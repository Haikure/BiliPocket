#pragma once

#include <QObject>
#include <QString>

class QTcpServer;
class QTcpSocket;

namespace BiliBackend {

class BiliBackendRouter;

// 按需启动的极简本地回环桥接服务（127.0.0.1:0 随机端口），专为外部 mpv 的 bili_heartbeat.lua 上报播放进度
class BiliHeartbeatBridge : public QObject {
  Q_OBJECT

public:
  explicit BiliHeartbeatBridge(BiliBackendRouter *router, QObject *parent = nullptr);
  ~BiliHeartbeatBridge() override;

  bool ensureStarted();
  void stop();
  QString heartbeatUrl() const;

private:
  void onNewConnection();
  void handleHeartbeat(QTcpSocket *socket, const QByteArray &rawQuery, const QByteArray &rawBody);

  BiliBackendRouter *m_router;
  QTcpServer *m_server = nullptr;
};

} // namespace BiliBackend
