#include "media/DownloadManager.h"
#include "media/DownloadWorker.h"
#include "media/DownloadTypes.h"
#include "core/FileUtils.h"
#include "core/StoragePaths.h"

#include <QDateTime>
#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QMutexLocker>
#include <QThread>
#include <algorithm>

namespace BiliBackend {

// ==================== BiliDownloadManager 主控制逻辑 ====================

BiliDownloadManager::BiliDownloadManager(BiliAuthStore *auth, BiliMediaMerger *merger,
                                         QObject *parent)
    : QObject(parent),
      m_auth(auth),
      m_merger(merger),
      m_rootDir(downloadsRootDir()),
      m_outputDir(mediaOutputDir()),
      m_snapshot{{QStringLiteral("paused"), false},
                 {QStringLiteral("tasks"), QJsonArray()},
                 {QStringLiteral("completed_count"), 0},
                 {QStringLiteral("published"), QJsonArray()}} {}

BiliDownloadManager::~BiliDownloadManager() {
  stop();
}

void BiliDownloadManager::start() {
  Q_ASSERT(QThread::currentThread() == thread());
  if (m_workerThread) return;

  m_stopRequested.store(false);
  m_workerThread = new QThread(this);
  m_worker = new Worker(this);
  m_worker->moveToThread(m_workerThread);
  connect(m_workerThread, &QThread::started, m_worker, &Worker::initOnThread);
  connect(m_workerThread, &QThread::finished, m_worker, &QObject::deleteLater);
  m_workerThread->start();

  wakeWorker();
}

void BiliDownloadManager::requestStop() {
  if (!m_workerThread || m_stopRequested.exchange(true)) return;
  m_activeCanceled.store(true);
  if (m_worker) {
    Worker *w = m_worker;
    QMetaObject::invokeMethod(w, [w]() { w->abortActiveReplies(); }, Qt::QueuedConnection);
  }
  m_workerThread->quit();
}

void BiliDownloadManager::stop() {
  if (!m_workerThread) return;
  requestStop();
  m_workerThread->wait();
  delete m_workerThread;
  m_workerThread = nullptr;
  m_worker = nullptr;
}

QString BiliDownloadManager::makeTaskId(const QString &bvid, qint64 cid, int quality) {
  const QByteArray keyBytes =
      QStringLiteral("%1:%2:%3").arg(bvid).arg(cid).arg(quality).toUtf8();
  return QString::fromLatin1(
      QCryptographicHash::hash(keyBytes, QCryptographicHash::Sha256).left(16).toHex());
}

QString BiliDownloadManager::publishedSuffixKey(const QString &taskId, int quality) {
  const QString ext = (quality == 0) ? QStringLiteral(".m4a") : QStringLiteral(".mp4");
  return taskId.left(12).toLower() + ext;
}

bool BiliDownloadManager::validTaskId(const QString &id) {
  if (id.size() != 32) return false;
  for (const QChar &ch : id) {
    const ushort c = ch.unicode();
    const bool hex = (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F');
    if (!hex) return false;
  }
  return true;
}

QString BiliDownloadManager::taskDir(const QString &id) const {
  return QDir(m_rootDir).filePath(id);
}

bool BiliDownloadManager::loadDisk() {
  Q_ASSERT(QThread::currentThread() == m_workerThread);
  m_storageError.clear();
  m_tasks.clear();
  m_diskPaused = false;

  if (!QDir().mkpath(m_rootDir)) {
    m_storageError = QStringLiteral("无法创建下载缓存目录");
    return false;
  }

  const QString queuePath = QDir(m_rootDir).filePath(QStringLiteral("queue.json"));
  if (QFileInfo::exists(queuePath)) {
    QFile f(queuePath);
    if (!f.open(QIODevice::ReadOnly)) {
      m_storageError = QStringLiteral("无法读取缓存索引: ") + f.errorString();
      return false;
    }
    QJsonParseError pe;
    const QJsonDocument doc = QJsonDocument::fromJson(f.readAll(), &pe);
    if (pe.error != QJsonParseError::NoError || !doc.isObject()) {
      m_storageError = QStringLiteral("缓存索引损坏: ") + pe.errorString();
      return false;
    }
    const QJsonObject root = doc.object();
    m_diskPaused = root.value(QStringLiteral("paused")).toBool(false);

    QSet<QString> keep;
    bool removed = false;
    const QJsonArray arr = root.value(QStringLiteral("tasks")).toArray();
    for (const QJsonValue &v : arr) {
      if (!v.isObject()) continue;
      DownloadTask t;
      DownloadTask::fromJson(v.toObject(), &t);
      if (!validTaskId(t.id) || keep.contains(t.id)) continue;
      keep.insert(t.id);
      if (t.state == QLatin1String("deleting")) {
        if (t.deleteOutput) {
          removePublishedFiles(t, nullptr);
        }
        QDir(taskDir(t.id)).removeRecursively();
        removed = removed || t.output.isEmpty();
        continue;
      }
      if (t.state != QLatin1String("complete") && t.state != QLatin1String("error")) {
        setWaitingState(t);
      }
      if (t.state == QLatin1String("complete")) {
        const QFileInfo fi(t.output);
        if (fi.exists() && fi.isFile()) {
          t.received = fi.size();
          t.total = fi.size();
        }
        QDir(taskDir(t.id)).removeRecursively();
      }
      m_tasks.append(t);
    }
    if (removed) {
      resetPauseAfterRemoval();
    }

    // 清理无记录的孤立任务目录
    const QFileInfoList entries = QDir(m_rootDir).entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot);
    for (const QFileInfo &e : entries) {
      if (validTaskId(e.fileName()) && !keep.contains(e.fileName())) {
        QDir(e.absoluteFilePath()).removeRecursively();
      }
    }
  }
  refreshPublishedKeysOnWorker();
  return saveDisk();
}

bool BiliDownloadManager::saveDisk() {
  Q_ASSERT(QThread::currentThread() == m_workerThread);
  QJsonArray arr;
  for (const auto &t : m_tasks) {
    arr.append(t.toJson());
  }
  QJsonObject root;
  root.insert(QStringLiteral("paused"), m_diskPaused);
  root.insert(QStringLiteral("tasks"), arr);

  QString err;
  if (!atomicWriteJson(QDir(m_rootDir).filePath(QStringLiteral("queue.json")), root, &err)) {
    m_storageError = err;
    return false;
  }
  return true;
}

bool BiliDownloadManager::taskPaused(const DownloadTask &t) const {
  return t.paused || (m_diskPaused && !t.runWhilePaused);
}

void BiliDownloadManager::setWaitingState(DownloadTask &t) const {
  t.speed = 0;
  if (taskPaused(t)) {
    t.state = QStringLiteral("paused");
    t.status = QStringLiteral("已暂停 · 点击继续");
  } else {
    t.state = QStringLiteral("queued");
    t.status = QStringLiteral("等待下载 · 点击暂停");
  }
}

void BiliDownloadManager::resetPauseAfterRemoval() {
  for (const auto &t : m_tasks) {
    if (t.state != QLatin1String("complete")) {
      return;
    }
  }
  m_diskPaused = false;
}

bool BiliDownloadManager::hasPublishedDownload(const DownloadTask &t, QString *errorOut) const {
  const QDir outDir(m_outputDir);
  if (!outDir.exists()) return false;
  const QString ext = (t.quality == 0) ? QStringLiteral(".m4a") : QStringLiteral(".mp4");
  const QString suffix = QLatin1Char('_') + t.id.left(12) + ext;
  const QFileInfoList entries = outDir.entryInfoList(QDir::Files);
  for (const QFileInfo &fi : entries) {
    if (fi.fileName().endsWith(suffix) && fi.size() > 0) {
      return true;
    }
  }
  Q_UNUSED(errorOut);
  return false;
}

bool BiliDownloadManager::removePublishedFiles(const DownloadTask &t, QString *errorOut) const {
  const QDir outDir(m_outputDir);
  const QString outDirAbs = QDir::cleanPath(QFileInfo(m_outputDir).absoluteFilePath());
  const QString outDirCanon = outDir.canonicalPath();

  auto removeSafeFile = [&](const QString &path) -> bool {
    if (path.isEmpty()) return true;
    const QFileInfo fi(path);
    const QString parentAbs = QDir::cleanPath(fi.absolutePath());
    const bool sameDir =
        (parentAbs == outDirAbs) ||
        (!outDirCanon.isEmpty() && QFileInfo(fi.absolutePath()).canonicalFilePath() == outDirCanon);
    if (!sameDir) return true;
    if ((fi.exists() || fi.isSymLink()) && !QFile::remove(fi.absoluteFilePath())) {
      if (errorOut) *errorOut = QStringLiteral("删除源文件失败");
      return false;
    }
    return true;
  };

  auto removeWithCompanionSubtitle = [&](const QString &mediaPath) -> bool {
    if (!removeSafeFile(mediaPath)) return false;
    const QFileInfo fi(mediaPath);
    const QString subPath =
        fi.absolutePath() + QLatin1Char('/') + fi.completeBaseName() + QStringLiteral(".ass");
    return removeSafeFile(subPath);
  };

  if (!t.output.isEmpty()) {
    return removeWithCompanionSubtitle(t.output);
  }

  if (!outDir.exists() || !validTaskId(t.id)) return true;
  const QString ext = (t.quality == 0) ? QStringLiteral(".m4a") : QStringLiteral(".mp4");
  const QString suffix = QLatin1Char('_') + t.id.left(12) + ext;
  const QFileInfoList entries = outDir.entryInfoList(QDir::Files);
  for (const QFileInfo &fi : entries) {
    if (fi.fileName().endsWith(suffix)) {
      if (!removeWithCompanionSubtitle(fi.absoluteFilePath())) return false;
    }
  }
  return true;
}

bool BiliDownloadManager::refreshPublishedKeysOnWorker() {
  Q_ASSERT(QThread::currentThread() == m_workerThread);
  QSet<QString> scanned;
  const QDir outDir(m_outputDir);
  if (outDir.exists()) {
    const QFileInfoList entries = outDir.entryInfoList(QDir::Files);
    for (const QFileInfo &fi : entries) {
      if (fi.size() <= 0) continue;
      const QString name = fi.fileName();
      QString ext;
      if (name.endsWith(QLatin1String(".mp4"), Qt::CaseInsensitive)) {
        ext = QStringLiteral(".mp4");
      } else if (name.endsWith(QLatin1String(".m4a"), Qt::CaseInsensitive)) {
        ext = QStringLiteral(".m4a");
      } else {
        continue;
      }
      // 匹配 "_<12位hex>.mp4/.m4a"
      if (name.size() < 17) continue;
      const int idStart = name.size() - 4 - 12;
      if (name.at(idStart - 1) != QLatin1Char('_')) continue;
      bool hexOk = true;
      for (int i = 0; i < 12; ++i) {
        const ushort c = name.at(idStart + i).unicode();
        const bool isHex =
            (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F');
        if (!isHex) {
          hexOk = false;
          break;
        }
      }
      if (!hexOk) continue;
      scanned.insert(name.mid(idStart, 12).toLower() + ext);
    }
  }
  m_lastPublishedScanMs = QDateTime::currentMSecsSinceEpoch();
  if (scanned == m_publishedKeys) return false;
  m_publishedKeys = std::move(scanned);
  return true;
}

void BiliDownloadManager::markPublishedKeyOnWorker(const DownloadTask &t) {
  Q_ASSERT(QThread::currentThread() == m_workerThread);
  if (!validTaskId(t.id)) return;
  m_publishedKeys.insert(publishedSuffixKey(t.id, t.quality));
}

QJsonObject BiliDownloadManager::snapshot() const {
  QMutexLocker locker(&m_snapshotMutex);
  return m_snapshot;
}

void BiliDownloadManager::queueCommand(std::function<bool(QString *)> command,
                                      CommandCallback onFinished) {
  Q_ASSERT(QThread::currentThread() == thread());
  if (m_stopRequested.load()) {
    if (onFinished) onFinished(false, QStringLiteral("下载队列已停止"));
    return;
  }
  if (!m_workerThread || !m_worker) {
    if (onFinished) onFinished(false, QStringLiteral("下载队列未就绪"));
    return;
  }
  Worker *worker = m_worker;
  QMetaObject::invokeMethod(
      worker, [this, command = std::move(command), onFinished = std::move(onFinished)]() {
        QString error;
        const bool ok = !m_stopRequested.load() && command(&error);
        if (!ok && error.isEmpty()) error = QStringLiteral("下载队列已停止");
        emitSnapshotThrottled(true);
        QMetaObject::invokeMethod(
            this, [onFinished, ok, error]() {
              if (onFinished) onFinished(ok, error);
            }, Qt::QueuedConnection);
      }, Qt::QueuedConnection);
}

void BiliDownloadManager::enqueue(const QJsonObject &taskObj, CommandCallback onFinished) {
  queueCommand([this, taskObj](QString *error) { return enqueueOnWorker(taskObj, error); },
               std::move(onFinished));
}

void BiliDownloadManager::control(const QString &action, const QString &id,
                                 CommandCallback onFinished) {
  queueCommand([this, action, id](QString *error) { return controlOnWorker(action, id, error); },
               std::move(onFinished));
}

void BiliDownloadManager::syncPublished() {
  Q_ASSERT(QThread::currentThread() == thread());
  if (m_stopRequested.load() || !m_workerThread || !m_worker) return;
  Worker *worker = m_worker;
  QMetaObject::invokeMethod(
      worker,
      [this]() {
        if (m_stopRequested.load()) return;
        const qint64 now = QDateTime::currentMSecsSinceEpoch();
        if (m_lastPublishedScanMs > 0 && (now - m_lastPublishedScanMs) < 1500) return;
        if (refreshPublishedKeysOnWorker()) {
          emitSnapshotThrottled(true);
        }
      },
      Qt::QueuedConnection);
}

bool BiliDownloadManager::enqueueOnWorker(const QJsonObject &taskObj, QString *errorOut) {
  Q_ASSERT(QThread::currentThread() == m_workerThread);
  DownloadTask t;
  DownloadTask::fromJson(taskObj, &t);

  if (t.aid <= 0 || t.cid <= 0 || t.bvid.isEmpty() || t.title.size() > 2000 ||
      t.cover.size() > 4096) {
    if (errorOut) *errorOut = QStringLiteral("视频信息不完整");
    return false;
  }
  switch (t.quality) {
  case 0:
  case 16:
  case 32:
  case 64:
  case 80:
  case 112:
  case 116:
  case 120:
  case 125:
    break;
  default:
    if (errorOut) *errorOut = QStringLiteral("不支持的清晰度");
    return false;
  }

  if (!t.subtitle.isEmpty()) {
    QUrl u(t.subtitle);
    if (!u.isValid() || u.path() != QLatin1String("/video/subtitle/ass/file")) {
      if (errorOut) *errorOut = QStringLiteral("字幕参数无效");
      return false;
    }
    u.setScheme(QString());
    u.setHost(QString());
    u.setPort(-1);
    t.subtitle = u.toString();
  }

  t.id = makeTaskId(t.bvid, t.cid, t.quality);
  t.state = QStringLiteral("queued");
  t.status = QStringLiteral("等待下载");
  t.progress = 0.0;
  t.output.clear();
  t.speed = 0;
  t.received = 0;
  t.total = 0;
  t.paused = false;
  t.runWhilePaused = false;
  t.kind = t.quality == 0 ? QStringLiteral("音频")
                          : (t.preferMp4 ? QStringLiteral("MP4") : QStringLiteral("DASH"));
  t.actualQuality = t.quality;

  {
    if (!m_storageError.isEmpty()) {
      if (errorOut) *errorOut = m_storageError;
      return false;
    }
    for (const auto &old : m_tasks) {
      if (old.id == t.id) {
        if (errorOut) *errorOut = QStringLiteral("该视频已在缓存列表中");
        return false;
      }
    }
    if (hasPublishedDownload(t, errorOut)) {
      markPublishedKeyOnWorker(t);
      if (errorOut) *errorOut = QStringLiteral("该视频已下载，文件在 bili 文件夹中");
      return false;
    }
    setWaitingState(t);
    m_tasks.append(t);
    if (!saveDisk()) {
      m_tasks.removeLast();
      if (errorOut) *errorOut = m_storageError;
      return false;
    }
  }

  wakeWorker();
  return true;
}

bool BiliDownloadManager::controlOnWorker(const QString &action, const QString &id,
                                         QString *errorOut) {
  Q_ASSERT(QThread::currentThread() == m_workerThread);
  bool needCancel = false;
  bool needWake = false;

  {
    if (!m_storageError.isEmpty()) {
      if (errorOut) *errorOut = m_storageError;
      return false;
    }

    if (action == QLatin1String("clear_completed")) {
      QVector<DownloadTask> keep;
      keep.reserve(m_tasks.size());
      for (const auto &t : m_tasks) {
        if (t.state != QLatin1String("complete")) {
          keep.append(t);
          continue;
        }
        QDir dir(taskDir(t.id));
        if (dir.exists() && !dir.removeRecursively()) {
          if (errorOut) *errorOut = QStringLiteral("清理缓存失败");
          return false;
        }
      }
      if (keep.size() != m_tasks.size()) {
        const auto prev = m_tasks;
        m_tasks = keep;
        if (!saveDisk()) {
          m_tasks = prev;
          if (errorOut) *errorOut = m_storageError;
          return false;
        }
      }
    } else if (action == QLatin1String("pause") || action == QLatin1String("start")) {
      const bool oldPaused = m_diskPaused;
      const auto prev = m_tasks;
      m_diskPaused = (action == QLatin1String("pause"));
      for (auto &t : m_tasks) {
        if (t.state == QLatin1String("complete") || t.state == QLatin1String("deleting")) {
          continue;
        }
        t.paused = m_diskPaused;
        t.runWhilePaused = false;
        if (m_activeId != t.id || m_diskPaused || t.state == QLatin1String("paused")) {
          setWaitingState(t);
        }
      }
      if (!saveDisk()) {
        m_diskPaused = oldPaused;
        m_tasks = prev;
        if (errorOut) *errorOut = m_storageError;
        return false;
      }
      if (m_diskPaused && !m_activeId.isEmpty()) {
        needCancel = true;
      } else {
        needWake = true;
      }
    } else if (action == QLatin1String("pause_task") || action == QLatin1String("resume_task")) {
      DownloadTask *target = nullptr;
      for (auto &t : m_tasks) {
        if (t.id == id) {
          target = &t;
          break;
        }
      }
      if (!target) {
        if (errorOut) *errorOut = QStringLiteral("缓存任务已移除");
        return false;
      }
      if (target->state == QLatin1String("complete") ||
          target->state == QLatin1String("deleting")) {
        return true;
      }
      const bool pause = (action == QLatin1String("pause_task"));
      if (!pause && !taskPaused(*target) && target->state != QLatin1String("error")) {
        return true;
      }
      const DownloadTask prev = *target;
      target->paused = pause;
      target->runWhilePaused = !pause && m_diskPaused;
      setWaitingState(*target);
      if (!saveDisk()) {
        *target = prev;
        if (errorOut) *errorOut = m_storageError;
        return false;
      }
      if (pause && m_activeId == id) {
        needCancel = true;
      } else if (!pause) {
        needWake = true;
      }
    } else if (action == QLatin1String("remove") || action == QLatin1String("remove_with_files")) {
      const bool withFiles = (action == QLatin1String("remove_with_files"));
      for (int i = 0; i < m_tasks.size(); ++i) {
        if (m_tasks[i].id != id) continue;
        const QString oldState = m_tasks[i].state;
        const bool oldDeleteOutput = m_tasks[i].deleteOutput;
        m_tasks[i].state = QStringLiteral("deleting");
        m_tasks[i].deleteOutput = withFiles;
        if (!saveDisk()) {
          m_tasks[i].state = oldState;
          m_tasks[i].deleteOutput = oldDeleteOutput;
          if (errorOut) *errorOut = m_storageError;
          return false;
        }
        if (m_activeId == id) {
          needCancel = true;
          break;
        }
        if (withFiles && !removePublishedFiles(m_tasks[i], errorOut)) {
          m_tasks[i].state = oldState;
          m_tasks[i].deleteOutput = oldDeleteOutput;
          saveDisk();
          return false;
        }
        if (withFiles) {
          refreshPublishedKeysOnWorker();
        }
        QDir dir(taskDir(id));
        if (dir.exists() && !dir.removeRecursively()) {
          if (errorOut) *errorOut = QStringLiteral("删除缓存目录失败");
          return false;
        }
        m_tasks.removeAt(i);
        if (oldState != QLatin1String("complete")) {
          resetPauseAfterRemoval();
        }
        if (!saveDisk()) {
          if (errorOut) *errorOut = m_storageError;
          return false;
        }
        break;
      }
    } else {
      if (errorOut) *errorOut = QStringLiteral("未知队列操作");
      return false;
    }
  }

  if (needCancel) {
    cancelActiveTask(m_activeId, m_activeGeneration);
  }
  if (needWake) {
    wakeWorker();
  }
  return true;
}

void BiliDownloadManager::updateTaskProgress(const QString &id, const QString &state,
                                             const QString &status, double progress,
                                             qint64 received, qint64 total, qint64 speed) {
  bool stateChanged = false;
  {
    for (auto &t : m_tasks) {
      if (t.id == id && t.state != QLatin1String("deleting") && !taskPaused(t)) {
        stateChanged = (t.state != state || t.status != status);
        t.state = state;
        t.status = status;
        t.progress = progress;
        t.received = received;
        t.total = total;
        t.speed = speed;
        break;
      }
    }
  }
  emitSnapshotThrottled(stateChanged);
}

void BiliDownloadManager::emitSnapshotThrottled(bool force) {
  const qint64 now = QDateTime::currentMSecsSinceEpoch();
  if (!force && (now - m_lastEmitMs) < 250) return;
  m_lastEmitMs = now;

  QJsonObject snap;
  snap.insert(QStringLiteral("paused"), !m_storageError.isEmpty() || m_diskPaused);
  if (!m_storageError.isEmpty()) snap.insert(QStringLiteral("error"), m_storageError);
  QJsonArray tasks;
  int completed = 0;
  for (const auto &task : m_tasks) {
    tasks.append(task.toJson());
    if (task.state == QLatin1String("complete")) ++completed;
  }
  snap.insert(QStringLiteral("tasks"), tasks);
  snap.insert(QStringLiteral("completed_count"), completed);
  QStringList sortedPublished(m_publishedKeys.begin(), m_publishedKeys.end());
  std::sort(sortedPublished.begin(), sortedPublished.end());
  QJsonArray publishedArr;
  for (const QString &key : sortedPublished) {
    publishedArr.append(key);
  }
  snap.insert(QStringLiteral("published"), publishedArr);
  {
    QMutexLocker locker(&m_snapshotMutex);
    m_snapshot = snap;
    if (m_snapshotDeliveryQueued) return;
    m_snapshotDeliveryQueued = true;
  }
  QMetaObject::invokeMethod(
      this, [this]() {
        QJsonObject latest;
        {
          QMutexLocker locker(&m_snapshotMutex);
          latest = m_snapshot;
          m_snapshotDeliveryQueued = false;
        }
        emit snapshotChanged(latest);
      }, Qt::QueuedConnection);
}

void BiliDownloadManager::wakeWorker() {
  if (!m_stopRequested.load() && m_worker) {
    Worker *w = m_worker;
    QMetaObject::invokeMethod(w, [w]() { w->processNext(); }, Qt::QueuedConnection);
  }
}

void BiliDownloadManager::cancelActiveTask(const QString &id, quint64 generation) {
  if (id.isEmpty() || m_activeId != id || m_activeGeneration != generation) return;
  m_activeCanceled.store(true);
  if (!m_stopRequested.load() && m_worker) {
    Worker *w = m_worker;
    QMetaObject::invokeMethod(w, [w, id, generation]() { w->abortActiveReplies(id, generation); },
                              Qt::QueuedConnection);
  }
}

} // namespace BiliBackend
