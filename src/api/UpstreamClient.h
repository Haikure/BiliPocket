#pragma once

#include <QByteArray>
#include <QList>
#include <QMap>
#include <QNetworkCookie>
#include <QObject>
#include <QPointer>
#include <QSet>
#include <QString>
#include <functional>
#include <memory>

class QNetworkAccessManager;
class QNetworkReply;
class QJsonObject;

namespace BiliBackend {

class BiliAuthStore;

struct UpstreamResponse {
  bool networkOk = false;
  bool canceled = false;
  int httpStatus = 0;
  int networkError = 0;
  QString errorMessage;
  QByteArray body;
  QList<QNetworkCookie> cookies;
};

class BiliUpstreamClient : public QObject {
  Q_OBJECT

public:
  using ResponseCallback = std::function<void(const UpstreamResponse &resp)>;

  explicit BiliUpstreamClient(BiliAuthStore *auth, QObject *parent = nullptr);
  ~BiliUpstreamClient() override;

  QNetworkAccessManager *nam() const { return m_nam; }
  BiliAuthStore *auth() const { return m_auth; }

  void request(const QString &apiUrl, const QMap<QString, QString> &params,
               const QByteArray &method, ResponseCallback cb, int timeoutMs = 15000);
  void wbiRequest(const QString &apiUrl, const QMap<QString, QString> &params,
                  const QByteArray &method, ResponseCallback cb, int timeoutMs = 15000);
  void appRequest(const QString &apiUrl, const QMap<QString, QString> &params,
                  ResponseCallback cb, int timeoutMs = 15000);
  void webPost(const QString &apiUrl, const QMap<QString, QString> &params,
               ResponseCallback cb, int timeoutMs = 15000);
  void rawGet(const QString &fullUrl, const QMap<QString, QString> &params,
              ResponseCallback cb, int timeoutMs = 15000, bool attachCookies = true);

  // 自定义头请求（用于退出登录 / 二维码等特殊接口）
  void customRequest(const QString &fullUrl, const QByteArray &method, const QByteArray &body,
                     const QMap<QByteArray, QByteArray> &headers, bool isWrite,
                     ResponseCallback cb, int timeoutMs = 15000);

  // 刷新时通知所有请求完成；对象销毁和页面取消仍使用静默取消。
  void cancelAll(bool notifyCallbacks = false);

  // 解析 B 站响应为统一 {code, message, data}，兼容带前后缀的非严格 JSON
  static bool parseBiliJson(const QByteArray &raw, QJsonObject *rootOut, QString *errorOut = nullptr);

private:
  struct TokenBucket {
    double tokens = 0.0;
    double capacity = 0.0;
    double refillMs = 1.0;
    qint64 lastMs = 0;

    void init(double cap, double intervalMs);
    // 返回需要等待的毫秒数（0 表示立即可发并已扣减令牌）
    int takeOrDelayMs(qint64 nowMs);
  };

  void scheduleRateLimited(bool isWrite, std::function<void()> fn);
  ResponseCallback trackRequest(ResponseCallback cb);
  void applyAuthCookie(QMap<QByteArray, QByteArray> &headers) const;
  void dispatchNetwork(const QString &fullUrl, const QByteArray &method, const QByteArray &body,
                       const QMap<QByteArray, QByteArray> &headers, ResponseCallback cb,
                       int timeoutMs);
  void webPostAttempt(const QString &apiUrl, const QByteArray &encodedBody, int attempt,
                      quint64 generation, ResponseCallback cb, int timeoutMs);

  BiliAuthStore *m_auth = nullptr;
  QNetworkAccessManager *m_nam = nullptr;
  TokenBucket m_readBucket;
  TokenBucket m_writeBucket;
  QSet<QNetworkReply *> m_activeReplies;
  QMap<quint64, std::shared_ptr<ResponseCallback>> m_pendingCallbacks;
  quint64 m_nextRequestId = 0;
  quint64 m_generation = 0;
};

} // namespace BiliBackend
