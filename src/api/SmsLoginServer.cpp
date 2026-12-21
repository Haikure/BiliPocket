#include "api/SmsLoginServer.h"
#include "api/AuthStore.h"
#include "api/ApiConfig.h"

#include <QDebug>
#include <QFile>
#include <QHostAddress>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkAccessManager>
#include <QNetworkCookie>
#include <QNetworkCookieJar>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QPointer>
#include <QTcpServer>
#include <QTcpSocket>
#include <QTimer>
#include <QUrl>

namespace BiliBackend {

namespace {
constexpr int kSmsCid = 86;
constexpr int kMaxHttpBodyBytes = 64 * 1024;
const char *const kResponseSent = "biliSmsResponseSent";
} // namespace

BiliSmsLoginServer::BiliSmsLoginServer(BiliAuthStore *auth, QObject *parent)
    : QObject(parent), m_auth(auth), m_server(new QTcpServer(this)) {
  connect(m_server, &QTcpServer::newConnection, this, &BiliSmsLoginServer::onNewConnection);
}

BiliSmsLoginServer::~BiliSmsLoginServer() {
  stop();
}

bool BiliSmsLoginServer::start(quint16 preferredPort) {
  if (m_server->isListening()) {
    return true;
  }
  stop();
  // 每次启动短信登录流都用全新 CookieJar，防止旧会话串号
  m_nam = new QNetworkAccessManager(this);
  m_nam->setCookieJar(new QNetworkCookieJar(m_nam));

  if (!m_server->listen(QHostAddress::AnyIPv4, preferredPort)) {
    qWarning() << "[BiliSmsServer] Failed to bind port" << preferredPort
               << ":" << m_server->errorString() << ", trying ephemeral port";
    if (!m_server->listen(QHostAddress::AnyIPv4, 0)) {
      qWarning() << "[BiliSmsServer] Failed to bind any port:" << m_server->errorString();
      stop();
      return false;
    }
  }
  qInfo() << "[BiliSmsServer] Listening on 0.0.0.0:" << m_server->serverPort();
  return true;
}

void BiliSmsLoginServer::stop() {
  ++m_generation;
  if (m_server && m_server->isListening()) {
    m_server->close();
    qInfo() << "[BiliSmsServer] Stopped";
  }
  const auto sockets = m_sockets;
  m_sockets.clear();
  for (QTcpSocket *socket : sockets) {
    if (socket->property(kResponseSent).toBool()) {
      // loginSucceeded 会立即触发 stop；已写出的成功响应仍需排空到浏览器。
      socket->disconnectFromHost();
      QTimer::singleShot(1000, socket, [socket]() {
        socket->abort();
        socket->deleteLater();
      });
    } else {
      socket->abort();
      socket->deleteLater();
    }
  }
  if (m_nam) {
    auto *nam = m_nam;
    m_nam = nullptr;
    for (auto *reply : nam->findChildren<QNetworkReply *>()) {
      if (reply->isRunning()) reply->abort();
    }
    nam->deleteLater();
  }
}

bool BiliSmsLoginServer::isRunning() const {
  return m_server && m_server->isListening();
}

quint16 BiliSmsLoginServer::port() const {
  return m_server && m_server->isListening() ? m_server->serverPort() : 0;
}

void BiliSmsLoginServer::sendResponse(QTcpSocket *socket, int statusCode,
                                      const QByteArray &reason, const QByteArray &contentType,
                                      const QByteArray &body) {
  if (!socket || socket->state() != QAbstractSocket::ConnectedState) {
    return;
  }
  QByteArray resp;
  resp.reserve(256 + body.size());
  resp += "HTTP/1.1 " + QByteArray::number(statusCode) + " " + reason + "\r\n";
  resp += "Content-Type: " + contentType + "\r\n";
  resp += "Content-Length: " + QByteArray::number(body.size()) + "\r\n";
  resp += "Connection: close\r\n\r\n";
  resp += body;
  socket->setProperty(kResponseSent, true);
  socket->write(resp);
  socket->disconnectFromHost();
}

void BiliSmsLoginServer::onNewConnection() {
  while (QTcpSocket *socket = m_server->nextPendingConnection()) {
    if (!isRunning() || !m_nam) {
      socket->abort();
      socket->deleteLater();
      continue;
    }
    m_sockets.insert(socket);
    const quint64 generation = m_generation;
    auto buf = std::make_shared<QByteArray>();
    auto handled = std::make_shared<bool>(false);
    connect(socket, &QTcpSocket::disconnected, socket, &QObject::deleteLater);
    connect(socket, &QObject::destroyed, this, [this, socket]() { m_sockets.remove(socket); });
    connect(socket, &QTcpSocket::readyRead, this, [this, socket, buf, handled, generation]() {
      if (m_generation != generation || !isRunning() || !m_nam) {
        socket->abort();
        return;
      }
      if (*handled) return;
      buf->append(socket->readAll());
      if (buf->size() > kMaxHttpBodyBytes + 8192) {
        *handled = true;
        sendResponse(socket, 413, "Payload Too Large", "text/plain; charset=utf-8",
                     "payload too large");
        return;
      }

      const int headerEnd = buf->indexOf("\r\n\r\n");
      if (headerEnd < 0) return;

      const QByteArray headerPart = buf->left(headerEnd);
      const QList<QByteArray> lines = headerPart.split('\n');
      if (lines.isEmpty()) return;

      const QList<QByteArray> reqLine = lines.first().trimmed().split(' ');
      if (reqLine.size() < 2) {
        *handled = true;
        sendResponse(socket, 400, "Bad Request", "text/plain; charset=utf-8", "bad request");
        return;
      }

      int contentLength = 0;
      for (int i = 1; i < lines.size(); ++i) {
        const QByteArray line = lines.at(i).trimmed();
        const int colon = line.indexOf(':');
        if (colon > 0 && line.left(colon).trimmed().toLower() == "content-length") {
          contentLength = line.mid(colon + 1).trimmed().toInt();
        }
      }
      if (contentLength < 0 || contentLength > kMaxHttpBodyBytes) {
        *handled = true;
        sendResponse(socket, 400, "Bad Request", "text/plain; charset=utf-8", "invalid length");
        return;
      }

      const int bodyStart = headerEnd + 4;
      if (buf->size() - bodyStart < contentLength) {
        return; // 等待 body 收齐
      }

      *handled = true;
      HttpRequest req;
      QByteArray rawTarget = reqLine.at(1);
      const int qIdx = rawTarget.indexOf('?');
      req.path = (qIdx >= 0) ? rawTarget.left(qIdx) : rawTarget;
      req.contentLength = contentLength;
      req.body = buf->mid(bodyStart, contentLength);
      req.headersComplete = true;

      handleRequest(socket, req);
    });
  }
}

void BiliSmsLoginServer::handleRequest(QTcpSocket *socket, const HttpRequest &req) {
  if (!isRunning() || !m_nam) {
    sendResponse(socket, 503, "Service Unavailable", "text/plain; charset=utf-8", "server stopped");
    return;
  }
  if (req.path == "/api/captcha") {
    handleCaptcha(socket);
  } else if (req.path == "/api/sms/send") {
    handleSmsSend(socket, req.body);
  } else if (req.path == "/api/login/sms") {
    handleSmsLogin(socket, req.body);
  } else {
    serveStatic(socket, req.path);
  }
}

void BiliSmsLoginServer::serveStatic(QTcpSocket *socket, const QByteArray &path) {
  QString resPath;
  QByteArray contentType = "text/html; charset=utf-8";
  if (path == "/" || path == "/verify.html") {
    resPath = QStringLiteral(":/bili_sms/verify.html");
  } else if (path == "/gt.js") {
    resPath = QStringLiteral(":/bili_sms/gt.js");
    contentType = "application/javascript; charset=utf-8";
  } else if (path == "/jquery.js") {
    resPath = QStringLiteral(":/bili_sms/jquery.js");
    contentType = "application/javascript; charset=utf-8";
  } else {
    sendResponse(socket, 404, "Not Found", "text/plain; charset=utf-8", "404 Not Found");
    return;
  }

  QFile f(resPath);
  if (!f.open(QIODevice::ReadOnly)) {
    sendResponse(socket, 500, "Internal Server Error", "text/plain; charset=utf-8",
                 "missing resource");
    return;
  }
  sendResponse(socket, 200, "OK", contentType, f.readAll());
}

void BiliSmsLoginServer::handleCaptcha(QTcpSocket *socket) {
  if (!isRunning() || !m_nam) {
    sendResponse(socket, 500, "Internal Server Error", "text/plain; charset=utf-8",
                 "server not ready");
    return;
  }
  QNetworkRequest req(
      QUrl(QStringLiteral("https://passport.bilibili.com/x/passport-login/captcha?source=main_web")));
  req.setRawHeader("User-Agent", kDefaultUserAgent);
  req.setTransferTimeout(15000);
  QNetworkReply *reply = m_nam->get(req);
  QPointer<QTcpSocket> safeSock(socket);
  const quint64 generation = m_generation;
  connect(reply, &QNetworkReply::finished, this, [this, reply, safeSock, generation]() {
    const QByteArray body = reply->readAll();
    const auto err = reply->error();
    reply->deleteLater();
    if (m_generation != generation || !m_nam || !safeSock) return;
    if (err != QNetworkReply::NoError) {
      sendResponse(safeSock, 500, "Internal Server Error", "text/plain; charset=utf-8",
                   "captcha 获取失败");
      return;
    }
    const QJsonObject root = QJsonDocument::fromJson(body).object();
    if (root.value(QStringLiteral("code")).toInt(-1) != 0) {
      sendResponse(safeSock, 500, "Internal Server Error", "text/plain; charset=utf-8",
                   "captcha 获取失败");
      return;
    }
    const QJsonObject data = root.value(QStringLiteral("data")).toObject();
    const QJsonObject geetest = data.value(QStringLiteral("geetest")).toObject();
    QJsonObject out;
    out.insert(QStringLiteral("gt"), geetest.value(QStringLiteral("gt")).toString());
    out.insert(QStringLiteral("challenge"), geetest.value(QStringLiteral("challenge")).toString());
    out.insert(QStringLiteral("token"), data.value(QStringLiteral("token")).toString());
    sendResponse(safeSock, 200, "OK", "application/json",
                 QJsonDocument(out).toJson(QJsonDocument::Compact));
  });
}

void BiliSmsLoginServer::handleSmsSend(QTcpSocket *socket, const QByteArray &body) {
  if (!isRunning() || !m_nam) {
    sendResponse(socket, 503, "Service Unavailable", "text/plain; charset=utf-8", "server stopped");
    return;
  }
  const QJsonObject reqObj = QJsonDocument::fromJson(body).object();
  const QString tel = reqObj.value(QStringLiteral("tel")).toString().trimmed();
  bool telOk = false;
  tel.toLongLong(&telOk);
  if (!telOk || tel.isEmpty()) {
    sendResponse(socket, 400, "Bad Request", "text/plain; charset=utf-8", "tel 必须是数字");
    return;
  }

  QMap<QString, QString> form;
  form.insert(QStringLiteral("tel"), tel);
  form.insert(QStringLiteral("cid"), QString::number(kSmsCid));
  form.insert(QStringLiteral("source"), QStringLiteral("main_web"));
  form.insert(QStringLiteral("token"), reqObj.value(QStringLiteral("token")).toString());
  form.insert(QStringLiteral("challenge"), reqObj.value(QStringLiteral("challenge")).toString());
  form.insert(QStringLiteral("validate"), reqObj.value(QStringLiteral("validate")).toString());
  form.insert(QStringLiteral("seccode"), reqObj.value(QStringLiteral("seccode")).toString());

  QNetworkRequest req(
      QUrl(QStringLiteral("https://passport.bilibili.com/x/passport-login/web/sms/send")));
  req.setHeader(QNetworkRequest::ContentTypeHeader,
                QStringLiteral("application/x-www-form-urlencoded"));
  req.setRawHeader("User-Agent", kDefaultUserAgent);
  req.setTransferTimeout(15000);

  QNetworkReply *reply = m_nam->post(req, buildSortedQuery(form));
  QPointer<QTcpSocket> safeSock(socket);
  const quint64 generation = m_generation;
  connect(reply, &QNetworkReply::finished, this, [this, reply, safeSock, generation]() {
    const QByteArray respBytes = reply->readAll();
    const auto err = reply->error();
    reply->deleteLater();
    if (m_generation != generation || !m_nam || !safeSock) return;
    if (err != QNetworkReply::NoError && respBytes.isEmpty()) {
      sendResponse(safeSock, 500, "Internal Server Error", "text/plain; charset=utf-8",
                   "短信发送失败");
      return;
    }
    sendResponse(safeSock, 200, "OK", "application/json", respBytes);
  });
}

void BiliSmsLoginServer::handleSmsLogin(QTcpSocket *socket, const QByteArray &body) {
  if (!isRunning() || !m_nam) {
    sendResponse(socket, 503, "Service Unavailable", "text/plain; charset=utf-8", "server stopped");
    return;
  }
  const QJsonObject reqObj = QJsonDocument::fromJson(body).object();
  const QString tel = reqObj.value(QStringLiteral("tel")).toString().trimmed();
  bool telOk = false;
  tel.toLongLong(&telOk);
  if (!telOk || tel.isEmpty()) {
    sendResponse(socket, 400, "Bad Request", "text/plain; charset=utf-8", "tel 必须是数字");
    return;
  }

  QMap<QString, QString> form;
  form.insert(QStringLiteral("cid"), QString::number(kSmsCid));
  form.insert(QStringLiteral("tel"), tel);
  form.insert(QStringLiteral("code"), reqObj.value(QStringLiteral("code")).toString());
  form.insert(QStringLiteral("source"), QStringLiteral("main_web"));
  form.insert(QStringLiteral("captcha_key"),
              reqObj.value(QStringLiteral("captcha_key")).toString());

  QNetworkRequest req(
      QUrl(QStringLiteral("https://passport.bilibili.com/x/passport-login/web/login/sms")));
  req.setHeader(QNetworkRequest::ContentTypeHeader,
                QStringLiteral("application/x-www-form-urlencoded"));
  req.setRawHeader("User-Agent", kDefaultUserAgent);
  req.setTransferTimeout(15000);

  QNetworkReply *reply = m_nam->post(req, buildSortedQuery(form));
  QPointer<QTcpSocket> safeSock(socket);
  QPointer<BiliSmsLoginServer> self(this);
  const quint64 generation = m_generation;
  connect(reply, &QNetworkReply::finished, this, [self, reply, safeSock, generation]() {
    const QByteArray respBytes = reply->readAll();
    const auto err = reply->error();
    const QList<QNetworkCookie> loginCookies =
        qvariant_cast<QList<QNetworkCookie>>(reply->header(QNetworkRequest::SetCookieHeader));
    reply->deleteLater();

    if (!self || self->m_generation != generation || !self->m_nam) return;
    if (err != QNetworkReply::NoError && respBytes.isEmpty()) {
      if (safeSock) {
        sendResponse(safeSock, 500, "Internal Server Error", "text/plain; charset=utf-8",
                     "登录失败");
      }
      return;
    }

    const QJsonObject root = QJsonDocument::fromJson(respBytes).object();
    if (root.value(QStringLiteral("code")).toInt(-1) != 0) {
      if (safeSock) {
        sendResponse(safeSock, 200, "OK", "application/json", respBytes);
      }
      return;
    }

    const QString refreshToken =
        root.value(QStringLiteral("data")).toObject().value(QStringLiteral("refresh_token")).toString();

    // 访问主站补齐可能延迟下发的 buvid3 Cookie
    QNetworkRequest homeReq(QUrl(QStringLiteral("https://www.bilibili.com")));
    homeReq.setRawHeader("User-Agent", kDefaultUserAgent);
    homeReq.setTransferTimeout(8000);
    QNetworkReply *homeReply = self->m_nam ? self->m_nam->get(homeReq) : nullptr;
    auto finishLogin = [self, safeSock, respBytes, refreshToken, loginCookies, generation]() {
      if (!self || self->m_generation != generation || !self->m_nam) return;

      QMap<QString, QString> ckMap;
      if (self->m_nam && self->m_nam->cookieJar()) {
        for (const char *u : {"https://www.bilibili.com", "https://passport.bilibili.com",
                              "https://api.bilibili.com"}) {
          for (const QNetworkCookie &ck : self->m_nam->cookieJar()->cookiesForUrl(QUrl(QLatin1String(u)))) {
            const QString name = QString::fromUtf8(ck.name());
            if (!ckMap.contains(name)) {
              ckMap.insert(name, QString::fromUtf8(ck.value()));
            }
          }
        }
      }
      for (const QNetworkCookie &ck : loginCookies) {
        const QString name = QString::fromUtf8(ck.name());
        if (!ckMap.contains(name)) {
          ckMap.insert(name, QString::fromUtf8(ck.value()));
        }
      }

      const QString sessdata = ckMap.value(QStringLiteral("SESSDATA"));
      const QString biliJct = ckMap.value(QStringLiteral("bili_jct"));
      const QString buvid3 = ckMap.value(QStringLiteral("buvid3"));
      const QString uid = ckMap.value(QStringLiteral("DedeUserID"));
      const QString ckMd5 = ckMap.value(QStringLiteral("DedeUserID__ckMd5"));

      if (self->m_auth && !sessdata.isEmpty() && !biliJct.isEmpty()) {
        self->m_auth->updateAuth(sessdata, buvid3, biliJct, refreshToken, uid, ckMd5);
      }

      if (safeSock) {
        sendResponse(safeSock, 200, "OK", "application/json", respBytes);
      }
      if (!sessdata.isEmpty() && !biliJct.isEmpty()) {
        qInfo() << "[BiliSmsServer] SMS login succeeded, auth updated";
        emit self->loginSucceeded();
      }
    };

    if (!homeReply) {
      finishLogin();
      return;
    }
    connect(homeReply, &QNetworkReply::finished, self, [homeReply, finishLogin]() {
      homeReply->deleteLater();
      finishLogin();
    });
  });
}

} // namespace BiliBackend
