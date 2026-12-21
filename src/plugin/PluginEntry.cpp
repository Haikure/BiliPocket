#include "app/BiliController.h"
#include "app/ImageProvider.h"
#include "models/Models.h"
#include "app/NetworkApi.h"
#include "app/BackendCore.h"
#include "app/BackendControl.h"
#include "app/DownloadQueue.h"

#include <QMutex>
#include <QMutexLocker>
#include <QTimer>
#include <QtQml>
#include <functional>

static QQmlEngine *s_engine = nullptr;

extern "C" {

// 全局变量
static BiliImageProvider *s_imageProvider = nullptr;
static QMutex s_providerMutex;

} // extern "C"

extern "C" {

void init_plugin() {
  qDebug() << "BiliPlugin: Initializing...";

  qmlRegisterType<BiliController>("BiliPlugin", 1, 0, "BiliController");
  qmlRegisterType<VideoListModel>("BiliPlugin", 1, 0, "VideoListModel");
  qmlRegisterType<CommentListModel>("BiliPlugin", 1, 0, "CommentListModel");
  qmlRegisterType<HotSearchModel>("BiliPlugin", 1, 0, "HotSearchModel");
  qmlRegisterType<DynamicListModel>("BiliPlugin", 1, 0, "DynamicListModel");
  qmlRegisterType<SearchResultModel>("BiliPlugin", 1, 0, "SearchResultModel");
  qmlRegisterType<VideoPartListModel>("BiliPlugin", 1, 0, "VideoPartListModel");
  qmlRegisterType<FavoriteFolderModel>("BiliPlugin", 1, 0, "FavoriteFolderModel");
  qmlRegisterType<UpSeasonListModel>("BiliPlugin", 1, 0, "UpSeasonListModel");

  // Startup may run on a loader thread without a dispatcher. Defer all network
  // and backend initialization to attach_engine's event loop; never block plugin opening.

  qDebug() << "BiliPlugin: Registered successfully!";
}

void attach_engine(QQmlEngine *engine) {
  QMutexLocker locker(&s_providerMutex);

  s_engine = engine;

  if (s_engine) {
    // 在引擎/GUI 线程首次触及 BiliNetwork 与 BiliBackendCore，保证 QNAM 线程亲和正确
    BiliNetwork *network = BiliNetwork::instance();
    BiliBackend::BiliBackendCore::instance();
    network->resetApiServerState();
    network->beginApiServerRestart();
    QTimer::singleShot(0, network, [network]() {
      bili_startApiServerAsync([network](bool ok) {
        network->finishApiServerRestart(ok);
      });
    });
    s_imageProvider = new BiliImageProvider(network);

    s_engine->addImageProvider("bili", s_imageProvider);

    qDebug() << "BiliPlugin: Engine attached, in-process backend and ImageProvider registered";
  }
}

void destroy_plugin() {
  qDebug() << "BiliPlugin: Destroying...";
  BiliDownloadQueue::destroyInstance();

  {
    QMutexLocker locker(&s_providerMutex);
    s_imageProvider = nullptr;
  }

  BiliNetwork *network = BiliNetwork::instance();
  if (network) {
    network->cancelAllRequests();
    network->resetApiServerState();
    network->setApiServerReady(true);
  }

  bili_stopApiServer();

  s_engine = nullptr;

  qDebug() << "BiliPlugin: Destroyed successfully";
}

} // extern "C"
