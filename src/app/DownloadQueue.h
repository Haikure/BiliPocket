#pragma once

#include <QAbstractListModel>
#include <QJsonObject>
#include <QSet>
#include <QVariantMap>
#include <QVector>

// UI adapter only. The in-process BiliDownloadManager and its durable queue survive every QML page.
class BiliDownloadQueue : public QAbstractListModel {
  Q_OBJECT
  Q_PROPERTY(bool paused READ paused NOTIFY queueChanged)
  Q_PROPERTY(int count READ count NOTIFY queueChanged)
  Q_PROPERTY(int completedCount READ completedCount NOTIFY queueChanged)
  Q_PROPERTY(QString error READ error NOTIFY queueChanged)
  Q_PROPERTY(int revision READ revision NOTIFY snapshotUpdated)
public:
  static BiliDownloadQueue *instance();
  static void destroyInstance();
  int rowCount(const QModelIndex &parent = QModelIndex()) const override;
  QVariant data(const QModelIndex &index, int role) const override;
  QHash<int, QByteArray> roleNames() const override;
  bool paused() const { return m_paused; }
  int count() const { return m_count; }
  int completedCount() const;
  QString error() const { return m_error; }
  int revision() const { return m_revision; }
  void enqueue(const QJsonObject &task);
  Q_INVOKABLE void pauseAll();
  Q_INVOKABLE void startAll();
  Q_INVOKABLE void clearCompleted();
  Q_INVOKABLE void pauseTask(const QString &id);
  Q_INVOKABLE void resumeTask(const QString &id);
  Q_INVOKABLE void remove(const QString &id);
  Q_INVOKABLE void removeWithFiles(const QString &id);
  Q_INVOKABLE void refresh();
  Q_INVOKABLE void syncPublished();
  Q_INVOKABLE QVariantMap taskStatusForVideo(const QString &bvid, qint64 cid, int quality) const;
  Q_INVOKABLE void setViewVisible(QObject *view, bool visible);
signals:
  void queueChanged();
  void snapshotUpdated();
  void message(const QString &text);
private:
  explicit BiliDownloadQueue(QObject *parent = nullptr);
  void command(const QString &action, const QString &id = QString());
  void applySnapshot(const QJsonObject &data);
  static BiliDownloadQueue *s_instance;
  QVector<QJsonObject> m_tasks;
  QVector<QJsonObject> m_allTasks;
  QSet<QString> m_publishedKeys;
  QSet<QObject *> m_knownViews;
  QSet<QObject *> m_visibleViews;
  bool m_paused = false;
  int m_count = 0;
  int m_completedCount = 0;
  int m_revision = 0;
  QString m_error;
};
