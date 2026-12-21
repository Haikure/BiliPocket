#pragma once

#include "models/ModelTypes.h"
#include <QAbstractListModel>
#include "models/VideoListModel.h"

class SearchResultModel : public VideoListModel
{
    Q_OBJECT
    Q_PROPERTY(QString keyword READ keyword NOTIFY keywordChanged)

public:
    explicit SearchResultModel(QObject *parent = nullptr);

    QString keyword() const;
    void setKeyword(const QString &keyword);

    Q_INVOKABLE void clear();

signals:
    void keywordChanged();

private:
    QString m_keyword;
};
