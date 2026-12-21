#pragma once

#include <QObject>
#include <QSet>
#include <QString>

class QTcpServer;
class QTcpSocket;
class QNetworkAccessManager;

namespace BiliBackend {

class BiliAuthStore;

// 按需启动的短信验证码登录内置 HTTP 服务（直接托管 :/bili_sms/* 静态页与 B 站短信接口）
class BiliSmsLoginServer : public QObject {
  Q_OBJECT

public:
  explicit BiliSmsLoginServer(BiliAuthStore *auth, QObject *parent = nullptr);
  ~BiliSmsLoginServer() override;

  bool start(quint16 preferredPort = 8666);
  void stop();
  bool isRunning() const;
  quint16 port() const;

signals:
  void loginSucceeded();

private:
  struct HttpRequest {
    QByteArray path;
    QByteArray body;
    int contentLength = 0;
    bool headersComplete = false;
  };

  void onNewConnection();
  void handleRequest(QTcpSocket *socket, const HttpRequest &req);

  void serveStatic(QTcpSocket *socket, const QByteArray &path);
  void handleCaptcha(QTcpSocket *socket);
  void handleSmsSend(QTcpSocket *socket, const QByteArray &body);
  void handleSmsLogin(QTcpSocket *socket, const QByteArray &body);

  static void sendResponse(QTcpSocket *socket, int statusCode, const QByteArray &reason,
                           const QByteArray &contentType, const QByteArray &body);

  BiliAuthStore *m_auth = nullptr;
  QTcpServer *m_server = nullptr;
  QNetworkAccessManager *m_nam = nullptr;
  QSet<QTcpSocket *> m_sockets;
  quint64 m_generation = 0;
};

} // namespace BiliBackend
