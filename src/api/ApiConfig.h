#pragma once

#include <QByteArray>
#include <QMap>
#include <QNetworkRequest>
#include <QString>
#include <QUrl>

namespace BiliBackend {

inline constexpr const char *kAppKey = "1d8b6e7d45233436";
inline constexpr const char *kAppSec = "560c52ccd288fed045859ed18bffd973";
inline constexpr const char *kPiliPlusAppKey = "dfca71928277209b";
inline constexpr const char *kPiliPlusAppSec = "b5475a8825547a4fc26c7d518eaaa02e";

inline constexpr const char *kDefaultUserAgent =
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
    "(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36";
inline constexpr const char *kDefaultReferer = "https://www.bilibili.com/";
inline constexpr const char *kAppUserAgent =
    "Mozilla/5.0 BiliDroid/8.43.0 (bbcallen@gmail.com) os/android model/android "
    "mobi_app/android build/8430300 channel/master innerVer/8430300 osVer/15 network/2";
inline constexpr const char *kAppStatistics =
    R"({"appId":1,"platform":3,"version":"8.43.0","abtest":""})";
inline constexpr const char *kDynamicFeatures =
    "itemOpusStyle,listOnlyfans,opusBigCover,onlyfansVote,decorationCard,"
    "onlyfansAssetsV2,forwardListHidden,ugcDelete";

// 认证 Cookie 由 BiliAuthStore 显式管理，避免 QNAM 的 CookieJar 覆盖请求头或保存旧会话。
inline void useManualCookies(QNetworkRequest &request) {
  request.setAttribute(QNetworkRequest::CookieLoadControlAttribute, QNetworkRequest::Manual);
  request.setAttribute(QNetworkRequest::CookieSaveControlAttribute, QNetworkRequest::Manual);
}

// RFC 3986 百分号编码（保留 A-Za-z0-9-_.~，大写 hex），用于 WBI/APP 签名和请求拼接，
// 保证签名串与实际发送的 URL query 逐字节一致。
inline QByteArray encodeQueryComponent(const QString &value) {
  return QUrl::toPercentEncoding(value, QByteArrayLiteral("-_.~"));
}

inline QByteArray buildSortedQuery(const QMap<QString, QString> &params) {
  QByteArray out;
  bool first = true;
  for (auto it = params.constBegin(); it != params.constEnd(); ++it) {
    if (!first) {
      out.append('&');
    }
    first = false;
    out.append(encodeQueryComponent(it.key()));
    out.append('=');
    out.append(encodeQueryComponent(it.value()));
  }
  return out;
}

inline QString maskSensitive(const QString &value) {
  if (value.size() <= 8) {
    return value;
  }
  return value.left(4) + QStringLiteral("...") + value.right(4);
}

} // namespace BiliBackend
