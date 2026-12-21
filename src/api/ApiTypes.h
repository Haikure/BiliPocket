#pragma once

#include <QJsonObject>
#include <QMap>
#include <QString>
#include <functional>

namespace BiliBackend {
using ApiParams = QMap<QString, QString>;
using ApiCallback = std::function<void(bool, int, const QString &, const QJsonObject &)>;
}
