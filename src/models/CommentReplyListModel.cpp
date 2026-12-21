#include "models/CommentReplyListModel.h"
#include "models/CommentListModel.h"

#include <QDateTime>
#include <QJsonArray>
#include <QSet>
#include <cmath>

#include "models/CommentParsing.h"

using BiliModelParsing::parseCommentEmotes;

// ============ CommentReplyListModel ============

CommentReplyListModel::CommentReplyListModel(QObject *parent)
    : QAbstractListModel(parent)
{
}

int CommentReplyListModel::rowCount(const QModelIndex &parent) const
{
    Q_UNUSED(parent)
    return m_items.count();
}

QVariant CommentReplyListModel::data(const QModelIndex &index, int role) const
{
    if (index.row() < 0 || index.row() >= m_items.count())
        return QVariant();

    const CommentReplyItem &item = m_items[index.row()];

    switch (role) {
    case RpidRole: return item.rpid;
    case UserNameRole: return item.userName;
    case UserMidRole: return item.mid;
    case AvatarRole: return item.avatar;
    case LevelRole: return item.level;
    case ContentRole: return item.content;
    case EmotesRole: return item.emotes;
    case PicturesRole: return item.pictures;
    case LikesRole: return item.likes;
    case CtimeRole: return item.ctime;
    case CtimeTextRole: return CommentListModel::formatTime(item.ctime);
    case IsVipRole: return item.isVip;
    case LikedRole: return item.liked;
    default: return QVariant();
    }
}

QHash<int, QByteArray> CommentReplyListModel::roleNames() const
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
        {CtimeRole, "ctime"},
        {CtimeTextRole, "ctimeText"},
        {IsVipRole, "isVip"},
        {LikedRole, "liked"}
    };
}

int CommentReplyListModel::count() const { return m_items.count(); }
int CommentReplyListModel::totalCount() const { return m_totalCount; }
bool CommentReplyListModel::loading() const { return m_loading; }
QString CommentReplyListModel::errorMessage() const { return m_errorMessage; }

void CommentReplyListModel::clear()
{
    beginResetModel();
    m_items.clear();
    m_errorMessage.clear();
    m_totalCount = 0;
    endResetModel();
    emit countChanged();
    emit totalCountChanged();
    emit errorMessageChanged();
}

void CommentReplyListModel::setItems(const QVector<CommentReplyItem> &items)
{
    beginResetModel();
    m_items = items;
    endResetModel();
    emit countChanged();
}

void CommentReplyListModel::appendItems(const QVector<CommentReplyItem> &items)
{
    if (items.isEmpty()) return;
    beginInsertRows(QModelIndex(), m_items.count(), m_items.count() + items.count() - 1);
    m_items.append(items);
    endInsertRows();
    emit countChanged();
}

void CommentReplyListModel::setLoading(bool loading)
{
    if (m_loading != loading) {
        m_loading = loading;
        emit loadingChanged();
    }
}

void CommentReplyListModel::setErrorMessage(const QString &msg)
{
    if (m_errorMessage != msg) {
        m_errorMessage = msg;
        emit errorMessageChanged();
    }
}

void CommentReplyListModel::setTotalCount(int total)
{
    if (m_totalCount != total) {
        m_totalCount = total;
        emit totalCountChanged();
    }
}

bool CommentReplyListModel::setLikeState(qint64 rpid, bool liked)
{
    for (int row = 0; row < m_items.size(); ++row) {
        CommentReplyItem &item = m_items[row];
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

CommentReplyItem CommentReplyListModel::parseCommentReplyItem(const QJsonObject &obj)
{
    CommentReplyItem item;
    item.rpid = obj.value("rpid").toVariant().toLongLong();
    item.ctime = obj.value("ctime").toVariant().toLongLong();
    item.likes = obj.value("like").toVariant().toLongLong();
    item.liked = obj.value("action").toVariant().toInt() == 1;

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

    return item;
}
