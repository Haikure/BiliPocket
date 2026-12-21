#include "models/VideoPartListModel.h"
#include "models/VideoListModel.h"

#include <QDateTime>
#include <QJsonArray>
#include <QSet>
#include <cmath>

// ============ VideoPartListModel ============

VideoPartListModel::VideoPartListModel(QObject *parent)
    : QAbstractListModel(parent)
{
}

int VideoPartListModel::rowCount(const QModelIndex &parent) const
{
    Q_UNUSED(parent)
    return m_items.count();
}

QVariant VideoPartListModel::data(const QModelIndex &index, int role) const
{
    if (index.row() < 0 || index.row() >= m_items.count())
        return QVariant();

    const VideoPartItem &item = m_items[index.row()];

    switch (role) {
    case CidRole:      return item.cid;
    case PageRole:     return item.page;
    case PartRole:     return item.part;
    case DurationRole: return item.duration;
    case DurationTextRole: return VideoListModel::formatDuration(item.duration);
    default: return QVariant();
    }
}

QHash<int, QByteArray> VideoPartListModel::roleNames() const
{
    return {
        {CidRole, "cid"},
        {PageRole, "page"},
        {PartRole, "part"},
        {DurationRole, "duration"},
        {DurationTextRole, "durationText"}
    };
}

int VideoPartListModel::count() const { return m_items.count(); }

QVector<VideoPartItem> VideoPartListModel::items() const { return m_items; }

void VideoPartListModel::clear()
{
    if (m_items.isEmpty()) return;
    beginResetModel();
    m_items.clear();
    endResetModel();
    emit countChanged();
}

void VideoPartListModel::setItems(const QVector<VideoPartItem> &items)
{
    beginResetModel();
    m_items = items;
    endResetModel();
    emit countChanged();
}

VideoPartItem VideoPartListModel::parseVideoPartItem(const QJsonObject &obj)
{
    VideoPartItem item;
    item.cid = obj.value("cid").toVariant().toLongLong();
    item.page = obj.value("page").toInt();
    item.part = obj.value("part").toString();
    item.duration = obj.value("duration").toInt();
    return item;
}
