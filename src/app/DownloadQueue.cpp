#include "app/DownloadQueue.h"
#include "app/BackendCore.h"
#include "media/DownloadManager.h"

#include <QJsonArray>
#include <QPointer>
#include <QQmlEngine>

namespace {

double computeVisualProgress(const QString &state, const QString &status,
                             const QString &kind, double rawProgress) {
  const double p = qBound(0.0, rawProgress, 1.0);
  if (state == QLatin1String("complete")) return 1.0;
  if (state == QLatin1String("saving")) return 0.99;
  if (state == QLatin1String("subtitle")) return 0.97;
  if (state == QLatin1String("merging")) return 0.94;
  if (state == QLatin1String("downloading")) {
    if (kind == QLatin1String("DASH")) {
      if (status.contains(QStringLiteral("2/2"))) {
        return 0.82 + p * 0.10;
      }
      return 0.06 + p * 0.76;
    }
    return 0.06 + p * 0.90;
  }
  if (state == QLatin1String("resolving")) return qMax(0.08, p * 0.85);
  if (state == QLatin1String("queued")) return p > 0.0 ? qMax(0.08, p * 0.85) : 0.06;
  if (state == QLatin1String("paused")) return p > 0.0 ? qMax(0.08, p * 0.85) : 0.08;
  if (state == QLatin1String("error")) return p;
  return 0.0;
}

int statePriority(const QString &state) {
  if (state == QLatin1String("downloading") || state == QLatin1String("merging") ||
      state == QLatin1String("subtitle") || state == QLatin1String("saving") ||
      state == QLatin1String("resolving")) {
    return 5;
  }
  if (state == QLatin1String("queued")) return 4;
  if (state == QLatin1String("error")) return 3;
  if (state == QLatin1String("paused")) return 2;
  if (state == QLatin1String("complete")) return 1;
  return 0;
}

QVariantMap makeStatusMap(const QString &state, const QString &taskId, bool inQueue,
                          bool exactMatch, int quality, double rawProgress,
                          const QString &status, const QString &kind) {
  QVariantMap m;
  m.insert(QStringLiteral("state"), state);
  m.insert(QStringLiteral("taskId"), taskId);
  m.insert(QStringLiteral("inQueue"), inQueue);
  m.insert(QStringLiteral("exactMatch"), exactMatch);
  m.insert(QStringLiteral("quality"), quality);
  m.insert(QStringLiteral("progress"), qBound(0.0, rawProgress, 1.0));
  m.insert(QStringLiteral("visualProgress"),
           computeVisualProgress(state, status, kind, rawProgress));
  m.insert(QStringLiteral("status"), status);
  m.insert(QStringLiteral("kind"), kind);
  return m;
}

} // namespace

BiliDownloadQueue *BiliDownloadQueue::s_instance = nullptr;

BiliDownloadQueue *BiliDownloadQueue::instance() {
  if (!s_instance) {
    s_instance = new BiliDownloadQueue();
    QQmlEngine::setObjectOwnership(s_instance, QQmlEngine::CppOwnership);
  }
  return s_instance;
}

void BiliDownloadQueue::destroyInstance() {
  delete s_instance;
  s_instance = nullptr;
}

BiliDownloadQueue::BiliDownloadQueue(QObject *parent) : QAbstractListModel(parent) {
  auto *manager = BiliBackend::BiliBackendCore::instance()->downloads();
  if (manager) {
    connect(manager, &BiliBackend::BiliDownloadManager::snapshotChanged, this,
            &BiliDownloadQueue::applySnapshot);
    applySnapshot(manager->snapshot());
  }
}

int BiliDownloadQueue::rowCount(const QModelIndex &parent) const {
  return parent.isValid() ? 0 : m_tasks.size();
}

int BiliDownloadQueue::completedCount() const {
  return m_completedCount;
}

QVariant BiliDownloadQueue::data(const QModelIndex &index, int role) const {
  if (!index.isValid() || index.row() < 0 || index.row() >= m_tasks.size() ||
      role != Qt::UserRole + 1) {
    return {};
  }
  return m_tasks.at(index.row()).toVariantMap();
}

QHash<int, QByteArray> BiliDownloadQueue::roleNames() const {
  return {{Qt::UserRole + 1, "task"}};
}

void BiliDownloadQueue::enqueue(const QJsonObject &task) {
  auto *manager = BiliBackend::BiliBackendCore::instance()->downloads();
  if (!manager) {
    emit message(QStringLiteral("下载队列未就绪"));
    return;
  }
  QPointer<BiliDownloadQueue> self(this);
  manager->enqueue(task, [self](bool ok, const QString &error) {
    if (!self) return;
    emit self->message(ok ? QStringLiteral("已加入下载队列")
                          : error.isEmpty() ? QStringLiteral("加入下载队列失败") : error);
  });
}

void BiliDownloadQueue::pauseAll() { command(QStringLiteral("pause")); }
void BiliDownloadQueue::startAll() { command(QStringLiteral("start")); }
void BiliDownloadQueue::clearCompleted() { command(QStringLiteral("clear_completed")); }
void BiliDownloadQueue::pauseTask(const QString &id) { command(QStringLiteral("pause_task"), id); }
void BiliDownloadQueue::resumeTask(const QString &id) { command(QStringLiteral("resume_task"), id); }
void BiliDownloadQueue::remove(const QString &id) { command(QStringLiteral("remove"), id); }

void BiliDownloadQueue::removeWithFiles(const QString &id) {
  auto *manager = BiliBackend::BiliBackendCore::instance()->downloads();
  if (!manager) {
    emit message(QStringLiteral("下载队列未就绪"));
    return;
  }
  QPointer<BiliDownloadQueue> self(this);
  manager->control(QStringLiteral("remove_with_files"), id, [self](bool ok, const QString &error) {
    if (!self) return;
    if (ok) emit self->message(QStringLiteral("已删除任务及源文件"));
    else if (!error.isEmpty()) emit self->message(error);
  });
}

void BiliDownloadQueue::command(const QString &action, const QString &id) {
  auto *manager = BiliBackend::BiliBackendCore::instance()->downloads();
  if (!manager) {
    emit message(QStringLiteral("下载队列未就绪"));
    return;
  }
  QPointer<BiliDownloadQueue> self(this);
  manager->control(action, id, [self](bool ok, const QString &error) {
    if (self && !ok && !error.isEmpty()) emit self->message(error);
  });
}

void BiliDownloadQueue::refresh() {
  auto *manager = BiliBackend::BiliBackendCore::instance()->downloads();
  if (manager) {
    applySnapshot(manager->snapshot());
  }
}

void BiliDownloadQueue::syncPublished() {
  auto *manager = BiliBackend::BiliBackendCore::instance()->downloads();
  if (manager) {
    manager->syncPublished();
  }
}

QVariantMap BiliDownloadQueue::taskStatusForVideo(const QString &bvid, qint64 cid,
                                                  int quality) const {
  if (bvid.isEmpty() || cid <= 0) {
    return makeStatusMap(QStringLiteral("none"), QString(), false, false, quality, 0.0,
                         QString(), QString());
  }

  auto normalizeState = [this](const QJsonObject &obj) -> QString {
    const QString raw = obj.value(QStringLiteral("state")).toString();
    if (raw == QLatin1String("complete") || raw == QLatin1String("error") ||
        raw == QLatin1String("deleting")) {
      return raw;
    }
    const bool paused = obj.value(QStringLiteral("paused")).toBool(false) ||
                        (m_paused && !obj.value(QStringLiteral("runWhilePaused")).toBool(false));
    if (paused) return QStringLiteral("paused");
    return raw;
  };

  auto fromTaskObject = [&](const QJsonObject &obj, bool exact) -> QVariantMap {
    const QString st = normalizeState(obj);
    const QString id = obj.value(QStringLiteral("id")).toString();
    const int q = obj.value(QStringLiteral("quality")).toInt(quality);
    const double rawProg = obj.value(QStringLiteral("progress")).toDouble(0.0);
    const QString statusText = obj.value(QStringLiteral("status")).toString();
    const QString kind = obj.value(QStringLiteral("kind")).toString();
    return makeStatusMap(st, id, true, exact, q, rawProg, statusText, kind);
  };

  // 1. 精确匹配队列中的 (bvid, cid, quality) 任务
  const QString exactId = BiliBackend::BiliDownloadManager::makeTaskId(bvid, cid, quality);
  for (const auto &obj : m_allTasks) {
    if (obj.value(QStringLiteral("id")).toString() != exactId) continue;
    const QString rawState = obj.value(QStringLiteral("state")).toString();
    if (rawState == QLatin1String("deleting")) continue;
    return fromTaskObject(obj, true);
  }

  // 2. 精确匹配磁盘已发布文件（队列记录已被清理/移出时仍可识别）
  if (m_publishedKeys.contains(
          BiliBackend::BiliDownloadManager::publishedSuffixKey(exactId, quality))) {
    return makeStatusMap(QStringLiteral("complete"), exactId, false, true, quality, 1.0,
                         QStringLiteral("已完成"),
                         quality == 0 ? QStringLiteral("音频") : QString());
  }

  // 3. 回退匹配同 (bvid, cid) 的其他清晰度队列任务（按活跃/错误/暂停/完成优先级择优）
  int bestPriority = 0;
  const QJsonObject *bestTask = nullptr;
  for (const auto &obj : m_allTasks) {
    if (obj.value(QStringLiteral("bvid")).toString() != bvid) continue;
    if (obj.value(QStringLiteral("cid")).toVariant().toLongLong() != cid) continue;
    const QString rawState = obj.value(QStringLiteral("state")).toString();
    if (rawState == QLatin1String("deleting")) continue;
    const QString norm = normalizeState(obj);
    const int prio = statePriority(norm);
    // 同优先级下取后者（最新入队）
    if (prio >= bestPriority && prio > 0) {
      bestPriority = prio;
      bestTask = &obj;
    }
  }
  if (bestTask) {
    return fromTaskObject(*bestTask, false);
  }

  // 4. 回退匹配同 (bvid, cid) 其他清晰度的磁盘已发布文件
  static constexpr int kSupportedQualities[] = {16, 32, 64, 80, 112, 116, 120, 125, 0};
  for (int q : kSupportedQualities) {
    if (q == quality) continue;
    const QString candId = BiliBackend::BiliDownloadManager::makeTaskId(bvid, cid, q);
    if (m_publishedKeys.contains(
            BiliBackend::BiliDownloadManager::publishedSuffixKey(candId, q))) {
      return makeStatusMap(QStringLiteral("complete"), candId, false, false, q, 1.0,
                           QStringLiteral("已完成"),
                           q == 0 ? QStringLiteral("音频") : QString());
    }
  }

  return makeStatusMap(QStringLiteral("none"), QString(), false, false, quality, 0.0,
                       QString(), QString());
}

void BiliDownloadQueue::setViewVisible(QObject *view, bool visible) {
  if (!view) return;
  if (!m_knownViews.contains(view)) {
    m_knownViews.insert(view);
    connect(view, &QObject::destroyed, this, [this, view]() {
      m_knownViews.remove(view);
      m_visibleViews.remove(view);
    });
  }
  const bool wasVisible = m_visibleViews.contains(view);
  if (visible) m_visibleViews.insert(view);
  else m_visibleViews.remove(view);
  if (visible && !wasVisible) refresh();
}

void BiliDownloadQueue::applySnapshot(const QJsonObject &data) {
  const auto previousError = m_error;
  const bool previousPaused = m_paused;
  const int previousCount = count();
  const int previousCompleted = completedCount();
  m_error = data.value("error").toString();
  m_paused = data.value("paused").toBool();
  const auto tasks = data.value("tasks").toArray();
  m_count = tasks.size();
  m_completedCount = data.value("completed_count").toInt();

  QVector<QJsonObject> nextAllTasks;
  nextAllTasks.reserve(tasks.size());
  for (const auto &v : tasks) {
    nextAllTasks.append(v.toObject());
  }
  QSet<QString> nextPublished;
  const auto published = data.value("published").toArray();
  for (const auto &v : published) {
    const QString key = v.toString();
    if (!key.isEmpty()) nextPublished.insert(key);
  }
  if (nextAllTasks != m_allTasks || nextPublished != m_publishedKeys ||
      m_paused != previousPaused) {
    m_allTasks = std::move(nextAllTasks);
    m_publishedKeys = std::move(nextPublished);
    ++m_revision;
    emit snapshotUpdated();
  }

  if (m_error != previousError || m_paused != previousPaused ||
      count() != previousCount || completedCount() != previousCompleted) {
    emit queueChanged();
  }
  // Keep summary notifications current without touching retained hidden delegates.
  // Showing any registered view refreshes once from the manager's latest cached snapshot.
  if (m_visibleViews.isEmpty()) return;
  QSet<QString> taskIds;
  for (const auto &task : tasks) taskIds.insert(task.toObject().value("id").toString());
  for (int i = m_tasks.size() - 1; i >= 0; --i) {
    if (!taskIds.contains(m_tasks[i].value("id").toString())) {
      beginRemoveRows({}, i, i);
      m_tasks.removeAt(i);
      endRemoveRows();
    }
  }
  for (int i = 0; i < tasks.size(); ++i) {
    // Display newest first while the worker retains its FIFO download order.
    const auto task = tasks[tasks.size() - 1 - i].toObject();
    if (i >= m_tasks.size() || m_tasks[i].value("id") != task.value("id")) {
      beginInsertRows({}, i, i);
      m_tasks.insert(i, task);
      endInsertRows();
    } else if (m_tasks[i] != task) {
      m_tasks[i] = task;
      emit dataChanged(index(i), index(i), {Qt::UserRole + 1});
    }
  }
}
