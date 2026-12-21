#pragma once

#include "models/ModelTypes.h"
#include <QAbstractListModel>

class HotSearchModel : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(int count READ count NOTIFY countChanged)
    Q_PROPERTY(bool loading READ loading NOTIFY loadingChanged)

public:
    enum Roles {
        KeywordRole = Qt::UserRole + 1,
        IconRole,
        PositionRole
    };
    Q_ENUM(Roles)

    explicit HotSearchModel(QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    int count() const;
    bool loading() const;

    Q_INVOKABLE void clear();
    void setItems(const QVector<HotSearchItem> &items);
    void setLoading(bool loading);

signals:
    void countChanged();
    void loadingChanged();

private:
    QVector<HotSearchItem> m_items;
    bool m_loading;
};
