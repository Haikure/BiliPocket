#include "app/PlaybackModule.h"
#include "app/BiliController.h"
#include "app/NetworkApi.h"
#include "media/CdnSelector.h"
#include "media/PlaybackSource.h"

#include <QDateTime>
#include <QNetworkReply>
#include <QPointer>

void BiliPlaybackModule::fetchPlayUrl(int quality) {
  if (m_controller->m_currentVideo.bvid.isEmpty() || m_controller->m_currentVideo.cid == 0) {
    emit m_controller->toastMessage("视频信息不完整，无法播放");
    return;
  }
  if (m_recoveringPlayback) return;
  m_failedVideoUrls.clear(); m_failedAudioUrls.clear();
  m_recoveryAttempts = 0; m_refreshedForRecovery = false;
  const bool audioOnly = quality == 0;
  const int requestedQuality = audioOnly ? 16 : qBound(16, quality, 127);
  const bool preferMp4 = m_controller->m_preferMp4Stream && !audioOnly;
  requestPlayUrlInternal(requestedQuality, audioOnly, preferMp4 ? 1 : 4048, preferMp4);
}
// ====== 仅获取可用清晰度 ======

void BiliPlaybackModule::fetchAcceptQualities(int quality) {
  if (m_controller->m_currentVideo.bvid.isEmpty() || m_controller->m_currentVideo.cid == 0) {
    emit m_controller->toastMessage("视频信息不完整，无法获取清晰度");
    return;
  }

  quality = qBound(16, quality, 127);
  const QString requestKey = QString("%1:%2:%3:%4")
                                 .arg(m_controller->m_currentVideo.bvid)
                                 .arg(m_controller->m_currentVideo.cid)
                                 .arg(quality)
                                 .arg(4048);
  const QString requestBvid = m_controller->m_currentVideo.bvid;
  const qint64 requestCid = m_controller->m_currentVideo.cid;
  if (m_controller->m_acceptQualitiesLoadingKey == requestKey) {
    return;
  }
  if (!m_controller->m_acceptQualitiesLoadingKey.isEmpty()) {
    m_controller->m_acceptQualitiesLoadingKey.clear();
    m_controller->setIsLoading(false);
  }
  m_controller->setIsLoading(true);
  m_controller->m_acceptQualitiesLoadingKey = requestKey;

  QMap<QString, QString> params;
  params["aid"] = QString::number(m_controller->videoAid());
  params["cid"] = QString::number(m_controller->m_currentVideo.cid);
  params["qn"] = QString::number(quality);
  params["bvid"] = m_controller->m_currentVideo.bvid;
  params["fnval"] = "4048";

  QPointer<BiliController> self(m_controller);

  m_controller->m_network->get(
      "/video/playurl", params,
      [self, requestKey, requestBvid, requestCid](const QJsonObject &data) {
        if (!self)
          return;
        if (self->m_acceptQualitiesLoadingKey != requestKey)
          return;

        self->m_acceptQualitiesLoadingKey.clear();
        if (self->m_currentVideo.bvid != requestBvid || self->m_currentVideo.cid != requestCid) {
          self->setIsLoading(false);
          return;
        }

        self->updateAcceptQualities(data);
        self->setIsLoading(false);
      },
      [self, requestKey](int, const QString &msg) {
        if (!self)
          return;
        if (self->m_acceptQualitiesLoadingKey != requestKey)
          return;
        self->m_acceptQualitiesLoadingKey.clear();
        self->setIsLoading(false);
        emit self->toastMessage(QString("获取清晰度失败：%1").arg(msg));
      });
}




void BiliPlaybackModule::requestPlayUrlInternal(int requestedQuality, bool audioOnly,
                                              int fnval, bool allowDashFallback) {
  const QString bvid = m_controller->videoBvid();
  const qint64 cid = m_controller->videoCid();
  const QString key = QString("%1:%2:%3:%4").arg(bvid).arg(cid)
      .arg(audioOnly ? 0 : requestedQuality).arg(fnval);
  if (m_controller->m_playUrlLoadingKey == key) return;
  cancelSourceSelection();
  const quint64 generation = m_sourceGeneration;
  m_sourcesBvid = bvid; m_sourcesCid = cid;
  m_controller->m_playUrlLoadingKey = key;
  m_controller->setIsLoading(true);
  if (!m_recoveringPlayback) m_controller->clearPlayResult();

  QMap<QString, QString> params{{"aid", QString::number(m_controller->videoAid())},
      {"cid", QString::number(cid)}, {"qn", QString::number(requestedQuality)},
      {"bvid", bvid}, {"fnval", QString::number(fnval)}};
  QPointer<BiliPlaybackModule> self(this);
  m_controller->m_network->get("/video/playurl", params,
      [self, generation, key, bvid, cid, requestedQuality, audioOnly, fnval, allowDashFallback](const QJsonObject &data) {
        if (!self || self->m_sourceGeneration != generation ||
            self->m_controller->m_playUrlLoadingKey != key ||
            self->m_controller->videoBvid() != bvid || self->m_controller->videoCid() != cid) return;
        auto *controller = self->m_controller;
        const QStringList mp4 = BiliPlaybackSource::mp4Urls(data);
        const int apiQuality = data.value("quality").toInt();
        if (!audioOnly && fnval == 1 && allowDashFallback &&
            (mp4.isEmpty() || (apiQuality > 0 && apiQuality < requestedQuality))) {
          self->requestPlayUrlInternal(requestedQuality, false, 4048, false);
          return;
        }
        if (fnval == 4048) controller->updateAcceptQualities(data);
        self->m_audioOnlySource = audioOnly;
        self->m_dashSource = fnval == 4048;
        self->m_sourceQuality = audioOnly ? 0 : (apiQuality > 0 ? apiQuality : requestedQuality);
        self->m_rawVideoUrls.clear(); self->m_rawAudioUrls.clear();
        if (audioOnly) {
          self->m_rawVideoUrls = BiliPlaybackSource::dash(data, requestedQuality).audioUrls;
        } else if (!mp4.isEmpty()) {
          self->m_rawVideoUrls = mp4;
        } else if (fnval == 4048) {
          const BiliPlaybackSources dash = BiliPlaybackSource::dash(data, requestedQuality);
          self->m_rawVideoUrls = dash.videoUrls;
          self->m_rawAudioUrls = dash.audioUrls;
          self->m_sourceQuality = dash.finalQuality;
        }
        self->m_sourcesObtainedAt = QDateTime::currentMSecsSinceEpoch();
        self->chooseSources([self, generation, key](const BiliCdnSelection &selection) {
          if (!self || self->m_sourceGeneration != generation ||
              self->m_controller->m_playUrlLoadingKey != key) return;
          auto *controller = self->m_controller;
          controller->m_playUrlLoadingKey.clear();
          controller->setIsLoading(false);
          if (self->m_recoveringPlayback) {
            self->finishRecovery(selection);
            return;
          }
          if (!selection.ok) {
            controller->clearPlayResult();
            emit controller->toastMessage(selection.error);
            return;
          }
          self->applySelection(selection);
          emit controller->playbackReady(selection.videoUrl);
        });
      },
      [self, generation, key](int code, const QString &message) {
        if (!self || self->m_sourceGeneration != generation ||
            self->m_controller->m_playUrlLoadingKey != key) return;
        auto *controller = self->m_controller;
        controller->m_playUrlLoadingKey.clear();
        controller->setIsLoading(false);
        controller->clearPlayResult();
        if (code == QNetworkReply::OperationCanceledError) return;
        if (self->m_recoveringPlayback) {
          self->m_recoveringPlayback = false;
          emit self->cdnSelectionChanged();
          emit self->embeddedPlaybackFailed(QStringLiteral("重新获取播放地址失败：") + message);
        } else {
          emit controller->toastMessage(QStringLiteral("获取播放地址失败：") + message);
        }
      });
}
