#include "media/DownloadTypes.h"

namespace BiliBackend {

QJsonObject DownloadTask::toJson() const {
  QJsonObject o;
  o.insert(QStringLiteral("id"), id);
  o.insert(QStringLiteral("bvid"), bvid);
  o.insert(QStringLiteral("aid"), aid);
  o.insert(QStringLiteral("cid"), cid);
  o.insert(QStringLiteral("title"), title);
  o.insert(QStringLiteral("cover"), cover);
  o.insert(QStringLiteral("quality"), quality);
  o.insert(QStringLiteral("actualQuality"), actualQuality);
  o.insert(QStringLiteral("preferMp4"), preferMp4);
  o.insert(QStringLiteral("subtitle"), subtitle);
  o.insert(QStringLiteral("defaultSubtitle"), defaultSubtitle);
  o.insert(QStringLiteral("kind"), kind);
  o.insert(QStringLiteral("state"), state);
  o.insert(QStringLiteral("status"), status);
  o.insert(QStringLiteral("progress"), progress);
  o.insert(QStringLiteral("received"), received);
  o.insert(QStringLiteral("total"), total);
  o.insert(QStringLiteral("speed"), speed);
  o.insert(QStringLiteral("output"), output);
  o.insert(QStringLiteral("paused"), paused);
  o.insert(QStringLiteral("runWhilePaused"), runWhilePaused);
  if (deleteOutput) o.insert(QStringLiteral("deleteOutput"), true);
  return o;
}

bool DownloadTask::fromJson(const QJsonObject &o, DownloadTask *out) {
  DownloadTask t;
  t.id = o.value(QStringLiteral("id")).toString();
  t.bvid = o.value(QStringLiteral("bvid")).toString();
  t.aid = o.value(QStringLiteral("aid")).toVariant().toLongLong();
  t.cid = o.value(QStringLiteral("cid")).toVariant().toLongLong();
  t.title = o.value(QStringLiteral("title")).toString();
  t.cover = o.value(QStringLiteral("cover")).toString();
  t.quality = o.value(QStringLiteral("quality")).toInt();
  t.actualQuality = o.value(QStringLiteral("actualQuality")).toInt(t.quality);
  t.preferMp4 = o.value(QStringLiteral("preferMp4")).toBool(false);
  t.subtitle = o.value(QStringLiteral("subtitle")).toString();
  t.defaultSubtitle = o.value(QStringLiteral("defaultSubtitle")).toBool(false);
  t.kind = o.value(QStringLiteral("kind")).toString();
  t.state = o.value(QStringLiteral("state")).toString();
  t.status = o.value(QStringLiteral("status")).toString();
  t.progress = o.value(QStringLiteral("progress")).toDouble(0.0);
  t.received = o.value(QStringLiteral("received")).toVariant().toLongLong();
  t.total = o.value(QStringLiteral("total")).toVariant().toLongLong();
  t.speed = o.value(QStringLiteral("speed")).toVariant().toLongLong();
  t.output = o.value(QStringLiteral("output")).toString();
  t.paused = o.value(QStringLiteral("paused")).toBool(false);
  t.runWhilePaused = o.value(QStringLiteral("runWhilePaused")).toBool(false);
  t.deleteOutput = o.value(QStringLiteral("deleteOutput")).toBool(false);
  *out = t;
  return true;
}

} // namespace BiliBackend
