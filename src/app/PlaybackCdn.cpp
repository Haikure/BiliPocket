#include "app/PlaybackModule.h"
#include "app/BiliController.h"
#include "app/NetworkApi.h"
#include "media/CdnSelector.h"
#include "media/CdnSources.h"
#include "media/PlaybackSource.h"

#include <QDateTime>
#include <QPointer>
#include <QSettings>
#include <QTimer>
#include <QUrl>
#include <cmath>
#include <utility>

void BiliPlaybackModule::initializeCdn() {
  m_cdnSelector = new BiliCdnSelector(this);
  m_speedSelector = new BiliCdnSelector(this);
  QSettings settings("BiliPocket", "BiliPlugin");
  const QString mode = settings.value("playbackCdn", "auto").toString();
  if (BiliCdnSources::validMode(mode)) m_cdnMode = mode;
  m_audioFollowsCdn = settings.value("audioFollowsCdn", true).toBool();
  m_networkBufferSeconds = qBound(3, settings.value("networkBufferSeconds", 8).toInt(), 60);
}

QVariantList BiliPlaybackModule::cdnOptions() const { return BiliCdnSources::options(); }

void BiliPlaybackModule::setCdnMode(const QString &mode) {
  if (!BiliCdnSources::validMode(mode) || m_cdnMode == mode) return;
  cancelSourceSelection();
  m_cdnMode = mode;
  QSettings("BiliPocket", "BiliPlugin").setValue("playbackCdn", mode);
  m_controller->clearPlayResult();
  emit cdnSettingsChanged();
}

void BiliPlaybackModule::setAudioFollowsCdn(bool enabled) {
  if (m_audioFollowsCdn == enabled) return;
  cancelSourceSelection();
  m_audioFollowsCdn = enabled;
  QSettings("BiliPocket", "BiliPlugin").setValue("audioFollowsCdn", enabled);
  m_controller->clearPlayResult();
  emit cdnSettingsChanged();
}

void BiliPlaybackModule::setNetworkBufferSeconds(int seconds) {
  seconds = qBound(3, seconds, 60);
  if (m_networkBufferSeconds == seconds) return;
  m_networkBufferSeconds = seconds;
  QSettings("BiliPocket", "BiliPlugin").setValue("networkBufferSeconds", seconds);
  emit cdnSettingsChanged();
}

void BiliPlaybackModule::setSelectingCdn(bool selecting) {
  if (m_selectingCdn == selecting) return;
  m_selectingCdn = selecting;
  emit cdnSelectionChanged();
}

void BiliPlaybackModule::cancelSourceSelection() {
  ++m_sourceGeneration;
  if (m_cdnSelector) m_cdnSelector->cancel();
  setSelectingCdn(false);
  if (!m_controller->m_playUrlLoadingKey.isEmpty()) {
    m_controller->m_playUrlLoadingKey.clear();
    m_controller->setIsLoading(false);
  }
}

void BiliPlaybackModule::chooseSources(std::function<void(const BiliCdnSelection &)> callback) {
  m_videoUrls = BiliCdnSources::candidates(m_rawVideoUrls, m_cdnMode);
  m_audioUrls = BiliCdnSources::candidates(m_rawAudioUrls, m_audioFollowsCdn ? m_cdnMode : QStringLiteral("auto"));
  QStringList video, audio;
  for (const QString &url : m_videoUrls) if (!m_failedVideoUrls.contains(url)) video.append(url);
  for (const QString &url : m_audioUrls) if (!m_failedAudioUrls.contains(url)) audio.append(url);
  const quint64 generation = m_sourceGeneration;
  QPointer<BiliPlaybackModule> self(this);
  setSelectingCdn(true);
  const auto finished = [self, generation, callback = std::move(callback)](const BiliCdnSelection &selection) {
    if (!self || self->m_sourceGeneration != generation ||
        self->m_sourcesCid != self->m_controller->videoCid() ||
        self->m_sourcesBvid != self->m_controller->videoBvid()) return;
    self->setSelectingCdn(false);
    if (callback) callback(selection);
  };
  if (video.isEmpty() || (!m_rawAudioUrls.isEmpty() && audio.isEmpty())) {
    BiliCdnSelection selection;
    selection.error = video.isEmpty() ? QStringLiteral("未获取到可用的视频或音频线路") : QStringLiteral("音频线路已尝试完毕");
    QTimer::singleShot(0, this, [finished, selection]() { finished(selection); });
    return;
  }
  m_cdnSelector->select(video, audio, finished, m_cdnMode != "auto",
                       m_audioFollowsCdn && m_cdnMode != "auto");
}

void BiliPlaybackModule::applySelection(const BiliCdnSelection &selection) {
  const QString dashVideo = !m_audioOnlySource && m_dashSource ? selection.videoUrl : QString();
  const QString dashAudio = m_audioOnlySource ? selection.videoUrl : selection.audioUrl;
  m_controller->setPlayResult(selection.videoUrl, m_sourceQuality, dashVideo, dashAudio);
  m_currentCdn = BiliCdnSources::labelForUrl(selection.videoUrl);
  if (!selection.audioUrl.isEmpty() && QUrl(selection.audioUrl).host() != QUrl(selection.videoUrl).host()) {
    m_currentCdn += QStringLiteral(" / 音频：") + BiliCdnSources::labelForUrl(selection.audioUrl);
  }
  emit cdnSelectionChanged();
}

bool BiliPlaybackModule::retryEmbeddedPlayback(const QString &message, double position) {
  if (!m_embeddedActive || m_recoveringPlayback || !std::isfinite(position) ||
      m_sourcesCid != m_controller->videoCid() || m_sourcesBvid != m_controller->videoBvid() ||
      m_recoveryAttempts >= 6) return false;
  const QString lower = message.toLower();
  if (lower.contains("decoder") || lower.contains("codec") || lower.contains("invalid http header") ||
      lower.contains("unsupported") || lower.contains("解码")) return false;
  if (!(lower.contains("open input") || lower.contains("independent audio") || lower.contains("network") ||
        lower.contains("connection") || lower.contains("timeout") || lower.contains("timed out") ||
        lower.contains("http") || lower.contains("i/o") || lower.contains("input/output") ||
        lower.contains("网络") || lower.contains("连接") || lower.contains("超时"))) return false;

  ++m_recoveryAttempts;
  m_recoveryError = message;
  m_recoveryPosition = static_cast<int>(qBound(0.0, position, static_cast<double>(2147483647)));
  if (m_embeddedDuration > 0) m_recoveryPosition = qMin(m_recoveryPosition, m_embeddedDuration - 1);
  const bool audioError = lower.contains("independent audio");
  const bool videoError = !audioError && lower.contains("open input");
  const bool alternatives = (!audioError && m_videoUrls.size() > 1) ||
                            (!videoError && m_audioUrls.size() > 1);
  if (!alternatives && m_refreshedForRecovery) return false;
  if (!audioError && m_videoUrls.size() > 1) {
    m_failedVideoUrls.insert(m_controller->m_playUrl);
    m_cdnSelector->markFailed(m_controller->m_playUrl);
  }
  if (!videoError && m_audioUrls.size() > 1) {
    m_failedAudioUrls.insert(m_controller->m_dashAudioUrl);
    m_cdnSelector->markFailed(m_controller->m_dashAudioUrl);
  }
  m_recoveringPlayback = true;
  emit cdnSelectionChanged();
  if (!alternatives) {
    m_refreshedForRecovery = true;
    const bool mp4 = m_controller->m_preferMp4Stream && !m_audioOnlySource;
    requestPlayUrlInternal(m_audioOnlySource ? 16 : qBound(16, m_sourceQuality, 127),
                           m_audioOnlySource, mp4 ? 1 : 4048, mp4);
    return true;
  }
  QPointer<BiliPlaybackModule> self(this);
  chooseSources([self](const BiliCdnSelection &selection) { if (self) self->finishRecovery(selection); });
  return true;
}

void BiliPlaybackModule::finishRecovery(const BiliCdnSelection &selection) {
  if (!m_recoveringPlayback || !m_embeddedActive) return;
  if (!selection.ok && !m_refreshedForRecovery) {
    m_refreshedForRecovery = true;
    m_failedVideoUrls.clear(); m_failedAudioUrls.clear();
    const bool mp4 = m_controller->m_preferMp4Stream && !m_audioOnlySource;
    requestPlayUrlInternal(m_audioOnlySource ? 16 : qBound(16, m_sourceQuality, 127),
                           m_audioOnlySource, mp4 ? 1 : 4048, mp4);
    return;
  }
  m_recoveringPlayback = false;
  emit cdnSelectionChanged();
  if (!selection.ok) {
    m_controller->clearPlayResult();
    emit embeddedPlaybackFailed(QStringLiteral("播放线路切换失败：") + selection.error);
    return;
  }
  applySelection(selection);
  const QString subtitle = m_embeddedSubtitlePath.isEmpty() ? QString() :
      QUrl::fromLocalFile(m_embeddedSubtitlePath).toString();
  emit embeddedPlaybackReady(selection.videoUrl, selection.audioUrl, subtitle, m_recoveryPosition);
}

void BiliPlaybackModule::cancelCdnSpeedTest() {
  ++m_speedGeneration;
  if (m_speedSelector) m_speedSelector->cancel();
  if (m_cdnSpeedTesting) { m_cdnSpeedTesting = false; emit cdnSpeedResultsChanged(); }
}

void BiliPlaybackModule::testCdnSpeed() {
  cancelCdnSpeedTest();
  const quint64 generation = m_speedGeneration;
  m_cdnSpeedTesting = true;
  m_cdnSpeedResults = cdnOptions();
  for (QVariant &item : m_cdnSpeedResults) { QVariantMap row = item.toMap(); row["status"] = "pending"; item = row; }
  emit cdnSpeedResultsChanged();
  if (!m_rawVideoUrls.isEmpty() && m_sourcesCid == m_controller->videoCid() &&
      m_sourcesBvid == m_controller->videoBvid() && QDateTime::currentMSecsSinceEpoch() - m_sourcesObtainedAt < 5 * 60 * 1000) {
    beginCdnSpeedTest(m_rawVideoUrls, generation);
    return;
  }
  // 没有当前视频时取公开视频的短样本，结果不会覆盖当前播放地址或加载状态。
  const QMap<QString, QString> params{{"aid", "170001"}, {"cid", "279786"},
      {"bvid", "BV1GJ411x7h7"}, {"qn", "16"}, {"fnval", "4048"}};
  QPointer<BiliPlaybackModule> self(this);
  m_controller->m_network->get("/video/playurl", params,
      [self, generation](const QJsonObject &data) {
        if (!self || self->m_speedGeneration != generation) return;
        QStringList urls = BiliPlaybackSource::dash(data, 16).videoUrls;
        if (urls.isEmpty()) urls = BiliPlaybackSource::mp4Urls(data);
        self->beginCdnSpeedTest(urls, generation);
      }, [self, generation](int, const QString &message) {
        if (!self || self->m_speedGeneration != generation) return;
        self->cancelCdnSpeedTest();
        emit self->m_controller->toastMessage(QStringLiteral("无法获取测速视频：") + message);
      });
}

void BiliPlaybackModule::beginCdnSpeedTest(const QStringList &original, quint64 generation) {
  if (m_speedGeneration != generation || !m_cdnSpeedTesting) return;
  if (original.isEmpty()) {
    cancelCdnSpeedTest();
    emit m_controller->toastMessage(QStringLiteral("未获取到测速视频地址"));
    return;
  }
  QStringList urls;
  for (const QVariant &item : m_cdnSpeedResults) urls.append(BiliCdnSources::testUrl(original, item.toMap().value("id").toString()));
  QPointer<BiliPlaybackModule> self(this);
  m_speedSelector->testUrls(urls,
      [self, generation](int index, const BiliCdnProbeResult &result) {
        if (!self || self->m_speedGeneration != generation || index < 0 || index >= self->m_cdnSpeedResults.size()) return;
        QVariantMap row = self->m_cdnSpeedResults.at(index).toMap();
        row["status"] = result.ok ? "ok" : "unavailable";
        row["speed"] = result.bytesPerSecond; row["firstByteMs"] = result.firstByteMs;
        row["error"] = result.error;
        self->m_cdnSpeedResults[index] = row;
        emit self->cdnSpeedResultsChanged();
      }, [self, generation]() {
        if (!self || self->m_speedGeneration != generation) return;
        self->m_cdnSpeedTesting = false;
        emit self->cdnSpeedResultsChanged();
      });
}
