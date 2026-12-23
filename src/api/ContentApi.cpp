#include "api/ContentApi.h"
#include "api/AuthStore.h"
#include "api/ApiConfig.h"
#include "api/SubtitleService.h"
#include "api/UpstreamClient.h"

#include <QDateTime>
#include <QDebug>
#include <QJsonArray>
#include <QJsonDocument>
#include <QPointer>
#include <QSet>
#include <QVector>
#include <algorithm>
#include <memory>

namespace BiliBackend {

bool ContentApi::dispatch(const QString &path, const Params &q, Callback cb) {
  if (path == QLatin1String("/popular")) {
    handlePopular(q, std::move(cb));
    return true;
  }
  if (path == QLatin1String("/ranking")) {
    handleRanking(q, std::move(cb));
    return true;
  }
  if (path == QLatin1String("/popular/weekly/list")) {
    handleWeeklySeriesList(std::move(cb));
    return true;
  }
  if (path == QLatin1String("/popular/weekly/one")) {
    handleWeeklySeriesOne(q, std::move(cb));
    return true;
  }
  if (path == QLatin1String("/dynamic/feed")) {
    handleDynamicFeed(q, std::move(cb));
    return true;
  }
  if (path == QLatin1String("/search")) {
    handleSearch(q, std::move(cb));
    return true;
  }
  if (path == QLatin1String("/hot/search")) {
    handleHotSearch(q, std::move(cb));
    return true;
  }
  if (path == QLatin1String("/recommend")) {
    handleRecommend(q, std::move(cb));
    return true;
  }
  if (path == QLatin1String("/video/info")) {
    handleVideoInfo(q, std::move(cb));
    return true;
  }
  if (path == QLatin1String("/video/tags")) {
    handleVideoTags(q, std::move(cb));
    return true;
  }
  if (path == QLatin1String("/video/related")) {
    handleVideoRelated(q, std::move(cb));
    return true;
  }
  if (path == QLatin1String("/video/relation")) {
    handleVideoRelation(q, std::move(cb));
    return true;
  }
  if (path == QLatin1String("/video/playurl")) {
    handleVideoPlayurl(q, std::move(cb));
    return true;
  }
  if (path == QLatin1String("/video/player/info")) {
    handleVideoPlayerInfo(q, std::move(cb));
    return true;
  }
  if (path == QLatin1String("/video/danmaku")) {
    handleVideoDanmaku(q, std::move(cb));
    return true;
  }
  if (path == QLatin1String("/video/danmaku/config")) {
    handleVideoDanmakuConfig(q, std::move(cb));
    return true;
  }
  if (path == QLatin1String("/video/comments")) {
    handleVideoComments(q, std::move(cb));
    return true;
  }
  if (path == QLatin1String("/video/comments/replies")) {
    handleVideoCommentsReplies(q, std::move(cb));
    return true;
  }
  if (path == QLatin1String("/comment/like/toggle")) {
    handleCommentLikeToggle(q, std::move(cb));
    return true;
  }
  if (path == QLatin1String("/video/subtitle/list")) {
    handleVideoSubtitleList(q, std::move(cb));
    return true;
  }
  if (path == QLatin1String("/video/subtitle/ass")) {
    handleVideoSubtitleAss(q, std::move(cb));
    return true;
  }
  if (path == QLatin1String("/user/info")) {
    handleUserInfo(q, std::move(cb));
    return true;
  }
  if (path == QLatin1String("/user/videos")) {
    handleUserVideos(q, std::move(cb));
    return true;
  }
  if (path == QLatin1String("/user/search")) {
    handleUserSearch(q, std::move(cb));
    return true;
  }
  if (path == QLatin1String("/user/seasons")) {
    handleUserSeasons(q, std::move(cb));
    return true;
  }
  if (path == QLatin1String("/user/season/videos")) {
    handleUserSeasonVideos(q, std::move(cb));
    return true;
  }
  if (path == QLatin1String("/user/series/videos")) {
    handleUserSeriesVideos(q, std::move(cb));
    return true;
  }
  return false;
}


namespace {

qint64 jsonInt64(const QJsonObject &obj, const QStringList &keys) {
  for (const QString &key : keys) {
    const QJsonValue v = obj.value(key);
    if (v.isUndefined() || v.isNull()) continue;
    if (v.isDouble()) {
      const qint64 n = static_cast<qint64>(v.toDouble());
      if (n != 0) return n;
    } else if (v.isString()) {
      bool ok = false;
      const qint64 n = v.toString().trimmed().toLongLong(&ok);
      if (ok && n != 0) return n;
    }
  }
  return 0;
}

QString jsonStr(const QJsonObject &obj, const QStringList &keys) {
  for (const QString &key : keys) {
    const QJsonValue v = obj.value(key);
    if (v.isString()) {
      const QString s = v.toString().trimmed();
      if (!s.isEmpty()) return s;
    } else if (v.isDouble() && v.toDouble() > 0) {
      return QString::number(static_cast<qint64>(v.toDouble()));
    }
  }
  return QString();
}

int partCountFromObject(const QJsonObject &obj) {
  const qint64 c = jsonInt64(
      obj, {QStringLiteral("videos"), QStringLiteral("page_count"), QStringLiteral("pages_count"),
            QStringLiteral("part_count"), QStringLiteral("parts")});
  if (c > 0) return static_cast<int>(c);
  const QJsonValue pages = obj.value(QStringLiteral("pages"));
  if (pages.isArray() && !pages.toArray().isEmpty()) {
    return pages.toArray().size();
  }
  if (pages.isDouble() && pages.toInt() > 0) {
    return pages.toInt();
  }
  return 0;
}

int recommendPartCount(const QJsonObject &item) {
  int c = partCountFromObject(item);
  if (c > 0) return c;
  for (const char *k : {"archive", "arc", "video"}) {
    const QJsonValue nv = item.value(QLatin1String(k));
    if (nv.isObject()) {
      c = partCountFromObject(nv.toObject());
      if (c > 0) return c;
    }
  }
  return 0;
}

bool recommendIdentity(const QJsonObject &item, qint64 *aidOut, QString *bvidOut) {
  const QString bvid = jsonStr(item, {QStringLiteral("bvid"), QStringLiteral("bvid_str")});
  const QString gotoType = jsonStr(item, {QStringLiteral("goto"), QStringLiteral("card_goto")});
  qint64 aid = jsonInt64(item, {QStringLiteral("aid")});
  if (aid <= 0 && (gotoType.isEmpty() || gotoType == QLatin1String("av") ||
                   gotoType == QLatin1String("video"))) {
    aid = jsonInt64(item, {QStringLiteral("id")});
  }
  if (aid <= 0) {
    bool ok = false;
    const qint64 p = jsonStr(item, {QStringLiteral("param")}).toLongLong(&ok);
    if (ok && p > 0) aid = p;
  }
  if (bvid.isEmpty() && aid <= 0) return false;
  if (bvid.isEmpty() && !gotoType.isEmpty() && gotoType != QLatin1String("av") &&
      gotoType != QLatin1String("video")) {
    return false;
  }
  *aidOut = aid;
  *bvidOut = bvid;
  return true;
}

QJsonObject normalizeUserCardInfo(const QJsonObject &cardResp, bool *okOut) {
  const QJsonObject data = cardResp.value(QStringLiteral("data")).toObject();
  const QJsonObject card = data.value(QStringLiteral("card")).toObject();
  if (card.isEmpty()) {
    *okOut = false;
    return {};
  }
  QJsonObject res;
  for (const char *k : {"mid", "name", "face", "sign", "level_info", "pendant", "nameplate", "vip",
                        "Official", "official_verify"}) {
    if (card.contains(QLatin1String(k))) res.insert(QLatin1String(k), card.value(QLatin1String(k)));
  }
  if (card.contains(QStringLiteral("Official")))
    res.insert(QStringLiteral("official"), card.value(QStringLiteral("Official")));
  if (data.contains(QStringLiteral("follower")))
    res.insert(QStringLiteral("follower"), data.value(QStringLiteral("follower")));
  if (data.contains(QStringLiteral("following")))
    res.insert(QStringLiteral("is_following"), data.value(QStringLiteral("following")));
  if (data.contains(QStringLiteral("archive_count")))
    res.insert(QStringLiteral("archive_count"), data.value(QStringLiteral("archive_count")));
  if (data.contains(QStringLiteral("like_num")))
    res.insert(QStringLiteral("like_num"), data.value(QStringLiteral("like_num")));
  *okOut = true;
  return res;
}

QJsonObject normalizeUserSpaceAppInfo(const QJsonObject &spaceResp, bool *okOut) {
  const QJsonObject data = spaceResp.value(QStringLiteral("data")).toObject();
  const QJsonObject card = data.value(QStringLiteral("card")).toObject();
  if (card.isEmpty()) {
    *okOut = false;
    return {};
  }
  QJsonObject res;
  for (const char *k : {"mid", "name", "face", "sign", "level_info", "pendant", "vip",
                        "official_verify", "nameplate", "relation"}) {
    if (card.contains(QLatin1String(k))) res.insert(QLatin1String(k), card.value(QLatin1String(k)));
  }
  if (card.contains(QStringLiteral("fans")))
    res.insert(QStringLiteral("follower"), card.value(QStringLiteral("fans")));
  if (card.contains(QStringLiteral("attention")))
    res.insert(QStringLiteral("following"), card.value(QStringLiteral("attention")));
  if (data.value(QStringLiteral("relation")).isDouble()) {
    const int rel = data.value(QStringLiteral("relation")).toInt();
    res.insert(QStringLiteral("relation_attribute"), rel);
    res.insert(QStringLiteral("is_following"),
               rel == 2 || rel == 6 || rel == 128 || rel == 129 || rel == 130);
  }
  *okOut = true;
  return res;
}

bool userInfoNeedsFallback(const QJsonObject &resp) {
  if (resp.value(QStringLiteral("code")).toInt(0) != 0) return true;
  const QJsonObject data = resp.value(QStringLiteral("data")).toObject();
  if (data.isEmpty()) return true;
  return data.value(QStringLiteral("name")).toString().trimmed().isEmpty() &&
         data.value(QStringLiteral("uname")).toString().trimmed().isEmpty() &&
         data.value(QStringLiteral("face")).toString().trimmed().isEmpty();
}

QJsonObject userInfoRespFromData(const QJsonObject &data) {
  QJsonObject r;
  r.insert(QStringLiteral("code"), 0);
  r.insert(QStringLiteral("message"), QStringLiteral("0"));
  r.insert(QStringLiteral("data"), data);
  return r;
}

QJsonArray filterListByMetaMid(const QJsonArray &items, qint64 mid) {
  if (mid <= 0) return items;
  QJsonArray out;
  for (const QJsonValue &v : items) {
    const QJsonObject meta = v.toObject().value(QStringLiteral("meta")).toObject();
    const qint64 metaMid = jsonInt64(meta, {QStringLiteral("mid")});
    if (metaMid > 0 && metaMid != mid) continue;
    out.append(v);
  }
  return out;
}

qint64 videoItemTimestamp(const QJsonObject &obj) {
  qint64 t = jsonInt64(
      obj, {QStringLiteral("pubdate"), QStringLiteral("ctime"), QStringLiteral("created")});
  if (t > 0) return t;
  const QJsonObject arc = obj.value(QStringLiteral("archive")).toObject();
  return jsonInt64(
      arc, {QStringLiteral("pubdate"), QStringLiteral("ctime"), QStringLiteral("created")});
}

} // namespace

// ==================== 推荐 / 热门 / 排行 / 动态 / 搜索 ====================

void ContentApi::handlePopular(const Params &q, Callback cb) {
  int pn = 1, ps = 20;
  QString err;
  if (!getIntParam(q, QStringLiteral("pn"), 1, 1, true, &pn, &err) ||
      !getIntParam(q, QStringLiteral("ps"), 1, 20, true, &ps, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  Params params;
  params.insert(QStringLiteral("pn"), QString::number(pn));
  params.insert(QStringLiteral("ps"), QString::number(ps));
  m_upstream->wbiRequest(
      QStringLiteral("https://api.bilibili.com/x/web-interface/popular"), params, "GET",
      [cb = std::move(cb)](const UpstreamResponse &r) { replyUpstreamJson(r, cb); });
}

void ContentApi::handleRanking(const Params &q, Callback cb) {
  int rid = 0;
  QString err;
  if (!getIntParam(q, QStringLiteral("rid"), 0, 0, true, &rid, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  QString typ = q.value(QStringLiteral("type"));
  if (typ.isEmpty()) typ = QStringLiteral("all");
  Params params;
  params.insert(QStringLiteral("rid"), QString::number(rid));
  params.insert(QStringLiteral("type"), typ);
  m_upstream->wbiRequest(
      QStringLiteral("https://api.bilibili.com/x/web-interface/ranking/v2"), params, "GET",
      [cb = std::move(cb)](const UpstreamResponse &r) { replyUpstreamJson(r, cb); });
}

void ContentApi::handleWeeklySeriesList(Callback cb) {
  m_upstream->request(
      QStringLiteral("https://api.bilibili.com/x/web-interface/popular/series/list"), {}, "GET",
      [cb = std::move(cb)](const UpstreamResponse &r) { replyUpstreamJson(r, cb); });
}

void ContentApi::handleWeeklySeriesOne(const Params &q, Callback cb) {
  int number = 0;
  QString err;
  if (!getIntParam(q, QStringLiteral("number"), 1, 0, false, &number, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  Params params;
  params.insert(QStringLiteral("number"), QString::number(number));
  m_upstream->wbiRequest(
      QStringLiteral("https://api.bilibili.com/x/web-interface/popular/series/one"), params, "GET",
      [cb = std::move(cb)](const UpstreamResponse &r) { replyUpstreamJson(r, cb); });
}

void ContentApi::handleDynamicFeed(const Params &q, Callback cb) {
  bool valid = true;
  QString err;
  const qint64 hostMid = getInt64Optional(q, {QStringLiteral("host_mid")}, &valid, &err);
  if (!valid) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  QString typ = q.value(QStringLiteral("type")).trimmed();
  if (typ.isEmpty()) typ = QStringLiteral("all");
  const QString offset = q.value(QStringLiteral("offset")).trimmed();

  Params params;
  params.insert(QStringLiteral("type"), typ);
  params.insert(QStringLiteral("platform"), QStringLiteral("web"));
  params.insert(QStringLiteral("features"), QString::fromLatin1(kDynamicFeatures));
  params.insert(QStringLiteral("web_location"), QStringLiteral("333.1365"));
  if (!offset.isEmpty()) params.insert(QStringLiteral("offset"), offset);
  if (hostMid > 0) params.insert(QStringLiteral("host_mid"), QString::number(hostMid));

  const QString url =
      hostMid > 0 ? QStringLiteral("https://api.bilibili.com/x/polymer/web-dynamic/v1/feed/space")
                  : QStringLiteral("https://api.bilibili.com/x/polymer/web-dynamic/v1/feed/all");
  m_upstream->request(url, params, "GET",
                      [cb = std::move(cb)](const UpstreamResponse &r) { replyUpstreamJson(r, cb); });
}

void ContentApi::handleSearch(const Params &q, Callback cb) {
  const QString keyword = q.value(QStringLiteral("keyword"));
  if (keyword.isEmpty()) {
    if (cb) cb(false, -1, QStringLiteral("keyword 不能为空"), {});
    return;
  }
  int page = 1, pageSize = 20;
  QString err;
  if (!getIntParam(q, QStringLiteral("page"), 1, 1, true, &page, &err) ||
      !getIntParam(q, QStringLiteral("page_size"), 1, 20, true, &pageSize, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  Params params;
  params.insert(QStringLiteral("search_type"), QStringLiteral("video"));
  params.insert(QStringLiteral("keyword"), keyword);
  params.insert(QStringLiteral("page"), QString::number(page));
  params.insert(QStringLiteral("page_size"), QString::number(pageSize));
  m_upstream->wbiRequest(
      QStringLiteral("https://api.bilibili.com/x/web-interface/wbi/search/type"), params, "GET",
      [cb = std::move(cb)](const UpstreamResponse &r) { replyUpstreamJson(r, cb); });
}

void ContentApi::handleHotSearch(const Params &q, Callback cb) {
  int limit = 10;
  QString err;
  if (!getIntParam(q, QStringLiteral("limit"), 1, 10, true, &limit, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  Params params;
  params.insert(QStringLiteral("limit"), QString::number(limit));
  m_upstream->request(QStringLiteral("https://api.bilibili.com/x/web-interface/search/square"),
                      params, "GET",
                      [cb = std::move(cb)](const UpstreamResponse &r) { replyUpstreamJson(r, cb); });
}

void ContentApi::handleRecommend(const Params &q, Callback cb) {
  int freshType = 3;
  int ps = 14;
  int freshIdx = 0;
  QString err;
  if (!getIntParam(q, QStringLiteral("fresh_type"), 0, 3, true, &freshType, &err) ||
      !getIntParam(q, QStringLiteral("ps"), 1, 14, true, &ps, &err) ||
      !getIntParam(q, QStringLiteral("fresh_idx"), 0, 0, true, &freshIdx, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  ps = qBound(1, ps, 30);
  if (freshIdx <= 0) {
    freshIdx = ++m_recommendFreshIdx;
  } else if (freshIdx > m_recommendFreshIdx) {
    m_recommendFreshIdx = freshIdx;
  }

  Params params;
  params.insert(QStringLiteral("fresh_type"), QString::number(freshType));
  params.insert(QStringLiteral("fresh_idx"), QString::number(freshIdx));
  params.insert(QStringLiteral("fresh_idx_1h"), QString::number(freshIdx));
  params.insert(QStringLiteral("brush"), QString::number(freshIdx));
  params.insert(QStringLiteral("ps"), QString::number(ps));
  params.insert(QStringLiteral("feed_version"), QStringLiteral("V8"));
  params.insert(QStringLiteral("y_num"), QStringLiteral("4"));
  params.insert(QStringLiteral("fetch_row"), QString::number(1 + (freshIdx - 1) * 3));

  QPointer<ContentApi> self(this);
  auto sharedCb = std::make_shared<Callback>(std::move(cb));

  auto sendRequest = [self, params, sharedCb]() {
    if (!self) return;
    self->m_upstream->wbiRequest(
        QStringLiteral("https://api.bilibili.com/x/web-interface/wbi/index/top/feed/rcmd"), params,
        "GET", [self, sharedCb](const UpstreamResponse &resp) mutable {
          Callback cb = std::move(*sharedCb);
          if (!resp.networkOk) {
            if (cb) cb(false, resp.networkError ? resp.networkError : -1, resp.errorMessage, {});
            return;
          }
          QJsonObject root;
          if (!BiliUpstreamClient::parseBiliJson(resp.body, &root) ||
              root.value(QStringLiteral("code")).toInt(-1) != 0) {
            replyUpstreamJson(resp, cb);
            return;
          }
          QJsonObject data = root.value(QStringLiteral("data")).toObject();
          const QString msg = root.value(QStringLiteral("message")).toString();

          // 过滤非视频卡片（ad / login_card / live 等无 bvid 项），并按需补齐前 12 条视频的分P数量
          struct Target {
            QString listKey;
            int index = 0;
            qint64 aid = 0;
            QString bvid;
          };
          QVector<Target> targets;
          const QStringList listKeys = {QStringLiteral("item"), QStringLiteral("items"),
                                        QStringLiteral("list"), QStringLiteral("result")};
          for (const QString &lk : listKeys) {
            if (!data.value(lk).isArray()) continue;
            const QJsonArray rawArr = data.value(lk).toArray();
            QJsonArray filtered;
            bool mutated = false;
            for (int i = 0; i < rawArr.size(); ++i) {
              if (!rawArr.at(i).isObject()) {
                mutated = true;
                continue;
              }
              QJsonObject item = rawArr.at(i).toObject();
              const QString goTo = item.value(QStringLiteral("goto")).toString().trimmed();
              const QString bvidVal = item.value(QStringLiteral("bvid")).toString().trimmed();
              if (bvidVal.isEmpty() || (!goTo.isEmpty() && goTo != QLatin1String("av"))) {
                mutated = true;
                continue;
              }
              const int outIdx = filtered.size();
              const int existing = recommendPartCount(item);
              if (existing > 0) {
                item.insert(QStringLiteral("videos"), existing);
                item.insert(QStringLiteral("part_count"), existing);
                item.insert(QStringLiteral("page_count"), existing);
                filtered.append(item);
                mutated = true;
                continue;
              }
              filtered.append(item);
              if (targets.size() >= 12) continue;
              qint64 aid = 0;
              QString bvid;
              if (recommendIdentity(item, &aid, &bvid)) {
                targets.append({lk, outIdx, aid, bvid});
              }
            }
            if (mutated) data.insert(lk, filtered);
          }

          if (targets.isEmpty() || !self) {
            if (cb) cb(true, 0, msg, data);
            return;
          }

          struct EnrichCtx {
            QJsonObject data;
            QString msg;
            QVector<Target> targets;
            int nextIdx = 0;
            int inFlight = 0;
            Callback cb;
            bool done = false;
          };
          auto ctx = std::make_shared<EnrichCtx>();
          ctx->data = data;
          ctx->msg = msg;
          ctx->targets = targets;
          ctx->cb = std::move(cb);

          auto launchNext = std::make_shared<std::function<void()>>();
          std::weak_ptr<std::function<void()>> weakLaunch(launchNext);
          *launchNext = [self, ctx, weakLaunch]() {
            auto launchNext = weakLaunch.lock();
            if (!launchNext) return;
            if (ctx->done) return;
            while (self && ctx->inFlight < 4 && ctx->nextIdx < ctx->targets.size()) {
              const Target t = ctx->targets.at(ctx->nextIdx++);
              ++ctx->inFlight;
              Params p;
              if (t.aid > 0) p.insert(QStringLiteral("aid"), QString::number(t.aid));
              if (!t.bvid.isEmpty()) p.insert(QStringLiteral("bvid"), t.bvid);
              self->m_upstream->request(
                  QStringLiteral("https://api.bilibili.com/x/web-interface/view"), p, "GET",
                  [ctx, t, launchNext](const UpstreamResponse &vr) {
                    if (ctx->done) return;
                    if (vr.canceled) {
                      ctx->done = true;
                      auto callback = std::move(ctx->cb);
                      ctx->cb = {};
                      if (callback) callback(false, vr.networkError, vr.errorMessage, {});
                      return;
                    }
                    if (vr.networkOk) {
                      QJsonObject vRoot;
                      if (BiliUpstreamClient::parseBiliJson(vr.body, &vRoot) &&
                          vRoot.value(QStringLiteral("code")).toInt(-1) == 0) {
                        const int count = partCountFromObject(
                            vRoot.value(QStringLiteral("data")).toObject());
                        if (count > 0) {
                          QJsonArray arr = ctx->data.value(t.listKey).toArray();
                          if (t.index >= 0 && t.index < arr.size()) {
                            QJsonObject item = arr.at(t.index).toObject();
                            item.insert(QStringLiteral("videos"), count);
                            item.insert(QStringLiteral("part_count"), count);
                            item.insert(QStringLiteral("page_count"), count);
                            arr[t.index] = item;
                            ctx->data.insert(t.listKey, arr);
                          }
                        }
                      }
                    }
                    --ctx->inFlight;
                    (*launchNext)();
                  });
            }
            if (ctx->inFlight == 0 && (ctx->nextIdx >= ctx->targets.size() || !self)) {
              ctx->done = true;
              auto callback = std::move(ctx->cb);
              ctx->cb = {};
              if (callback) callback(true, 0, ctx->msg, ctx->data);
            }
          };
          (*launchNext)();
        });
  };

  // 未登录刷新推荐依赖 buvid3 Cookie；若尚未获取到则先通过 spi 补齐后再请求
  if (m_auth && m_auth->snapshot().buvid3.isEmpty()) {
    m_auth->ensureBuvid3Async(m_upstream->nam(), std::move(sendRequest));
    return;
  }
  sendRequest();
}

// ==================== 视频详情 / 播放地址 / 弹幕 / 评论 / 字幕 / 合并 ====================

void ContentApi::handleVideoInfo(const Params &q, Callback cb) {
  qint64 aid = 0;
  QString bvid, err;
  if (!requireAidOrBvid(q, &aid, &bvid, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  Params params;
  if (aid > 0) params.insert(QStringLiteral("aid"), QString::number(aid));
  if (!bvid.isEmpty()) params.insert(QStringLiteral("bvid"), bvid);
  m_upstream->request(QStringLiteral("https://api.bilibili.com/x/web-interface/view"), params,
                      "GET",
                      [cb = std::move(cb)](const UpstreamResponse &r) { replyUpstreamJson(r, cb); });
}

void ContentApi::handleVideoTags(const Params &q, Callback cb) {
  qint64 aid = 0;
  QString bvid, err;
  if (!requireAidOrBvid(q, &aid, &bvid, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  Params params;
  if (aid > 0) params.insert(QStringLiteral("aid"), QString::number(aid));
  if (!bvid.isEmpty()) params.insert(QStringLiteral("bvid"), bvid);
  m_upstream->request(QStringLiteral("https://api.bilibili.com/x/web-interface/view/detail/tag"),
                      params, "GET",
                      [cb = std::move(cb)](const UpstreamResponse &r) {
                        replyUpstreamListWrapped(r, cb);
                      });
}

void ContentApi::handleVideoRelated(const Params &q, Callback cb) {
  qint64 aid = 0;
  QString bvid, err;
  if (!requireAidOrBvid(q, &aid, &bvid, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  Params params;
  if (aid > 0) params.insert(QStringLiteral("aid"), QString::number(aid));
  if (!bvid.isEmpty()) params.insert(QStringLiteral("bvid"), bvid);
  m_upstream->request(QStringLiteral("https://api.bilibili.com/x/web-interface/archive/related"),
                      params, "GET",
                      [cb = std::move(cb)](const UpstreamResponse &r) {
                        replyUpstreamListWrapped(r, cb);
                      });
}

void ContentApi::handleVideoRelation(const Params &q, Callback cb) {
  qint64 aid = 0;
  QString bvid, err;
  if (!requireAidOrBvid(q, &aid, &bvid, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  Params params;
  if (aid > 0) params.insert(QStringLiteral("aid"), QString::number(aid));
  if (!bvid.isEmpty()) params.insert(QStringLiteral("bvid"), bvid);
  m_upstream->request(QStringLiteral("https://api.bilibili.com/x/web-interface/archive/relation"),
                      params, "GET",
                      [cb = std::move(cb)](const UpstreamResponse &r) { replyUpstreamJson(r, cb); });
}

void ContentApi::handleVideoPlayurl(const Params &q, Callback cb) {
  qint64 aid = 0, cid = 0;
  int qn = 64, fnval = 1;
  QString err;
  if (!requireInt64Param(q, QStringLiteral("aid"), &aid, &err) ||
      !requireInt64Param(q, QStringLiteral("cid"), &cid, &err) ||
      !getIntParam(q, QStringLiteral("qn"), 0, 64, true, &qn, &err) ||
      !getIntParam(q, QStringLiteral("fnval"), 0, 1, false, &fnval, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  if (qn <= 0) qn = 32;
  if (fnval <= 0) fnval = 4048;
  QString platform = q.value(QStringLiteral("platform"));
  if (platform.isEmpty()) platform = QStringLiteral("pc");

  static const QSet<int> kAllowedQn = {16, 32, 64, 80, 112, 116, 120, 125};
  if (!kAllowedQn.contains(qn)) qn = 32;

  Params params;
  params.insert(QStringLiteral("avid"), QString::number(aid));
  params.insert(QStringLiteral("cid"), QString::number(cid));
  params.insert(QStringLiteral("qn"), QString::number(qn));
  params.insert(QStringLiteral("type"), QString());
  params.insert(QStringLiteral("otype"), QStringLiteral("json"));
  params.insert(QStringLiteral("fourk"), QStringLiteral("1"));
  params.insert(QStringLiteral("fnver"), QStringLiteral("0"));
  params.insert(QStringLiteral("fnval"), QString::number(fnval));
  params.insert(QStringLiteral("platform"), platform);
  params.insert(QStringLiteral("gaia_source"), QStringLiteral("pre-load"));
  params.insert(QStringLiteral("isGaiaAvoided"), QStringLiteral("true"));
  params.insert(QStringLiteral("web_location"), QStringLiteral("1315873"));
  params.insert(QStringLiteral("try_look"), QStringLiteral("1"));
  params.insert(QStringLiteral("dm_img_list"), QStringLiteral("[]"));
  params.insert(QStringLiteral("dm_img_str"), QString());
  params.insert(QStringLiteral("dm_cover_img_str"), QString());
  params.insert(QStringLiteral("dm_img_inter"), QStringLiteral("{}"));
  params.insert(QStringLiteral("cur_language"), QString());

  m_upstream->wbiRequest(
      QStringLiteral("https://api.bilibili.com/x/player/wbi/playurl"), params, "GET",
      [cb = std::move(cb)](const UpstreamResponse &resp) {
        if (!resp.networkOk) {
          if (cb) cb(false, resp.networkError ? resp.networkError : -1, resp.errorMessage, {});
          return;
        }
        QJsonObject root;
        if (!BiliUpstreamClient::parseBiliJson(resp.body, &root)) {
          if (cb) cb(false, -1, QStringLiteral("解析播放地址响应失败"), {});
          return;
        }
        const int code = root.value(QStringLiteral("code")).toInt(0);
        const QString msg = root.value(QStringLiteral("message")).toString();
        QJsonObject data = root.value(QStringLiteral("data")).toObject();
        if (code == 0 && !data.isEmpty()) {
          QSet<int> allowed;
          const QJsonArray aq = data.value(QStringLiteral("accept_quality")).toArray();
          for (const QJsonValue &v : aq) {
            const int qv = v.toInt();
            if (qv > 0) allowed.insert(qv);
          }
          if (data.value(QStringLiteral("support_formats")).isArray()) {
            QJsonArray filtered;
            for (const QJsonValue &v : data.value(QStringLiteral("support_formats")).toArray()) {
              const QJsonObject fo = v.toObject();
              const int qv = fo.value(QStringLiteral("quality")).toInt();
              const int canWatch = fo.value(QStringLiteral("can_watch_qn_reason")).toInt();
              const int limit = fo.value(QStringLiteral("limit_watch_reason")).toInt();
              if (qv <= 0) continue;
              if (canWatch != 0 || limit != 0) {
                allowed.remove(qv);
                continue;
              }
              filtered.append(fo);
            }
            data.insert(QStringLiteral("support_formats"), filtered);
          }
          if (!aq.isEmpty()) {
            QJsonArray newAq;
            for (const QJsonValue &v : aq) {
              if (allowed.contains(v.toInt())) newAq.append(v);
            }
            if (!newAq.isEmpty()) data.insert(QStringLiteral("accept_quality"), newAq);
          }
        }
        if (cb) cb(code == 0, code, msg, data);
      });
}

void ContentApi::handleVideoPlayerInfo(const Params &q, Callback cb) {
  qint64 aid = 0, cid = 0;
  QString err;
  if (!requireInt64Param(q, QStringLiteral("aid"), &aid, &err) ||
      !requireInt64Param(q, QStringLiteral("cid"), &cid, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  Params params;
  params.insert(QStringLiteral("aid"), QString::number(aid));
  params.insert(QStringLiteral("cid"), QString::number(cid));
  const QString bvid = q.value(QStringLiteral("bvid"));
  if (!bvid.isEmpty()) params.insert(QStringLiteral("bvid"), bvid);
  m_upstream->wbiRequest(
      QStringLiteral("https://api.bilibili.com/x/player/wbi/v2"), params, "GET",
      [cb = std::move(cb)](const UpstreamResponse &r) { replyUpstreamJson(r, cb); });
}

void ContentApi::handleVideoDanmaku(const Params &q, Callback cb) {
  qint64 cid = 0;
  int segment = 1;
  QString err;
  if (!requireInt64Param(q, QStringLiteral("cid"), &cid, &err) ||
      !getIntParam(q, QStringLiteral("segment"), 1, 1, true, &segment, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  Params params;
  params.insert(QStringLiteral("type"), QStringLiteral("1"));
  params.insert(QStringLiteral("oid"), QString::number(cid));
  params.insert(QStringLiteral("segment_index"), QString::number(segment));
  m_upstream->rawGet(
      QStringLiteral("https://api.bilibili.com/x/v2/dm/web/seg.so"), params,
      [cid, segment, cb = std::move(cb)](const UpstreamResponse &r) {
        if (!r.networkOk) {
          if (cb) cb(false, -1, r.errorMessage, {});
          return;
        }
        QJsonObject data;
        data.insert(QStringLiteral("cid"), cid);
        data.insert(QStringLiteral("segment"), segment);
        data.insert(QStringLiteral("size"), r.body.size());
        data.insert(QStringLiteral("note"),
                    QStringLiteral("弹幕数据为 Protobuf 二进制格式，需使用专用解析器"));
        if (cb) cb(true, 0, QStringLiteral("success"), data);
      });
}

void ContentApi::handleVideoDanmakuConfig(const Params &q, Callback cb) {
  qint64 oid = 0, pid = 0;
  QString err;
  if (!requireInt64Param(q, QStringLiteral("oid"), &oid, &err) ||
      !getInt64Param(q, QStringLiteral("pid"), 1, 0, true, &pid, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  Params params;
  params.insert(QStringLiteral("type"), QStringLiteral("1"));
  params.insert(QStringLiteral("oid"), QString::number(oid));
  if (pid > 0) params.insert(QStringLiteral("pid"), QString::number(pid));
  m_upstream->request(QStringLiteral("https://api.bilibili.com/x/v2/dm/web/view"), params, "GET",
                      [cb = std::move(cb)](const UpstreamResponse &r) { replyUpstreamJson(r, cb); });
}

void ContentApi::handleVideoComments(const Params &q, Callback cb) {
  qint64 oid = 0;
  int typ = 1, sortVal = 0, pn = 1, ps = 20;
  QString err;
  if (!requireInt64Param(q, QStringLiteral("oid"), &oid, &err) ||
      !getIntParam(q, QStringLiteral("type"), 0, 1, true, &typ, &err) ||
      !getIntParam(q, QStringLiteral("sort"), 0, 0, true, &sortVal, &err) ||
      !getIntParam(q, QStringLiteral("pn"), 1, 1, true, &pn, &err) ||
      !getIntParam(q, QStringLiteral("ps"), 1, 20, true, &ps, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  QString paginationStr = q.value(QStringLiteral("pagination_str")).trimmed();
  const QString offset = q.value(QStringLiteral("offset")).trimmed();
  if (paginationStr.isEmpty() && !offset.isEmpty()) {
    QJsonObject o;
    o.insert(QStringLiteral("offset"), offset);
    paginationStr = QString::fromUtf8(QJsonDocument(o).toJson(QJsonDocument::Compact));
  }
  const int defaultMode = (sortVal == 0) ? 2 : 3;
  int mode = defaultMode;
  if (!getIntParam(q, QStringLiteral("mode"), 0, defaultMode, true, &mode, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  if (mode != 2 && mode != 3) mode = defaultMode;

  const bool useMain = m_auth->snapshot().sessdata.isEmpty() || !paginationStr.isEmpty();
  if (useMain) {
    Params params;
    params.insert(QStringLiteral("type"), QString::number(typ));
    params.insert(QStringLiteral("oid"), QString::number(oid));
    params.insert(QStringLiteral("mode"), QString::number(mode));
    params.insert(QStringLiteral("ps"), QString::number(ps));
    params.insert(QStringLiteral("plat"), QStringLiteral("1"));
    params.insert(QStringLiteral("web_location"), QStringLiteral("1315875"));
    params.insert(QStringLiteral("pagination_str"),
                  paginationStr.isEmpty() ? QStringLiteral("{\"offset\":\"\"}") : paginationStr);
    m_upstream->wbiRequest(QStringLiteral("https://api.bilibili.com/x/v2/reply/wbi/main"), params,
                           "GET", [cb = std::move(cb)](const UpstreamResponse &r) {
                             replyUpstreamJson(r, cb);
                           });
  } else {
    Params params;
    params.insert(QStringLiteral("type"), QString::number(typ));
    params.insert(QStringLiteral("oid"), QString::number(oid));
    params.insert(QStringLiteral("sort"), QString::number(sortVal));
    params.insert(QStringLiteral("ps"), QString::number(ps));
    params.insert(QStringLiteral("pn"), QString::number(pn));
    m_upstream->request(QStringLiteral("https://api.bilibili.com/x/v2/reply"), params, "GET",
                        [cb = std::move(cb)](const UpstreamResponse &r) {
                          replyUpstreamJson(r, cb);
                        });
  }
}

void ContentApi::handleVideoCommentsReplies(const Params &q, Callback cb) {
  qint64 oid = 0, root = 0;
  int typ = 1, pn = 1, ps = 20;
  QString err;
  if (!requireInt64Param(q, QStringLiteral("oid"), &oid, &err) ||
      !requireInt64Param(q, QStringLiteral("root"), &root, &err) ||
      !getIntParam(q, QStringLiteral("type"), 0, 1, true, &typ, &err) ||
      !getIntParam(q, QStringLiteral("pn"), 1, 1, true, &pn, &err) ||
      !getIntParam(q, QStringLiteral("ps"), 1, 20, true, &ps, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  Params params;
  params.insert(QStringLiteral("type"), QString::number(typ));
  params.insert(QStringLiteral("oid"), QString::number(oid));
  params.insert(QStringLiteral("root"), QString::number(root));
  params.insert(QStringLiteral("sort"), QStringLiteral("1"));
  params.insert(QStringLiteral("ps"), QString::number(ps));
  params.insert(QStringLiteral("pn"), QString::number(pn));
  QString sess, jct;
  if (m_auth->requireLogin(&sess, &jct, nullptr) && !jct.isEmpty()) {
    params.insert(QStringLiteral("csrf"), jct);
  }
  m_upstream->request(QStringLiteral("https://api.bilibili.com/x/v2/reply/reply"), params, "GET",
                      [cb = std::move(cb)](const UpstreamResponse &r) { replyUpstreamJson(r, cb); });
}

void ContentApi::handleCommentLikeToggle(const Params &q, Callback cb) {
  qint64 oid = 0, rpid = 0;
  int typ = 1, action = 1;
  QString err;
  if (!requireInt64Param(q, QStringLiteral("oid"), &oid, &err) ||
      !requireInt64Param(q, QStringLiteral("rpid"), &rpid, &err) ||
      !getIntParam(q, QStringLiteral("type"), 0, 1, true, &typ, &err) ||
      !getIntParam(q, QStringLiteral("action"), 0, 1, true, &action, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  if (action != 0 && action != 1) action = 1;
  QString sess, jct;
  if (!m_auth->requireLogin(&sess, &jct, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  Params params;
  params.insert(QStringLiteral("oid"), QString::number(oid));
  params.insert(QStringLiteral("type"), QString::number(typ));
  params.insert(QStringLiteral("rpid"), QString::number(rpid));
  params.insert(QStringLiteral("action"), QString::number(action));
  params.insert(QStringLiteral("csrf"), jct);
  m_upstream->webPost(QStringLiteral("https://api.bilibili.com/x/v2/reply/action"), params,
                      [cb = std::move(cb)](const UpstreamResponse &r) { replyUpstreamJson(r, cb); });
}

void ContentApi::handleVideoSubtitleList(const Params &q, Callback cb) {
  qint64 aid = 0, cid = 0;
  QString err;
  if (!requireInt64Param(q, QStringLiteral("aid"), &aid, &err) ||
      !requireInt64Param(q, QStringLiteral("cid"), &cid, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  m_subtitles->fetchSubtitleList(
      aid, cid, q.value(QStringLiteral("bvid")),
      [cb = std::move(cb)](bool ok, const QJsonArray &subs, const QString &e) {
        if (!ok) {
          if (cb) cb(false, -1, e, {});
          return;
        }
        QJsonObject data;
        data.insert(QStringLiteral("subtitles"), subs);
        if (cb) cb(true, 0, QStringLiteral("success"), data);
      });
}

void ContentApi::handleVideoSubtitleAss(const Params &q, Callback cb) {
  qint64 aid = 0, cid = 0;
  qint64 sid = 0;
  QString err;
  if (!requireInt64Param(q, QStringLiteral("aid"), &aid, &err) ||
      !requireInt64Param(q, QStringLiteral("cid"), &cid, &err) ||
      !requireInt64Param(q, QStringLiteral("sid"), &sid, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  SubtitleStyleOptions style;
  if (!SubtitleStyleOptions::fromQueryMap(q, &style, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  m_subtitles->fetchAssToFile(
      aid, cid, sid, q.value(QStringLiteral("bvid")), q.value(QStringLiteral("subtitle_url")),
      style, QString(),
      [cb = std::move(cb)](bool ok, int, const QString &path, const QString &e) {
        if (!ok) {
          if (cb) cb(false, -1, e, {});
          return;
        }
        QJsonObject data;
        data.insert(QStringLiteral("path"), path);
        if (cb) cb(true, 0, QStringLiteral("success"), data);
      });
}

// ==================== UP 主信息 / 投稿 / 搜索 / 合集 / 系列 ====================

void ContentApi::finishUserInfoEnrichment(qint64 mid, QJsonObject baseResp, Callback cb) {
  QJsonObject dataObj = baseResp.value(QStringLiteral("data")).toObject();
  const int baseCode = baseResp.value(QStringLiteral("code")).toInt(0);
  const QString baseMsg = baseResp.value(QStringLiteral("message")).toString();

  Params statParams;
  statParams.insert(QStringLiteral("vmid"), QString::number(mid));
  QPointer<ContentApi> self(this);
  m_upstream->request(
      QStringLiteral("https://api.bilibili.com/x/relation/stat"), statParams, "GET",
      [self, mid, baseCode, baseMsg, dataObj, cb = std::move(cb)](
          const UpstreamResponse &relResp) mutable {
        if (relResp.canceled) {
          replyUpstreamJson(relResp, cb);
          return;
        }
        if (relResp.networkOk) {
          QJsonObject rr;
          if (BiliUpstreamClient::parseBiliJson(relResp.body, &rr) &&
              rr.value(QStringLiteral("code")).toInt(-1) == 0) {
            const QJsonObject rd = rr.value(QStringLiteral("data")).toObject();
            if (rd.contains(QStringLiteral("follower")))
              dataObj.insert(QStringLiteral("follower"), rd.value(QStringLiteral("follower")));
            if (rd.contains(QStringLiteral("following")))
              dataObj.insert(QStringLiteral("following"), rd.value(QStringLiteral("following")));
          }
        }

        if (!self || !self->m_auth) {
          if (cb) cb(baseCode == 0, baseCode, baseMsg, dataObj);
          return;
        }
        const AuthSnapshot s = self->m_auth->snapshot();
        if (s.sessdata.isEmpty() || s.dedeUserID == QString::number(mid)) {
          if (cb) cb(baseCode == 0, baseCode, baseMsg, dataObj);
          return;
        }

        Params fp;
        fp.insert(QStringLiteral("fid"), QString::number(mid));
        self->m_upstream->request(
            QStringLiteral("https://api.bilibili.com/x/relation"), fp, "GET",
            [baseCode, baseMsg, dataObj, cb = std::move(cb)](
                const UpstreamResponse &rResp) mutable {
              if (rResp.canceled) {
                replyUpstreamJson(rResp, cb);
                return;
              }
              if (rResp.networkOk) {
                QJsonObject rr;
                if (BiliUpstreamClient::parseBiliJson(rResp.body, &rr) &&
                    rr.value(QStringLiteral("code")).toInt(-1) == 0) {
                  const int attr = rr.value(QStringLiteral("data"))
                                       .toObject()
                                       .value(QStringLiteral("attribute"))
                                       .toInt(0);
                  const bool isFollowing =
                      (attr == 2 || attr == 6 || attr == 128 || attr == 129 || attr == 130);
                  dataObj.insert(QStringLiteral("relation_attribute"), attr);
                  dataObj.insert(QStringLiteral("is_following"), isFollowing);
                }
              }
              if (cb) cb(baseCode == 0, baseCode, baseMsg, dataObj);
            });
      });
}

void ContentApi::handleUserInfo(const Params &q, Callback cb) {
  qint64 mid = 0;
  QString err;
  if (!requireInt64Param(q, QStringLiteral("mid"), &mid, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }

  Params params;
  params.insert(QStringLiteral("mid"), QString::number(mid));
  params.insert(QStringLiteral("token"), QString());
  params.insert(QStringLiteral("platform"), QStringLiteral("web"));
  params.insert(QStringLiteral("web_location"), QStringLiteral("1550101"));
  params.insert(QStringLiteral("dm_img_list"), QStringLiteral("[]"));
  params.insert(QStringLiteral("dm_img_str"), QString());
  params.insert(QStringLiteral("dm_cover_img_str"), QString());
  params.insert(QStringLiteral("dm_img_inter"),
                QStringLiteral(R"({"ds":[],"wh":[0,0,0],"of":[0,0,0]})"));

  QPointer<ContentApi> self(this);
  auto tryFallback = [self, mid, cb](const QJsonObject &origResp, const QString &origErr) {
    if (!self) return;
    // 1) APP space 兜底
    Params appP;
    appP.insert(QStringLiteral("build"), QStringLiteral("8430300"));
    appP.insert(QStringLiteral("version"), QStringLiteral("8.43.0"));
    appP.insert(QStringLiteral("c_locale"), QStringLiteral("zh_CN"));
    appP.insert(QStringLiteral("channel"), QStringLiteral("master"));
    appP.insert(QStringLiteral("mobi_app"), QStringLiteral("android"));
    appP.insert(QStringLiteral("platform"), QStringLiteral("android"));
    appP.insert(QStringLiteral("s_locale"), QStringLiteral("zh_CN"));
    appP.insert(QStringLiteral("statistics"), QString::fromLatin1(kAppStatistics));
    appP.insert(QStringLiteral("vmid"), QString::number(mid));
    self->m_upstream->appRequest(
        QStringLiteral("https://app.bilibili.com/x/v2/space"), appP,
        [self, mid, origResp, origErr, cb](const UpstreamResponse &appResp) {
          if (!self) return;
          if (appResp.canceled) {
            replyUpstreamJson(appResp, cb);
            return;
          }
          if (appResp.networkOk) {
            QJsonObject ar;
            if (BiliUpstreamClient::parseBiliJson(appResp.body, &ar) &&
                ar.value(QStringLiteral("code")).toInt(-1) == 0) {
              bool ok = false;
              const QJsonObject norm = normalizeUserSpaceAppInfo(ar, &ok);
              if (ok) {
                self->finishUserInfoEnrichment(mid, userInfoRespFromData(norm), cb);
                return;
              }
            }
          }
          // 2) web-interface/card 兜底
          Params cardP;
          cardP.insert(QStringLiteral("mid"), QString::number(mid));
          cardP.insert(QStringLiteral("photo"), QStringLiteral("false"));
          self->m_upstream->request(
              QStringLiteral("https://api.bilibili.com/x/web-interface/card"), cardP, "GET",
              [self, mid, origResp, origErr, cb](const UpstreamResponse &cardResp) {
                if (!self) return;
                if (cardResp.canceled) {
                  replyUpstreamJson(cardResp, cb);
                  return;
                }
                if (cardResp.networkOk) {
                  QJsonObject cr;
                  if (BiliUpstreamClient::parseBiliJson(cardResp.body, &cr) &&
                      cr.value(QStringLiteral("code")).toInt(-1) == 0) {
                    bool ok = false;
                    const QJsonObject norm = normalizeUserCardInfo(cr, &ok);
                    if (ok) {
                      self->finishUserInfoEnrichment(mid, userInfoRespFromData(norm), cb);
                      return;
                    }
                  }
                }
                if (!origResp.isEmpty()) {
                  const int code = origResp.value(QStringLiteral("code")).toInt(-1);
                  if (cb) {
                    cb(code == 0, code, origResp.value(QStringLiteral("message")).toString(),
                       origResp.value(QStringLiteral("data")).toObject());
                  }
                } else if (cb) {
                  cb(false, -1, origErr, {});
                }
              });
        });
  };

  m_upstream->wbiRequest(
      QStringLiteral("https://api.bilibili.com/x/space/wbi/acc/info"), params, "GET",
      [self, mid, cb, tryFallback](const UpstreamResponse &resp) {
        if (!self) return;
        if (resp.canceled) {
          replyUpstreamJson(resp, cb);
          return;
        }
        if (!resp.networkOk) {
          tryFallback(QJsonObject(), resp.errorMessage);
          return;
        }
        QJsonObject root;
        if (!BiliUpstreamClient::parseBiliJson(resp.body, &root)) {
          tryFallback(QJsonObject(), QStringLiteral("用户信息解析失败"));
          return;
        }
        if (userInfoNeedsFallback(root)) {
          tryFallback(root, QStringLiteral("用户信息主接口失败或为空"));
          return;
        }
        self->finishUserInfoEnrichment(mid, root, cb);
      });
}

void ContentApi::fetchUserVideosAppPage(qint64 mid, qint64 cursorAid, int ps,
                                               bool includeCursor, const QString &sortOrder,
                                               std::function<void(const UpstreamResponse &)> cb) {
  if (ps <= 0) ps = 20;
  if (ps > 30) ps = 30;
  Params params;
  params.insert(QStringLiteral("vmid"), QString::number(mid));
  params.insert(QStringLiteral("pn"), QStringLiteral("1"));
  params.insert(QStringLiteral("ps"), QString::number(ps));
  params.insert(QStringLiteral("order"), QStringLiteral("pubdate"));
  params.insert(QStringLiteral("build"), QStringLiteral("8430300"));
  params.insert(QStringLiteral("version"), QStringLiteral("8.43.0"));
  params.insert(QStringLiteral("c_locale"), QStringLiteral("zh_CN"));
  params.insert(QStringLiteral("s_locale"), QStringLiteral("zh_CN"));
  params.insert(QStringLiteral("channel"), QStringLiteral("master"));
  params.insert(QStringLiteral("platform"), QStringLiteral("android"));
  params.insert(QStringLiteral("mobi_app"), QStringLiteral("android"));
  params.insert(QStringLiteral("device"), QStringLiteral("android"));
  params.insert(QStringLiteral("ts"), QString::number(QDateTime::currentSecsSinceEpoch()));
  if (cursorAid > 0) params.insert(QStringLiteral("aid"), QString::number(cursorAid));
  if (includeCursor) params.insert(QStringLiteral("include_cursor"), QStringLiteral("true"));
  if (!sortOrder.isEmpty()) params.insert(QStringLiteral("sort"), sortOrder);

  const Params signedParams = BiliAuthStore::appSign(params);
  m_upstream->request(QStringLiteral("https://app.biliapi.com/x/v2/space/archive/cursor"),
                      signedParams, "GET",
                      [cb = std::move(cb)](const UpstreamResponse &resp) {
                        if (!resp.networkOk) {
                          if (cb) cb(resp);
                          return;
                        }
                        QJsonObject root;
                        if (BiliUpstreamClient::parseBiliJson(resp.body, &root) &&
                            root.value(QStringLiteral("code")).toInt(-1) == 0) {
                          QJsonObject data = root.value(QStringLiteral("data")).toObject();
                          if (!data.isEmpty() &&
                              !data.contains(QStringLiteral("last_watched_locator"))) {
                            QString listKey = QStringLiteral("item");
                            if (!data.value(listKey).isArray()) listKey = QStringLiteral("archives");
                            if (data.value(listKey).isArray()) {
                              const QJsonArray arr = data.value(listKey).toArray();
                              if (arr.size() > 1) {
                                QVector<QJsonValue> vec;
                                vec.reserve(arr.size());
                                for (const auto &v : arr) vec.append(v);
                                std::stable_sort(vec.begin(), vec.end(),
                                                 [](const QJsonValue &a, const QJsonValue &b) {
                                                   return videoItemTimestamp(a.toObject()) >
                                                          videoItemTimestamp(b.toObject());
                                                 });
                                QJsonArray sorted;
                                for (const auto &v : vec) sorted.append(v);
                                data.insert(listKey, sorted);
                                root.insert(QStringLiteral("data"), data);
                                UpstreamResponse mod = resp;
                                mod.body = QJsonDocument(root).toJson(QJsonDocument::Compact);
                                if (cb) cb(mod);
                                return;
                              }
                            }
                          }
                        }
                        if (cb) cb(resp);
                      });
}

void ContentApi::fetchUserVideosAdvance(qint64 mid, int remainingPages, qint64 cursor,
                                               int ps, Callback cb) {
  if (remainingPages <= 0) {
    fetchUserVideosAppPage(mid, cursor, ps, false, QString(),
                           [cb = std::move(cb)](const UpstreamResponse &r) {
                             replyUpstreamJson(r, cb);
                           });
    return;
  }
  QPointer<ContentApi> self(this);
  fetchUserVideosAppPage(
      mid, cursor, ps, false, QString(),
      [self, mid, remainingPages, ps, cb = std::move(cb)](const UpstreamResponse &resp) mutable {
        if (!self) return;
        if (!resp.networkOk) {
          replyUpstreamJson(resp, cb);
          return;
        }
        QJsonObject root;
        if (!BiliUpstreamClient::parseBiliJson(resp.body, &root) ||
            root.value(QStringLiteral("code")).toInt(-1) != 0) {
          replyUpstreamJson(resp, cb);
          return;
        }
        const QJsonObject data = root.value(QStringLiteral("data")).toObject();
        qint64 nextCursor = 0;
        const QJsonObject curObj = data.value(QStringLiteral("cursor")).toObject();
        if (!curObj.isEmpty()) {
          nextCursor = jsonInt64(curObj, {QStringLiteral("next"), QStringLiteral("max")});
        }
        if (nextCursor <= 0) {
          const QJsonArray items = data.value(QStringLiteral("item")).toArray();
          if (!items.isEmpty()) {
            nextCursor = jsonInt64(items.last().toObject(), {QStringLiteral("param")});
          }
        }
        if (nextCursor <= 0) {
          self->fetchUserVideosAppPage(mid, 0, ps, false, QString(),
                                       [cb = std::move(cb)](const UpstreamResponse &r) {
                                         replyUpstreamJson(r, cb);
                                       });
          return;
        }
        self->fetchUserVideosAdvance(mid, remainingPages - 1, nextCursor, ps, std::move(cb));
      });
}

void ContentApi::handleUserVideos(const Params &q, Callback cb) {
  qint64 mid = 0;
  int pn = 1, ps = 20;
  QString err;
  if (!requireInt64Param(q, QStringLiteral("mid"), &mid, &err) ||
      !getIntParam(q, QStringLiteral("pn"), 1, 1, true, &pn, &err) ||
      !getIntParam(q, QStringLiteral("ps"), 1, 20, true, &ps, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  const qint64 maxVal = getInt64Optional(q, {QStringLiteral("max"), QStringLiteral("cursor")});
  const qint64 targetAid = getInt64Optional(q, {QStringLiteral("aid")});
  const QString incStr = q.value(QStringLiteral("include_cursor"));
  const bool includeCursor =
      (incStr.compare(QLatin1String("true"), Qt::CaseInsensitive) == 0 || incStr == QLatin1String("1"));
  const QString sortOrder = q.value(QStringLiteral("sort"));

  if (targetAid > 0) {
    fetchUserVideosAppPage(mid, targetAid, ps, includeCursor, sortOrder,
                           [cb = std::move(cb)](const UpstreamResponse &r) {
                             replyUpstreamJson(r, cb);
                           });
    return;
  }
  if (maxVal <= 0 && pn > 1) {
    fetchUserVideosAdvance(mid, pn - 1, 0, ps, std::move(cb));
    return;
  }
  fetchUserVideosAppPage(mid, maxVal, ps, false, QString(),
                         [cb = std::move(cb)](const UpstreamResponse &r) {
                           replyUpstreamJson(r, cb);
                         });
}

void ContentApi::handleUserSearch(const Params &q, Callback cb) {
  qint64 mid = 0;
  int pn = 1, ps = 20;
  QString err;
  if (!requireInt64Param(q, QStringLiteral("mid"), &mid, &err) ||
      !getIntParam(q, QStringLiteral("pn"), 1, 1, true, &pn, &err) ||
      !getIntParam(q, QStringLiteral("ps"), 1, 20, true, &ps, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  const QString keyword = q.value(QStringLiteral("keyword")).trimmed();
  if (keyword.isEmpty()) {
    if (cb) cb(false, -1, QStringLiteral("keyword 不能为空"), {});
    return;
  }
  if (ps > 30) ps = 30;
  Params params;
  params.insert(QStringLiteral("mid"), QString::number(mid));
  params.insert(QStringLiteral("keyword"), keyword);
  params.insert(QStringLiteral("pn"), QString::number(pn));
  params.insert(QStringLiteral("ps"), QString::number(ps));
  params.insert(QStringLiteral("order"), QStringLiteral("pubdate"));
  params.insert(QStringLiteral("platform"), QStringLiteral("web"));
  params.insert(QStringLiteral("web_location"), QStringLiteral("333.1387"));
  params.insert(QStringLiteral("order_avoided"), QStringLiteral("true"));
  m_upstream->wbiRequest(
      QStringLiteral("https://api.bilibili.com/x/space/wbi/arc/search"), params, "GET",
      [cb = std::move(cb)](const UpstreamResponse &r) { replyUpstreamJson(r, cb); });
}

void ContentApi::handleUserSeasons(const Params &q, Callback cb) {
  qint64 mid = 0;
  int pn = 1, ps = 20;
  QString err;
  if (!requireInt64Param(q, QStringLiteral("mid"), &mid, &err) ||
      !getIntParam(q, QStringLiteral("pn"), 1, 1, true, &pn, &err) ||
      !getIntParam(q, QStringLiteral("ps"), 1, 20, true, &ps, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  Params params;
  params.insert(QStringLiteral("mid"), QString::number(mid));
  params.insert(QStringLiteral("page_num"), QString::number(pn));
  params.insert(QStringLiteral("page_size"), QString::number(ps));
  params.insert(QStringLiteral("web_location"), QStringLiteral("333.999"));
  m_upstream->wbiRequest(
      QStringLiteral("https://api.bilibili.com/x/polymer/web-space/seasons_series_list"), params,
      "GET", [mid, cb = std::move(cb)](const UpstreamResponse &resp) {
        if (!resp.networkOk) {
          replyUpstreamJson(resp, cb);
          return;
        }
        QJsonObject root;
        if (BiliUpstreamClient::parseBiliJson(resp.body, &root) &&
            root.value(QStringLiteral("code")).toInt(-1) == 0) {
          QJsonObject data = root.value(QStringLiteral("data")).toObject();
          QJsonObject lists = data.value(QStringLiteral("items_lists")).toObject();
          if (!lists.isEmpty()) {
            lists.insert(QStringLiteral("seasons_list"),
                         filterListByMetaMid(lists.value(QStringLiteral("seasons_list")).toArray(),
                                             mid));
            lists.insert(QStringLiteral("series_list"),
                         filterListByMetaMid(lists.value(QStringLiteral("series_list")).toArray(),
                                             mid));
            data.insert(QStringLiteral("items_lists"), lists);
            if (cb) cb(true, 0, root.value(QStringLiteral("message")).toString(), data);
            return;
          }
        }
        replyUpstreamJson(resp, cb);
      });
}

void ContentApi::handleUserSeasonVideos(const Params &q, Callback cb) {
  qint64 mid = 0, seasonId = 0;
  int pn = 1, ps = 30;
  QString err;
  if (!requireInt64Param(q, QStringLiteral("mid"), &mid, &err) ||
      !requireInt64Param(q, QStringLiteral("season_id"), &seasonId, &err) ||
      !getIntParam(q, QStringLiteral("pn"), 1, 1, true, &pn, &err) ||
      !getIntParam(q, QStringLiteral("ps"), 1, 30, true, &ps, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  const bool sortReverse =
      (q.value(QStringLiteral("sort_reverse")).compare(QLatin1String("true"), Qt::CaseInsensitive) == 0);
  Params params;
  params.insert(QStringLiteral("mid"), QString::number(mid));
  params.insert(QStringLiteral("season_id"), QString::number(seasonId));
  params.insert(QStringLiteral("sort_reverse"),
                sortReverse ? QStringLiteral("true") : QStringLiteral("false"));
  params.insert(QStringLiteral("page_num"), QString::number(pn));
  params.insert(QStringLiteral("page_size"), QString::number(ps));
  params.insert(QStringLiteral("web_location"), QStringLiteral("333.999"));
  m_upstream->wbiRequest(
      QStringLiteral("https://api.bilibili.com/x/polymer/web-space/seasons_archives_list"), params,
      "GET", [mid, seasonId, cb = std::move(cb)](const UpstreamResponse &resp) {
        if (!resp.networkOk) {
          replyUpstreamJson(resp, cb);
          return;
        }
        QJsonObject root;
        if (BiliUpstreamClient::parseBiliJson(resp.body, &root) &&
            root.value(QStringLiteral("code")).toInt(-1) == 0) {
          const QJsonObject data = root.value(QStringLiteral("data")).toObject();
          const QJsonObject meta = data.value(QStringLiteral("meta")).toObject();
          if (!meta.isEmpty()) {
            const qint64 metaMid = jsonInt64(meta, {QStringLiteral("mid")});
            const qint64 metaSeason = jsonInt64(meta, {QStringLiteral("season_id")});
            if (metaMid > 0 && metaMid != mid) {
              if (cb) cb(false, -1, QStringLiteral("合集归属不匹配"), {});
              return;
            }
            if (metaSeason > 0 && metaSeason != seasonId) {
              if (cb) cb(false, -1, QStringLiteral("合集ID不匹配"), {});
              return;
            }
          }
        }
        replyUpstreamJson(resp, cb);
      });
}

void ContentApi::handleUserSeriesVideos(const Params &q, Callback cb) {
  qint64 mid = 0, seriesId = 0;
  int pn = 1, ps = 30;
  QString err;
  if (!requireInt64Param(q, QStringLiteral("mid"), &mid, &err) ||
      !requireInt64Param(q, QStringLiteral("series_id"), &seriesId, &err) ||
      !getIntParam(q, QStringLiteral("pn"), 1, 1, true, &pn, &err) ||
      !getIntParam(q, QStringLiteral("ps"), 1, 30, true, &ps, &err)) {
    if (cb) cb(false, -1, err, {});
    return;
  }
  if (ps > 100) ps = 100;
  QString sortOrder = q.value(QStringLiteral("sort"));
  if (sortOrder.isEmpty()) sortOrder = QStringLiteral("desc");

  Params params;
  params.insert(QStringLiteral("vmid"), QString::number(mid));
  params.insert(QStringLiteral("series_id"), QString::number(seriesId));
  params.insert(QStringLiteral("pn"), QString::number(pn));
  params.insert(QStringLiteral("ps"), QString::number(ps));
  params.insert(QStringLiteral("sort"), sortOrder);
  params.insert(QStringLiteral("build"), QStringLiteral("8430300"));
  params.insert(QStringLiteral("version"), QStringLiteral("8.43.0"));
  params.insert(QStringLiteral("c_locale"), QStringLiteral("zh_CN"));
  params.insert(QStringLiteral("s_locale"), QStringLiteral("zh_CN"));
  params.insert(QStringLiteral("channel"), QStringLiteral("master"));
  params.insert(QStringLiteral("platform"), QStringLiteral("android"));
  params.insert(QStringLiteral("mobi_app"), QStringLiteral("android"));
  params.insert(QStringLiteral("device"), QStringLiteral("android"));
  params.insert(QStringLiteral("ts"), QString::number(QDateTime::currentSecsSinceEpoch()));
  const Params signedParams = BiliAuthStore::appSign(params);
  m_upstream->request(QStringLiteral("https://app.biliapi.com/x/v2/space/series"), signedParams,
                      "GET",
                      [cb = std::move(cb)](const UpstreamResponse &r) { replyUpstreamJson(r, cb); });
}

} // namespace BiliBackend
