#pragma once

#include "models/ModelTypes.h"
#include <QAbstractListModel>

class VideoListModel : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(int count READ count NOTIFY countChanged)
    Q_PROPERTY(bool loading READ loading NOTIFY loadingChanged)
    Q_PROPERTY(bool hasMore READ hasMore NOTIFY hasMoreChanged)
    Q_PROPERTY(QString errorMessage READ errorMessage NOTIFY errorMessageChanged)

public:
    enum Roles {
        BvidRole = Qt::UserRole + 1,
        TitleRole,
        PicRole,
        OwnerNameRole,
        OwnerFaceRole,
        OwnerMidRole,
        ViewsRole,
        DanmakuRole,
        LikesRole,
        DurationRole,
        CidRole,
        DescRole,
        RcmdReasonRole,
        DurationTextRole,
        PartCountRole,
        AidRole,
        IsLastWatchedArcRole,
        LastWatchedRankRole,
        HistoryBusinessRole,
        HistoryKidRole
    };
    Q_ENUM(Roles)

    explicit VideoListModel(QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    int count() const;
    bool loading() const;
    bool hasMore() const;
    QString errorMessage() const;

    Q_INVOKABLE void clear();
    Q_INVOKABLE int indexOfBvid(const QString &bvid) const;
    Q_INVOKABLE int indexOfAid(qint64 aid) const;
    Q_INVOKABLE int indexOfLastWatched() const;
    Q_INVOKABLE int indexOfLastWatchedRank(int rank) const;
    Q_INVOKABLE QString bvidAt(int row) const;
    Q_INVOKABLE void removeAt(int row);
    void appendItems(const QVector<VideoItem> &items);
    void prependItems(const QVector<VideoItem> &items);
    void setLoading(bool loading);
    void setHasMore(bool hasMore);
    void setErrorMessage(const QString &msg);

    static QString formatDuration(int seconds);
    static QString formatCount(qint64 count);
    static VideoItem parseVideoItem(const QJsonObject &obj);

signals:
    void countChanged();
    void loadingChanged();
    void hasMoreChanged();
    void errorMessageChanged();

private:
    QVector<VideoItem> m_items;
    bool m_loading;
    bool m_hasMore;
    QString m_errorMessage;
};
