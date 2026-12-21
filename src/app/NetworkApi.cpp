#include "app/NetworkApi.h"
#include "app/BackendCore.h"
#include "app/BackendRouter.h"
#include "api/UpstreamClient.h"

#include <QCoreApplication>
#include <QDateTime>
#include <QDebug>
#include <QFile>
#include <QNetworkRequest>
#include <QThread>
#include <memory>
#include <utility>

// 注意：BiliNetwork 单例必须在 GUI/qApp 线程首次创建。
// init_plugin 可能跑在无事件循环的加载线程——那里绝不能 instance()。

namespace {

const char *const kRequestTimedOut = "biliRequestTimedOut";
const char *const kRequestCanceled = "biliRequestCanceled";

} // namespace

BiliNetwork *BiliNetwork::s_instance = nullptr;
QMutex BiliNetwork::s_instanceMutex;

BiliNetwork *BiliNetwork::instance() {
  QMutexLocker locker(&s_instanceMutex);
  if (!s_instance) {
    if (qApp && QThread::currentThread() != qApp->thread()) {
      qWarning() << "[BiliNet] instance() first created off GUI thread"
                 << QThread::currentThread()
                 << "— QNAM events may never dispatch. "
                    "Create it from attach_engine / QML thread instead.";
    }
    s_instance = new BiliNetwork(qApp);
  }
  return s_instance;
}

BiliNetwork::BiliNetwork(QObject *parent)
    : QObject(parent), m_nam(new QNetworkAccessManager(this)) {}

BiliNetwork::~BiliNetwork() {
  cancelAllRequests();
}

void BiliNetwork::cancelVideoDownload() {
  QList<QPointer<QNetworkReply>> repliesToAbort;
  {
    QMutexLocker locker(&m_replyMutex);
    repliesToAbort = m_downloadReplies.values();
  }

  for (const QPointer<QNetworkReply> &reply : repliesToAbort) {
    if (reply) {
      qDebug() << "[BiliNetwork] Aborting download request...";
      reply->setProperty(kRequestCanceled, true);
      reply->abort();
    }
  }
}

bool BiliNetwork::beginApiServerRestart() {
  if (m_apiServerRestarting)
    return false;
  m_apiServerRestarting = true;
  emit apiServerRecovered();
  setApiServerReady(false);
  return true;
}

void BiliNetwork::finishApiServerRestart(bool ok) {
  if (!m_apiServerRestarting)
    return;
  m_apiServerRestarting = false;
  if (ok) {
    emit apiServerRecovered();
    setApiServerReady(true);
  } else {
    emit apiServerRestartFailed();
    const auto pending = std::move(m_pendingRequests);
    m_pendingRequests.clear();
    for (const auto &request : pending) {
      if (request.onError) {
        request.onError(-18, QStringLiteral("后端初始化失败，请重试"));
      }
    }
  }
}

void BiliNetwork::resetApiServerState() {
  m_apiServerRestarting = false;
  emit apiServerRecovered();
}

void BiliNetwork::applyCommonHeaders(QNetworkRequest &request) {
  request.setRawHeader(
      "User-Agent",
      "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
      "(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36");
  request.setRawHeader("Referer", "https://www.bilibili.com");
  request.setAttribute(QNetworkRequest::RedirectPolicyAttribute,
                       QNetworkRequest::NoLessSafeRedirectPolicy);
}

void BiliNetwork::trackReply(QNetworkReply *reply) {
  {
    QMutexLocker locker(&m_replyMutex);
    m_activeReplies.insert(reply);
  }
  connect(reply, &QObject::destroyed, this,
          [this, reply]() { untrackReply(reply); });
}

void BiliNetwork::untrackReply(QNetworkReply *reply) {
  QMutexLocker locker(&m_replyMutex);
  m_activeReplies.remove(reply);
}

void BiliNetwork::setApiServerReady(bool ready) {
  if (m_apiServerReady == ready) {
    return;
  }
  m_apiServerReady = ready;
  if (ready) {
    flushPendingRequests();
    return;
  }

  const int generation = ++m_readyGateGeneration;
  QTimer::singleShot(READY_GATE_TIMEOUT_MS, this, [this, generation]() {
    if (m_apiServerReady || m_readyGateGeneration != generation) {
      return;
    }
    qWarning() << "[BiliNet] Backend init timed out, releasing gate";
    finishApiServerRestart(true);
  });
}

void BiliNetwork::flushPendingRequests() {
  if (!m_apiServerReady || m_pendingRequests.isEmpty()) {
    return;
  }
  auto pending = std::move(m_pendingRequests);
  m_pendingRequests.clear();
  for (PendingRequest &req : pending) {
    get(req.path, req.params, std::move(req.onSuccess), std::move(req.onError));
  }
}

void BiliNetwork::cancelAllRequests() {
  // 丢弃尚未发出的排队请求，并递增 epoch 静默在途内嵌路由回调
  m_pendingRequests.clear();
  ++m_requestEpoch;
  emit requestsCanceled();

  if (auto *core = BiliBackend::BiliBackendCore::existingInstance()) {
    if (auto *upstream = core->upstream()) {
      upstream->cancelAll();
    }
  }

  QList<QNetworkReply *> replies;
  {
    QMutexLocker locker(&m_replyMutex);
    replies = m_activeReplies.values();
  }

  for (QNetworkReply *reply : replies) {
    if (reply && reply->isRunning()) {
      reply->setProperty(kRequestCanceled, true);
      reply->abort();
    }
  }
}

void BiliNetwork::get(const QString &path, const QMap<QString, QString> &params,
                      SuccessCallback onSuccess, ErrorCallback onError) {
  if (!m_apiServerReady) {
    if (m_pendingRequests.size() >= MAX_PENDING_REQUESTS) {
      qWarning() << "[BiliNet] Pending queue full, rejecting:" << path;
      if (onError) {
        onError(-17, QStringLiteral("后端初始化中，请稍后重试"));
      }
      return;
    }
    m_pendingRequests.append(
        {path, params, std::move(onSuccess), std::move(onError)});
    return;
  }

  auto *core = BiliBackend::BiliBackendCore::instance();
  auto *router = core ? core->router() : nullptr;
  if (!router) {
    if (onError) {
      onError(-13, QStringLiteral("内嵌后端未初始化"));
    }
    return;
  }

  QUrlQuery query;
  for (auto it = params.constBegin(); it != params.constEnd(); ++it) {
    query.addQueryItem(it.key(), it.value());
  }

  const quint64 epoch = m_requestEpoch;
  QPointer<BiliNetwork> self(this);
  router->dispatch(
      path, query,
      [self, epoch, onSuccess = std::move(onSuccess),
       onError = std::move(onError)](bool ok, int code, const QString &message,
                                     const QJsonObject &data) {
        if (!self || self->m_requestEpoch != epoch) {
          return;
        }
        if (ok) {
          if (onSuccess) {
            onSuccess(data);
          }
          return;
        }
        qWarning() << "[BiliNet] API error:" << code << message;
        if (onError) {
          onError(code, message);
        }
      });
}

void BiliNetwork::downloadImage(const QUrl &url, RawCallback onSuccess,
                                ErrorCallback onError) {
  if (!url.isValid()) {
    if (onError)
      onError(-3, "无效的图片地址");
    return;
  }

  QNetworkRequest request(url);
  applyCommonHeaders(request);

  QNetworkReply *reply = m_nam->get(request);
  if (!reply) {
    if (onError)
      onError(-13, "创建请求失败");
    return;
  }

  trackReply(reply);

  constexpr qint64 MAX_IMAGE_SIZE = 10 * 1024 * 1024; // 10MB
  QTimer *timer = new QTimer(reply);
  timer->setSingleShot(true);
  timer->setInterval(30000);
  connect(timer, &QTimer::timeout, reply, [reply]() {
    if (reply->isRunning()) {
      reply->setProperty(kRequestTimedOut, true);
      reply->abort();
    }
  });
  connect(reply, &QIODevice::readyRead, timer, [timer]() { timer->start(); });
  connect(reply, &QNetworkReply::downloadProgress, reply,
          [reply](qint64 received, qint64 total) {
            if (received > MAX_IMAGE_SIZE || total > MAX_IMAGE_SIZE) {
              reply->setProperty("biliImageSizeExceeded", true);
              reply->abort();
            }
          });
  timer->start();

  connect(reply, &QNetworkReply::finished, this,
          [this, reply, onSuccess, onError, timer]() {
            timer->stop();
            untrackReply(reply);

            if (reply->property(kRequestCanceled).toBool()) {
              if (onError)
                onError(QNetworkReply::OperationCanceledError, "请求已取消");
            } else if (reply->property("biliImageSizeExceeded").toBool()) {
              if (onError)
                onError(-14, "图片超过 10 MB，无法加载原图");
            } else if (reply->property(kRequestTimedOut).toBool() ||
                       reply->error() == QNetworkReply::TimeoutError) {
              if (onError)
                onError(QNetworkReply::TimeoutError,
                        "图片下载超时（30 秒未收到数据）");
            } else if (reply->error() == QNetworkReply::NoError) {
              QByteArray data = reply->readAll();
              if (data.isEmpty()) {
                if (onError)
                  onError(-4, "图片数据为空");
              } else if (data.size() > MAX_IMAGE_SIZE) {
                if (onError)
                  onError(-14, "图片超过 10 MB，无法加载原图");
              } else {
                if (onSuccess)
                  onSuccess(data);
              }
            } else {
              if (onError) {
                onError(reply->error(), reply->errorString());
              }
            }
            reply->deleteLater();
          });
}

void BiliNetwork::downloadVideo(
    const QString &url, const QString &targetPath,
    std::function<void(const QString &path)> onSuccess,
    std::function<void(int code, const QString &msg)> onError,
    std::function<void(qint64 received, qint64 total)> onProgress,
    const QString &tag) {
  QUrl downloadUrl(url);
  if (!downloadUrl.isValid()) {
    if (onError)
      onError(-3, "无效的视频地址");
    return;
  }

  QNetworkRequest request(downloadUrl);
  applyCommonHeaders(request);
  request.setTransferTimeout(30000);

  QNetworkReply *reply = m_nam->get(request);
  if (!reply) {
    if (onError)
      onError(-13, "创建请求失败");
    return;
  }

  {
    QMutexLocker locker(&m_replyMutex);
    m_downloadReplies.insert(tag, reply);
  }

  trackReply(reply);

  QFile *file = new QFile(targetPath, this);
  if (!file->open(QIODevice::WriteOnly)) {
    qWarning() << "[BiliNet] Failed to create temp file:" << targetPath;
    if (onError)
      onError(-15, "无法创建临时文件");

    untrackReply(reply);
    {
      QMutexLocker locker(&m_replyMutex);
      if (m_downloadReplies.value(tag) == reply) {
        m_downloadReplies.remove(tag);
      }
    }

    reply->abort();
    reply->deleteLater();
    delete file;
    return;
  }

  connect(reply, &QNetworkReply::downloadProgress,
          [onProgress](qint64 received, qint64 total) {
            if (onProgress) {
              onProgress(received, total);
            }
          });

  auto writeFailed = std::make_shared<bool>(false);
  QTimer *timer = new QTimer(reply);
  timer->setSingleShot(true);
  connect(reply, &QNetworkReply::readyRead, [file, reply, writeFailed, timer]() {
    if (*writeFailed || !file || !file->isOpen() || !reply) {
      return;
    }
    if (reply->bytesAvailable() <= 0) {
      return;
    }
    const QByteArray data = reply->readAll();
    if (data.isEmpty()) {
      return;
    }
    timer->start(30000);
    const qint64 written = file->write(data);
    if (written != data.size() || file->error() != QFileDevice::NoError) {
      *writeFailed = true;
      qWarning() << "[BiliNet] File write failed:" << file->errorString();
      reply->abort();
    }
  });

  QPointer<QNetworkReply> safeReply(reply);
  connect(timer, &QTimer::timeout, this, [safeReply]() {
    if (safeReply && safeReply->isRunning()) {
      safeReply->setProperty(kRequestTimedOut, true);
      safeReply->abort();
    }
  });
  timer->start(30000);

  connect(reply, &QNetworkReply::finished, this,
          [this, reply, file, targetPath, onSuccess, onError, timer,
           writeFailed, tag]() {
            timer->stop();
            timer->disconnect();
            timer->deleteLater();
            untrackReply(reply);

            {
              QMutexLocker locker(&m_replyMutex);
              if (m_downloadReplies.value(tag) == reply) {
                m_downloadReplies.remove(tag);
              }
            }

            if (file && file->isOpen()) {
              if (!*writeFailed && reply->bytesAvailable() > 0) {
                const QByteArray data = reply->readAll();
                if (!data.isEmpty()) {
                  const qint64 written = file->write(data);
                  if (written != data.size() ||
                      file->error() != QFileDevice::NoError) {
                    *writeFailed = true;
                    qWarning() << "[BiliNet] File write failed:"
                               << file->errorString();
                  }
                }
              }
              if (!*writeFailed && !file->flush()) {
                *writeFailed = true;
                qWarning() << "[BiliNet] File flush failed:"
                           << file->errorString();
              }
              file->close();
            }

            if (reply->error() == QNetworkReply::NoError && !*writeFailed) {
              if (onSuccess) {
                onSuccess(targetPath);
              }
            } else {
              file->remove();
              if (*writeFailed) {
                qWarning() << "[BiliNet] Download aborted by write failure";
                if (onError) {
                  onError(-16, "写入文件失败（磁盘空间可能不足）");
                }
              } else {
                int code = reply->error();
                QString message = reply->errorString();
                if (code == QNetworkReply::OperationCanceledError &&
                    reply->property(kRequestTimedOut).toBool() &&
                    !reply->property(kRequestCanceled).toBool()) {
                  code = QNetworkReply::TimeoutError;
                  message = QStringLiteral("网络请求超时");
                }
                qWarning() << "[BiliNet] Download failed:" << message;
                if (onError)
                  onError(code, message);
              }
            }
            reply->deleteLater();
            file->deleteLater();
          });
}
