#include "models/SearchResultModel.h"

#include <QDateTime>
#include <QJsonArray>
#include <QSet>
#include <cmath>

// ============ SearchResultModel ============

SearchResultModel::SearchResultModel(QObject *parent)
    : VideoListModel(parent)
{
}

QString SearchResultModel::keyword() const { return m_keyword; }

void SearchResultModel::setKeyword(const QString &keyword)
{
    if (m_keyword != keyword) {
        m_keyword = keyword;
        emit keywordChanged();
    }
}

void SearchResultModel::clear()
{
    VideoListModel::clear(); // 调用基类的 clear
    setKeyword("");          // 清空关键词
}
