#include "media/DownloadWorker.h"
#include "media/DownloadTransfer.h"
#include "media/DownloadTypes.h"
#include "api/AuthStore.h"
#include "api/ApiConfig.h"
#include "core/StoragePaths.h"
#include "core/FileUtils.h"
#include "media/MediaMerger.h"
#include "api/SubtitleService.h"
#include "api/UpstreamClient.h"

#include <QCryptographicHash>
#include <QDateTime>
#include <QDebug>
#include <QDir>
#include <QEventLoop>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QMetaObject>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QRegularExpression>
#include <QSet>
#include <QThread>
#include <QTimer>
#include <QUrl>
#include <QUrlQuery>

#include <cerrno>
#include <cstring>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

#include <memory>

namespace BiliBackend {

namespace {
constexpr qint64 kStreamBufferSize = 128 * 1024;
constexpr int kMaxIdleRetries = 3;
constexpr qint64 kSpeedWindowMs = 8000;
constexpr qint64 kSpeedMinElapsedMs = 1000;

class SpeedMeter {
public:
  void reset(qint64 nowMs, qint64 received) {
    m_samples.clear();
    m_samples.append({nowMs, received});
  }

  qint64 sample(qint64 nowMs, qint64 received) {
    if (m_samples.isEmpty() || received < m_samples.last().bytes) {
      reset(nowMs, received);
      return 0;
    }
    if (nowMs <= m_samples.last().atMs) {
      return 0;
    }
    m_samples.append({nowMs, received});
    const qint64 cutoff = nowMs - kSpeedWindowMs;
    while (m_samples.size() > 2 && m_samples.at(1).atMs <= cutoff) {
      m_samples.removeFirst();
    }
    const Sample first = m_samples.first();
    qint64 startMs = first.atMs;
    double bytesAtStart = static_cast<double>(first.bytes);
    if (first.atMs < cutoff && m_samples.size() >= 2) {
      const Sample next = m_samples.at(1);
      const double span = static_cast<double>(next.atMs - first.atMs);
      if (span > 0.0) {
        const double fraction = static_cast<double>(cutoff - first.atMs) / span;
        bytesAtStart += static_cast<double>(next.bytes - first.bytes) * fraction;
      }
      startMs = cutoff;
    }
    const qint64 elapsedMs = nowMs - startMs;
    if (elapsedMs < kSpeedMinElapsedMs) {
      return 0;
    }
    return static_cast<qint64>((static_cast<double>(received) - bytesAtStart) * 1000.0 /
                               static_cast<double>(elapsedMs));
  }

private:
  struct Sample {
    qint64 atMs = 0;
    qint64 bytes = 0;
  };
  QVector<Sample> m_samples;
};

struct PlayStreamInfo {
  int id = 0;
  QString codecs;
  QString url;
};

PlayStreamInfo chooseStream(const QVector<PlayStreamInfo> &streams, int qn) {
  PlayStreamInfo chosen;
  for (const auto &s : streams) {
    if (s.url.isEmpty()) continue;
    const bool better =
        chosen.url.isEmpty() || (s.id == qn && chosen.id != qn) ||
        (chosen.id != qn && s.id <= qn && (chosen.id > qn || s.id > chosen.id)) ||
        (chosen.id > qn && s.id < chosen.id) ||
        (s.id == chosen.id && s.codecs.startsWith(QLatin1String("avc")) &&
         !chosen.codecs.startsWith(QLatin1String("avc")));
    if (better) {
      chosen = s;
    }
  }
  return chosen;
}

bool copyFileStreamingAtomic(const QString &source, const QString &dest, QString *errOut) {
  QFile src(source);
  if (!src.open(QIODevice::ReadOnly)) {
    if (errOut) *errOut = src.errorString();
    return false;
  }
  const QString tmp = dest + QStringLiteral(".tmp");
  QFile::remove(tmp);
  const int fd =
      ::open(QFile::encodeName(tmp).constData(), O_CREAT | O_TRUNC | O_WRONLY, 0644);
  if (fd < 0) {
    if (errOut) *errOut = QString::fromLocal8Bit(std::strerror(errno));
    return false;
  }
  QByteArray buf;
  buf.resize(static_cast<int>(kStreamBufferSize));
  qint64 offset = 0;
  bool ok = true;
  while (!src.atEnd()) {
    const qint64 n = src.read(buf.data(), buf.size());
    if (n < 0) {
      ok = false;
      if (errOut) *errOut = src.errorString();
      break;
    }
    if (n == 0) break;
    if (!pwriteAll(fd, buf.constData(), n, offset, errOut)) {
      ok = false;
      break;
    }
    offset += n;
  }
  if (ok && ::fsync(fd) != 0) {
    ok = false;
    if (errOut) *errOut = QString::fromLocal8Bit(std::strerror(errno));
  }
  ::close(fd);
  if (ok && ::rename(QFile::encodeName(tmp).constData(),
                     QFile::encodeName(dest).constData()) != 0) {
    ok = false;
    if (errOut) *errOut = QString::fromLocal8Bit(std::strerror(errno));
  }
  if (!ok) {
    QFile::remove(tmp);
  }
  return ok;
}

bool publishFile(const QString &source, const QString &dest, QString *errOut) {
  const QByteArray srcNative = QFile::encodeName(source);
  const QByteArray dstNative = QFile::encodeName(dest);
  if (::link(srcNative.constData(), dstNative.constData()) == 0) {
    return true;
  }
  const int linkErr = errno;
  struct stat stSrc {};
  struct stat stDst {};
  const bool hasSrc = (::stat(srcNative.constData(), &stSrc) == 0);
  const bool hasDst = (::stat(dstNative.constData(), &stDst) == 0);
  if (hasSrc && hasDst && stSrc.st_dev == stDst.st_dev && stSrc.st_ino == stDst.st_ino) {
    return true;
  }
  if (hasSrc && !hasDst) {
    if (linkErr == EPERM || linkErr == EOPNOTSUPP || linkErr == ENOSYS) {
      if (::rename(srcNative.constData(), dstNative.constData()) == 0) {
        return true;
      }
      if (errno == EXDEV) {
        return copyFileStreamingAtomic(source, dest, errOut);
      }
      if (errOut) {
        *errOut = QStringLiteral("保存文件失败: ") + QString::fromLocal8Bit(std::strerror(errno));
      }
      return false;
    }
    if (linkErr == EXDEV) {
      return copyFileStreamingAtomic(source, dest, errOut);
    }
  }
  if (errOut) {
    *errOut = QStringLiteral("保存文件失败: ") + QString::fromLocal8Bit(std::strerror(linkErr));
  }
  return false;
}

QString sanitizeFileTitle(const QString &rawTitle, const QString &fallback) {
  QString cleaned;
  cleaned.reserve(rawTitle.size());
  static const QString kForbidden = QStringLiteral("/\\:*?\"<>|");
  for (const QChar &ch : rawTitle) {
    if (ch.unicode() < 32 || kForbidden.contains(ch)) {
      continue;
    }
    cleaned.append(ch);
  }
  cleaned = cleaned.trimmed();
  const QVector<uint> cps = cleaned.toUcs4();
  if (cps.size() > 60) {
    cleaned = QString::fromUcs4(cps.constData(), 60);
  }
  return cleaned.isEmpty() ? fallback : cleaned;
}

} // namespace

class BiliDownloadManager::Worker::Impl : public QObject {
public:
  explicit Impl(BiliDownloadManager *mgr, QObject *parent) : QObject(parent), m_mgr(mgr) {}

  void initOnThread() {
    m_nam = new QNetworkAccessManager(this);
    m_transfer = std::make_unique<BiliDownloadTransfer>(
        m_nam, m_activeReplies, [this]() { return isCanceled(); });
    if (m_mgr->m_stopRequested.load()) return;
    m_mgr->loadDisk();
    m_mgr->emitSnapshotThrottled(true);
  }

  void processNext() {
    if (m_running || m_mgr->m_stopRequested.load()) {
      return;
    }
    m_running = true;

    while (!m_mgr->m_stopRequested.load()) {
      DownloadTask task;
      bool found = false;
      {
        if (m_mgr->m_storageError.isEmpty()) {
          for (const auto &t : m_mgr->m_tasks) {
            if (t.state == QLatin1String("queued") && !m_mgr->taskPaused(t)) {
              task = t;
              found = true;
              break;
            }
          }
        }
        if (found) {
          m_mgr->m_activeId = task.id;
          ++m_mgr->m_activeGeneration;
          m_mgr->m_activeCanceled.store(false);
        }
      }
      if (!found) {
        break;
      }

      QString errMsg;
      const bool ok = executeTask(task, &errMsg);
      const bool canceled = m_mgr->m_activeCanceled.load() || m_mgr->m_stopRequested.load();

      {
        for (int i = 0; i < m_mgr->m_tasks.size(); ++i) {
          DownloadTask &live = m_mgr->m_tasks[i];
          if (live.id != task.id) continue;

          if (live.state == QLatin1String("deleting")) {
            QString delErr;
            if (live.deleteOutput) {
              if (live.output.isEmpty() && !task.output.isEmpty()) live.output = task.output;
              m_mgr->removePublishedFiles(live, &delErr);
              m_mgr->refreshPublishedKeysOnWorker();
            }
            QDir dir(m_mgr->taskDir(live.id));
            if (!delErr.isEmpty() || (dir.exists() && !dir.removeRecursively())) {
              live.state = QStringLiteral("error");
              live.status = delErr.isEmpty() ? QStringLiteral("清理失败") : delErr;
            } else {
              m_mgr->m_tasks.removeAt(i);
              m_mgr->resetPauseAfterRemoval();
            }
          } else if (ok) {
            live.state = QStringLiteral("complete");
            live.status = task.status;
            live.progress = 1.0;
            live.received = task.received;
            live.total = task.total;
            live.output = task.output;
            live.paused = false;
            live.runWhilePaused = false;
            m_mgr->markPublishedKeyOnWorker(live);
          } else if (canceled || m_mgr->taskPaused(live)) {
            m_mgr->setWaitingState(live);
          } else {
            live.state = QStringLiteral("error");
            live.status = QStringLiteral("下载失败: ") + errMsg;
          }
          if (i < m_mgr->m_tasks.size() && m_mgr->m_tasks[i].id == task.id) {
            m_mgr->m_tasks[i].speed = 0;
          }
          break;
        }
        m_mgr->m_activeId.clear();
        if (!m_mgr->saveDisk()) {
          m_mgr->m_diskPaused = true;
        } else {
          for (const auto &t : m_mgr->m_tasks) {
            if (t.id == task.id && t.state == QLatin1String("complete")) {
              QDir(m_mgr->taskDir(t.id)).removeRecursively();
            }
          }
        }
      }
      m_mgr->emitSnapshotThrottled(true);
    }

    m_running = false;
  }

  void abortActiveReplies() {
    const QList<QNetworkReply *> replies = m_activeReplies.values();
    m_activeReplies.clear();
    for (QNetworkReply *r : replies) {
      if (r && r->isRunning()) {
        r->abort();
      }
    }
  }

  void abortActiveReplies(const QString &id, quint64 generation) {
    if (m_mgr->m_activeId != id || m_mgr->m_activeGeneration != generation) return;
    abortActiveReplies();
  }

private:
  bool isCanceled() const {
    return m_mgr->m_activeCanceled.load() || m_mgr->m_stopRequested.load();
  }

  // 在 Worker 线程事件循环中同步等待单个轻量 JSON GET 请求（用于取播放地址/字幕）
  bool fetchJsonSync(const QString &url, const QMap<QString, QString> &signedParams,
                     bool withCookie, QJsonObject *rootOut, QString *errOut) {
    if (isCanceled()) {
      if (errOut) *errOut = QStringLiteral("已取消");
      return false;
    }
    QString fullUrl = url;
    const QByteArray q = buildSortedQuery(signedParams);
    if (!q.isEmpty()) {
      fullUrl += (fullUrl.contains(QLatin1Char('?')) ? QLatin1Char('&') : QLatin1Char('?')) +
                 QString::fromLatin1(q);
    }
    QNetworkRequest req(QUrl::fromEncoded(fullUrl.toUtf8(), QUrl::StrictMode));
    useManualCookies(req);
    req.setRawHeader("User-Agent", kDefaultUserAgent);
    req.setRawHeader("Referer", kDefaultReferer);
    if (withCookie && m_mgr->m_auth) {
      const QString ck = m_mgr->m_auth->snapshot().cookieHeader;
      if (!ck.isEmpty()) req.setRawHeader("Cookie", ck.toUtf8());
    }
    req.setAttribute(QNetworkRequest::RedirectPolicyAttribute,
                     QNetworkRequest::NoLessSafeRedirectPolicy);
    req.setTransferTimeout(15000);

    QNetworkReply *reply = m_nam->get(req);
    m_activeReplies.insert(reply);

    QEventLoop loop;
    QTimer cancelWatch;
    cancelWatch.setInterval(150);
    connect(&cancelWatch, &QTimer::timeout, &loop, [&]() {
      if (isCanceled() && reply->isRunning()) {
        reply->abort();
      }
    });
    connect(reply, &QNetworkReply::finished, &loop, &QEventLoop::quit);
    cancelWatch.start();
    loop.exec();
    cancelWatch.stop();

    m_activeReplies.remove(reply);
    const QByteArray body = reply->readAll();
    const auto netErr = reply->error();
    const QString netErrStr = reply->errorString();
    reply->deleteLater();

    if (isCanceled()) {
      if (errOut) *errOut = QStringLiteral("已取消");
      return false;
    }
    if (netErr != QNetworkReply::NoError && body.isEmpty()) {
      if (errOut) *errOut = netErrStr;
      return false;
    }
    if (!BiliUpstreamClient::parseBiliJson(body, rootOut, errOut)) {
      return false;
    }
    return true;
  }

  bool fetchPlayData(const DownloadTask &t, int fnval, int *qualityOut, QString *mp4UrlOut,
                     QVector<PlayStreamInfo> *videosOut, QVector<PlayStreamInfo> *audiosOut,
                     QString *errOut) {
    QMap<QString, QString> params;
    params.insert(QStringLiteral("avid"), QString::number(t.aid));
    params.insert(QStringLiteral("cid"), QString::number(t.cid));
    params.insert(QStringLiteral("qn"), QString::number(t.quality == 0 ? 16 : t.quality));
    params.insert(QStringLiteral("fnval"), QString::number(fnval));
    params.insert(QStringLiteral("fourk"), QStringLiteral("1"));
    params.insert(QStringLiteral("fnver"), QStringLiteral("0"));
    params.insert(QStringLiteral("platform"), QStringLiteral("pc"));
    // Match web playback: anonymous requests can return only v_voucher without this parameter.
    params.insert(QStringLiteral("gaia_source"), QStringLiteral("pre-load"));
    params.insert(QStringLiteral("try_look"), QStringLiteral("1"));
    const QMap<QString, QString> signedParams =
        m_mgr->m_auth ? m_mgr->m_auth->signWbiParams(params) : params;

    QJsonObject root;
    if (!fetchJsonSync(QStringLiteral("https://api.bilibili.com/x/player/wbi/playurl"),
                       signedParams, true, &root, errOut)) {
      return false;
    }
    const int code = root.value(QStringLiteral("code")).toInt(-1);
    if (code != 0) {
      if (errOut) {
        *errOut = QStringLiteral("获取地址失败: %1 (%2)")
                      .arg(root.value(QStringLiteral("message")).toString())
                      .arg(code);
      }
      return false;
    }
    const QJsonObject data = root.value(QStringLiteral("data")).toObject();
    if (!data.value(QStringLiteral("v_voucher")).toString().isEmpty()) {
      if (errOut) *errOut = QStringLiteral("获取下载地址触发平台风控，请稍后重试");
      return false;
    }
    *qualityOut = data.value(QStringLiteral("quality")).toInt(0);

    mp4UrlOut->clear();
    const QJsonArray durl = data.value(QStringLiteral("durl")).toArray();
    if (fnval == 1 && durl.size() == 1 && (*qualityOut == 0 || *qualityOut >= t.quality)) {
      const QJsonObject d0 = durl.first().toObject();
      *mp4UrlOut = d0.value(QStringLiteral("url")).toString();
      if (mp4UrlOut->isEmpty()) {
        const QJsonArray backups = d0.value(QStringLiteral("backup_url")).toArray();
        if (!backups.isEmpty()) *mp4UrlOut = backups.first().toString();
      }
    }

    videosOut->clear();
    audiosOut->clear();
    const QJsonObject dash = data.value(QStringLiteral("dash")).toObject();
    auto parseStreams = [](const QJsonArray &arr, QVector<PlayStreamInfo> *out) {
      for (const QJsonValue &v : arr) {
        const QJsonObject o = v.toObject();
        PlayStreamInfo s;
        s.id = o.value(QStringLiteral("id")).toInt();
        s.codecs = o.value(QStringLiteral("codecs")).toString();
        s.url = o.value(QStringLiteral("base_url")).toString();
        if (s.url.isEmpty()) s.url = o.value(QStringLiteral("baseUrl")).toString();
        if (!s.url.isEmpty()) out->append(s);
      }
    };
    parseStreams(dash.value(QStringLiteral("video")).toArray(), videosOut);
    parseStreams(dash.value(QStringLiteral("audio")).toArray(), audiosOut);
    return true;
  }

  // 下载单个流（带 30 秒无字节超时 + 最多 3 次指数退避重试 + 4 路 Range 分片并发流式 pwrite）
  bool transferStream(const DownloadTask &t, const QString &streamUrl, const QString &fileName,
                      const QString &identity, const QString &label, QString *errOut) {
    const QString path = QDir(m_mgr->taskDir(t.id)).filePath(fileName);
    const QString donePath = path + QStringLiteral(".done");

    {
      QFile df(donePath);
      if (df.open(QIODevice::ReadOnly)) {
        const QJsonObject d = QJsonDocument::fromJson(df.readAll()).object();
        const QString doneId = d.value(QStringLiteral("Identity")).toString();
        const qint64 doneSize = d.value(QStringLiteral("Size")).toVariant().toLongLong();
        const QFileInfo fi(path);
        if (doneId == identity && fi.exists() && fi.size() == doneSize && doneSize > 0) {
          return true;
        }
      }
    }

    SpeedMeter meter;
    bool initialized = false;
    qint64 lastReceived = 0;
    qint64 lastTotal = 0;
    qint64 lastSpeed = 0;

    auto reportProgress = [&](qint64 received, qint64 total) {
      const qint64 now = QDateTime::currentMSecsSinceEpoch();
      if (!initialized || received < lastReceived) {
        meter.reset(now, received);
        initialized = true;
        lastSpeed = 0;
      }
      lastReceived = received;
      lastTotal = total;
      const double p = (total > 0) ? (static_cast<double>(received) / static_cast<double>(total)) : 0.0;
      m_mgr->updateTaskProgress(t.id, QStringLiteral("downloading"), label, p, received, total,
                                lastSpeed);
    };

    QTimer speedTicker;
    speedTicker.setInterval(1000);
    connect(&speedTicker, &QTimer::timeout, [&]() {
      if (!initialized || isCanceled()) return;
      lastSpeed = meter.sample(QDateTime::currentMSecsSinceEpoch(), lastReceived);
      const double p =
          (lastTotal > 0) ? (static_cast<double>(lastReceived) / static_cast<double>(lastTotal)) : 0.0;
      m_mgr->updateTaskProgress(t.id, QStringLiteral("downloading"), label, p, lastReceived,
                                lastTotal, lastSpeed);
    });
    speedTicker.start();

    bool ok = false;
    QString lastErr;
    for (int retry = 0;; ++retry) {
      bool isIdleErr = false;
      ok = m_transfer->downloadOnce(streamUrl, path, identity, reportProgress, &isIdleErr, &lastErr);
      if (ok || isCanceled() || !isIdleErr || retry >= kMaxIdleRetries) {
        break;
      }
      // 退避等待 1s / 2s / 4s，暂停/取消立即打断
      const int backoffMs = 1000 << retry;
      QEventLoop sleepLoop;
      QTimer backoffTimer;
      backoffTimer.setSingleShot(true);
      QTimer cancelPoll;
      cancelPoll.setInterval(100);
      connect(&backoffTimer, &QTimer::timeout, &sleepLoop, &QEventLoop::quit);
      connect(&cancelPoll, &QTimer::timeout, &sleepLoop, [&]() {
        if (isCanceled()) sleepLoop.quit();
      });
      backoffTimer.start(backoffMs);
      cancelPoll.start();
      sleepLoop.exec();
      if (isCanceled()) {
        lastErr = QStringLiteral("已取消");
        break;
      }
    }

    speedTicker.stop();
    if (!ok) {
      if (errOut) {
        *errOut = isCanceled() ? QStringLiteral("已取消")
                               : (label + QStringLiteral(": ") + lastErr);
      }
      return false;
    }

    const QFileInfo fi(path);
    if (!fi.exists() || fi.size() <= 0) {
      if (errOut) *errOut = QStringLiteral("下载文件为空");
      return false;
    }

    QJsonObject doneObj;
    doneObj.insert(QStringLiteral("Identity"), identity);
    doneObj.insert(QStringLiteral("Size"), fi.size());
    return atomicWriteJson(donePath, doneObj, errOut);
  }

  bool saveSubtitleSync(const DownloadTask &t, const QString &destPath, QString *errOut) {
    const QUrl u(t.subtitle);
    const QUrlQuery q(u);
    bool sidOk = false;
    const qint64 sid = q.queryItemValue(QStringLiteral("sid")).toLongLong(&sidOk);
    if (!sidOk || sid <= 0) {
      if (errOut) *errOut = QStringLiteral("字幕 ID 无效");
      return false;
    }

    QMap<QString, QString> styleQuery;
    for (const auto &pair : q.queryItems(QUrl::FullyDecoded)) {
      styleQuery.insert(pair.first, pair.second);
    }
    SubtitleStyleOptions style;
    if (!SubtitleStyleOptions::fromQueryMap(styleQuery, &style, errOut)) {
      return false;
    }

    // 拉取字幕列表拿到最新签名 URL
    QMap<QString, QString> p;
    p.insert(QStringLiteral("aid"), QString::number(t.aid));
    p.insert(QStringLiteral("cid"), QString::number(t.cid));
    if (!t.bvid.isEmpty()) p.insert(QStringLiteral("bvid"), t.bvid);
    const QMap<QString, QString> signedP = m_mgr->m_auth ? m_mgr->m_auth->signWbiParams(p) : p;

    QJsonObject listRoot;
    if (!fetchJsonSync(QStringLiteral("https://api.bilibili.com/x/player/wbi/v2"), signedP, true,
                       &listRoot, errOut)) {
      return false;
    }
    if (listRoot.value(QStringLiteral("code")).toInt(-1) != 0) {
      if (errOut) *errOut = QStringLiteral("获取字幕列表失败");
      return false;
    }
    const QJsonArray subs = listRoot.value(QStringLiteral("data"))
                                .toObject()
                                .value(QStringLiteral("subtitle"))
                                .toObject()
                                .value(QStringLiteral("subtitles"))
                                .toArray();
    const QString subUrl = BiliSubtitleService::findSubtitleUrl(subs, sid);
    if (subUrl.isEmpty()) {
      if (errOut) *errOut = QStringLiteral("字幕不可用");
      return false;
    }

    QJsonObject bodyRoot;
    if (!fetchJsonSync(subUrl, {}, true, &bodyRoot, errOut)) {
      return false;
    }
    const QJsonArray body = bodyRoot.value(QStringLiteral("body")).toArray();
    if (body.isEmpty()) {
      if (errOut) *errOut = QStringLiteral("字幕内容为空");
      return false;
    }
    const QString ass = BiliSubtitleService::buildAssFromBody(body, style);
    return atomicWriteFile(destPath, ass.toUtf8(), errOut);
  }

  bool finishPublication(DownloadTask &t, const DownloadPublication &pub, QString *errOut) {
    if (isCanceled()) {
      *errOut = QStringLiteral("已取消");
      return false;
    }
    if (pub.source != QFileInfo(pub.source).fileName() ||
        pub.destination != QFileInfo(pub.destination).fileName() ||
        pub.source == QLatin1String(".") || pub.destination == QLatin1String(".")) {
      *errOut = QStringLiteral("保存路径无效");
      return false;
    }
    if (!QDir().mkpath(m_mgr->m_outputDir)) {
      *errOut = QStringLiteral("创建输出目录失败");
      return false;
    }
    t.output = QDir(m_mgr->m_outputDir).filePath(pub.destination);
    t.status = pub.status;

    const QString dir = m_mgr->taskDir(t.id);
    const QString source = QDir(dir).filePath(pub.source);
    if (!QFileInfo::exists(source)) {
      const QFileInfo outFi(t.output);
      if (!outFi.exists() || outFi.size() != pub.size || pub.size <= 0) {
        *errOut = QStringLiteral("已保存文件缺失或不完整");
        return false;
      }
    } else if (!publishFile(source, t.output, errOut)) {
      return false;
    }

    const QString subSrc = QDir(dir).filePath(QStringLiteral("subtitle.ass"));
    if (QFileInfo::exists(subSrc)) {
      const QFileInfo outFi(t.output);
      const QString subDest =
          outFi.absolutePath() + QLatin1Char('/') + outFi.completeBaseName() + QStringLiteral(".ass");
      QString subErr;
      if (!publishFile(subSrc, subDest, &subErr)) {
        t.status = QStringLiteral("已完成 · 字幕保存失败");
      }
    }

    t.received = pub.size;
    t.total = pub.size;
    return true;
  }

  bool executeTask(DownloadTask &t, QString *errOut) {
    const QString dir = m_mgr->taskDir(t.id);
    if (!QDir().mkpath(dir)) {
      *errOut = QStringLiteral("创建任务目录失败");
      return false;
    }

    // 幂等发布日志恢复
    const QString pubJsonPath = QDir(dir).filePath(QStringLiteral("publish.json"));
    if (QFileInfo::exists(pubJsonPath)) {
      QFile pf(pubJsonPath);
      DownloadPublication pub;
      if (!pf.open(QIODevice::ReadOnly) ||
          !DownloadPublication::fromJson(QJsonDocument::fromJson(pf.readAll()).object(), &pub)) {
        *errOut = QStringLiteral("保存记录损坏");
        return false;
      }
      return finishPublication(t, pub, errOut);
    }

    m_mgr->updateTaskProgress(t.id, QStringLiteral("resolving"), QStringLiteral("获取下载地址"),
                              t.progress, t.received, t.total, 0);

    int fnval = (t.preferMp4 && t.quality != 0) ? 1 : 4048;
    int actualQ = 0;
    QString mp4Url;
    QVector<PlayStreamInfo> videos, audios;
    if (!fetchPlayData(t, fnval, &actualQ, &mp4Url, &videos, &audios, errOut)) {
      return false;
    }
    if (fnval == 1 && mp4Url.isEmpty()) {
      if (!fetchPlayData(t, 4048, &actualQ, &mp4Url, &videos, &audios, errOut)) {
        return false;
      }
    }

    const PlayStreamInfo video = chooseStream(videos, t.quality);
    const PlayStreamInfo audio = chooseStream(audios, 30280);
    QString output = QDir(dir).filePath(QStringLiteral("result.mp4"));

    if (t.quality == 0) {
      t.kind = QStringLiteral("音频");
      t.actualQuality = 0;
      output = QDir(dir).filePath(QStringLiteral("audio.m4a"));
    } else if (!mp4Url.isEmpty()) {
      t.kind = QStringLiteral("MP4");
      t.actualQuality = actualQ;
    } else if (!video.url.isEmpty() && !audio.url.isEmpty()) {
      t.kind = QStringLiteral("DASH");
      t.actualQuality = video.id;
    } else {
      *errOut = QStringLiteral("未获取到完整音视频流");
      return false;
    }

    {
      for (auto &live : m_mgr->m_tasks) {
        if (live.id == t.id) {
          live.kind = t.kind;
          live.actualQuality = t.actualQuality;
          break;
        }
      }
    }

    bool ok = false;
    if (t.kind == QLatin1String("MP4")) {
      ok = transferStream(t, mp4Url, QStringLiteral("result.mp4"),
                          QStringLiteral("mp4:%1").arg(t.actualQuality),
                          QStringLiteral("下载视频"), errOut);
    } else if (t.kind == QLatin1String("音频")) {
      if (audio.url.isEmpty()) {
        *errOut = QStringLiteral("未获取到音频流");
        return false;
      }
      ok = transferStream(t, audio.url, QStringLiteral("audio.m4a"),
                          QStringLiteral("audio:%1:%2").arg(audio.id).arg(audio.codecs),
                          QStringLiteral("下载音频"), errOut);
    } else {
      if (BiliMediaMerger::ffmpegBinary().isEmpty()) {
        *errOut = QStringLiteral("未找到 ffmpeg，无法合并 DASH，请尝试 MP4 或仅音频");
        return false;
      }
      ok = transferStream(t, video.url, QStringLiteral("video.m4s"),
                          QStringLiteral("video:%1:%2").arg(video.id).arg(video.codecs),
                          QStringLiteral("下载视频 1/2"), errOut);
      if (ok) {
        ok = transferStream(t, audio.url, QStringLiteral("audio.m4s"),
                            QStringLiteral("audio:%1:%2").arg(audio.id).arg(audio.codecs),
                            QStringLiteral("下载音频 2/2"), errOut);
      }
      if (ok) {
        m_mgr->updateTaskProgress(t.id, QStringLiteral("merging"), QStringLiteral("正在合并"),
                                  0.0, 0, 0, 0);
        const QString vPath = QDir(dir).filePath(QStringLiteral("video.m4s"));
        const QString aPath = QDir(dir).filePath(QStringLiteral("audio.m4s"));
        // 清理可能残留的旧 result.mp4（若上次合并完成后尚未写 publish.json）
        QFile::remove(output);
        const MergeResult mr = m_mgr->m_merger->mergeSync(
            vPath, aPath, output, false, &m_mgr->m_activeCanceled);
        if (!mr.ok) {
          *errOut = mr.httpStatus == 507 ? QStringLiteral("空间不足，已保留断点") : mr.error;
          return false;
        }
      }
    }

    if (!ok || isCanceled()) {
      if (isCanceled()) *errOut = QStringLiteral("已取消");
      return false;
    }

    t.status = QStringLiteral("已完成");
    if (t.subtitle.isEmpty() && t.defaultSubtitle) {
      QMap<QString, QString> p;
      p.insert(QStringLiteral("aid"), QString::number(t.aid));
      p.insert(QStringLiteral("cid"), QString::number(t.cid));
      if (!t.bvid.isEmpty()) p.insert(QStringLiteral("bvid"), t.bvid);
      const QMap<QString, QString> signedP =
          m_mgr->m_auth ? m_mgr->m_auth->signWbiParams(p) : p;
      QJsonObject listRoot;
      QString subListErr;
      if (!fetchJsonSync(QStringLiteral("https://api.bilibili.com/x/player/wbi/v2"), signedP, true,
                         &listRoot, &subListErr) ||
          listRoot.value(QStringLiteral("code")).toInt(-1) != 0) {
        t.status = QStringLiteral("已完成 · 字幕获取失败");
      } else {
        const QJsonArray subs = listRoot.value(QStringLiteral("data"))
                                    .toObject()
                                    .value(QStringLiteral("subtitle"))
                                    .toObject()
                                    .value(QStringLiteral("subtitles"))
                                    .toArray();
        for (const QJsonValue &v : subs) {
          const QJsonObject o = v.toObject();
          const QString lan =
              (o.value(QStringLiteral("lan")).toString() +
               o.value(QStringLiteral("lan_doc")).toString())
                  .toLower();
          if (!lan.contains(QLatin1String("zh")) && !lan.contains(QStringLiteral("中文")) &&
              !lan.contains(QLatin1String("chinese"))) {
            continue;
          }
          QString sid = o.value(QStringLiteral("id_str")).toString();
          if (sid.isEmpty()) {
            const qint64 n = o.value(QStringLiteral("id")).toVariant().toLongLong();
            if (n > 0) sid = QString::number(n);
          }
          if (sid.isEmpty()) {
            const qint64 n = o.value(QStringLiteral("subtitle_id")).toVariant().toLongLong();
            if (n > 0) sid = QString::number(n);
          }
          if (!sid.isEmpty()) {
            t.subtitle = QStringLiteral("/video/subtitle/ass/file?aid=%1&cid=%2&sid=%3&bvid=%4")
                             .arg(t.aid)
                             .arg(t.cid)
                             .arg(QString::fromLatin1(encodeQueryComponent(sid)),
                                  QString::fromLatin1(encodeQueryComponent(t.bvid)));
            break;
          }
        }
      }
    }

    if (!t.subtitle.isEmpty()) {
      m_mgr->updateTaskProgress(t.id, QStringLiteral("subtitle"), QStringLiteral("保存字幕"),
                                0.0, 0, 0, 0);
      QString subErr;
      if (!saveSubtitleSync(t, QDir(dir).filePath(QStringLiteral("subtitle.ass")), &subErr)) {
        if (isCanceled()) {
          *errOut = QStringLiteral("已取消");
          return false;
        }
        t.status = QStringLiteral("已完成 · 字幕保存失败");
      }
    }

    m_mgr->updateTaskProgress(t.id, QStringLiteral("saving"), QStringLiteral("保存文件"),
                              0.0, 0, 0, 0);
    if (!QDir().mkpath(m_mgr->m_outputDir)) {
      *errOut = QStringLiteral("创建输出目录失败");
      return false;
    }

    const QString title = sanitizeFileTitle(t.title, t.bvid);
    const QString ext = (t.quality == 0) ? QStringLiteral(".m4a") : QStringLiteral(".mp4");
    const QString destName = QStringLiteral("%1_%2%3").arg(title, t.id.left(12), ext);
    const QFileInfo outFi(output);
    if (!outFi.exists()) {
      *errOut = QStringLiteral("合并输出文件缺失");
      return false;
    }

    DownloadPublication pub;
    pub.source = outFi.fileName();
    pub.destination = destName;
    pub.status = t.status;
    pub.size = outFi.size();
    if (!atomicWriteJson(pubJsonPath, pub.toJson(), errOut)) {
      return false;
    }
    return finishPublication(t, pub, errOut);
  }

  BiliDownloadManager *m_mgr = nullptr;
  QNetworkAccessManager *m_nam = nullptr;
  QSet<QNetworkReply *> m_activeReplies;
  std::unique_ptr<BiliDownloadTransfer> m_transfer;
  bool m_running = false;
};

BiliDownloadManager::Worker::Worker(BiliDownloadManager *manager)
    : m_impl(new Impl(manager, this)) {}
BiliDownloadManager::Worker::~Worker() = default;
void BiliDownloadManager::Worker::initOnThread() { m_impl->initOnThread(); }
void BiliDownloadManager::Worker::processNext() { m_impl->processNext(); }
void BiliDownloadManager::Worker::abortActiveReplies() { m_impl->abortActiveReplies(); }
void BiliDownloadManager::Worker::abortActiveReplies(const QString &id, quint64 generation) {
  m_impl->abortActiveReplies(id, generation);
}

} // namespace BiliBackend
