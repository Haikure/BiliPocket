#pragma once

#include "models/ModelTypes.h"
#include <QAbstractListModel>

class CommentReplyListModel : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(int count READ count NOTIFY countChanged)
    Q_PROPERTY(int totalCount READ totalCount NOTIFY totalCountChanged)
    Q_PROPERTY(bool loading READ loading NOTIFY loadingChanged)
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
        CtimeRole,
        CtimeTextRole,
        IsVipRole,
        LikedRole
    };
    Q_ENUM(Roles)

    explicit CommentReplyListModel(QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    int count() const;
    int totalCount() const;
    bool loading() const;
    QString errorMessage() const;

    Q_INVOKABLE void clear();
    void setItems(const QVector<CommentReplyItem> &items);
    void appendItems(const QVector<CommentReplyItem> &items);
    void setLoading(bool loading);
    void setErrorMessage(const QString &msg);
    void setTotalCount(int total);
    bool setLikeState(qint64 rpid, bool liked);

    static CommentReplyItem parseCommentReplyItem(const QJsonObject &obj);

signals:
    void countChanged();
    void totalCountChanged();
    void loadingChanged();
    void errorMessageChanged();

private:
    QVector<CommentReplyItem> m_items;
    int m_totalCount = 0;
    bool m_loading = false;
    QString m_errorMessage;
};
