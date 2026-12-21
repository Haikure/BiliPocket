#pragma once

#include "models/ModelTypes.h"
#include <QAbstractListModel>

class UpSeasonListModel : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(int count READ count NOTIFY countChanged)
    Q_PROPERTY(bool loading READ loading NOTIFY loadingChanged)
    Q_PROPERTY(bool hasMore READ hasMore NOTIFY hasMoreChanged)

public:
    enum Roles {
        SeasonIdRole = Qt::UserRole + 1,
        NameRole,
        CoverRole,
        TotalRole,
        IsSeriesRole
    };
    Q_ENUM(Roles)

    explicit UpSeasonListModel(QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    int count() const { return m_items.count(); }
    bool loading() const { return m_loading; }
    bool hasMore() const { return m_hasMore; }

    Q_INVOKABLE void clear();
    void setItems(const QVector<UpSeasonItem> &items);
    void appendItems(const QVector<UpSeasonItem> &items);
    void setLoading(bool loading);
    void setHasMore(bool hasMore);

signals:
    void countChanged();
    void loadingChanged();
    void hasMoreChanged();

private:
    QVector<UpSeasonItem> m_items;
    bool m_loading = false;
    bool m_hasMore = false;
};
