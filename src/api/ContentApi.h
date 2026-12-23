#pragma once

#include "api/ApiService.h"

namespace BiliBackend {
class BiliSubtitleService;
class ContentApi : public ApiService {
public:
  ContentApi(BiliAuthStore *auth, BiliUpstreamClient *upstream,
             BiliSubtitleService *subtitles, QObject *parent = nullptr)
      : ApiService(auth, upstream, parent), m_subtitles(subtitles) {}
  bool dispatch(const QString &path, const Params &q, Callback cb);

private:
  void handlePopular(const Params &q, Callback cb);
  void handleRanking(const Params &q, Callback cb);
  void handleWeeklySeriesList(Callback cb);
  void handleWeeklySeriesOne(const Params &q, Callback cb);
  void handleDynamicFeed(const Params &q, Callback cb);
  void handleSearch(const Params &q, Callback cb);
  void handleHotSearch(const Params &q, Callback cb);
  void handleRecommend(const Params &q, Callback cb);
  void handleVideoInfo(const Params &q, Callback cb);
  void handleVideoTags(const Params &q, Callback cb);
  void handleVideoRelated(const Params &q, Callback cb);
  void handleVideoRelation(const Params &q, Callback cb);
  void handleVideoPlayurl(const Params &q, Callback cb);
  void handleVideoPlayerInfo(const Params &q, Callback cb);
  void handleVideoDanmaku(const Params &q, Callback cb);
  void handleVideoDanmakuConfig(const Params &q, Callback cb);
  void handleVideoComments(const Params &q, Callback cb);
  void handleVideoCommentsReplies(const Params &q, Callback cb);
  void handleCommentLikeToggle(const Params &q, Callback cb);
  void handleVideoSubtitleList(const Params &q, Callback cb);
  void handleVideoSubtitleAss(const Params &q, Callback cb);
  void handleUserInfo(const Params &q, Callback cb);
  void handleUserVideos(const Params &q, Callback cb);
  void handleUserSearch(const Params &q, Callback cb);
  void handleUserSeasons(const Params &q, Callback cb);
  void handleUserSeasonVideos(const Params &q, Callback cb);
  void handleUserSeriesVideos(const Params &q, Callback cb);

  // 辅助组合流程
  void fetchUserVideosAppPage(qint64 mid, qint64 cursorAid, int ps, bool includeCursor,
                              const QString &sortOrder,
                              std::function<void(const UpstreamResponse &)> cb);
  void fetchUserVideosAdvance(qint64 mid, int remainingPages, qint64 cursor, int ps, Callback cb);
  void finishUserInfoEnrichment(qint64 mid, QJsonObject baseResp, Callback cb);
  BiliSubtitleService *m_subtitles = nullptr;
  int m_recommendFreshIdx = 0;
};
}
