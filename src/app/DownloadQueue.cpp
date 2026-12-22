#include "app/DownloadQueue.h"
#include "app/BackendCore.h"
#include "media/DownloadManager.h"

#include <QJsonArray>
#include <QPointer>
#include <QQmlEngine>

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
