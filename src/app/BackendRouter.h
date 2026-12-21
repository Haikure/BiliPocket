#pragma once

#include "api/ApiTypes.h"
#include <QObject>
#include <QUrlQuery>

namespace BiliBackend {
class BiliAuthStore;
class BiliUpstreamClient;
class BiliSubtitleService;
class BiliMediaMerger;
class BiliDownloadManager;
class AccountApi;
class ContentApi;

// 应用组合路由：协议服务与下载、合并在此连接，api 层不依赖 media。
class BiliBackendRouter : public QObject {
  Q_OBJECT
public:
  using Callback = ApiCallback;
  BiliBackendRouter(BiliAuthStore *auth, BiliUpstreamClient *upstream,
                    BiliSubtitleService *subtitles, BiliMediaMerger *merger,
                    BiliDownloadManager *downloads, QObject *parent = nullptr);
  void dispatch(const QString &endpoint, const QUrlQuery &extraQuery, Callback cb);

private:
  using Params = ApiParams;
  static Params mergeQuery(const QString &endpoint, const QUrlQuery &extraQuery, QString *pathOut);
  void handleVideoMerge(const Params &q, Callback cb);
  AccountApi *m_account = nullptr;
  ContentApi *m_content = nullptr;
  BiliMediaMerger *m_merger = nullptr;
  BiliDownloadManager *m_downloads = nullptr;
};
}
