#include "app/HeartbeatBridge.h"
#include "app/BackendRouter.h"

#include <QDebug>
#include <QHostAddress>
#include <memory>
#include <QTcpServer>
#include <QTcpSocket>
#include <QUrlQuery>

namespace BiliBackend {

namespace {
void sendJson(QTcpSocket *socket, int status, const QByteArray &body) {
  if (!socket || socket->state() != QAbstractSocket::ConnectedState) return;
  QByteArray resp = "HTTP/1.1 " + QByteArray::number(status) + " OK\r\n"
                    "Content-Type: application/json; charset=utf-8\r\n"
                    "Content-Length: " + QByteArray::number(body.size()) + "\r\n"
                    "Connection: close\r\n\r\n" + body;
  socket->write(resp);
  socket->disconnectFromHost();
}
} // namespace

BiliHeartbeatBridge::BiliHeartbeatBridge(BiliBackendRouter *router, QObject *parent)
    : QObject(parent), m_router(router), m_server(new QTcpServer(this)) {
  connect(m_server, &QTcpServer::newConnection, this, &BiliHeartbeatBridge::onNewConnection);
}

BiliHeartbeatBridge::~BiliHeartbeatBridge() {
  stop();
}

bool BiliHeartbeatBridge::ensureStarted() {
  if (m_server->isListening()) {
    return true;
  }
  // 优先尝试 127.0.0.1:8000 以无缝兼容旧版 bili_heartbeat.lua，占用则自动回退随机端口
  if (!m_server->listen(QHostAddress::LocalHost, 8000) &&
      !m_server->listen(QHostAddress::LocalHost, 0)) {
    qWarning() << "[BiliHeartbeatBridge] Failed to listen:" << m_server->errorString();
    return false;
  }
  qInfo() << "[BiliHeartbeatBridge] Listening on" << heartbeatUrl();
  return true;
}

void BiliHeartbeatBridge::stop() {
  if (m_server && m_server->isListening()) {
    m_server->close();
  }
}

QString BiliHeartbeatBridge::heartbeatUrl() const {
  if (!m_server || !m_server->isListening()) {
    return QString();
  }
  return QStringLiteral("http://127.0.0.1:%1/player/heartbeat").arg(m_server->serverPort());
}

void BiliHeartbeatBridge::onNewConnection() {
  while (QTcpSocket *socket = m_server->nextPendingConnection()) {
    auto buf = std::make_shared<QByteArray>();
    auto handled = std::make_shared<bool>(false);
    connect(socket, &QTcpSocket::disconnected, socket, &QObject::deleteLater);
    connect(socket, &QTcpSocket::readyRead, this, [this, socket, buf, handled]() {
      if (*handled) return;
      buf->append(socket->readAll());
      if (buf->size() > 16384) {
        *handled = true;
        sendJson(socket, 413, R"({"code":-1,"message":"too large"})");
        return;
      }
      const int hdrEnd = buf->indexOf("\r\n\r\n");
      if (hdrEnd < 0) return;

      const QList<QByteArray> lines = buf->left(hdrEnd).split('\n');
      if (lines.isEmpty()) return;
      const QList<QByteArray> reqLine = lines.first().trimmed().split(' ');
      if (reqLine.size() < 2) {
        *handled = true;
        sendJson(socket, 400, R"({"code":-1,"message":"bad request"})");
        return;
      }

      int contentLength = 0;
      for (int i = 1; i < lines.size(); ++i) {
        const QByteArray l = lines.at(i).trimmed();
        const int c = l.indexOf(':');
        if (c > 0 && l.left(c).trimmed().toLower() == "content-length") {
          contentLength = l.mid(c + 1).trimmed().toInt();
        }
      }
      const int bodyStart = hdrEnd + 4;
      if (contentLength > 0 && buf->size() - bodyStart < contentLength) {
        return;
      }

      *handled = true;
      const QByteArray target = reqLine.at(1);
      const int qIdx = target.indexOf('?');
      const QByteArray path = qIdx >= 0 ? target.left(qIdx) : target;
      const QByteArray rawQuery = qIdx >= 0 ? target.mid(qIdx + 1) : QByteArray();
      const QByteArray rawBody =
          contentLength > 0 ? buf->mid(bodyStart, contentLength) : QByteArray();

      if (path != "/player/heartbeat") {
        sendJson(socket, 404, R"({"code":-1,"message":"not found"})");
        return;
      }
      handleHeartbeat(socket, rawQuery, rawBody);
    });
  }
}

void BiliHeartbeatBridge::handleHeartbeat(QTcpSocket *socket, const QByteArray &rawQuery,
                                          const QByteArray &rawBody) {
  // mpv 不必等待上游返回。与内置播放器共用参数校验和心跳表单。
  sendJson(socket, 200, R"({"code":0,"message":"queued","data":null})");
  const QByteArray params = rawBody.isEmpty() ? rawQuery
                          : rawQuery.isEmpty() ? rawBody : rawBody + '&' + rawQuery;
  m_router->dispatch(QStringLiteral("/player/heartbeat"), QUrlQuery(QString::fromUtf8(params)),
                     [](bool ok, int code, const QString &message, const QJsonObject &) {
    if (!ok) qWarning() << "[BiliHeartbeatBridge] Heartbeat failed:" << code << message;
  });
}

} // namespace BiliBackend
