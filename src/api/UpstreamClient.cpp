#include "api/UpstreamClient.h"
#include "api/AuthStore.h"
#include "api/ApiConfig.h"

#include <QDebug>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QTimer>
#include <QUrl>

#include <chrono>
#include <cmath>
#include <limits>

namespace BiliBackend {

namespace {
const char *const kSilentCancelProp = "biliUpstreamSilentCancel";

qint64 monotonicMs() {
  return std::chrono::duration_cast<std::chrono::milliseconds>(
             std::chrono::steady_clock::now().time_since_epoch())
      .count();
}
} // namespace

void BiliUpstreamClient::TokenBucket::init(double cap, double intervalMs) {
  capacity = cap;
  tokens = cap;
  refillMs = intervalMs;
  lastMs = monotonicMs();
}

int BiliUpstreamClient::TokenBucket::takeOrDelayMs(qint64 nowMs) {
  if (lastMs <= 0) {
    lastMs = nowMs;
  }
  const qint64 elapsed = qMax<qint64>(0, nowMs - lastMs);
  if (elapsed > 0) {
    tokens = qMin(capacity, tokens + static_cast<double>(elapsed) / refillMs);
    lastMs = nowMs;
  }
  // 负令牌保留已经预约的未来配额，每个请求都追加一次扣减。
  tokens -= 1.0;
  if (tokens >= 0.0) return 0;
  const double waitMs = std::ceil(-tokens * refillMs);
  return static_cast<int>(qMin(waitMs, static_cast<double>(std::numeric_limits<int>::max())));
}

BiliUpstreamClient::BiliUpstreamClient(BiliAuthStore *auth, QObject *parent)
    : QObject(parent), m_auth(auth), m_nam(new QNetworkAccessManager(this)) {
  // 与原 Go client.go 限流参数一致：读 30ms/burst 5，写 200ms/burst 2
  m_readBucket.init(5.0, 30.0);
  m_writeBucket.init(2.0, 200.0);
}

BiliUpstreamClient::~BiliUpstreamClient() {
  cancelAll();
}

void BiliUpstreamClient::cancelAll(bool notifyCallbacks) {
  ++m_generation;
  auto pending = std::move(m_pendingCallbacks);
  m_pendingCallbacks.clear();
  QList<ResponseCallback> callbacks;
  for (const auto &callback : pending) {
    callbacks.append(std::move(*callback));
    *callback = {};
  }
  m_readBucket.init(m_readBucket.capacity, m_readBucket.refillMs);
  m_writeBucket.init(m_writeBucket.capacity, m_writeBucket.refillMs);
  const QList<QNetworkReply *> replies = m_activeReplies.values();
  m_activeReplies.clear();
  for (QNetworkReply *reply : replies) {
    if (reply && reply->isRunning()) {
      reply->setProperty(kSilentCancelProp, true);
      reply->abort();
    }
  }
  if (notifyCallbacks) {
    UpstreamResponse canceled;
    canceled.canceled = true;
    canceled.networkError = QNetworkReply::OperationCanceledError;
    canceled.errorMessage = QStringLiteral("请求已取消，请重试");
    for (const auto &cb : callbacks) {
      if (cb) cb(canceled);
    }
  }
}

BiliUpstreamClient::ResponseCallback BiliUpstreamClient::trackRequest(ResponseCallback cb) {
  if (!cb) return {};
  const quint64 id = ++m_nextRequestId;
  auto pending = std::make_shared<ResponseCallback>(std::move(cb));
  m_pendingCallbacks.insert(id, pending);
  QPointer<BiliUpstreamClient> self(this);
  return [self, id, pending](const UpstreamResponse &response) {
    if (!self || !*pending) return;
    self->m_pendingCallbacks.remove(id);
    auto callback = std::move(*pending);
    *pending = {};
    callback(response);
  };
}

void BiliUpstreamClient::applyAuthCookie(QMap<QByteArray, QByteArray> &headers) const {
  headers.remove("Cookie");
  const QString cookie = m_auth ? m_auth->snapshot().cookieHeader : QString();
  if (!cookie.isEmpty()) headers.insert("Cookie", cookie.toUtf8());
}

void BiliUpstreamClient::scheduleRateLimited(bool isWrite, std::function<void()> fn) {
  const qint64 now = monotonicMs();
  const int delayMs = isWrite ? m_writeBucket.takeOrDelayMs(now) : m_readBucket.takeOrDelayMs(now);
  if (delayMs <= 0) {
    fn();
    return;
  }
  const quint64 gen = m_generation;
  QPointer<BiliUpstreamClient> self(this);
  QTimer::singleShot(delayMs, Qt::PreciseTimer, this, [self, gen, fn = std::move(fn)]() {
    if (!self || self->m_generation != gen) return;
    fn();
  });
}

void BiliUpstreamClient::dispatchNetwork(const QString &fullUrl, const QByteArray &method,
                                         const QByteArray &body,
                                         const QMap<QByteArray, QByteArray> &headers,
                                         ResponseCallback cb, int timeoutMs) {
  const QUrl url = QUrl::fromEncoded(fullUrl.toUtf8(), QUrl::StrictMode);
  if (!url.isValid()) {
    UpstreamResponse r;
    r.networkError = -12;
    r.errorMessage = QStringLiteral("无效的上游请求地址");
    if (cb) cb(r);
    return;
  }

  QNetworkRequest req(url);
  useManualCookies(req);
  for (auto it = headers.constBegin(); it != headers.constEnd(); ++it) {
    req.setRawHeader(it.key(), it.value());
  }
  req.setAttribute(QNetworkRequest::RedirectPolicyAttribute,
                   QNetworkRequest::NoLessSafeRedirectPolicy);
  req.setTransferTimeout(timeoutMs > 0 ? timeoutMs : 15000);

  QNetworkReply *reply = nullptr;
  if (method == "POST") {
    reply = m_nam->post(req, body);
  } else {
    reply = m_nam->get(req);
  }

  if (!reply) {
    UpstreamResponse r;
    r.networkError = -13;
    r.errorMessage = QStringLiteral("创建上游网络请求失败");
    if (cb) cb(r);
    return;
  }

  m_activeReplies.insert(reply);
  connect(reply, &QObject::destroyed, this, [this, reply]() { m_activeReplies.remove(reply); });

  const quint64 gen = m_generation;
  QPointer<BiliUpstreamClient> self(this);
  connect(reply, &QNetworkReply::finished, this, [self, reply, gen, cb = std::move(cb)]() {
    if (self) {
      self->m_activeReplies.remove(reply);
    }

    UpstreamResponse r;
    r.canceled = reply->property(kSilentCancelProp).toBool() || (self && self->m_generation != gen);
    r.httpStatus = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
    r.networkError = static_cast<int>(reply->error());
    r.body = reply->readAll();
    r.cookies = qvariant_cast<QList<QNetworkCookie>>(
        reply->header(QNetworkRequest::SetCookieHeader));

    // HTTP 状态码存在（即使是 4xx/5xx）但非传输断开时，某些接口仍需检查 body/status
    if (reply->error() == QNetworkReply::NoError) {
      r.networkOk = true;
    } else if (r.httpStatus >= 200 && r.httpStatus < 600 && !r.body.isEmpty() &&
               reply->error() >= QNetworkReply::ContentAccessDenied) {
      // Qt 对 HTTP 4xx/5xx 会置 error != NoError，但响应体完整保留供业务层处理
      r.networkOk = true;
      r.errorMessage = reply->errorString();
    } else {
      r.networkOk = false;
      r.errorMessage = reply->errorString();
    }
    reply->deleteLater();

    if (r.canceled) {
      return;
    }
    if (cb) cb(r);
  });
}

void BiliUpstreamClient::request(const QString &apiUrl, const QMap<QString, QString> &params,
                                 const QByteArray &method, ResponseCallback cb, int timeoutMs) {
  cb = trackRequest(std::move(cb));
  const QByteArray query = buildSortedQuery(params);
  QString fullUrl = apiUrl;
  QByteArray body;
  QMap<QByteArray, QByteArray> headers;
  headers.insert("User-Agent", kDefaultUserAgent);
  headers.insert("Referer", kDefaultReferer);

  const bool isPost = (method.toUpper() == "POST");
  if (isPost) {
    headers.insert("Content-Type", "application/x-www-form-urlencoded");
    body = query;
  } else if (!query.isEmpty()) {
    fullUrl += (fullUrl.contains(QLatin1Char('?')) ? QLatin1Char('&') : QLatin1Char('?')) +
               QString::fromLatin1(query);
  }

  scheduleRateLimited(isPost, [this, fullUrl, m = isPost ? QByteArray("POST") : QByteArray("GET"),
                               body, headers, cb = std::move(cb), timeoutMs]() mutable {
    applyAuthCookie(headers);
    dispatchNetwork(fullUrl, m, body, headers, std::move(cb), timeoutMs);
  });
}

void BiliUpstreamClient::wbiRequest(const QString &apiUrl, const QMap<QString, QString> &params,
                                    const QByteArray &method, ResponseCallback cb, int timeoutMs) {
  const QMap<QString, QString> signedParams =
      m_auth ? m_auth->signWbiParams(params) : params;
  request(apiUrl, signedParams, method, std::move(cb), timeoutMs);
}

void BiliUpstreamClient::appRequest(const QString &apiUrl, const QMap<QString, QString> &params,
                                    ResponseCallback cb, int timeoutMs) {
  cb = trackRequest(std::move(cb));
  const QMap<QString, QString> signedParams = BiliAuthStore::piliPlusAppSign(params);
  const QByteArray query = buildSortedQuery(signedParams);
  QString fullUrl = apiUrl;
  if (!query.isEmpty()) {
    fullUrl += (fullUrl.contains(QLatin1Char('?')) ? QLatin1Char('&') : QLatin1Char('?')) +
               QString::fromLatin1(query);
  }

  QMap<QByteArray, QByteArray> headers;
  headers.insert("User-Agent", kAppUserAgent);
  headers.insert("Referer", kDefaultReferer);
  headers.insert("bili-http-engine", "cronet");
  headers.insert("env", "prod");
  headers.insert("app-key", "android64");
  headers.insert("x-bili-aurora-zone", "sh001");
  if (m_auth) {
    const QString uid = m_auth->snapshot().dedeUserID;
    if (!uid.isEmpty()) {
      headers.insert("x-bili-mid", uid.toUtf8());
    }
  }

  scheduleRateLimited(false, [this, fullUrl, headers, cb = std::move(cb), timeoutMs]() mutable {
    dispatchNetwork(fullUrl, "GET", QByteArray(), headers, std::move(cb), timeoutMs);
  });
}

void BiliUpstreamClient::webPost(const QString &apiUrl, const QMap<QString, QString> &params,
                                 ResponseCallback cb, int timeoutMs) {
  cb = trackRequest(std::move(cb));
  const QByteArray encodedBody = buildSortedQuery(params);
  webPostAttempt(apiUrl, encodedBody, 1, m_generation, std::move(cb), timeoutMs);
}

void BiliUpstreamClient::webPostAttempt(const QString &apiUrl, const QByteArray &encodedBody,
                                        int attempt, quint64 generation, ResponseCallback cb,
                                        int timeoutMs) {
  QMap<QByteArray, QByteArray> headers;
  headers.insert("User-Agent", kDefaultUserAgent);
  headers.insert("Referer", kDefaultReferer);
  headers.insert("Content-Type", "application/x-www-form-urlencoded; charset=UTF-8");
  headers.insert("Origin", "https://www.bilibili.com");
  headers.insert("X-Requested-With", "XMLHttpRequest");

  QPointer<BiliUpstreamClient> self(this);
  scheduleRateLimited(true, [this, self, apiUrl, encodedBody, headers, attempt, generation,
                             cb = std::move(cb), timeoutMs]() mutable {
    applyAuthCookie(headers);
    dispatchNetwork(
        apiUrl, "POST", encodedBody, headers,
        [self, apiUrl, encodedBody, attempt, generation, cb = std::move(cb),
         timeoutMs](const UpstreamResponse &resp) mutable {
          if (!self || self->m_generation != generation || resp.canceled) return;
          const bool needRetry = !resp.networkOk || resp.httpStatus >= 400;
          if (needRetry && attempt < 2) {
            qWarning() << "[BiliUpstream] webPost retrying attempt=" << attempt
                       << "status=" << resp.httpStatus << "url=" << apiUrl;
            QTimer::singleShot(300, self, [self, apiUrl, encodedBody, attempt, generation,
                                           cb = std::move(cb), timeoutMs]() mutable {
              if (!self || self->m_generation != generation) return;
              self->webPostAttempt(apiUrl, encodedBody, attempt + 1, generation, std::move(cb),
                                   timeoutMs);
            });
            return;
          }
          if (resp.httpStatus == 403) {
            UpstreamResponse errResp = resp;
            errResp.networkOk = false;
            errResp.errorMessage = QStringLiteral("HTTP 403 Forbidden");
            if (cb) cb(errResp);
            return;
          }
          if (resp.httpStatus >= 400) {
            UpstreamResponse errResp = resp;
            errResp.networkOk = false;
            errResp.errorMessage = QStringLiteral("HTTP %1").arg(resp.httpStatus);
            if (cb) cb(errResp);
            return;
          }
          if (cb) cb(resp);
        },
        timeoutMs);
  });
}

void BiliUpstreamClient::rawGet(const QString &fullUrl, const QMap<QString, QString> &params,
                                ResponseCallback cb, int timeoutMs, bool attachCookies) {
  cb = trackRequest(std::move(cb));
  QString target = fullUrl;
  const QByteArray query = buildSortedQuery(params);
  if (!query.isEmpty()) {
    target += (target.contains(QLatin1Char('?')) ? QLatin1Char('&') : QLatin1Char('?')) +
              QString::fromLatin1(query);
  }
  QMap<QByteArray, QByteArray> headers;
  headers.insert("User-Agent", kDefaultUserAgent);
  headers.insert("Referer", kDefaultReferer);
  scheduleRateLimited(false, [this, target, headers, attachCookies, cb = std::move(cb), timeoutMs]() mutable {
    if (attachCookies) applyAuthCookie(headers);
    dispatchNetwork(target, "GET", QByteArray(), headers, std::move(cb), timeoutMs);
  });
}

void BiliUpstreamClient::customRequest(const QString &fullUrl, const QByteArray &method,
                                       const QByteArray &body,
                                       const QMap<QByteArray, QByteArray> &headers, bool isWrite,
                                       ResponseCallback cb, int timeoutMs) {
  cb = trackRequest(std::move(cb));
  scheduleRateLimited(isWrite, [this, fullUrl, method, body, headers, cb = std::move(cb),
                                timeoutMs]() mutable {
    dispatchNetwork(fullUrl, method, body, headers, std::move(cb), timeoutMs);
  });
}

bool BiliUpstreamClient::parseBiliJson(const QByteArray &raw, QJsonObject *rootOut,
                                       QString *errorOut) {
  QJsonParseError pe;
  QJsonDocument doc = QJsonDocument::fromJson(raw, &pe);
  if (pe.error != QJsonParseError::NoError || !doc.isObject()) {
    const int start = raw.indexOf('{');
    const int end = raw.lastIndexOf('}');
    if (start >= 0 && end > start) {
      doc = QJsonDocument::fromJson(raw.mid(start, end - start + 1), &pe);
    }
  }
  if (pe.error != QJsonParseError::NoError || !doc.isObject()) {
    if (errorOut) *errorOut = QStringLiteral("上游返回非 JSON");
    return false;
  }
  if (rootOut) {
    *rootOut = doc.object();
  }
  return true;
}

} // namespace BiliBackend
