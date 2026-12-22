#pragma once

#include <QJsonObject>
#include <QString>

namespace BiliBackend {

struct DownloadTask {
  QString id;
  QString bvid;
  qint64 aid = 0;
  qint64 cid = 0;
  QString title;
  QString cover;
  int quality = 0;
  int actualQuality = 0;
  bool preferMp4 = false;
  QString subtitle;
  bool defaultSubtitle = false;
  QString kind;
  QString state;
  QString status;
  double progress = 0.0;
  qint64 received = 0;
  qint64 total = 0;
  qint64 speed = 0;
  QString output;
  bool paused = false;
  bool runWhilePaused = false;
  bool deleteOutput = false;

  QJsonObject toJson() const;
  static bool fromJson(const QJsonObject &obj, DownloadTask *out);
};

struct DownloadPublication {
  QString source;
  QString destination;
  QString status;
  qint64 size = 0;

  QJsonObject toJson() const {
    QJsonObject o;
    o.insert(QStringLiteral("Source"), source);
    o.insert(QStringLiteral("Destination"), destination);
    o.insert(QStringLiteral("Status"), status);
    o.insert(QStringLiteral("Size"), size);
    return o;
  }

  static bool fromJson(const QJsonObject &o, DownloadPublication *out) {
    if (!o.contains(QStringLiteral("Source")) || !o.contains(QStringLiteral("Destination"))) {
      return false;
    }
    out->source = o.value(QStringLiteral("Source")).toString();
    out->destination = o.value(QStringLiteral("Destination")).toString();
    out->status = o.value(QStringLiteral("Status")).toString();
    out->size = o.value(QStringLiteral("Size")).toVariant().toLongLong();
    return true;
  }
};

} // namespace BiliBackend
