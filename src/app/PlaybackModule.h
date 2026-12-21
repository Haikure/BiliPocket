#pragma once

#include <QObject>
#include <QtGlobal>
#include <QString>
#include <QStringList>
#include <QVariantMap>
#include <QVariantList>
#include <QSet>
#include <functional>
#include <vector>

class BiliController;
class BiliCdnSelector;
struct BiliCdnSelection;

class BiliPlaybackModule : public QObject {
  Q_OBJECT
  Q_PROPERTY(QVariantList cdnOptions READ cdnOptions CONSTANT)
  Q_PROPERTY(QString cdnMode READ cdnMode NOTIFY cdnSettingsChanged)
  Q_PROPERTY(bool audioFollowsCdn READ audioFollowsCdn NOTIFY cdnSettingsChanged)
  Q_PROPERTY(int networkBufferSeconds READ networkBufferSeconds NOTIFY cdnSettingsChanged)
  Q_PROPERTY(bool selectingCdn READ selectingCdn NOTIFY cdnSelectionChanged)
  Q_PROPERTY(bool recoveringPlayback READ recoveringPlayback NOTIFY cdnSelectionChanged)
  Q_PROPERTY(QString currentCdn READ currentCdn NOTIFY cdnSelectionChanged)
  Q_PROPERTY(bool cdnSpeedTesting READ cdnSpeedTesting NOTIFY cdnSpeedResultsChanged)
  Q_PROPERTY(QVariantList cdnSpeedResults READ cdnSpeedResults NOTIFY cdnSpeedResultsChanged)
public:
  explicit BiliPlaybackModule(BiliController *controller);
  ~BiliPlaybackModule() override;
  QVariantList cdnOptions() const;
  QString cdnMode() const { return m_cdnMode; }
  bool audioFollowsCdn() const { return m_audioFollowsCdn; }
  int networkBufferSeconds() const { return m_networkBufferSeconds; }
  bool selectingCdn() const { return m_selectingCdn; }
  bool recoveringPlayback() const { return m_recoveringPlayback; }
  QString currentCdn() const { return m_currentCdn; }
  bool cdnSpeedTesting() const { return m_cdnSpeedTesting; }
  QVariantList cdnSpeedResults() const { return m_cdnSpeedResults; }
  Q_INVOKABLE void setCdnMode(const QString &mode);
  Q_INVOKABLE void setAudioFollowsCdn(bool enabled);
  Q_INVOKABLE void setNetworkBufferSeconds(int seconds);
  Q_INVOKABLE void testCdnSpeed();
  Q_INVOKABLE void cancelCdnSpeedTest();
  Q_INVOKABLE bool retryEmbeddedPlayback(const QString &message, double position);
  void cancelSourceSelection();
  Q_INVOKABLE void fetchPlayUrl(int quality = 64);
  Q_INVOKABLE void fetchAcceptQualities(int quality = 64);
  Q_INVOKABLE void cancelDownload();
  Q_INVOKABLE void cleanupTempSubtitle();
  Q_INVOKABLE bool externalPlayerRunning() const;
  Q_INVOKABLE QVariantMap localMediaSource(const QString &path);
  Q_INVOKABLE bool launchLocalFile(const QString &path, const QString &title);
  Q_INVOKABLE void launchExternalPlayer(const QString &path);
  Q_INVOKABLE void launchExternalPlayerWithAudioUrl(const QString &videoUrl, const QString &audioUrl);
  Q_INVOKABLE void launchExternalPlayerWithAudioUrlAndSubtitle(const QString &videoUrl, const QString &audioUrl, const QString &subtitlePath);
  Q_INVOKABLE void fetchSubtitleList(bool silent = false);
  Q_INVOKABLE void selectSubtitle(qint64 subtitleId, const QString &label);
  Q_INVOKABLE void clearSelectedSubtitle();
  Q_INVOKABLE void setSubtitleFontSize(int value);
  Q_INVOKABLE void setSubtitleMarginV(int value);
  Q_INVOKABLE void setSubtitleSpacing(double value);
  Q_INVOKABLE void setSubtitleWeight(int value);
  Q_INVOKABLE void setSubtitleColorPreset(const QString &value);
  Q_INVOKABLE void setSubtitleOutlineEnabled(bool enabled);
  Q_INVOKABLE void setSubtitleOutlineWidth(int value);
  Q_INVOKABLE void setSubtitleBackgroundEnabled(bool enabled);
  Q_INVOKABLE void setSubtitleBackgroundOpacity(double value);
  Q_INVOKABLE void setVideoCardOffscreenPlaceholderEnabled(bool enabled);
  Q_INVOKABLE void setVideoDetailPreloadEnabled(bool enabled);
  Q_INVOKABLE void setDefaultSubtitleEnabled(bool enabled);
  Q_INVOKABLE void setPreferMp4Stream(bool enabled);
  Q_INVOKABLE void setUseEmbeddedPlayer(bool enabled);
  Q_INVOKABLE void prepareEmbeddedPlayback();
  Q_INVOKABLE void cancelEmbeddedPlayback();
  Q_INVOKABLE void reportEmbeddedProgress(double position, double duration, bool finished = false);
  Q_INVOKABLE void launchExternalPlayerCurrentSelection();
  bool ensureDefaultSubtitleForCurrentVideo(std::function<void()> onFinished);

signals:
  void cdnSettingsChanged();
  void cdnSelectionChanged();
  void cdnSpeedResultsChanged();
  void embeddedPlaybackReady(const QString &videoUrl, const QString &audioUrl,
                             const QString &subtitleUrl, int startSeconds);
  void embeddedPlaybackFailed(const QString &message);

private:
  void initializeCdn();
  void chooseSources(std::function<void(const BiliCdnSelection &)> callback);
  void applySelection(const BiliCdnSelection &selection);
  void setSelectingCdn(bool selecting);
  void finishRecovery(const BiliCdnSelection &selection);
  void beginCdnSpeedTest(const QStringList &urls, quint64 generation);
  // 按 fnval 发起播放地址请求；fnval=1 为 MP4 单流，4048 为 DASH 双流。
  // allowDashFallback 为 true 时，MP4 不可用会自动回退 DASH。
  void requestPlayUrlInternal(int requestedQuality, bool audioOnly, int fnval,
                              bool allowDashFallback);
  void fetchSubtitleListInternal(bool silent, std::function<void()> onFinished = nullptr);
  void runSubtitleListCallbacks(const QString &requestKey);
  bool shouldLoadDefaultSubtitle() const;
  bool isExternalPlayerRunning() const;
  QString externalPlayerTitle() const;
  int resumeStartSeconds() const;
  void appendResumeStartArg(QStringList &args) const;
  bool startExternalPlayer(const QStringList &args);
  void launchExternalPlayerWithSubtitle(const QString &path, const QString &subtitlePath);
  void downloadSelectedSubtitle(std::function<void(const QString &subtitlePath)> onFinished);
  BiliController *m_controller;
  QString m_subtitleCallbackKey;
  QString m_defaultSubtitleAttemptedKey;
  std::vector<std::function<void()>> m_subtitleCallbacks;
  quint64 m_embeddedGeneration = 0;
  qint64 m_embeddedAid = 0;
  qint64 m_embeddedCid = 0;
  QString m_embeddedBvid;
  QString m_embeddedSubtitlePath;
  int m_embeddedDuration = 0;
  bool m_embeddedActive = false;
  BiliCdnSelector *m_cdnSelector = nullptr;
  BiliCdnSelector *m_speedSelector = nullptr;
  QString m_cdnMode = "auto";
  bool m_audioFollowsCdn = true;
  int m_networkBufferSeconds = 8;
  bool m_selectingCdn = false;
  bool m_recoveringPlayback = false;
  bool m_cdnSpeedTesting = false;
  QString m_currentCdn;
  QVariantList m_cdnSpeedResults;
  QStringList m_rawVideoUrls, m_rawAudioUrls, m_videoUrls, m_audioUrls;
  QSet<QString> m_failedVideoUrls, m_failedAudioUrls;
  quint64 m_sourceGeneration = 0, m_speedGeneration = 0;
  QString m_sourcesBvid;
  qint64 m_sourcesCid = 0, m_sourcesObtainedAt = 0;
  int m_sourceQuality = 0;
  bool m_audioOnlySource = false, m_dashSource = false;
  int m_recoveryAttempts = 0, m_recoveryPosition = 0;
  bool m_refreshedForRecovery = false;
  QString m_recoveryError;
};
