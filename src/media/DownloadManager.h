#pragma once
#include "media/DownloadTypes.h"

#include <QJsonObject>
#include <QMutex>
#include <QObject>
#include <QPointer>
#include <QSet>
#include <QString>
#include <QVector>
#include <atomic>
#include <functional>

class QThread;

namespace BiliBackend {

class BiliAuthStore;
class BiliMediaMerger;

// 持久化、可断点续传、严格流式写入的后台下载队列管理器（兼容旧版 .downloads/queue.json）
class BiliDownloadManager : public QObject {
  Q_OBJECT

public:
  using CommandCallback = std::function<void(bool, const QString &)>;

  explicit BiliDownloadManager(BiliAuthStore *auth, BiliMediaMerger *merger,
                               QObject *parent = nullptr);
  ~BiliDownloadManager() override;

  void start();
  void requestStop();
  // 最终卸载时等待协作退出；常规取消操作只提交取消请求。
  void stop();

  static QString makeTaskId(const QString &bvid, qint64 cid, int quality);
  static QString publishedSuffixKey(const QString &taskId, int quality);

  QJsonObject snapshot() const;
  // Commands and disk work run in order on the download thread; completion returns to this object's thread.
  void enqueue(const QJsonObject &taskObj, CommandCallback onFinished = {});
  void control(const QString &action, const QString &id, CommandCallback onFinished = {});
  void syncPublished();

signals:
  void snapshotChanged(const QJsonObject &snapshot);

private:
  class Worker;
  friend class Worker;

  void queueCommand(std::function<bool(QString *)> command, CommandCallback onFinished);
  bool enqueueOnWorker(const QJsonObject &taskObj, QString *errorOut);
  bool controlOnWorker(const QString &action, const QString &id, QString *errorOut);
  bool loadDisk();
  bool saveDisk();
  bool taskPaused(const DownloadTask &t) const;
  void setWaitingState(DownloadTask &t) const;
  void resetPauseAfterRemoval();
  bool hasPublishedDownload(const DownloadTask &t, QString *errorOut) const;
  bool removePublishedFiles(const DownloadTask &t, QString *errorOut) const;
  bool refreshPublishedKeysOnWorker();
  void markPublishedKeyOnWorker(const DownloadTask &t);
  QString taskDir(const QString &id) const;
  static bool validTaskId(const QString &id);

  void emitSnapshotThrottled(bool force = false);
  void updateTaskProgress(const QString &id, const QString &state, const QString &status,
                          double progress, qint64 received, qint64 total, qint64 speed);
  void wakeWorker();
  void cancelActiveTask(const QString &id, quint64 generation);

  BiliAuthStore *m_auth = nullptr;
  BiliMediaMerger *m_merger = nullptr;
  QString m_rootDir;
  QString m_outputDir;

  // Only the cached snapshot is shared with the GUI. Queue state and disk I/O belong to Worker.
  mutable QMutex m_snapshotMutex;
  QJsonObject m_snapshot;
  bool m_snapshotDeliveryQueued = false;
  bool m_diskPaused = false;
  QVector<DownloadTask> m_tasks;
  QSet<QString> m_publishedKeys;
  qint64 m_lastPublishedScanMs = 0;
  QString m_storageError;
  QString m_activeId;
  quint64 m_activeGeneration = 0;
  qint64 m_lastEmitMs = 0;

  std::atomic<bool> m_stopRequested{false};
  std::atomic<bool> m_activeCanceled{false};
  QThread *m_workerThread = nullptr;
  QPointer<Worker> m_worker;
};

} // namespace BiliBackend
