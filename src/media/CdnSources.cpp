#include "media/CdnSources.h"
#include "media/PlaybackSource.h"

#include <QUrl>
#include <QUrlQuery>
#include <QVariantMap>

namespace {
struct Cdn {
  const char *id;
  const char *label;
  const char *host;
};
// 线路目录参考 PiliPlus / BiliRoaming；可用性由当前视频的请求结果决定。
constexpr Cdn kCdns[] = {
  {"ali", "阿里云 ali", "upos-sz-mirrorali.bilivideo.com"},
  {"alib", "阿里云 alib", "upos-sz-mirroralib.bilivideo.com"},
  {"alio1", "阿里云 alio1", "upos-sz-mirroralio1.bilivideo.com"},
  {"cos", "腾讯云 cos", "upos-sz-mirrorcos.bilivideo.com"},
  {"cosb", "腾讯云 cosb", "upos-sz-mirrorcosb.bilivideo.com"},
  {"coso1", "腾讯云 coso1", "upos-sz-mirrorcoso1.bilivideo.com"},
  {"hw", "华为云 hw", "upos-sz-mirrorhw.bilivideo.com"},
  {"hwb", "华为云 hwb", "upos-sz-mirrorhwb.bilivideo.com"},
  {"hwo1", "华为云 hwo1", "upos-sz-mirrorhwo1.bilivideo.com"},
  {"hw_08c", "华为云 08c", "upos-sz-mirror08c.bilivideo.com"},
  {"hw_08h", "华为云 08h", "upos-sz-mirror08h.bilivideo.com"},
  {"hw_08ct", "华为云 08ct", "upos-sz-mirror08ct.bilivideo.com"},
  {"tf_hw", "华为云 tf_hw", "upos-tf-all-hw.bilivideo.com"},
  {"tf_tx", "腾讯云 tf_tx", "upos-tf-all-tx.bilivideo.com"},
  {"akamai", "Akamai 海外", "upos-hz-mirrorakam.akamaized.net"},
  {"aliov", "阿里云海外", "upos-sz-mirroraliov.bilivideo.com"},
  {"cosov", "腾讯云海外", "upos-sz-mirrorcosov.bilivideo.com"},
  {"hwov", "华为云海外", "upos-sz-mirrorhwov.bilivideo.com"},
  {"hk_bcache", "Bilibili 香港", "cn-hk-eq-bcache-01.bilivideo.com"},
};

const Cdn *findCdn(const QString &id) {
  for (const Cdn &cdn : kCdns) if (id == QLatin1String(cdn.id)) return &cdn;
  return nullptr;
}

QString replaceHost(const QString &value, const QString &host) {
  // 原始路径、query 顺序与百分号编码逐字节保留，签名 URL 不经过重新编码。
  const int start = value.indexOf(QLatin1String("://"));
  const int path = value.indexOf(QLatin1Char('/'), start + 3);
  if (start < 0 || path < 0) return {};
  return value.left(start + 3) + host + value.mid(path);
}

QString preferred(const QStringList &original, const Cdn &cdn) {
  for (const QString &value : original) {
    if (QUrl(value).host() == QLatin1String(cdn.host)) return value;
  }
  if (QLatin1String(cdn.id) == QLatin1String("akamai")) return {};
  for (const QString &value : original) {
    if (BiliCdnSources::standardUpos(value)) return replaceHost(value, QLatin1String(cdn.host));
  }
  return {};
}

QStringList automatic(const QStringList &original) {
  QStringList result;
  const auto append = [&result](const QString &url) {
    if (BiliPlaybackSource::validHttpUrl(url) && !result.contains(url)) result.append(url);
  };
  // 标准 UPOS 备用先于调度给出的 Edge / MCDN 主节点。
  for (int i = 1; i < original.size(); ++i) if (BiliCdnSources::standardUpos(original.at(i))) append(original.at(i));
  if (!original.isEmpty() && BiliCdnSources::standardUpos(original.first())) append(original.first());
  for (int i = 1; i < original.size(); ++i) append(original.at(i));
  if (!original.isEmpty()) append(original.first());
  return result;
}
}

namespace BiliCdnSources {

QVariantList options() {
  QVariantList result;
  const auto append = [&result](const QString &id, const QString &label, const QString &host) {
    result.append(QVariantMap{{"id", id}, {"label", label}, {"host", host}});
  };
  append("auto", "自动选择（推荐）", {});
  append("original", "原始地址优先", {});
  append("backup", "官方备用优先", {});
  for (const Cdn &cdn : kCdns) append(QLatin1String(cdn.id), QString::fromUtf8(cdn.label), QLatin1String(cdn.host));
  return result;
}

bool validMode(const QString &mode) {
  return mode == "auto" || mode == "original" || mode == "backup" || findCdn(mode);
}

bool standardUpos(const QString &value) {
  if (!BiliPlaybackSource::validHttpUrl(value)) return false;
  const QUrl url = QUrl::fromEncoded(value.toUtf8(), QUrl::StrictMode);
  return url.host().startsWith("upos-") && url.host().endsWith(".bilivideo.com") &&
         url.path().startsWith("/upgcxcode/") && url.userInfo().isEmpty() &&
         (url.port() == -1 || (url.scheme() == "http" && url.port() == 80) ||
          (url.scheme() == "https" && url.port() == 443)) &&
         QUrlQuery(url).queryItemValue("os").toLower() != "mcdn";
}

QStringList candidates(const QStringList &original, const QString &mode) {
  if (mode == "original") return original;
  QStringList result = automatic(original);
  if (const Cdn *cdn = findCdn(mode)) {
    const QString value = preferred(original, *cdn);
    if (!value.isEmpty()) { result.removeAll(value); result.prepend(value); }
  }
  return result;
}

QString testUrl(const QStringList &original, const QString &mode) {
  if (original.isEmpty()) return {};
  if (mode == "original") return original.first();
  if (const Cdn *cdn = findCdn(mode)) return preferred(original, *cdn);
  const QStringList urls = automatic(original);
  return urls.isEmpty() ? QString() : urls.first();
}

QString labelForUrl(const QString &value) {
  const QString host = QUrl(value).host();
  for (const Cdn &cdn : kCdns) if (host == QLatin1String(cdn.host)) return QString::fromUtf8(cdn.label);
  return host;
}
}
