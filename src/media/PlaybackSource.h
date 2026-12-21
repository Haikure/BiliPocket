#pragma once

#include <QJsonObject>
#include <QStringList>

// 每组 URL 都指向同一清晰度、编码和音轨，换线路不会换流。
struct BiliPlaybackSources {
  QString videoUrl;
  QString audioUrl;
  QStringList videoUrls;
  QStringList audioUrls;
  int finalQuality = 0;
};

namespace BiliPlaybackSource {
QStringList streamUrls(const QJsonObject &stream);
QStringList mp4Urls(const QJsonObject &data);
BiliPlaybackSources dash(const QJsonObject &data, int requestedQuality);
bool validHttpUrl(const QString &url);
}
