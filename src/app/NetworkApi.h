#pragma once

#include <QHash>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMap>
#include <QMutex>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QObject>
#include <QPointer>
#include <QSet>
#include <QTimer>
#include <QUrl>
#include <QUrlQuery>
#include <functional>

class QNetworkRequest;

class BiliNetwork : public QObject {
  Q_OBJECT

public:
  // 回调类型定义
  using SuccessCallback = std::function<void(const QJsonObject &data)>;
  using ErrorCallback = std::function<void(int code, const QString &message)>;
  using RawCallback = std::function<void(const QByteArray &data)>;

  static BiliNetwork *instance();

  // 由进程内后端路由处理请求和超时
  void get(const QString &path, const QMap<QString, QString> &params,
           SuccessCallback onSuccess, ErrorCallback onError = nullptr);

  // 下载图片
  void downloadImage(const QUrl &url, RawCallback onSuccess,
                     ErrorCallback onError = nullptr);

  // 下载直链文件到临时路径；tag 区分用途（"video"/"subtitle"），
  // 各用途独立跟踪 reply，取消时一并中止，互不覆盖。
  void downloadVideo(const QString &url, const QString &targetPath,
                     std::function<void(const QString &path)> onSuccess,
                     std::function<void(int code, const QString &msg)> onError,
                     std::function<void(qint64 received, qint64 total)> onProgress = nullptr,
                     const QString &tag = QStringLiteral("video"));

  // 未就绪时 get() 请求进入队列，就绪后自动发出（仅主线程调用）
  void setApiServerReady(bool ready);
  bool beginApiServerRestart();
  void finishApiServerRestart(bool ok);
  void resetApiServerState();

  // 取消所有正在进行的请求
  Q_INVOKABLE void cancelAllRequests();
  // 单独取消视频下载
  void cancelVideoDownload();

signals:
  void requestsCanceled();
  void apiServerRecovered();
  void apiServerRestartFailed();

private:
  explicit BiliNetwork(QObject *parent = nullptr);
  ~BiliNetwork();

  // 禁止拷贝
  BiliNetwork(const BiliNetwork &) = delete;
  BiliNetwork &operator=(const BiliNetwork &) = delete;

  // 设置 B 站请求公共头（UA / Referer / 重定向）
  void applyCommonHeaders(QNetworkRequest &request);

  void trackReply(QNetworkReply *reply);
  void untrackReply(QNetworkReply *reply);
  void flushPendingRequests();

  QNetworkAccessManager *m_nam;
  quint64 m_requestEpoch = 0;
  bool m_apiServerRestarting = false;

  // 就绪前的请求排队（初始化及刷新期间使用）
  struct PendingRequest {
    QString path;
    QMap<QString, QString> params;
    SuccessCallback onSuccess;
    ErrorCallback onError;
  };
  bool m_apiServerReady = true;
  QVector<PendingRequest> m_pendingRequests;
  static constexpr int MAX_PENDING_REQUESTS = 32;
  int m_readyGateGeneration = 0;
  static constexpr int READY_GATE_TIMEOUT_MS = 30000;

  // 外部直链请求跟踪（用于取消和防止泄漏）
  QMutex m_replyMutex;
  QSet<QNetworkReply *> m_activeReplies;
  QHash<QString, QPointer<QNetworkReply>> m_downloadReplies;

  static BiliNetwork *s_instance;
  static QMutex s_instanceMutex;
};
