#pragma once

#include "models/ModelTypes.h"
#include <QAbstractListModel>

class CommentListModel : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(int count READ count NOTIFY countChanged)
    Q_PROPERTY(bool loading READ loading NOTIFY loadingChanged)
    Q_PROPERTY(int totalCount READ totalCount NOTIFY totalCountChanged)
    Q_PROPERTY(QString errorMessage READ errorMessage NOTIFY errorMessageChanged)

public:
    enum Roles {
        RpidRole = Qt::UserRole + 1,
        UserNameRole,
        UserMidRole,
        AvatarRole,
        LevelRole,
        ContentRole,
        EmotesRole,
        PicturesRole,
        LikesRole,
        RcountRole,
        CtimeRole,
        CtimeTextRole,
        IsVipRole,
        IsTopRole,
        LikedRole
    };
    Q_ENUM(Roles)

    explicit CommentListModel(QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    int count() const;
    bool loading() const;
    int totalCount() const;
    QString errorMessage() const;

    Q_INVOKABLE void clear();
    void appendItems(const QVector<CommentItem> &items);
    void setLoading(bool loading);
    void setTotalCount(int total);
    void setErrorMessage(const QString &msg);
    bool setLikeState(qint64 rpid, bool liked);

    static CommentItem parseCommentItem(const QJsonObject &obj);
    static QString formatTime(qint64 timestamp);

signals:
    void countChanged();
    void loadingChanged();
    void totalCountChanged();
    void errorMessageChanged();

private:
    QVector<CommentItem> m_items;
    bool m_loading;
    int m_totalCount;
    QString m_errorMessage;
};
