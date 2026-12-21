#include "models/VideoListModel.h"

#include <QDateTime>
#include <QJsonArray>
#include <QSet>
#include <cmath>

// ============ VideoListModel ============

VideoListModel::VideoListModel(QObject *parent)
    : QAbstractListModel(parent)
    , m_loading(false)
    , m_hasMore(true)
{
}

int VideoListModel::rowCount(const QModelIndex &parent) const
{
    Q_UNUSED(parent)
    return m_items.count();
}

QVariant VideoListModel::data(const QModelIndex &index, int role) const
{
    if (index.row() < 0 || index.row() >= m_items.count())
        return QVariant();

    const VideoItem &item = m_items[index.row()];

    switch (role) {
    case BvidRole:      return item.bvid;
    case TitleRole:     return item.title;
    case PicRole:       return item.pic;
    case OwnerNameRole: return item.ownerName;
    case OwnerFaceRole: return item.ownerFace;
    case OwnerMidRole:  return item.ownerMid;
    case ViewsRole:     return formatCount(item.views);
    case DanmakuRole:   return formatCount(item.danmaku);
    case LikesRole:     return formatCount(item.likes);
    case DurationRole:  return item.duration;
    case CidRole:       return item.cid;
    case DescRole:      return item.desc;
    case RcmdReasonRole: return item.rcmdReason;
    case DurationTextRole: return formatDuration(item.duration);
    case PartCountRole: return item.partCount;
    case AidRole: return item.aid;
    case IsLastWatchedArcRole: return item.isLastWatchedArc;
    case LastWatchedRankRole: return item.lastWatchedRank;
    case HistoryBusinessRole: return item.historyBusiness;
    case HistoryKidRole: return item.historyKid;
    default: return QVariant();
    }
}

QHash<int, QByteArray> VideoListModel::roleNames() const
{
    return {
        {BvidRole, "bvid"},
        {TitleRole, "title"},
        {PicRole, "pic"},
        {OwnerNameRole, "ownerName"},
        {OwnerFaceRole, "ownerFace"},
        {OwnerMidRole, "ownerMid"},
        {ViewsRole, "views"},
        {DanmakuRole, "danmakuCount"},
        {LikesRole, "likes"},
        {DurationRole, "duration"},
        {CidRole, "cid"},
        {DescRole, "desc"},
        {RcmdReasonRole, "rcmdReason"},
        {DurationTextRole, "durationText"},
        {PartCountRole, "partCount"},
        {AidRole, "aid"},
        {IsLastWatchedArcRole, "isLastWatchedArc"},
        {LastWatchedRankRole, "lastWatchedRank"},
        {HistoryBusinessRole, "historyBusiness"},
        {HistoryKidRole, "historyKid"}
    };
}

int VideoListModel::count() const { return m_items.count(); }
bool VideoListModel::loading() const { return m_loading; }
bool VideoListModel::hasMore() const { return m_hasMore; }
QString VideoListModel::errorMessage() const { return m_errorMessage; }

void VideoListModel::clear()
{
    beginResetModel();
    m_items.clear();
    m_errorMessage.clear();
    endResetModel();
    emit countChanged();
    emit errorMessageChanged();
}

int VideoListModel::indexOfBvid(const QString &bvid) const
{
    if (bvid.isEmpty()) return -1;
    for (int i = 0; i < m_items.count(); ++i) {
        if (m_items.at(i).bvid == bvid) return i;
    }
    return -1;
}

int VideoListModel::indexOfAid(qint64 aid) const
{
    if (aid <= 0) return -1;
    for (int i = 0; i < m_items.count(); ++i) {
        if (m_items.at(i).aid == aid) return i;
    }
    return -1;
}

int VideoListModel::indexOfLastWatched() const
{
    for (int i = 0; i < m_items.count(); ++i) {
        if (m_items.at(i).isLastWatchedArc) return i;
    }
    return -1;
}

int VideoListModel::indexOfLastWatchedRank(int rank) const
{
    if (rank <= 0) return -1;
    for (int i = 0; i < m_items.count(); ++i) {
        if (m_items.at(i).lastWatchedRank == rank) return i;
    }
    return -1;
}

QString VideoListModel::bvidAt(int row) const
{
    if (row < 0 || row >= m_items.count()) return QString();
    return m_items.at(row).bvid;
}

void VideoListModel::removeAt(int row)
{
    if (row < 0 || row >= m_items.count()) return;
    beginRemoveRows(QModelIndex(), row, row);
    m_items.removeAt(row);
    endRemoveRows();
    emit countChanged();
}

void VideoListModel::appendItems(const QVector<VideoItem> &items)
{
    if (items.isEmpty()) return;

    beginInsertRows(QModelIndex(), m_items.count(),
                    m_items.count() + items.count() - 1);
    m_items.append(items);
    endInsertRows();
    emit countChanged();
}

void VideoListModel::prependItems(const QVector<VideoItem> &items)
{
    if (items.isEmpty()) return;

    beginInsertRows(QModelIndex(), 0, items.count() - 1);
    m_items = items + m_items;
    endInsertRows();
    emit countChanged();
}

void VideoListModel::setLoading(bool loading)
{
    if (m_loading != loading) {
        m_loading = loading;
        emit loadingChanged();
    }
}

void VideoListModel::setHasMore(bool hasMore)
{
    if (m_hasMore != hasMore) {
        m_hasMore = hasMore;
        emit hasMoreChanged();
    }
}

void VideoListModel::setErrorMessage(const QString &msg)
{
    if (m_errorMessage != msg) {
        m_errorMessage = msg;
        emit errorMessageChanged();
    }
}

QString VideoListModel::formatDuration(int seconds)
{
    if (seconds <= 0) return "00:00";
    int h = seconds / 3600;
    int m = (seconds % 3600) / 60;
    int s = seconds % 60;
    if (h > 0) {
        return QString("%1:%2:%3")
            .arg(h)
            .arg(m, 2, 10, QChar('0'))
            .arg(s, 2, 10, QChar('0'));
    }
    return QString("%1:%2")
        .arg(m, 2, 10, QChar('0'))
        .arg(s, 2, 10, QChar('0'));
}

QString VideoListModel::formatCount(qint64 count)
{
    if (count < 0) return "0";
    if (count < 10000) return QString::number(count);
    double wan = count / 10000.0;
    if (wan < 10000) {
        return QString("%1 万").arg(wan, 0, 'f', 1);
    }
    double yi = count / 100000000.0;
    return QString("%1 亿").arg(yi, 0, 'f', 1);
}

VideoItem VideoListModel::parseVideoItem(const QJsonObject &obj)
{
    VideoItem item;
    item.bvid = obj.value("bvid").toString();
    item.title = obj.value("title").toString();
    item.pic = obj.value("pic").toString();
    if (item.pic.isEmpty()) item.pic = obj.value("cover").toString();
    item.desc = obj.value("desc").toString();

    // duration 可能是数字字符串，或 mm:ss / hh:mm:ss
    auto parseDurationString = [](const QString &durationStr) -> int {
        QString s = durationStr.trimmed();
        if (s.contains(':')) {
            QStringList parts = s.split(':');
            if (parts.size() == 2) {
                return parts[0].toInt() * 60 + parts[1].toInt();
            } else if (parts.size() == 3) {
                return parts[0].toInt() * 3600 + parts[1].toInt() * 60 + parts[2].toInt();
            }
            return 0;
        }
        return s.toInt();
    };

    if (obj.value("duration").isString()) {
        item.duration = parseDurationString(obj.value("duration").toString());
    } else {
        item.duration = obj.value("duration").toInt();
    }

    if (item.duration <= 0 && obj.value("length").isString()) {
        item.duration = parseDurationString(obj.value("length").toString());
    }

    item.cid = obj.value("cid").toVariant().toLongLong();
    item.pubdate = obj.value("pubdate").toVariant().toLongLong();

    QJsonObject cursorAttr = obj.value("cursor_attr").toObject();
    item.isLastWatchedArc = cursorAttr.value("is_last_watched_arc").toVariant().toBool();
    item.lastWatchedRank = cursorAttr.value("rank").toVariant().toInt();

    // 分P数量：不同列表接口字段名不完全一致，统一收敛到 partCount。
    int videos = obj.value("videos").toVariant().toInt();
    if (videos <= 0) videos = obj.value("page_count").toVariant().toInt();
    if (videos <= 0) videos = obj.value("pages_count").toVariant().toInt();
    if (videos <= 0) videos = obj.value("part_count").toVariant().toInt();
    if (videos <= 0) videos = obj.value("parts").toVariant().toInt();
    if (videos > 0) {
        item.partCount = videos;
    } else {
        // 有些接口返回 pages 数组或 pages 数值
        QJsonArray pages = obj.value("pages").toArray();
        if (!pages.isEmpty()) {
            item.partCount = pages.size();
        } else {
            int pagesCount = obj.value("pages").toVariant().toInt();
            if (pagesCount > 0) item.partCount = pagesCount;
        }
    }

    QJsonObject owner = obj.value("owner").toObject();
    item.ownerName = owner.value("name").toString();
    if (item.ownerName.isEmpty()) item.ownerName = obj.value("author").toString();
    item.ownerFace = owner.value("face").toString();
    item.ownerMid = owner.value("mid").toVariant().toLongLong();

    QSet<qint64> staffMids;
    QJsonArray staffArray = obj.value("staff").toArray();
    item.staff.reserve(staffArray.size() + 1);
    for (const QJsonValue &staffValue : staffArray) {
        if (!staffValue.isObject()) continue;
        QJsonObject staffObj = staffValue.toObject();
        VideoStaffItem staff;
        staff.mid = staffObj.value("mid").toVariant().toLongLong();
        staff.name = staffObj.value("name").toString();
        staff.face = staffObj.value("face").toString();
        staff.title = staffObj.value("title").toString();
        if (staff.title.isEmpty()) staff.title = staffObj.value("role").toString();
        if (staff.mid <= 0 || staff.name.isEmpty() || staffMids.contains(staff.mid)) continue;
        staffMids.insert(staff.mid);
        item.staff.append(staff);
    }
    if (!item.staff.isEmpty() && item.ownerMid > 0 && !staffMids.contains(item.ownerMid)) {
        VideoStaffItem ownerStaff;
        ownerStaff.mid = item.ownerMid;
        ownerStaff.name = item.ownerName;
        ownerStaff.face = item.ownerFace;
        item.staff.prepend(ownerStaff);
    }

    QJsonObject stat = obj.value("stat").toObject();
    item.views = stat.value("view").toVariant().toLongLong();
    item.danmaku = stat.value("danmaku").toVariant().toLongLong();
    item.likes = stat.value("like").toVariant().toLongLong();
    item.coins = stat.value("coin").toVariant().toLongLong();
    item.favorites = stat.value("favorite").toVariant().toLongLong();
    item.replies = stat.value("reply").toVariant().toLongLong();

    auto parseCountString = [](const QString &s) -> qint64 {
        QString t = s;
        t.remove(',');
        if (t.contains("万")) {
            bool ok = false;
            double v = t.left(t.indexOf("万")).toDouble(&ok);
            return ok ? static_cast<qint64>(v * 10000) : 0;
        }
        if (t.contains("亿")) {
            bool ok = false;
            double v = t.left(t.indexOf("亿")).toDouble(&ok);
            return ok ? static_cast<qint64>(v * 100000000) : 0;
        }
        bool ok = false;
        qint64 v = t.toLongLong(&ok);
        return ok ? v : 0;
    };

    // 搜索结果常用字段: play / video_review / view
    if (item.views <= 0) {
        if (obj.value("play").isString()) {
            item.views = parseCountString(obj.value("play").toString());
        } else {
            item.views = obj.value("play").toVariant().toLongLong();
        }
    }
    if (item.views <= 0) {
        item.views = obj.value("view").toVariant().toLongLong();
    }
    if (item.danmaku <= 0) {
        item.danmaku = obj.value("video_review").toVariant().toLongLong();
    }

    QJsonObject rcmd = obj.value("rcmd_reason").toObject();
    item.rcmdReason = rcmd.value("content").toString();

    return item;
}
