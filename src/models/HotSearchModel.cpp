#include "models/HotSearchModel.h"

#include <QDateTime>
#include <QJsonArray>
#include <QSet>
#include <cmath>

// ============ HotSearchModel ============

HotSearchModel::HotSearchModel(QObject *parent)
    : QAbstractListModel(parent)
    , m_loading(false)
{
}

int HotSearchModel::rowCount(const QModelIndex &parent) const
{
    Q_UNUSED(parent)
    return m_items.count();
}

QVariant HotSearchModel::data(const QModelIndex &index, int role) const
{
    if (index.row() < 0 || index.row() >= m_items.count())
        return QVariant();

    const HotSearchItem &item = m_items[index.row()];

    switch (role) {
    case KeywordRole: return item.keyword;
    case IconRole:    return item.icon;
    case PositionRole: return item.position;
    default: return QVariant();
    }
}

QHash<int, QByteArray> HotSearchModel::roleNames() const
{
    return {
        {KeywordRole, "keyword"},
        {IconRole, "icon"},
        {PositionRole, "position"}
    };
}

int HotSearchModel::count() const { return m_items.count(); }
bool HotSearchModel::loading() const { return m_loading; }

void HotSearchModel::clear()
{
    beginResetModel();
    m_items.clear();
    endResetModel();
    emit countChanged();
}

void HotSearchModel::setItems(const QVector<HotSearchItem> &items)
{
    beginResetModel();
    m_items = items;
    endResetModel();
    emit countChanged();
}

void HotSearchModel::setLoading(bool loading)
{
    if (m_loading != loading) {
        m_loading = loading;
        emit loadingChanged();
    }
}
