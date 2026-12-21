#pragma once

#include "api/ApiService.h"

namespace BiliBackend {
class AccountApi : public ApiService {
public:
  AccountApi(BiliAuthStore *auth, BiliUpstreamClient *upstream, QObject *parent = nullptr)
      : ApiService(auth, upstream, parent) {}
  bool dispatch(const QString &path, const Params &q, Callback cb);

private:
  void handleRoot(Callback cb);
  void handleLoginInfo(Callback cb);
  void handleLogout(Callback cb);
  void handleQrcodeGenerate(Callback cb);
  void handleQrcodePoll(const Params &q, Callback cb);
  void handleRecentHistory(const Params &q, Callback cb);
  void handleHistorySearch(const Params &q, Callback cb);
  void handleHistoryDelete(const Params &q, Callback cb);
  void handleToviewList(const Params &q, Callback cb);
  void handleToviewAdd(const Params &q, Callback cb);
  void handleToviewDel(const Params &q, Callback cb);
  void handlePlayerHeartbeat(const Params &q, Callback cb);
  void handleFavFolderList(const Params &q, Callback cb);
  void handleFavResourceList(const Params &q, Callback cb);
  void handleFavStatus(const Params &q, Callback cb);
  void handleFavToggle(const Params &q, Callback cb);
  void handleCoinStatus(const Params &q, Callback cb);
  void handleCoinAdd(const Params &q, Callback cb);
  void handleLikeStatus(const Params &q, Callback cb);
  void handleLikeToggle(const Params &q, Callback cb);
  void handleUserFollowToggle(const Params &q, Callback cb);
};
}
