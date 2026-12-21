#pragma once

#include <QObject>
#include <functional>

namespace BiliBackend {

class BiliAuthStore;
class BiliUpstreamClient;
class BiliSubtitleService;
class BiliMediaMerger;
class BiliDownloadManager;
class BiliSmsLoginServer;
class BiliHeartbeatBridge;
class BiliBackendRouter;

// 进程内 C++ 后端总控单例，统一管理所有后端服务生命周期
class BiliBackendCore : public QObject {
  Q_OBJECT

public:
  static BiliBackendCore *instance();
  static BiliBackendCore *existingInstance();
  static void destroyInstance();

  void initialize(std::function<void(bool)> onFinished = nullptr);
  void reinitialize(std::function<void(bool)> onFinished = nullptr);
  void shutdown();

  bool isInitialized() const { return m_initialized; }

  BiliAuthStore *auth() const { return m_auth; }
  BiliUpstreamClient *upstream() const { return m_upstream; }
  BiliSubtitleService *subtitles() const { return m_subtitles; }
  BiliMediaMerger *merger() const { return m_merger; }
  BiliDownloadManager *downloads() const { return m_downloads; }
  BiliSmsLoginServer *smsServer() const { return m_smsServer; }
  BiliHeartbeatBridge *heartbeatBridge() const { return m_heartbeatBridge; }
  BiliBackendRouter *router() const { return m_router; }

signals:
  void initializedChanged();

private:
  explicit BiliBackendCore(QObject *parent = nullptr);
  ~BiliBackendCore() override;

  static BiliBackendCore *s_instance;

  bool m_initialized = false;
  BiliAuthStore *m_auth = nullptr;
  BiliUpstreamClient *m_upstream = nullptr;
  BiliSubtitleService *m_subtitles = nullptr;
  BiliMediaMerger *m_merger = nullptr;
  BiliDownloadManager *m_downloads = nullptr;
  BiliSmsLoginServer *m_smsServer = nullptr;
  BiliHeartbeatBridge *m_heartbeatBridge = nullptr;
  BiliBackendRouter *m_router = nullptr;
};

} // namespace BiliBackend
