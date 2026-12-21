#include "media/PlaybackSource.h"

#include <QJsonArray>
#include <QUrl>
#include <QVector>

namespace BiliPlaybackSource {

bool validHttpUrl(const QString &value) {
  const QUrl url = QUrl::fromEncoded(value.toUtf8(), QUrl::StrictMode);
  return url.isValid() && !url.host().isEmpty() &&
         (url.scheme() == QLatin1String("http") || url.scheme() == QLatin1String("https"));
}

QStringList streamUrls(const QJsonObject &stream) {
  QStringList urls;
  const auto append = [&urls](const QString &value) {
    if (validHttpUrl(value) && !urls.contains(value)) urls.append(value);
  };
  for (const char *key : {"base_url", "baseUrl", "url"}) {
    const QString primary = stream.value(QLatin1String(key)).toString();
    if (validHttpUrl(primary)) { append(primary); break; }
  }
  for (const char *key : {"backup_url", "backupUrl"}) {
    for (const QJsonValue &value : stream.value(QLatin1String(key)).toArray()) {
      if (value.isString()) append(value.toString());
    }
  }
  return urls;
}

QStringList mp4Urls(const QJsonObject &data) {
  const QJsonArray durl = data.value(QStringLiteral("durl")).toArray();
  return durl.isEmpty() ? QStringList() : streamUrls(durl.first().toObject());
}

BiliPlaybackSources dash(const QJsonObject &data, int requestedQuality) {
  BiliPlaybackSources result;
  result.finalQuality = requestedQuality;
  const QJsonObject streams = data.value(QStringLiteral("dash")).toObject();
  const QJsonArray videos = streams.value(QStringLiteral("video")).toArray();
  const QJsonArray audios = streams.value(QStringLiteral("audio")).toArray();
  const auto pickVideo = [&](int quality, bool preferAvc) {
    for (const QJsonValue &value : videos) {
      const QJsonObject stream = value.toObject();
      if (stream.value(QStringLiteral("id")).toInt() != quality) continue;
      if (preferAvc && !stream.value(QStringLiteral("codecs")).toString().startsWith("avc")) continue;
      const QStringList urls = streamUrls(stream);
      if (urls.isEmpty()) continue;
      result.videoUrls = urls;
      result.videoUrl = urls.first();
      result.finalQuality = quality;
      return true;
    }
    return false;
  };
  if (!pickVideo(requestedQuality, true)) pickVideo(requestedQuality, false);
  if (result.videoUrls.isEmpty()) {
    for (int quality : {16, 32, 64, 80, 112, 116, 120, 125}) {
      if (quality != requestedQuality && (pickVideo(quality, true) || pickVideo(quality, false))) break;
    }
  }
  for (int quality : {30280, 30232, 30216}) {
    for (const QJsonValue &value : audios) {
      const QJsonObject stream = value.toObject();
      if (stream.value(QStringLiteral("id")).toInt() != quality) continue;
      result.audioUrls = streamUrls(stream);
      if (!result.audioUrls.isEmpty()) {
        result.audioUrl = result.audioUrls.first();
        break;
      }
    }
    if (!result.audioUrls.isEmpty()) break;
  }
  return result;
}
}
