#pragma once

#include <QJsonObject>
#include <QVariantMap>

namespace BiliModelParsing {
QVariantMap parseCommentEmotes(const QJsonObject &content);
}
