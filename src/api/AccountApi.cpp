#include "api/AccountApi.h"
#include "api/AuthStore.h"
#include "api/ApiConfig.h"
#include "api/QrCode.h"
#include "api/UpstreamClient.h"

#include <QDateTime>
#include <QDebug>
#include <QJsonArray>
#include <QJsonDocument>
#include <QNetworkCookie>
#include <QPointer>
#include <QUrl>
#include <QUrlQuery>

namespace BiliBackend {

bool AccountApi::dispatch(const QString &path, const Params &q, Callback cb) {
  if (path == QLatin1String("/")) {
    handleRoot(std::move(cb));
    return true;
  }
  if (path == QLatin1String("/user/follow/toggle")) {
    handleUserFollowToggle(q, std::move(cb));
    return true;
  }
  if (path == QLatin1String("/login/info")) {
    handleLoginInfo(std::move(cb));
    return true;
  }
  if (path == QLatin1String("/logout")) {
    handleLogout(std::move(cb));
    return true;
  }
  if (path == QLatin1String("/history/recent")) {
    handleRecentHistory(q, std::move(cb));
    return true;
  }
  if (path == QLatin1String("/history/search")) {
    handleHistorySearch(q, std::move(cb));
    return true;
  }
  if (path == QLatin1String("/history/delete")) {
    handleHistoryDelete(q, std::move(cb));
    return true;
  }
  if (path == QLatin1String("/toview/list")) {
    handleToviewList(q, std::move(cb));
    return true;
  }
  if (path == QLatin1String("/toview/add")) {
    handleToviewAdd(q, std::move(cb));
    return true;
  }
  if (path == QLatin1String("/toview/del")) {
    handleToviewDel(q, std::move(cb));
    return true;
  }
  if (path == QLatin1String("/player/heartbeat")) {
    handlePlayerHeartbeat(q, std::move(cb));
    return true;
  }
  if (path == QLatin1String("/fav/folder/list")) {
    handleFavFolderList(q, std::move(cb));
    return true;
  }
  if (path == QLatin1String("/fav/resource/list")) {
    handleFavResourceList(q, std::move(cb));
    return true;
  }
  if (path == QLatin1String("/fav/status")) {
    handleFavStatus(q, std::move(cb));
    return true;
  }
  if (path == QLatin1String("/fav/toggle")) {
    handleFavToggle(q, std::move(cb));
    return true;
  }
  if (path == QLatin1String("/coin/status")) {
    handleCoinStatus(q, std::move(cb));
    return true;
  }
  if (path == QLatin1String("/coin/add")) {
    handleCoinAdd(q, std::move(cb));
    return true;
  }
  if (path == QLatin1String("/like/status")) {
    handleLikeStatus(q, std::move(cb));
    return true;
  }
  if (path == QLatin1String("/like/toggle")) {
    handleLikeToggle(q, std::move(cb));
    return true;
  }
  if (path == QLatin1String("/qrcode/generate")) {
    handleQrcodeGenerate(std::move(cb));
    return true;
  }
  if (path == QLatin1String("/qrcode/poll")) {
    handleQrcodePoll(q, std::move(cb));
    return true;
  }
  return false;
}

// ==================== 账号、认证、互动路由 ====================

void AccountApi::handleRoot(Callback cb) {
  QJsonObject data;
  data.insert(QStringLiteral("version"), QStringLiteral("2.0.0-cpp"));
  if (cb) cb(true, 0, QStringLiteral("Bilibili In-Process Backend 运行中"), data);
}

void AccountApi::handleLoginInfo(Callback cb) {
  QPointer<AccountApi> self(this);
  const QString session = m_auth->snapshot().sessdata;
  m_upstream->request(
      QStringLiteral("https://api.bilibili.com/x/web-interface/nav"), {}, "GET",
      [self, session, cb = std::move(cb)](const UpstreamResponse &resp) {
        if (!resp.networkOk) {
          if (cb) cb(false, resp.networkError ? resp.networkError : -1, resp.errorMessage, {});
          return;
        }
        QJsonObject root;
        if (BiliUpstreamClient::parseBiliJson(resp.body, &root)) {
          const int code = root.value(QStringLiteral("code")).toInt(0);
          if (code == -101 || code == -401) {
            qWarning() << "[AccountApi] Login expired, clearing local auth";
            if (self && self->m_auth->snapshot().sessdata == session) self->m_auth->clearAuth();
            if (cb) cb(false, -101, QStringLiteral("登录已过期"), QJsonObject());
            return;
          }
        }
        replyUpstreamJson(resp, cb);
      });
}

void AccountApi::handleLogout(Callback cb) {
  const AuthSnapshot s = m_auth->snapshot();
  if (s.sessdata.isEmpty() || s.biliJct.isEmpty() || s.dedeUserID.isEmpty()) {
    m_auth->clearAuth();
    if (cb) cb(true, 0, QStringLiteral("logout(local)"), QJsonObject());
    return;
  }

  QMap<QString, QString> form;
  form.insert(QStringLiteral("biliCSRF"), s.biliJct);
  QMap<QByteArray, QByteArray> headers;
  headers.insert("User-Agent", kDefaultUserAgent);
  headers.insert("Referer", kDefaultReferer);
  headers.insert("Content-Type", "application/x-www-form-urlencoded");
  headers.insert("Cookie",
                 QStringLiteral("DedeUserID=%1; bili_jct=%2; SESSDATA=%3")
                     .arg(s.dedeUserID, s.biliJct, s.sessdata)
                     .toUtf8());

  QPointer<AccountApi> self(this);
  m_upstream->customRequest(
      QStringLiteral("https://passport.bilibili.com/login/exit/v2"), "POST",
      buildSortedQuery(form), headers, true,
      [self, cb = std::move(cb)](const UpstreamResponse &resp) {
        if (self && self->m_auth) self->m_auth->clearAuth();
        QString msg = QStringLiteral("logout");
        if (!resp.networkOk) {
          msg = QStringLiteral("logout(local)");
        } else if (resp.body.trimmed().startsWith('<')) {
          msg = QStringLiteral("logout(expired)");
        }
        if (cb) cb(true, 0, msg, QJsonObject());
      },
      10000);
}

void AccountApi::handleQrcodeGenerate(Callback cb) {
  QMap<QByteArray, QByteArray> headers;
  headers.insert("User-Agent", kDefaultUserAgent);
  m_upstream->customRequest(
      QStringLiteral("https://passport.bilibili.com/x/passport-login/web/qrcode/generate"), "GET",
      QByteArray(), headers, false,
      [cb = std::move(cb)](const UpstreamResponse &resp) {
        if (!resp.networkOk) {
          if (cb) cb(false, -1, resp.errorMessage, QJsonObject());
          return;
        }
        QJsonObject root;
        QString err;
        if (!BiliUpstreamClient::parseBiliJson(resp.body, &root, &err)) {
          if (cb) cb(false, -1, err, QJsonObject());
          return;
        }
        QJsonObject data = root.value(QStringLiteral("data")).toObject();
        const QString qrUrl = data.value(QStringLiteral("url")).toString();
        data.insert(QStringLiteral("qrcode"),
                    qrUrl.isEmpty() ? QString() : encodeQrCodeDataUri(qrUrl, 240));
        const int code = root.value(QStringLiteral("code")).toInt(0);
        const QString msg = root.value(QStringLiteral("message")).toString();
        if (cb) cb(code == 0, code, msg, data);
      },
      10000);
}

void AccountApi::handleQrcodePoll(const Params &q, Callback cb) {
  const QString qrcodeKey = q.value(QStringLiteral("qrcode_key"));
  if (qrcodeKey.isEmpty()) {
    if (cb) cb(false, -1, QStringLiteral("qrcode_key 为必填参数"), QJsonObject());
    return;
  }

  QMap<QString, QString> p;
  p.insert(QStringLiteral("qrcode_key"), qrcodeKey);
  const QString fullUrl =
      QStringLiteral("https://passport.bilibili.com/x/passport-login/web/qrcode/poll?") +
      QString::fromLatin1(buildSortedQuery(p));
  QMap<QByteArray, QByteArray> headers;
  headers.insert("User-Agent", kDefaultUserAgent);

  m_upstream->customRequest(
      fullUrl, "GET", QByteArray(), headers, false,
      [cb = std::move(cb)](const UpstreamResponse &resp) {
        if (!resp.networkOk) {
          if (cb) cb(false, -1, resp.errorMessage, QJsonObject());
          return;
        }
        QJsonObject root;
        QString err;
        if (!BiliUpstreamClient::parseBiliJson(resp.body, &root, &err)) {
          if (cb) cb(false, -1, err, QJsonObject());
          return;
        }
        const int code = root.value(QStringLiteral("code")).toInt(0);
        const QString msg = root.value(QStringLiteral("message")).toString();
        QJsonObject data = root.value(QStringLiteral("data")).toObject();

        // 仅解析凭据。登录面板确认仍在等待该二维码后才写入账号。
        const QUrlQuery redirect(QUrl(data.value(QStringLiteral("url")).toString()));
        if (code == 0 && data.value(QStringLiteral("code")).toInt(-1) == 0) {
          for (const auto *key : {"SESSDATA", "bili_jct", "buvid3", "DedeUserID", "DedeUserID__ckMd5"}) {
            const QString name = QString::fromLatin1(key);
            QString value;
            for (const auto &cookie : resp.cookies) {
              if (cookie.name() == key) value = QString::fromUtf8(cookie.value());
            }
            if (value.isEmpty()) value = redirect.queryItemValue(name, QUrl::FullyDecoded);
            data.insert(name, value);
          }
        }
        if (cb) cb(code == 0, code, msg, data);
      },
      10000);
}

void AccountApi::handleRecentHistory(const Params &q, Callback cb) {
  bool valid = true;
  QString err;
  const qint64 maxVal = getInt64Optional(q, {QStringLiteral("max")}, &valid, &err);
  if (!valid) return cb ? cb(false, -1, err, {}) : void();
  const qint64 viewAt = getInt64Optional(q, {QStringLiteral("view_at")}, &valid, &err);
  if (!valid) return cb ? cb(false, -1, err, {}) : void();
  int ps = 0;
  if (!getIntParam(q, QStringLiteral("ps"), 1, 0, true, &ps, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }

  Params params;
  if (maxVal > 0) params.insert(QStringLiteral("max"), QString::number(maxVal));
  if (viewAt > 0) params.insert(QStringLiteral("view_at"), QString::number(viewAt));
  if (ps > 0) params.insert(QStringLiteral("ps"), QString::number(ps));
  params.insert(QStringLiteral("business"), QStringLiteral("archive"));
  m_upstream->request(QStringLiteral("https://api.bilibili.com/x/web-interface/history/cursor"),
                      params, "GET",
                      [cb = std::move(cb)](const UpstreamResponse &r) { replyUpstreamJson(r, cb); });
}

void AccountApi::handleHistorySearch(const Params &q, Callback cb) {
  const QString keyword = q.value(QStringLiteral("keyword")).trimmed();
  if (keyword.isEmpty()) {
    if (cb) cb(false, -1, QStringLiteral("keyword 为必填参数"), {});
    return;
  }
  int pn = 1;
  QString err;
  if (!getIntParam(q, QStringLiteral("pn"), 1, 1, true, &pn, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  Params params;
  params.insert(QStringLiteral("pn"), QString::number(pn));
  params.insert(QStringLiteral("keyword"), keyword);
  params.insert(QStringLiteral("business"), QStringLiteral("all"));
  m_upstream->request(QStringLiteral("https://api.bilibili.com/x/web-interface/history/search"),
                      params, "GET",
                      [cb = std::move(cb)](const UpstreamResponse &r) { replyUpstreamJson(r, cb); });
}

void AccountApi::handleHistoryDelete(const Params &q, Callback cb) {
  const QString kid = q.value(QStringLiteral("kid")).trimmed();
  if (kid.isEmpty()) {
    if (cb) cb(false, -1, QStringLiteral("kid 为必填参数"), {});
    return;
  }
  QString sess, jct, err;
  if (!m_auth->requireLogin(&sess, &jct, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  Params params;
  params.insert(QStringLiteral("kid"), kid);
  params.insert(QStringLiteral("jsonp"), QStringLiteral("jsonp"));
  params.insert(QStringLiteral("csrf"), jct);
  m_upstream->webPost(QStringLiteral("https://api.bilibili.com/x/v2/history/delete"), params,
                      [cb = std::move(cb)](const UpstreamResponse &r) { replyUpstreamJson(r, cb); });
}

void AccountApi::handleToviewList(const Params &q, Callback cb) {
  int pn = 1, ps = 20;
  QString err;
  if (!getIntParam(q, QStringLiteral("pn"), 1, 1, true, &pn, &err) ||
      !getIntParam(q, QStringLiteral("ps"), 1, 20, true, &ps, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  if (ps > 50) ps = 50;
  Params params;
  params.insert(QStringLiteral("pn"), QString::number(pn));
  params.insert(QStringLiteral("ps"), QString::number(ps));
  m_upstream->request(QStringLiteral("https://api.bilibili.com/x/v2/history/toview"), params, "GET",
                      [cb = std::move(cb)](const UpstreamResponse &r) { replyUpstreamJson(r, cb); });
}

void AccountApi::handleToviewAdd(const Params &q, Callback cb) {
  qint64 aid = 0;
  QString bvid, err;
  if (!requireAidOrBvid(q, &aid, &bvid, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  QString sess, jct;
  if (!m_auth->requireLogin(&sess, &jct, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  Params params;
  params.insert(QStringLiteral("csrf"), jct);
  if (!bvid.isEmpty()) params.insert(QStringLiteral("bvid"), bvid);
  else params.insert(QStringLiteral("aid"), QString::number(aid));
  m_upstream->webPost(QStringLiteral("https://api.bilibili.com/x/v2/history/toview/add"), params,
                      [cb = std::move(cb)](const UpstreamResponse &r) { replyUpstreamJson(r, cb); });
}

void AccountApi::handleToviewDel(const Params &q, Callback cb) {
  qint64 aid = 0;
  QString err;
  if (!requireInt64Param(q, QStringLiteral("aid"), &aid, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  QString sess, jct;
  if (!m_auth->requireLogin(&sess, &jct, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  Params params;
  params.insert(QStringLiteral("csrf"), jct);
  params.insert(QStringLiteral("aid"), QString::number(aid));
  m_upstream->webPost(QStringLiteral("https://api.bilibili.com/x/v2/history/toview/del"), params,
                      [cb = std::move(cb)](const UpstreamResponse &r) { replyUpstreamJson(r, cb); });
}

void AccountApi::handlePlayerHeartbeat(const Params &q, Callback cb) {
  qint64 aid = 0, cid = 0;
  int playedTime = 0, videoDuration = 0;
  QString err;
  if (!getInt64Param(q, QStringLiteral("aid"), 1, 0, true, &aid, &err) ||
      !getInt64Param(q, QStringLiteral("cid"), 1, 0, true, &cid, &err) ||
      !getIntParam(q, QStringLiteral("played_time"), -1, 0, true, &playedTime, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  if (!q.value(QStringLiteral("video_duration")).isEmpty() &&
      !getIntParam(q, QStringLiteral("video_duration"), 1, 0, true, &videoDuration, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  const QString bvid = q.value(QStringLiteral("bvid"));
  if (bvid.isEmpty()) {
    if (cb) cb(false, -1, QStringLiteral("bvid 为必填参数"), {});
    return;
  }
  QString sess, jct;
  if (!m_auth->requireLogin(&sess, &jct, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  QString playType = q.value(QStringLiteral("play_type"));
  if (playType.isEmpty()) playType = (playedTime == -1) ? QStringLiteral("4") : QStringLiteral("0");
  QString videoType = q.value(QStringLiteral("type"));
  if (videoType.isEmpty()) videoType = QStringLiteral("3");

  Params params;
  params.insert(QStringLiteral("aid"), QString::number(aid));
  params.insert(QStringLiteral("cid"), QString::number(cid));
  params.insert(QStringLiteral("bvid"), bvid);
  params.insert(QStringLiteral("played_time"), QString::number(playedTime));
  params.insert(QStringLiteral("real_played_time"), QString::number(playedTime));
  params.insert(QStringLiteral("start_ts"), QString::number(QDateTime::currentSecsSinceEpoch()));
  params.insert(QStringLiteral("type"), videoType);
  params.insert(QStringLiteral("dt"), QStringLiteral("2"));
  params.insert(QStringLiteral("play_type"), playType);
  params.insert(QStringLiteral("csrf"), jct);
  if (videoDuration > 0) params.insert(QStringLiteral("video_duration"), QString::number(videoDuration));
  for (const char *k : {"sub_type", "epid", "sid"}) {
    const QString v = q.value(QLatin1String(k)).trimmed();
    if (!v.isEmpty()) params.insert(QLatin1String(k), v);
  }
  m_upstream->request(QStringLiteral("https://api.bilibili.com/x/click-interface/web/heartbeat"),
                      params, "POST",
                      [cb = std::move(cb)](const UpstreamResponse &r) { replyUpstreamJson(r, cb); });
}

void AccountApi::handleFavFolderList(const Params &q, Callback cb) {
  qint64 mid = 0;
  QString err;
  if (!requireInt64Param(q, QStringLiteral("mid"), &mid, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  Params params;
  params.insert(QStringLiteral("up_mid"), QString::number(mid));
  m_upstream->request(QStringLiteral("https://api.bilibili.com/x/v3/fav/folder/created/list-all"),
                      params, "GET",
                      [cb = std::move(cb)](const UpstreamResponse &r) { replyUpstreamJson(r, cb); });
}

void AccountApi::handleFavResourceList(const Params &q, Callback cb) {
  qint64 mediaId = 0;
  int pn = 1, ps = 20;
  QString err;
  if (!requireInt64Param(q, QStringLiteral("media_id"), &mediaId, &err) ||
      !getIntParam(q, QStringLiteral("pn"), 1, 1, true, &pn, &err) ||
      !getIntParam(q, QStringLiteral("ps"), 1, 20, true, &ps, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  Params params;
  params.insert(QStringLiteral("media_id"), QString::number(mediaId));
  params.insert(QStringLiteral("pn"), QString::number(pn));
  params.insert(QStringLiteral("ps"), QString::number(ps));
  params.insert(QStringLiteral("order"), QStringLiteral("mtime"));
  params.insert(QStringLiteral("type"), QStringLiteral("0"));
  m_upstream->request(QStringLiteral("https://api.bilibili.com/x/v3/fav/resource/list"), params,
                      "GET",
                      [cb = std::move(cb)](const UpstreamResponse &r) { replyUpstreamJson(r, cb); });
}

void AccountApi::handleFavStatus(const Params &q, Callback cb) {
  qint64 aid = 0;
  QString err;
  if (!requireInt64Param(q, QStringLiteral("aid"), &aid, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  Params params;
  params.insert(QStringLiteral("aid"), QString::number(aid));
  m_upstream->request(QStringLiteral("https://api.bilibili.com/x/v2/fav/video/favoured"), params,
                      "GET",
                      [cb = std::move(cb)](const UpstreamResponse &r) { replyUpstreamJson(r, cb); });
}

void AccountApi::handleFavToggle(const Params &q, Callback cb) {
  qint64 aid = 0;
  QString err;
  if (!requireInt64Param(q, QStringLiteral("aid"), &aid, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  const bool add = (q.value(QStringLiteral("action")) != QLatin1String("0"));
  qint64 mediaId = 0;
  if (!getInt64Param(q, QStringLiteral("media_id"), 1, 0, true, &mediaId, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }

  auto doDeal = [this, aid, add, cb](const QList<qint64> &mediaIds) {
    if (mediaIds.isEmpty()) {
      if (cb) {
        cb(false, -1, add ? QStringLiteral("未找到收藏夹") : QStringLiteral("未找到视频所在收藏夹"),
           {});
      }
      return;
    }
    QString sess, jct, authErr;
    if (!m_auth->requireLogin(&sess, &jct, &authErr)) {
      if (cb) cb(false, -1, authErr, {});
      return;
    }
    QStringList parts;
    for (qint64 id : mediaIds) {
      if (id > 0) parts.append(QString::number(id));
    }
    const QString joined = parts.join(QLatin1Char(','));
    if (joined.isEmpty()) {
      if (cb) cb(false, -1, QStringLiteral("收藏夹ID无效"), {});
      return;
    }
    Params params;
    params.insert(QStringLiteral("rid"), QString::number(aid));
    params.insert(QStringLiteral("type"), QStringLiteral("2"));
    params.insert(QStringLiteral("add_media_ids"), add ? joined : QString());
    params.insert(QStringLiteral("del_media_ids"), add ? QString() : joined);
    params.insert(QStringLiteral("csrf"), jct);
    m_upstream->webPost(QStringLiteral("https://api.bilibili.com/x/v3/fav/resource/deal"), params,
                        [cb](const UpstreamResponse &r) { replyUpstreamJson(r, cb); });
  };

  if (mediaId > 0) {
    doDeal({mediaId});
    return;
  }

  // 未传 media_id 时：先查当前登录用户 mid -> 再查收藏夹列表
  QPointer<AccountApi> self(this);
  m_upstream->request(
      QStringLiteral("https://api.bilibili.com/x/web-interface/nav"), {}, "GET",
      [self, aid, add, cb, doDeal](const UpstreamResponse &navResp) {
        if (!self) return;
        if (!navResp.networkOk) {
          if (cb) cb(false, -1, navResp.errorMessage, {});
          return;
        }
        QJsonObject root;
        if (!BiliUpstreamClient::parseBiliJson(navResp.body, &root)) {
          if (cb) cb(false, -1, QStringLiteral("登录信息解析失败"), {});
          return;
        }
        if (root.value(QStringLiteral("code")).toInt(-1) != 0) {
          const QString m = root.value(QStringLiteral("message")).toString();
          if (cb) cb(false, -1, m.isEmpty() ? QStringLiteral("登录信息请求失败") : m, {});
          return;
        }
        const QJsonObject data = root.value(QStringLiteral("data")).toObject();
        const qint64 mid = data.value(QStringLiteral("mid")).toVariant().toLongLong();
        if (mid <= 0 || !data.value(QStringLiteral("isLogin")).toBool(false)) {
          if (cb) cb(false, -101, QStringLiteral("未登录"), {});
          return;
        }

        Params fp;
        fp.insert(QStringLiteral("up_mid"), QString::number(mid));
        if (!add) {
          fp.insert(QStringLiteral("type"), QStringLiteral("2"));
          fp.insert(QStringLiteral("rid"), QString::number(aid));
        }
        self->m_upstream->request(
            QStringLiteral("https://api.bilibili.com/x/v3/fav/folder/created/list-all"), fp, "GET",
            [self, add, cb, doDeal](const UpstreamResponse &fResp) {
              if (!self) return;
              if (!fResp.networkOk) {
                if (cb) cb(false, -1, fResp.errorMessage, {});
                return;
              }
              QJsonObject fRoot;
              if (!BiliUpstreamClient::parseBiliJson(fResp.body, &fRoot)) {
                if (cb) cb(false, -1, QStringLiteral("收藏夹解析失败"), {});
                return;
              }
              if (fRoot.value(QStringLiteral("code")).toInt(-1) != 0) {
                const QString m = fRoot.value(QStringLiteral("message")).toString();
                if (cb) cb(false, -1, m.isEmpty() ? QStringLiteral("收藏夹列表请求失败") : m, {});
                return;
              }
              const QJsonArray list = fRoot.value(QStringLiteral("data"))
                                          .toObject()
                                          .value(QStringLiteral("list"))
                                          .toArray();
              QList<qint64> ids;
              for (const QJsonValue &v : list) {
                const QJsonObject fo = v.toObject();
                if (!add && fo.value(QStringLiteral("fav_state")).toInt() != 1) continue;
                qint64 id = fo.value(QStringLiteral("id")).toVariant().toLongLong();
                if (id <= 0) id = fo.value(QStringLiteral("fid")).toVariant().toLongLong();
                if (id > 0) ids.append(id);
              }
              if (add && !ids.isEmpty()) {
                doDeal({ids.first()});
              } else {
                doDeal(ids);
              }
            });
      });
}

void AccountApi::handleCoinStatus(const Params &q, Callback cb) {
  qint64 aid = 0;
  QString bvid, err;
  if (!requireAidOrBvid(q, &aid, &bvid, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  Params params;
  if (!bvid.isEmpty()) params.insert(QStringLiteral("bvid"), bvid);
  else params.insert(QStringLiteral("aid"), QString::number(aid));
  m_upstream->request(QStringLiteral("https://api.bilibili.com/x/web-interface/archive/coins"),
                      params, "GET",
                      [cb = std::move(cb)](const UpstreamResponse &r) { replyUpstreamJson(r, cb); });
}

void AccountApi::handleCoinAdd(const Params &q, Callback cb) {
  qint64 aid = 0;
  int multiply = 1;
  QString bvid, err;
  if (!requireAidOrBvid(q, &aid, &bvid, &err) ||
      !getIntParam(q, QStringLiteral("multiply"), 1, 1, true, &multiply, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  if (multiply > 2) multiply = 2;
  QString sess, buvid3, jct;
  if (!m_auth->requireRiskAuth(&sess, &buvid3, &jct, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  Params params;
  params.insert(QStringLiteral("multiply"), QString::number(multiply));
  params.insert(QStringLiteral("select_like"),
                q.value(QStringLiteral("select_like")) == QLatin1String("1") ? QStringLiteral("1")
                                                                              : QStringLiteral("0"));
  params.insert(QStringLiteral("csrf"), jct);
  if (!bvid.isEmpty()) params.insert(QStringLiteral("bvid"), bvid);
  else params.insert(QStringLiteral("aid"), QString::number(aid));
  m_upstream->webPost(QStringLiteral("https://api.bilibili.com/x/web-interface/coin/add"), params,
                      [cb = std::move(cb)](const UpstreamResponse &r) { replyUpstreamJson(r, cb); });
}

void AccountApi::handleLikeStatus(const Params &q, Callback cb) {
  qint64 aid = 0;
  QString bvid, err;
  if (!requireAidOrBvid(q, &aid, &bvid, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  Params params;
  if (!bvid.isEmpty()) params.insert(QStringLiteral("bvid"), bvid);
  else params.insert(QStringLiteral("aid"), QString::number(aid));
  m_upstream->request(
      QStringLiteral("https://api.bilibili.com/x/web-interface/archive/has/like"), params, "GET",
      [cb = std::move(cb)](const UpstreamResponse &resp) {
        if (!resp.networkOk) {
          if (cb) cb(false, -1, resp.errorMessage, {});
          return;
        }
        QJsonObject root;
        if (BiliUpstreamClient::parseBiliJson(resp.body, &root) &&
            root.value(QStringLiteral("code")).toInt(-1) == 0) {
          QJsonObject data;
          data.insert(QStringLiteral("liked"), root.value(QStringLiteral("data")).toInt(0));
          if (cb) cb(true, 0, QStringLiteral("success"), data);
          return;
        }
        replyUpstreamJson(resp, cb);
      });
}

void AccountApi::handleLikeToggle(const Params &q, Callback cb) {
  qint64 aid = 0;
  int likeVal = 1;
  QString bvid, err;
  if (!requireAidOrBvid(q, &aid, &bvid, &err) ||
      !getIntParam(q, QStringLiteral("like"), 1, 1, true, &likeVal, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  if (likeVal != 1 && likeVal != 2) likeVal = 1;
  QString sess, buvid3, jct;
  if (!m_auth->requireRiskAuth(&sess, &buvid3, &jct, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  Params params;
  params.insert(QStringLiteral("like"), QString::number(likeVal));
  params.insert(QStringLiteral("csrf"), jct);
  if (!bvid.isEmpty()) params.insert(QStringLiteral("bvid"), bvid);
  else params.insert(QStringLiteral("aid"), QString::number(aid));
  m_upstream->webPost(QStringLiteral("https://api.bilibili.com/x/web-interface/archive/like"),
                      params,
                      [cb = std::move(cb)](const UpstreamResponse &r) { replyUpstreamJson(r, cb); });
}

void AccountApi::handleUserFollowToggle(const Params &q, Callback cb) {
  qint64 mid = 0;
  QString err;
  if (!requireInt64Param(q, QStringLiteral("mid"), &mid, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  const bool follow = (q.value(QStringLiteral("action")) != QLatin1String("0"));
  QString sess, jct;
  if (!m_auth->requireLogin(&sess, &jct, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  Params params;
  params.insert(QStringLiteral("fid"), QString::number(mid));
  params.insert(QStringLiteral("act"), follow ? QStringLiteral("1") : QStringLiteral("2"));
  params.insert(QStringLiteral("re_src"), QStringLiteral("11"));
  params.insert(QStringLiteral("csrf"), jct);
  params.insert(QStringLiteral("csrf_token"), jct);
  m_upstream->webPost(
      QStringLiteral("https://api.bilibili.com/x/relation/modify"), params,
      [follow, cb = std::move(cb)](const UpstreamResponse &resp) {
        if (!resp.networkOk) {
          if (cb) cb(false, -1, resp.errorMessage, {});
          return;
        }
        QJsonObject root;
        if (BiliUpstreamClient::parseBiliJson(resp.body, &root) &&
            root.value(QStringLiteral("code")).toInt(-1) == 0) {
          QJsonObject data;
          data.insert(QStringLiteral("following"), follow);
          if (cb) cb(true, 0, QStringLiteral("success"), data);
          return;
        }
        replyUpstreamJson(resp, cb);
      });
}

} // namespace BiliBackend
