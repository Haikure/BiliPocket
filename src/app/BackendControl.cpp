#include "app/BackendControl.h"
#include "app/BackendCore.h"

#include <QDebug>
#include <utility>

// 供控制器调用的进程内 C++ 后端控制函数
void bili_startApiServerAsync(std::function<void(bool)> onFinished) {
  auto *core = BiliBackend::BiliBackendCore::instance();
  core->initialize(std::move(onFinished));
}

void bili_restartApiServerAsync(std::function<void(bool)> onFinished) {
  auto *core = BiliBackend::BiliBackendCore::instance();
  core->reinitialize(std::move(onFinished));
}

void bili_stopApiServer() {
  qDebug() << "BiliPlugin: Shutting down in-process backend...";
  BiliBackend::BiliBackendCore::destroyInstance();
  qDebug() << "BiliPlugin: In-process backend stopped";
}
