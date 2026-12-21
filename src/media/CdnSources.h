#pragma once

#include <QString>
#include <QStringList>
#include <QVariantList>

namespace BiliCdnSources {
QVariantList options();
bool validMode(const QString &mode);
bool standardUpos(const QString &url);
QStringList candidates(const QStringList &original, const QString &mode);
// 测速只返回指定线路本身，避免把回退节点的速度记到另一线路上。
QString testUrl(const QStringList &original, const QString &mode);
QString labelForUrl(const QString &url);
}
