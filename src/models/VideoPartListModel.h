#pragma once

#include "models/ModelTypes.h"
#include <QAbstractListModel>

class VideoPartListModel : public QAbstractListModel
{
    Q_OBJECT
    Q_PROPERTY(int count READ count NOTIFY countChanged)

public:
    enum Roles {
        CidRole = Qt::UserRole + 1,
        PageRole,
        PartRole,
        DurationRole,
        DurationTextRole
    };
    Q_ENUM(Roles)

    explicit VideoPartListModel(QObject *parent = nullptr);

    int rowCount(const QModelIndex &parent = QModelIndex()) const override;
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;

    int count() const;
    QVector<VideoPartItem> items() const;

    Q_INVOKABLE void clear();
    void setItems(const QVector<VideoPartItem> &items);

    static VideoPartItem parseVideoPartItem(const QJsonObject &obj);

signals:
    void countChanged();

private:
    QVector<VideoPartItem> m_items;
};
