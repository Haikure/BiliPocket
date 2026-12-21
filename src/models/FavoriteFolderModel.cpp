#include "models/FavoriteFolderModel.h"

#include <QDateTime>
#include <QJsonArray>
#include <QSet>
#include <cmath>

// ============ FavoriteFolderModel ============

FavoriteFolderModel::FavoriteFolderModel(QObject *parent)
    : QAbstractListModel(parent)
    , m_loading(false)
{
}

int FavoriteFolderModel::rowCount(const QModelIndex &parent) const
{
    Q_UNUSED(parent)
    return m_items.count();
}

QVariant FavoriteFolderModel::data(const QModelIndex &index, int role) const
{
    if (index.row() < 0 || index.row() >= m_items.count())
        return QVariant();

    const FavoriteFolderItem &item = m_items[index.row()];

    switch (role) {
    case IdRole: return item.id;
    case FidRole: return item.fid;
    case TitleRole: return item.title;
    case CoverRole: return item.cover;
    case MediaCountRole: return item.mediaCount;
    case IntroRole: return item.intro;
    case AttrRole: return item.attr;
    default: return QVariant();
    }
}

QHash<int, QByteArray> FavoriteFolderModel::roleNames() const
{
    return {
        {IdRole, "id"},
        {FidRole, "fid"},
        {TitleRole, "title"},
        {CoverRole, "cover"},
        {MediaCountRole, "mediaCount"},
        {IntroRole, "intro"},
        {AttrRole, "attr"}
    };
}

int FavoriteFolderModel::count() const { return m_items.count(); }

bool FavoriteFolderModel::loading() const { return m_loading; }

void FavoriteFolderModel::clear()
{
    beginResetModel();
    m_items.clear();
    endResetModel();
    emit countChanged();
}

void FavoriteFolderModel::setItems(const QVector<FavoriteFolderItem> &items)
{
    beginResetModel();
    m_items = items;
    endResetModel();
    emit countChanged();
}

void FavoriteFolderModel::setLoading(bool loading)
{
    if (m_loading != loading) {
        m_loading = loading;
        emit loadingChanged();
    }
}

void FavoriteFolderModel::updateCover(qint64 id, const QString &cover)
{
    if (cover.isEmpty()) return;
    for (int i = 0; i < m_items.size(); ++i) {
        if (m_items[i].id == id || m_items[i].fid == id) {
            if (m_items[i].cover == cover) return;
            m_items[i].cover = cover;
            QModelIndex idx = index(i, 0);
            emit dataChanged(idx, idx, {CoverRole});
            return;
        }
    }
}

FavoriteFolderItem FavoriteFolderModel::parseFavoriteFolderItem(const QJsonObject &obj)
{
    FavoriteFolderItem item;
    item.id = obj.value("id").toVariant().toLongLong();
    item.fid = obj.value("fid").toVariant().toLongLong();
    if (item.id == 0) item.id = item.fid;
    if (item.fid == 0) item.fid = item.id;
    item.title = obj.value("title").toString();
    item.cover = obj.value("cover").toString();
    item.mediaCount = obj.value("media_count").toInt();
    item.intro = obj.value("intro").toString();
    item.attr = obj.value("attr").toInt();
    return item;
}
