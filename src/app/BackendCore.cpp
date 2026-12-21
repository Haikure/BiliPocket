#include "app/BackendCore.h"
#include "api/AuthStore.h"
#include "app/BackendRouter.h"
#include "media/DownloadManager.h"
#include "app/HeartbeatBridge.h"
#include "media/MediaMerger.h"
#include "api/SmsLoginServer.h"
#include "api/SubtitleService.h"
#include "api/UpstreamClient.h"

#include <QDebug>

namespace BiliBackend {

BiliBackendCore *BiliBackendCore::s_instance = nullptr;

BiliBackendCore *BiliBackendCore::instance() {
  if (!s_instance) {
    s_instance = new BiliBackendCore();
  }
  return s_instance;
}

BiliBackendCore *BiliBackendCore::existingInstance() {
  return s_instance;
}

void BiliBackendCore::destroyInstance() {
  if (!s_instance) return;
  s_instance->shutdown();
  delete s_instance;
  s_instance = nullptr;
}

BiliBackendCore::BiliBackendCore(QObject *parent) : QObject(parent) {
  m_auth = new BiliAuthStore(this);
  m_upstream = new BiliUpstreamClient(m_auth, this);
  m_subtitles = new BiliSubtitleService(m_upstream, this);
  m_merger = new BiliMediaMerger(this);
  m_downloads = new BiliDownloadManager(m_auth, m_merger, this);
  m_smsServer = new BiliSmsLoginServer(m_auth, this);
  m_router = new BiliBackendRouter(m_auth, m_upstream, m_subtitles, m_merger, m_downloads, this);
  m_heartbeatBridge = new BiliHeartbeatBridge(m_router, this);
}

BiliBackendCore::~BiliBackendCore() {
  shutdown();
}

void BiliBackendCore::initialize(std::function<void(bool)> onFinished) {
  if (m_initialized) {
    if (onFinished) onFinished(true);
    return;
  }
  qInfo() << "[BiliBackendCore] Starting in-process C++ backend";
  m_auth->loadFromDisk();
  m_downloads->start();
  m_initialized = true;
  emit initializedChanged();

  // 异步刷新 bili_ticket / WBI keys / buvid3 / Cookie，不阻塞启动
  m_auth->initAsync(m_upstream->nam(), [onFinished = std::move(onFinished)]() {
    if (onFinished) onFinished(true);
  });
}

void BiliBackendCore::reinitialize(std::function<void(bool)> onFinished) {
  qInfo() << "[BiliBackendCore] Reinitializing auth and WBI keys";
  m_upstream->cancelAll(true);
  m_auth->loadFromDisk();
  m_auth->initAsync(m_upstream->nam(), [onFinished = std::move(onFinished)]() {
    if (onFinished) onFinished(true);
  });
}

void BiliBackendCore::shutdown() {
  if (!m_initialized) return;
  qInfo() << "[BiliBackendCore] Shutting down in-process C++ backend";
  m_initialized = false;
  if (m_downloads) m_downloads->requestStop();
  if (m_merger) m_merger->requestStop();
  if (m_smsServer) m_smsServer->stop();
  if (m_heartbeatBridge) m_heartbeatBridge->stop();
  if (m_upstream) m_upstream->cancelAll();
  if (m_downloads) m_downloads->stop();
  if (m_merger) m_merger->waitForFinished();
}

} // namespace BiliBackend
