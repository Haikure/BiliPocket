#pragma once

#include "models/ModelTypes.h"
#include <QAbstractListModel>

class DynamicListModel : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(int count READ count NOTIFY countChanged)
    Q_PROPERTY(bool loading READ loading NOTIFY loadingChanged)
    Q_PROPERTY(bool hasMore READ hasMore NOTIFY hasMoreChanged)
    Q_PROPERTY(QString errorMessage READ errorMessage NOTIFY errorMessageChanged)

public:
    enum Roles {
        IdStrRole = Qt::UserRole + 1,
        TypeRole,
        VisibleRole,
        AuthorNameRole,
        AuthorFaceRole,
        AuthorMidRole,
        PubActionRole,
        PubTimeRole,
        PubTsRole,
        TextRole,
        IsForwardRole,
        OrigSummaryRole,
        OrigTitleRole,
        OrigCoverRole,
        OrigBvidRole,
        OrigAidRole,
        MajorTypeRole,
        MajorTitleRole,
        MajorCoverRole,
        MajorBvidRole,
        MajorAidRole,
        MajorDurationTextRole,
        PicturesRole,
        RepostCountRole,
        CommentCountRole,
        LikeCountRole,
        RepostCountTextRole,
        CommentCountTextRole,
        LikeCountTextRole,
        CommentOidRole,
        CommentTypeRole,
        IsVideoRole,
        IsImageRole,
        IsArticleRole,
        IsLiveRole
    };
    Q_ENUM(Roles)

    explicit DynamicListModel(QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    int count() const;
    bool loading() const;
    bool hasMore() const;
    QString errorMessage() const;

    Q_INVOKABLE void clear();
    void appendItems(const QVector<DynamicItem> &items);
    void setLoading(bool loading);
    void setHasMore(bool hasMore);
    void setErrorMessage(const QString &msg);

    static DynamicItem parseDynamicItem(const QJsonObject &obj);

signals:
    void countChanged();
    void loadingChanged();
    void hasMoreChanged();
    void errorMessageChanged();

private:
    QVector<DynamicItem> m_items;
    bool m_loading = false;
    bool m_hasMore = true;
    QString m_errorMessage;
};
