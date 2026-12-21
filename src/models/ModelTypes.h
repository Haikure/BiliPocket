#pragma once

#include <QObject>
#include <QAbstractListModel>
#include <QJsonObject>
#include <QJsonArray>
#include <QVector>
#include <QString>
#include <QStringList>
#include <QVariantMap>

// ============ 数据结构 ============

struct VideoStaffItem {
    qint64 mid = 0;
    QString name;
    QString face;
    QString title;
};

struct VideoItem {
    qint64 aid = 0;
    QString bvid;
    QString title;
    QString pic;       // 封面 URL
    QString ownerName;
    QString ownerFace;
    qint64 ownerMid = 0;
    qint64 views = 0;
    qint64 danmaku = 0;
    qint64 likes = 0;
    qint64 coins = 0;
    qint64 favorites = 0;
    qint64 replies = 0;
    int duration = 0;    // 秒
    qint64 cid = 0;
    QString desc;
    QString rcmdReason;
    qint64 pubdate = 0;   // 发布时间（秒级时间戳）
    int partCount = 1;    // 分P数量，默认为1
    bool isLastWatchedArc = false;
    int lastWatchedRank = 0;
    QString historyBusiness;
    qint64 historyKid = 0;
    QVector<VideoStaffItem> staff;
};

struct CommentItem {
    qint64 rpid = 0;
    qint64 mid = 0;
    QString userName;
    QString avatar;
    int level = 0;
    QString content;
    QVariantMap emotes;
    QStringList pictures;
    qint64 likes = 0;
    bool liked = false;
    qint64 rcount = 0;
    qint64 ctime = 0;
    bool isVip = false;
    bool isTop = false;
};

struct CommentReplyItem {
    qint64 rpid = 0;
    qint64 mid = 0;
    QString userName;
    QString avatar;
    int level = 0;
    QString content;
    QVariantMap emotes;
    QStringList pictures;
    qint64 likes = 0;
    bool liked = false;
    qint64 ctime = 0;
    bool isVip = false;
};

struct HotSearchItem {
    QString keyword;
    QString icon;
    int position = 0;
};

struct VideoPartItem {
    qint64 cid = 0;
    int page = 0;
    QString part;
    int duration = 0;
};

struct FavoriteFolderItem {
    qint64 id = 0;
    qint64 fid = 0;
    QString title;
    QString cover;
    int mediaCount = 0;
    QString intro;
    int attr = 0;
};

struct DynamicItem {
    QString idStr;
    QString type;
    bool visible = true;

    QString authorName;
    QString authorFace;
    qint64 authorMid = 0;
    QString pubAction;
    QString pubTime;
    qint64 pubTs = 0;

    QString text;
    bool isForward = false;
    QString origSummary;
    QString origTitle;
    QString origCover;
    QString origBvid;
    qint64 origAid = 0;

    QString majorType;
    QString majorTitle;
    QString majorCover;
    QString majorBvid;
    qint64 majorAid = 0;
    QString majorDurationText;
    QStringList pictures;

    qint64 repostCount = 0;
    qint64 commentCount = 0;
    qint64 likeCount = 0;
    QString commentOid;
    int commentType = 0;

    bool isVideo = false;
    bool isImage = false;
    bool isArticle = false;
    bool isLive = false;
};

// UP 主合集/系列条目
struct UpSeasonItem {
    qint64 seasonId = 0;
    QString name;
    QString cover;
    int total = 0;
    bool isSeries = false; // false: 合集(seasons)，true: 系列(series)
};
