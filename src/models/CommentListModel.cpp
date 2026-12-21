#include "models/CommentListModel.h"

#include <QDateTime>
#include <QJsonArray>
#include <QSet>
#include <cmath>

#include "models/CommentParsing.h"

using BiliModelParsing::parseCommentEmotes;

// ============ CommentListModel ============

CommentListModel::CommentListModel(QObject *parent)
    : QAbstractListModel(parent)
    , m_loading(false)
    , m_totalCount(0)
{
}

int CommentListModel::rowCount(const QModelIndex &parent) const
{
    Q_UNUSED(parent)
    return m_items.count();
}

QVariant CommentListModel::data(const QModelIndex &index, int role) const
{
    if (index.row() < 0 || index.row() >= m_items.count())
        return QVariant();

    const CommentItem &item = m_items[index.row()];

    switch (role) {
    case RpidRole:     return item.rpid;
    case UserNameRole: return item.userName;
    case UserMidRole:  return item.mid;
    case AvatarRole:   return item.avatar;
    case LevelRole:    return item.level;
    case ContentRole:  return item.content;
    case EmotesRole:   return item.emotes;
    case PicturesRole: return item.pictures;
    case LikesRole:    return item.likes;
    case RcountRole:   return item.rcount;
    case CtimeRole:    return item.ctime;
    case CtimeTextRole: return formatTime(item.ctime);
    case IsVipRole:    return item.isVip;
    case IsTopRole:    return item.isTop;
    case LikedRole:    return item.liked;
    default: return QVariant();
    }
}

QHash<int, QByteArray> CommentListModel::roleNames() const
{
    return {
        {RpidRole, "rpid"},
        {UserNameRole, "userName"},
        {UserMidRole, "mid"},
        {AvatarRole, "avatar"},
        {LevelRole, "level"},
        {ContentRole, "content"},
        {EmotesRole, "emotes"},
        {PicturesRole, "pictures"},
        {LikesRole, "likes"},
        {RcountRole, "rcount"},
        {CtimeRole, "ctime"},
        {CtimeTextRole, "ctimeText"},
        {IsVipRole, "isVip"},
        {IsTopRole, "isTop"},
        {LikedRole, "liked"}
    };
}

int CommentListModel::count() const { return m_items.count(); }
bool CommentListModel::loading() const { return m_loading; }
int CommentListModel::totalCount() const { return m_totalCount; }
QString CommentListModel::errorMessage() const { return m_errorMessage; }

void CommentListModel::clear()
{
    beginResetModel();
    m_items.clear();
    m_errorMessage.clear();
    endResetModel();
    emit countChanged();
    emit errorMessageChanged();
}

void CommentListModel::appendItems(const QVector<CommentItem> &items)
{
    if (items.isEmpty()) return;

    QSet<qint64> existingRpids;
    existingRpids.reserve(m_items.size() + items.size());
    for (const CommentItem &item : m_items) {
        if (item.rpid > 0) existingRpids.insert(item.rpid);
    }

    QVector<CommentItem> uniqueItems;
    uniqueItems.reserve(items.size());
    for (const CommentItem &item : items) {
        if (item.rpid > 0 && existingRpids.contains(item.rpid)) continue;
        if (item.rpid > 0) existingRpids.insert(item.rpid);
        uniqueItems.append(item);
    }

    if (uniqueItems.isEmpty()) return;

    beginInsertRows(QModelIndex(), m_items.count(),
                    m_items.count() + uniqueItems.count() - 1);
    m_items.append(uniqueItems);
    endInsertRows();
    emit countChanged();
}

void CommentListModel::setLoading(bool loading)
{
    if (m_loading != loading) {
        m_loading = loading;
        emit loadingChanged();
    }
}

void CommentListModel::setTotalCount(int total)
{
    if (m_totalCount != total) {
        m_totalCount = total;
        emit totalCountChanged();
    }
}

void CommentListModel::setErrorMessage(const QString &msg)
{
    if (m_errorMessage != msg) {
        m_errorMessage = msg;
        emit errorMessageChanged();
    }
}

bool CommentListModel::setLikeState(qint64 rpid, bool liked)
{
    for (int row = 0; row < m_items.size(); ++row) {
        CommentItem &item = m_items[row];
        if (item.rpid != rpid) continue;
        if (item.liked == liked) return true;
        item.liked = liked;
        item.likes = qMax<qint64>(0, item.likes + (liked ? 1 : -1));
        const QModelIndex changed = index(row, 0);
        emit dataChanged(changed, changed, {LikesRole, LikedRole});
        return true;
    }
    return false;
}

CommentItem CommentListModel::parseCommentItem(const QJsonObject &obj)
{
    CommentItem item;
    item.rpid = obj.value("rpid").toVariant().toLongLong();
    item.ctime = obj.value("ctime").toVariant().toLongLong();
    item.likes = obj.value("like").toVariant().toLongLong();
    item.liked = obj.value("action").toVariant().toInt() == 1;
    item.rcount = obj.value("rcount").toVariant().toLongLong();

    QJsonObject member = obj.value("member").toObject();
    item.userName = member.value("uname").toString();
    item.mid = member.value("mid").toVariant().toLongLong();
    item.avatar = member.value("avatar").toString();

    QJsonObject levelInfo = member.value("level_info").toObject();
    item.level = levelInfo.value("current_level").toInt();

    QJsonObject vip = member.value("vip").toObject();
    item.isVip = (vip.value("vipStatus").toInt() == 1);

    QJsonObject content = obj.value("content").toObject();
    item.content = content.value("message").toString();
    item.emotes = parseCommentEmotes(content);

    QJsonArray pictures = content.value("pictures").toArray();
    for (const QJsonValue &pv : pictures) {
        if (pv.isObject()) {
            QString img = pv.toObject().value("img_src").toString();
            if (!img.isEmpty()) item.pictures.append(img);
        } else if (pv.isString()) {
            QString img = pv.toString();
            if (!img.isEmpty()) item.pictures.append(img);
        }
    }

    item.isTop = obj.value("is_top").toInt(0) == 1 || obj.value("is_top").toBool(false);

    return item;
}

QString CommentListModel::formatTime(qint64 timestamp)
{
    QDateTime dt = QDateTime::fromSecsSinceEpoch(timestamp);
    QDateTime now = QDateTime::currentDateTime();
    qint64 diff = now.toSecsSinceEpoch() - timestamp;

    if (diff < 60) return "刚刚";
    if (diff < 3600) return QString("%1 分钟前").arg(diff / 60);
    if (diff < 86400) return QString("%1 小时前").arg(diff / 3600);
    if (diff < 2592000) return QString("%1 天前").arg(diff / 86400);

    return dt.toString("yyyy-MM-dd");
}
