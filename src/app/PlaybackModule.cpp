#include "app/PlaybackModule.h"
#include "app/BiliController.h"
#include "app/DownloadQueue.h"
#include "core/JsonUtils.h"
#include "models/Models.h"
#include "app/NetworkApi.h"
#include "media/CdnSelector.h"
#include "app/BackendCore.h"
#include "app/HeartbeatBridge.h"
#include "api/SubtitleService.h"
#include "app/HistoryModule.h"
#include "app/LoginModule.h"
#include "app/SeasonModule.h"

#include <QCoreApplication>
#include <QDateTime>
#include <QDebug>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QMap>
#include <QPointer>
#include <QProcess>
#include <QRegExp>
#include <QSettings>
#include <QStandardPaths>
#include <QStringListModel>
#include <QTemporaryFile>
#include <QTimer>
#include <QUrl>
#include <QUrlQuery>
#include <QtGlobal>
#include <algorithm>
#include <cmath>
#include <functional>
#include <limits>
#include <utility>

namespace {

struct CurrentPartPlaybackInfo {
  int index = 1;
  int count = 1;
  int duration = 0;
};

CurrentPartPlaybackInfo currentPartPlaybackInfo(qint64 currentCid, int fallbackDuration,
                                                VideoPartListModel *partModel) {
  CurrentPartPlaybackInfo info;
  info.duration = fallbackDuration;
  if (!partModel || partModel->count() <= 0) return info;

  info.count = qMax(1, partModel->count());
  for (int i = 0; i < partModel->count(); ++i) {
    QModelIndex idx = partModel->index(i, 0);
    qint64 cid = partModel->data(idx, VideoPartListModel::CidRole).toLongLong();
    if (cid != currentCid) continue;

    info.index = i + 1;
    int partDuration = partModel->data(idx, VideoPartListModel::DurationRole).toInt();
    if (partDuration > 0) info.duration = partDuration;
    break;
  }
  return info;
}

QString biliHeartbeatScriptOpts(qint64 aid, qint64 cid, const QString &bvid, int duration,
                                VideoPartListModel *partModel) {
  CurrentPartPlaybackInfo part = currentPartPlaybackInfo(cid, duration, partModel);
  QString heartbeatUrl;
  if (auto *bridge = BiliBackend::BiliBackendCore::instance()->heartbeatBridge()) {
    if (bridge->ensureStarted()) {
      heartbeatUrl = bridge->heartbeatUrl();
    }
  }
  QString opts = QStringLiteral("--script-opts=bili-aid=%1,bili-cid=%2,bili-bvid=%3,"
                                "bili-part-index=%4,bili-part-count=%5,bili-part-duration=%6,"
                                "bili-type=3,bili-sub-type=0,bili-epid=0,bili-sid=0")
                     .arg(aid)
                     .arg(cid)
                     .arg(bvid)
                     .arg(part.index)
                     .arg(part.count)
                     .arg(part.duration);
  if (!heartbeatUrl.isEmpty()) {
    opts += QStringLiteral(",bili-heartbeat_url=") + heartbeatUrl;
  }
  return opts;
}

struct ParsedSubtitleRequest {
  qint64 aid = 0;
  qint64 cid = 0;
  qint64 sid = 0;
  QString bvid;
  QString subtitleUrlHint;
  BiliBackend::SubtitleStyleOptions style;
};

bool parseSubtitleAssRequest(const QString &subtitleUrl, ParsedSubtitleRequest *out) {
  if (!out || subtitleUrl.isEmpty()) return false;
  const QUrl url(subtitleUrl);
  const QUrlQuery query(url);
  QMap<QString, QString> map;
  const auto items = query.queryItems(QUrl::FullyDecoded);
  for (const auto &it : items) {
    map.insert(it.first, it.second);
  }
  out->aid = map.value(QStringLiteral("aid")).toLongLong();
  out->cid = map.value(QStringLiteral("cid")).toLongLong();
  out->sid = map.value(QStringLiteral("sid")).toLongLong();
  out->bvid = map.value(QStringLiteral("bvid")).trimmed();
  out->subtitleUrlHint = map.value(QStringLiteral("subtitle_url")).trimmed();
  BiliBackend::SubtitleStyleOptions::fromQueryMap(map, &out->style, nullptr);
  return out->sid > 0 || !out->subtitleUrlHint.isEmpty();
}

void stopHeartbeatBridgeIfRunning() {
  if (auto *core = BiliBackend::BiliBackendCore::existingInstance()) {
    if (auto *bridge = core->heartbeatBridge()) {
      bridge->stop();
    }
  }
}

} // namespace

BiliPlaybackModule::BiliPlaybackModule(BiliController *controller)
    : QObject(controller), m_controller(controller) {
  initializeCdn();
  connect(controller->network(), &BiliNetwork::requestsCanceled, this, [this]() {
    cancelSourceSelection();
    cancelCdnSpeedTest();
  });
  connect(controller, &BiliController::videoDetailChanged, this, [this]() {
    if (m_sourcesCid > 0 && (m_sourcesCid != m_controller->videoCid() ||
                            m_sourcesBvid != m_controller->videoBvid())) {
      cancelSourceSelection();
    }
    if (m_embeddedCid > 0 &&
        (m_embeddedCid != m_controller->videoCid() ||
         m_embeddedBvid != m_controller->videoBvid())) {
      cancelEmbeddedPlayback();
    }
  });
}

BiliPlaybackModule::~BiliPlaybackModule() {
  // 控制器的成员先于业务模块销毁；析构只清理模块自身，不再访问控制器。
  if (m_cdnSelector) m_cdnSelector->cancel();
  if (m_speedSelector) m_speedSelector->cancel();
  if (!m_embeddedSubtitlePath.isEmpty()) QFile::remove(m_embeddedSubtitlePath);
}

// ====== 取消下载 ======

void BiliPlaybackModule::cancelDownload() {
  BiliDownloadQueue::instance()->pauseAll();
}

void BiliPlaybackModule::cleanupTempSubtitle() {
  cancelEmbeddedPlayback();
  // 清掉请求 key，让页面销毁后迟到的 fetch 回调直接 return
  m_controller->m_playUrlLoadingKey.clear();
  m_controller->m_acceptQualitiesLoadingKey.clear();

  if (m_controller->m_tempSubtitlePath.isEmpty()) {
    m_controller->clearPlayResult();
    return;
  }

  const QString subtitlePath = m_controller->m_tempSubtitlePath;

  // mpv 以路径参数读字幕有打开时延，播放器仍在运行时不删，退出后再清
  if (isExternalPlayerRunning() && m_controller->m_externalPlayerProcess) {
    QPointer<BiliController> self(m_controller);
    QPointer<QProcess> proc(m_controller->m_externalPlayerProcess);
    QObject::connect(proc, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished),
                     proc,
                     [self, proc, subtitlePath](int, QProcess::ExitStatus) {
                       if (!self)
                         return;
                       QFile::remove(subtitlePath);
                       if (self->m_tempSubtitlePath == subtitlePath) {
                         self->m_tempSubtitlePath.clear();
                       }
                     });
    // 页面销毁时不立即删除；m_tempSubtitlePath 保留，待 mpv 退出后清理。
    m_controller->clearPlayResult();
    return;
  }

  QFile::remove(subtitlePath);
  m_controller->m_tempSubtitlePath.clear();
  m_controller->clearPlayResult();
}

bool BiliPlaybackModule::isExternalPlayerRunning() const {
  return m_controller->m_externalPlayerProcess &&
         m_controller->m_externalPlayerProcess->state() != QProcess::NotRunning;
}

bool BiliPlaybackModule::externalPlayerRunning() const {
  return isExternalPlayerRunning();
}

QString BiliPlaybackModule::externalPlayerTitle() const {
  QString title = m_controller->videoTitle().trimmed();
  if (title.isEmpty()) {
    title = m_controller->m_currentVideo.bvid.trimmed();
  }
  return title;
}

int BiliPlaybackModule::resumeStartSeconds() const {
  if (m_controller->m_playbackProgressCid <= 0 || m_controller->m_playbackProgressCid != m_controller->m_currentVideo.cid) {
    return 0;
  }
  int seconds = m_controller->m_playbackProgressSeconds;
  if (seconds <= 0) {
    return 0;
  }
  if (m_controller->m_currentVideo.duration > 0 && seconds >= m_controller->m_currentVideo.duration) {
    return 0;
  }
  return seconds;
}

void BiliPlaybackModule::appendResumeStartArg(QStringList &args) const {
  int seconds = resumeStartSeconds();
  if (seconds > 0) {
    args << ("--start=" + QString::number(seconds));
  }
}

bool BiliPlaybackModule::startExternalPlayer(const QStringList &args) {
  const QString player = "/userdisk/mpv/mpv";
  if (!QFile::exists(player)) {
    emit m_controller->toastMessage("外部播放器不存在");
    return false;
  }

  if (isExternalPlayerRunning()) {
    emit m_controller->toastMessage("播放器已在运行，请先关闭当前窗口");
    return false;
  }

  auto *process = new QProcess(m_controller);
  process->setProgram(player);
  process->setArguments(args);

  QObject::connect(process, &QProcess::errorOccurred, m_controller,
          [this, process](QProcess::ProcessError error) {
            if (process != m_controller->m_externalPlayerProcess) {
              process->deleteLater();
              return;
            }

            QString detail = process->errorString();
            if (detail.isEmpty()) {
              detail = QString::number(static_cast<int>(error));
            }
            emit m_controller->toastMessage(QString("启动外部播放器失败：%1").arg(detail));
            m_controller->m_externalPlayerProcess = nullptr;
            stopHeartbeatBridgeIfRunning();
            process->deleteLater();
          });

  QObject::connect(process,
          QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished), m_controller,
          [this, process](int, QProcess::ExitStatus) {
            if (process == m_controller->m_externalPlayerProcess) {
              m_controller->m_externalPlayerProcess = nullptr;
              stopHeartbeatBridgeIfRunning();
            }
            process->deleteLater();
          });

  m_controller->m_externalPlayerProcess = process;
  process->start();
  return true;
}

QVariantMap BiliPlaybackModule::localMediaSource(const QString &path) {
  const QFileInfo file(path.startsWith("file:") ? QUrl(path).toLocalFile() : path);
  if (!file.isAbsolute() || !file.isFile()) {
    emit m_controller->toastMessage(QStringLiteral("本地文件不存在或已被移动"));
    return {};
  }
  if (!file.isReadable() || file.size() <= 0) {
    emit m_controller->toastMessage(QStringLiteral("本地文件无法读取或为空"));
    return {};
  }
  QVariantMap media{{"path", file.absoluteFilePath()},
                   {"url", QUrl::fromLocalFile(file.absoluteFilePath()).toString(QUrl::FullyEncoded)},
                   {"title", file.completeBaseName()}};
  const QFileInfo subtitle(file.dir().filePath(file.completeBaseName() + ".ass"));
  if (subtitle.isFile() && subtitle.isReadable() && subtitle.size() > 0) {
    media.insert("subtitlePath", subtitle.absoluteFilePath());
    media.insert("subtitleUrl", QUrl::fromLocalFile(subtitle.absoluteFilePath()).toString(QUrl::FullyEncoded));
  }
  return media;
}

bool BiliPlaybackModule::launchLocalFile(const QString &path, const QString &title) {
  const auto media = localMediaSource(path);
  if (media.isEmpty()) return false;
  // Local files have their own title and subtitle. Never reuse another video's
  // online resume offset, selected subtitle, or heartbeat identifiers.
  QStringList args;
  args << ("--force-media-title=" + (title.trimmed().isEmpty() ? media.value("title").toString() : title));
  if (media.contains("subtitlePath")) args << ("--sub-file=" + media.value("subtitlePath").toString());
  args << "--" << media.value("path").toString();
  return startExternalPlayer(args);
}

void BiliPlaybackModule::launchExternalPlayer(const QString &path) {
  if (path.isEmpty()) {
    emit m_controller->toastMessage("播放路径为空");
    return;
  }

  QString filePath = path;
  if (filePath.startsWith("file://")) {
    filePath = filePath.mid(7);
  }

  QStringList args;
  args << ("--force-media-title=" + externalPlayerTitle());
  appendResumeStartArg(args);
  args << filePath;
  if (filePath.startsWith("http")) {
    args << "--referrer=https://www.bilibili.com"
         << "--user-agent=Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"
         << biliHeartbeatScriptOpts(m_controller->videoAid(), m_controller->m_currentVideo.cid,
                                  m_controller->m_currentVideo.bvid, m_controller->m_currentVideo.duration,
                                  m_controller->m_videoPartModel);
  }
  startExternalPlayer(args);
}

void BiliPlaybackModule::launchExternalPlayerWithSubtitle(const QString &path, const QString &subtitlePath) {
  if (path.isEmpty()) {
    emit m_controller->toastMessage("播放路径为空");
    return;
  }

  QString filePath = path;
  QString sub = subtitlePath;
  if (filePath.startsWith("file://")) {
    filePath = filePath.mid(7);
  }
  if (sub.startsWith("file://")) {
    sub = sub.mid(7);
  }

  QStringList args;
  args << ("--force-media-title=" + externalPlayerTitle());
  appendResumeStartArg(args);
  args << filePath;
  if (!sub.isEmpty()) {
    args << ("--sub-file=" + sub);
  }
  if (filePath.startsWith("http")) {
    args << "--referrer=https://www.bilibili.com"
         << "--user-agent=Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"
         << biliHeartbeatScriptOpts(m_controller->videoAid(), m_controller->m_currentVideo.cid,
                                  m_controller->m_currentVideo.bvid, m_controller->m_currentVideo.duration,
                                  m_controller->m_videoPartModel);
  }
  startExternalPlayer(args);
}

void BiliPlaybackModule::downloadSelectedSubtitle(std::function<void(const QString &subtitlePath)> onFinished) {
  const QString subtitleUrl = m_controller->selectedSubtitleAssUrl();
  if (subtitleUrl.isEmpty()) {
    if (onFinished) onFinished(QString());
    return;
  }

  if (!m_controller->m_tempSubtitlePath.isEmpty()) {
    QFile oldSubtitle(m_controller->m_tempSubtitlePath);
    if (oldSubtitle.exists()) {
      oldSubtitle.remove();
    }
    m_controller->m_tempSubtitlePath.clear();
  }

  const QString tempDir = QStandardPaths::writableLocation(QStandardPaths::TempLocation);
  const QString baseName = QString("bili_sub_%1_%2_%3_%4")
                               .arg(m_controller->m_currentVideo.bvid)
                               .arg(m_controller->m_currentVideo.cid)
                               .arg(m_controller->m_selectedSubtitleId)
                               .arg(QDateTime::currentMSecsSinceEpoch());
  const QString subtitlePath = QDir(tempDir).filePath(baseName + ".ass");
  m_controller->m_tempSubtitlePath = subtitlePath;

  ParsedSubtitleRequest subReq;
  auto *subService = BiliBackend::BiliBackendCore::instance()->subtitles();
  if (!subService || !parseSubtitleAssRequest(subtitleUrl, &subReq)) {
    m_controller->m_tempSubtitlePath.clear();
    if (onFinished) onFinished(QString());
    return;
  }

  QPointer<BiliController> self(m_controller);
  subService->fetchAssToFile(
      subReq.aid, subReq.cid, subReq.sid, subReq.bvid, subReq.subtitleUrlHint, subReq.style,
      subtitlePath,
      [self, onFinished](bool ok, int, const QString &path, const QString &msg) {
        if (!self) return;
        if (ok && !path.isEmpty()) {
          if (onFinished) onFinished(path);
          return;
        }
        self->m_tempSubtitlePath.clear();
        emit self->toastMessage(QString("字幕加载失败：%1").arg(msg));
        if (onFinished) onFinished(QString());
      });
}

void BiliPlaybackModule::launchExternalPlayerWithAudioUrl(const QString &videoUrl, const QString &audioUrl) {
  if (videoUrl.isEmpty() || audioUrl.isEmpty()) {
    emit m_controller->toastMessage("播放地址不完整");
    return;
  }

  QStringList args;
  args << ("--force-media-title=" + externalPlayerTitle());
  appendResumeStartArg(args);
  args << videoUrl << ("--audio-file=" + audioUrl)
       << "--referrer=https://www.bilibili.com"
       << "--user-agent=Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"
       << biliHeartbeatScriptOpts(m_controller->videoAid(), m_controller->m_currentVideo.cid,
                                  m_controller->m_currentVideo.bvid, m_controller->m_currentVideo.duration,
                                  m_controller->m_videoPartModel);

  startExternalPlayer(args);
}

void BiliPlaybackModule::launchExternalPlayerWithAudioUrlAndSubtitle(const QString &videoUrl, const QString &audioUrl, const QString &subtitlePath) {
  if (videoUrl.isEmpty() || audioUrl.isEmpty()) {
    emit m_controller->toastMessage("播放地址不完整");
    return;
  }

  QString sub = subtitlePath;
  if (sub.startsWith("file://")) {
    sub = sub.mid(7);
  }

  QStringList args;
  args << ("--force-media-title=" + externalPlayerTitle());
  appendResumeStartArg(args);
  args << videoUrl << ("--audio-file=" + audioUrl);
  if (!sub.isEmpty()) {
    args << ("--sub-file=" + sub);
  }
  args << "--referrer=https://www.bilibili.com"
       << "--user-agent=Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"
       << biliHeartbeatScriptOpts(m_controller->videoAid(), m_controller->m_currentVideo.cid,
                                  m_controller->m_currentVideo.bvid, m_controller->m_currentVideo.duration,
                                  m_controller->m_videoPartModel);

  qDebug() << "[BiliController] launchExternalPlayerWithAudioUrlAndSubtitle"
           << "sub=" << sub;

  startExternalPlayer(args);
}

void BiliPlaybackModule::fetchSubtitleList(bool silent) {
  fetchSubtitleListInternal(silent);
}

void BiliPlaybackModule::fetchSubtitleListInternal(bool silent, std::function<void()> onFinished) {
  if (m_controller->m_currentVideo.aid <= 0 || m_controller->m_currentVideo.cid <= 0) {
    if (!silent) emit m_controller->toastMessage("视频信息不完整，无法获取字幕");
    if (onFinished) onFinished();
    return;
  }

  const qint64 requestAid = m_controller->m_currentVideo.aid;
  const qint64 requestCid = m_controller->m_currentVideo.cid;
  const QString requestBvid = m_controller->m_currentVideo.bvid;
  const QString requestKey = m_controller->currentSubtitleRequestKey();
  if (m_controller->m_subtitleItemsKey == requestKey) {
    m_controller->applyDefaultSubtitleSelection();
    if (onFinished) onFinished();
    return;
  }
  if (m_controller->m_subtitleItemsLoadingKey == requestKey) {
    if (onFinished) {
      if (m_subtitleCallbackKey != requestKey) {
        m_subtitleCallbacks.clear();
        m_subtitleCallbackKey = requestKey;
      }
      m_subtitleCallbacks.push_back(std::move(onFinished));
    }
    return;
  }

  if (onFinished) {
    m_subtitleCallbackKey = requestKey;
    m_subtitleCallbacks.clear();
    m_subtitleCallbacks.push_back(std::move(onFinished));
  }

  QMap<QString, QString> params;
  params["aid"] = QString::number(requestAid);
  params["cid"] = QString::number(requestCid);
  params["bvid"] = requestBvid;

  m_controller->m_subtitleItemsLoadingKey = requestKey;
  QPointer<BiliController> self(m_controller);
  m_controller->m_network->get(
      "/video/subtitle/list", params,
      [self, requestAid, requestCid, requestBvid, requestKey](const QJsonObject &data) {
        if (!self)
          return;
        if (self->m_currentVideo.aid != requestAid ||
            self->m_currentVideo.cid != requestCid ||
            self->m_currentVideo.bvid != requestBvid) {
          if (self->m_subtitleItemsLoadingKey == requestKey) {
            self->m_subtitleItemsLoadingKey.clear();
          }
          return;
        }
        self->m_subtitleItemsLoadingKey.clear();
        self->m_subtitleItemsKey = requestKey;
        self->setSubtitleItems(data.value("subtitles").toArray());
        self->applyDefaultSubtitleSelection();
        if (self->m_playbackModule) {
          self->m_playbackModule->runSubtitleListCallbacks(requestKey);
        }
      },
      [self, requestAid, requestCid, requestBvid, requestKey, silent](int, const QString &msg) {
        if (!self)
          return;
        if (self->m_subtitleItemsLoadingKey == requestKey) {
          self->m_subtitleItemsLoadingKey.clear();
        }
        if (self->m_currentVideo.aid != requestAid ||
            self->m_currentVideo.cid != requestCid ||
            self->m_currentVideo.bvid != requestBvid) {
          return;
        }
        self->clearSubtitleItems();
        if (!silent) emit self->toastMessage(QString("获取字幕列表失败：%1").arg(msg));
        if (self->m_playbackModule) {
          self->m_playbackModule->runSubtitleListCallbacks(requestKey);
        }
      });
}

void BiliPlaybackModule::selectSubtitle(qint64 subtitleId, const QString &label) {
  m_controller->m_subtitleSelectionOverridden = true;
  m_controller->setSelectedSubtitle(subtitleId, label);
}

void BiliPlaybackModule::clearSelectedSubtitle() {
  m_controller->m_subtitleSelectionOverridden = true;
  m_controller->setSelectedSubtitle(0, QString());
}

void BiliPlaybackModule::setSubtitleFontSize(int value) {
  value = qBound(6, value, 40);
  if (m_controller->m_subtitleFontSize == value) return;
  m_controller->m_subtitleFontSize = value;
  QSettings settings("BiliPocket", "BiliPlugin");
  settings.setValue("subtitleFontSize", m_controller->m_subtitleFontSize);
  settings.sync();
  emit m_controller->subtitleStyleChanged();
}

void BiliPlaybackModule::setSubtitleMarginV(int value) {
  value = qBound(0, value, 30);
  if (m_controller->m_subtitleMarginV == value) return;
  m_controller->m_subtitleMarginV = value;
  QSettings settings("BiliPocket", "BiliPlugin");
  settings.setValue("subtitleMarginV", m_controller->m_subtitleMarginV);
  settings.sync();
  emit m_controller->subtitleStyleChanged();
}

void BiliPlaybackModule::setSubtitleSpacing(double value) {
  if (value < 0) value = 0;
  if (value > 6.0) value = 6.0;
  if (qFuzzyCompare(m_controller->m_subtitleSpacing, value)) return;
  m_controller->m_subtitleSpacing = value;
  QSettings settings("BiliPocket", "BiliPlugin");
  settings.setValue("subtitleSpacing", m_controller->m_subtitleSpacing);
  settings.sync();
  emit m_controller->subtitleStyleChanged();
}

void BiliPlaybackModule::setSubtitleWeight(int value) {
  value = qBound(100, value, 900);
  if (m_controller->m_subtitleWeight == value) return;
  m_controller->m_subtitleWeight = value;
  QSettings settings("BiliPocket", "BiliPlugin");
  settings.setValue("subtitleWeight", m_controller->m_subtitleWeight);
  settings.sync();
  emit m_controller->subtitleStyleChanged();
}

void BiliPlaybackModule::setSubtitleColorPreset(const QString &value) {
  QString preset = value;
  if (preset != "white" && preset != "yellow" && preset != "cyan" && preset != "black") {
    preset = "white";
  }
  if (m_controller->m_subtitleColorPreset == preset) return;
  m_controller->m_subtitleColorPreset = preset;
  QSettings settings("BiliPocket", "BiliPlugin");
  settings.setValue("subtitleColorPreset", m_controller->m_subtitleColorPreset);
  settings.sync();
  emit m_controller->subtitleStyleChanged();
}

void BiliPlaybackModule::setSubtitleOutlineEnabled(bool enabled) {
  if (m_controller->m_subtitleOutlineEnabled == enabled) return;
  m_controller->m_subtitleOutlineEnabled = enabled;
  QSettings settings("BiliPocket", "BiliPlugin");
  settings.setValue("subtitleOutlineEnabled", m_controller->m_subtitleOutlineEnabled);
  settings.sync();
  emit m_controller->subtitleStyleChanged();
}

void BiliPlaybackModule::setSubtitleOutlineWidth(int value) {
  value = qBound(1, value, 6);
  if (m_controller->m_subtitleOutlineWidth == value) return;
  m_controller->m_subtitleOutlineWidth = value;
  QSettings settings("BiliPocket", "BiliPlugin");
  settings.setValue("subtitleOutlineWidth", m_controller->m_subtitleOutlineWidth);
  settings.sync();
  emit m_controller->subtitleStyleChanged();
}

void BiliPlaybackModule::setSubtitleBackgroundEnabled(bool enabled) {
  if (m_controller->m_subtitleBackgroundEnabled == enabled) return;
  m_controller->m_subtitleBackgroundEnabled = enabled;
  QSettings settings("BiliPocket", "BiliPlugin");
  settings.setValue("subtitleBackgroundEnabled", m_controller->m_subtitleBackgroundEnabled);
  settings.sync();
  emit m_controller->subtitleStyleChanged();
}

void BiliPlaybackModule::setSubtitleBackgroundOpacity(double value) {
  if (value < 0.0) value = 0.0;
  if (value > 1.0) value = 1.0;
  if (qFuzzyCompare(m_controller->m_subtitleBackgroundOpacity, value)) return;
  m_controller->m_subtitleBackgroundOpacity = value;
  QSettings settings("BiliPocket", "BiliPlugin");
  settings.setValue("subtitleBackgroundOpacity", m_controller->m_subtitleBackgroundOpacity);
  settings.sync();
  emit m_controller->subtitleStyleChanged();
}

void BiliPlaybackModule::setVideoCardOffscreenPlaceholderEnabled(bool enabled) {
  if (m_controller->m_videoCardOffscreenPlaceholderEnabled == enabled) return;
  m_controller->m_videoCardOffscreenPlaceholderEnabled = enabled;
  QSettings settings("BiliPocket", "BiliPlugin");
  settings.setValue("videoCardOffscreenPlaceholderEnabled", m_controller->m_videoCardOffscreenPlaceholderEnabled);
  settings.sync();
  emit m_controller->preferenceSettingsChanged();
}

void BiliPlaybackModule::setVideoDetailPreloadEnabled(bool enabled) {
  if (m_controller->m_videoDetailPreloadEnabled == enabled) return;
  m_controller->m_videoDetailPreloadEnabled = enabled;
  QSettings settings("BiliPocket", "BiliPlugin");
  settings.setValue("videoDetailPreloadEnabled", m_controller->m_videoDetailPreloadEnabled);
  settings.sync();
  emit m_controller->preferenceSettingsChanged();
}

void BiliPlaybackModule::setDefaultSubtitleEnabled(bool enabled) {
  if (m_controller->m_defaultSubtitleEnabled == enabled) return;
  m_controller->m_defaultSubtitleEnabled = enabled;
  QSettings settings("BiliPocket", "BiliPlugin");
  settings.setValue("defaultSubtitleEnabled", m_controller->m_defaultSubtitleEnabled);
  settings.sync();
  if (enabled) {
    m_defaultSubtitleAttemptedKey.clear();
    m_controller->m_subtitleSelectionOverridden = false;
    if (!m_controller->applyDefaultSubtitleSelection()) {
      fetchSubtitleList(true);
    }
  }
  emit m_controller->preferenceSettingsChanged();
}

void BiliPlaybackModule::setPreferMp4Stream(bool enabled) {
  if (m_controller->m_preferMp4Stream == enabled) return;
  m_controller->m_preferMp4Stream = enabled;
  QSettings settings("BiliPocket", "BiliPlugin");
  settings.setValue("preferMp4Stream", m_controller->m_preferMp4Stream);
  settings.sync();
  emit m_controller->preferenceSettingsChanged();
}

void BiliPlaybackModule::setUseEmbeddedPlayer(bool enabled) {
  if (m_controller->m_useEmbeddedPlayer == enabled) return;
  m_controller->m_useEmbeddedPlayer = enabled;
  QSettings settings("BiliPocket", "BiliPlugin");
  settings.setValue("useEmbeddedPlayer", enabled);
  settings.sync();
  emit m_controller->preferenceSettingsChanged();
}

void BiliPlaybackModule::cancelEmbeddedPlayback() {
  cancelSourceSelection();
  m_recoveringPlayback = false;
  m_recoveryAttempts = 0;
  m_refreshedForRecovery = false;
  m_failedVideoUrls.clear();
  m_failedAudioUrls.clear();
  emit cdnSelectionChanged();
  ++m_embeddedGeneration;
  m_embeddedActive = false;
  m_embeddedAid = 0;
  m_embeddedCid = 0;
  m_embeddedBvid.clear();
  m_embeddedDuration = 0;
  if (!m_embeddedSubtitlePath.isEmpty()) {
    QFile::remove(m_embeddedSubtitlePath);
    m_embeddedSubtitlePath.clear();
  }
}

void BiliPlaybackModule::prepareEmbeddedPlayback() {
  cancelEmbeddedPlayback();
  const bool separateAudio = !m_controller->m_dashVideoUrl.isEmpty() &&
                             !m_controller->m_dashAudioUrl.isEmpty();
  const QString videoUrl = separateAudio ? m_controller->m_dashVideoUrl : m_controller->m_playUrl;
  const QString audioUrl = separateAudio ? m_controller->m_dashAudioUrl : QString();
  const auto validStream = [](const QString &value) {
    const QUrl url(value);
    return url.isValid() && !url.host().isEmpty() &&
           (url.scheme() == "http" || url.scheme() == "https");
  };
  if (!validStream(videoUrl) || (!audioUrl.isEmpty() && !validStream(audioUrl))) {
    emit embeddedPlaybackFailed(QStringLiteral("播放地址尚未准备好或无效"));
    return;
  }
  if (m_controller->videoAid() <= 0 || m_controller->videoCid() <= 0 ||
      m_controller->videoBvid().isEmpty()) {
    emit embeddedPlaybackFailed(QStringLiteral("视频信息不完整，无法播放"));
    return;
  }

  m_embeddedAid = m_controller->videoAid();
  m_embeddedCid = m_controller->videoCid();
  m_embeddedBvid = m_controller->videoBvid();
  m_embeddedDuration = currentPartPlaybackInfo(m_embeddedCid, m_controller->m_currentVideo.duration,
                                               m_controller->m_videoPartModel).duration;
  const quint64 generation = m_embeddedGeneration;
  int startSeconds = resumeStartSeconds();
  if (m_embeddedDuration > 0 && startSeconds >= m_embeddedDuration) startSeconds = 0;
  QPointer<BiliPlaybackModule> self(this);
  const auto isCurrent = [self, generation]() {
    return self && self->m_embeddedGeneration == generation &&
           self->m_embeddedCid == self->m_controller->videoCid() &&
           self->m_embeddedBvid == self->m_controller->videoBvid();
  };
  const auto ready = [self, isCurrent, videoUrl, audioUrl, startSeconds](const QString &subtitleUrl) {
    if (!isCurrent()) return;
    self->m_embeddedActive = true;
    emit self->embeddedPlaybackReady(videoUrl, audioUrl, subtitleUrl, startSeconds);
  };
  const auto loadSubtitle = [self, isCurrent, ready]() {
    if (!isCurrent()) return;
    const QString subtitleUrl = self->m_controller->selectedSubtitleAssUrl();
    if (subtitleUrl.isEmpty()) {
      ready(QString());
      return;
    }
    // The embedded plugin accepts local ASS files. Fetch content via in-process subtitle
    // service so a cancelled preparation never leaves a partially written file or starts another video.
    ParsedSubtitleRequest subReq;
    auto *subService = BiliBackend::BiliBackendCore::instance()->subtitles();
    if (!subService || !parseSubtitleAssRequest(subtitleUrl, &subReq)) {
      ready(QString());
      return;
    }
    subService->fetchAssContent(
        subReq.aid, subReq.cid, subReq.sid, subReq.bvid, subReq.subtitleUrlHint, subReq.style,
        [self, isCurrent, ready](bool ok, int, const QString &assContent, const QString &message) {
          if (!isCurrent()) return;
          if (!ok || assContent.isEmpty()) {
            emit self->m_controller->toastMessage(QStringLiteral("字幕加载失败：%1").arg(message));
            ready(QString());
            return;
          }
          const QByteArray data = assContent.toUtf8();
          QTemporaryFile subtitle(QDir(QStandardPaths::writableLocation(QStandardPaths::TempLocation))
                                      .filePath(QStringLiteral("bili_embedded_XXXXXX.ass")));
          if (!subtitle.open() || subtitle.write(data) != data.size() || !subtitle.flush()) {
            emit self->m_controller->toastMessage(QStringLiteral("字幕临时文件写入失败，将继续播放"));
            ready(QString());
            return;
          }
          self->m_embeddedSubtitlePath = subtitle.fileName();
          subtitle.setAutoRemove(false);
          subtitle.close();
          ready(QUrl::fromLocalFile(self->m_embeddedSubtitlePath).toString());
        });
  };
  if (!ensureDefaultSubtitleForCurrentVideo(loadSubtitle)) {
    loadSubtitle();
  }
}

void BiliPlaybackModule::reportEmbeddedProgress(double position, double duration, bool finished) {
  if (!m_embeddedActive || m_embeddedCid != m_controller->videoCid() ||
      m_embeddedBvid != m_controller->videoBvid() || !std::isfinite(position) || position < 0) {
    return;
  }
  const double maxSeconds = std::numeric_limits<int>::max();
  const int durationSeconds = std::isfinite(duration) && duration > 0
                                 ? static_cast<int>(qMin(duration, maxSeconds)) : m_embeddedDuration;
  int seconds = static_cast<int>(qMin(position, maxSeconds));
  if (durationSeconds > 0) seconds = qMin(seconds, durationSeconds);
  if (finished && durationSeconds > 0) seconds = durationSeconds;
  m_controller->m_playbackProgressCid = m_embeddedCid;
  m_controller->m_playbackProgressSeconds = seconds;
  emit m_controller->playbackProgressChanged();

  // The QML player reports periodically and on pause/close; anonymous playback
  // still updates local resume state without submitting a login-only heartbeat.
  if (m_controller->loggedIn()) {
    QMap<QString, QString> params;
    params["aid"] = QString::number(m_embeddedAid);
    params["cid"] = QString::number(m_embeddedCid);
    params["bvid"] = m_embeddedBvid;
    params["played_time"] = finished ? QStringLiteral("-1") : QString::number(seconds);
    if (durationSeconds > 0) params["video_duration"] = QString::number(durationSeconds);
    m_controller->m_network->get("/player/heartbeat", params,
                               [](const QJsonObject &) {}, [](int, const QString &) {});
  }
  if (finished) m_embeddedActive = false;
}

void BiliPlaybackModule::runSubtitleListCallbacks(const QString &requestKey) {
  if (m_subtitleCallbackKey != requestKey) {
    return;
  }
  auto callbacks = std::move(m_subtitleCallbacks);
  m_subtitleCallbacks.clear();
  m_subtitleCallbackKey.clear();
  for (const auto &callback : callbacks) {
    if (callback) {
      callback();
    }
  }
}

bool BiliPlaybackModule::shouldLoadDefaultSubtitle() const {
  if (!m_controller->m_defaultSubtitleEnabled ||
      m_controller->m_subtitleSelectionOverridden ||
      m_controller->m_selectedSubtitleId > 0) {
    return false;
  }

  const QString requestKey = m_controller->currentSubtitleRequestKey();
  if (requestKey.isEmpty()) {
    return false;
  }

  if (m_controller->m_subtitleItemsKey == requestKey) {
    m_controller->applyDefaultSubtitleSelection();
    return false;
  }
  if (m_controller->m_subtitleItemsLoadingKey == requestKey) {
    return true;
  }
  if (m_defaultSubtitleAttemptedKey == requestKey) {
    return false;
  }
  return true;
}

bool BiliPlaybackModule::ensureDefaultSubtitleForCurrentVideo(std::function<void()> onFinished) {
  if (!shouldLoadDefaultSubtitle()) {
    return false;
  }
  m_defaultSubtitleAttemptedKey = m_controller->currentSubtitleRequestKey();
  fetchSubtitleListInternal(true, std::move(onFinished));
  return true;
}

void BiliPlaybackModule::launchExternalPlayerCurrentSelection() {
  if (shouldLoadDefaultSubtitle()) {
    m_defaultSubtitleAttemptedKey = m_controller->currentSubtitleRequestKey();
    QPointer<BiliController> self(m_controller);
    fetchSubtitleListInternal(true, [self]() {
      if (!self || !self->m_playbackModule) return;
      self->m_playbackModule->launchExternalPlayerCurrentSelection();
    });
    return;
  }

  if (m_controller->m_dashVideoUrl.isEmpty() || m_controller->m_dashAudioUrl.isEmpty()) {
    if (!m_controller->m_playUrl.isEmpty()) {
      if (m_controller->m_selectedSubtitleId <= 0) {
        launchExternalPlayer(m_controller->m_playUrl);
      } else {
        const QString playUrl = m_controller->m_playUrl;
        QPointer<BiliController> self(m_controller);
        downloadSelectedSubtitle([self, playUrl](const QString &subtitlePath) {
          if (!self || !self->m_playbackModule) return;
          if (subtitlePath.isEmpty()) {
            self->m_playbackModule->launchExternalPlayer(playUrl);
          } else {
            self->m_playbackModule->launchExternalPlayerWithSubtitle(playUrl, subtitlePath);
          }
        });
      }
      return;
    }
    emit m_controller->toastMessage("播放地址尚未准备好");
    return;
  }

  if (m_controller->m_selectedSubtitleId <= 0) {
    launchExternalPlayerWithAudioUrl(m_controller->m_dashVideoUrl, m_controller->m_dashAudioUrl);
    return;
  }

  const QString videoUrl = m_controller->m_dashVideoUrl;
  const QString audioUrl = m_controller->m_dashAudioUrl;
  QPointer<BiliController> self(m_controller);
  downloadSelectedSubtitle([self, videoUrl, audioUrl](const QString &subtitlePath) {
    if (!self || !self->m_playbackModule) return;
    if (subtitlePath.isEmpty()) {
      self->m_playbackModule->launchExternalPlayerWithAudioUrl(videoUrl, audioUrl);
    } else {
      self->m_playbackModule->launchExternalPlayerWithAudioUrlAndSubtitle(
          videoUrl, audioUrl, subtitlePath);
    }
  });
}
