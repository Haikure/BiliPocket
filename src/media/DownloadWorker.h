#pragma once

#include "media/DownloadManager.h"
#include <memory>

namespace BiliBackend {

// 下载线程的任务执行器，队列状态仍由 DownloadManager 管理。
class BiliDownloadManager::Worker : public QObject {
public:
  explicit Worker(BiliDownloadManager *manager);
  ~Worker() override;
  void initOnThread();
  void processNext();
  void abortActiveReplies();
  void abortActiveReplies(const QString &id, quint64 generation);

private:
  class Impl;
  std::unique_ptr<Impl> m_impl;
};
}
