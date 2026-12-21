#include "app/BackendRouter.h"
#include "api/AccountApi.h"
#include "api/ContentApi.h"
#include "media/DownloadManager.h"
#include "media/MediaMerger.h"

#include <QDebug>
#include <QUrl>
#include <utility>

namespace BiliBackend {

BiliBackendRouter::BiliBackendRouter(BiliAuthStore *auth, BiliUpstreamClient *upstream,
                                     BiliSubtitleService *subtitles, BiliMediaMerger *merger,
                                     BiliDownloadManager *downloads, QObject *parent)
    : QObject(parent),
      m_account(new AccountApi(auth, upstream, this)),
      m_content(new ContentApi(auth, upstream, subtitles, this)),
      m_merger(merger), m_downloads(downloads) {}

BiliBackendRouter::Params BiliBackendRouter::mergeQuery(const QString &endpoint,
                                                        const QUrlQuery &extraQuery,
                                                        QString *pathOut) {
  Params out;
  QString path = endpoint;
  const int qIdx = endpoint.indexOf(QLatin1Char('?'));
  if (qIdx >= 0) {
    path = endpoint.left(qIdx);
    const QUrlQuery embedded(endpoint.mid(qIdx + 1));
    for (const auto &kv : embedded.queryItems(QUrl::FullyDecoded)) {
      out.insert(kv.first, kv.second);
    }
  }
  for (const auto &kv : extraQuery.queryItems(QUrl::FullyDecoded)) {
    out.insert(kv.first, kv.second);
  }
  if (!path.startsWith(QLatin1Char('/'))) {
    path.prepend(QLatin1Char('/'));
  }
  if (pathOut) *pathOut = path;
  return out;
}

void BiliBackendRouter::dispatch(const QString &endpoint, const QUrlQuery &extraQuery,
                                 Callback cb) {
  QString path;
  const Params q = mergeQuery(endpoint, extraQuery, &path);
  if (path == QLatin1String("/video/merge")) return handleVideoMerge(q, std::move(cb));
  if (path == QLatin1String("/downloads")) {
    if (cb) cb(true, 0, QStringLiteral("ok"), m_downloads ? m_downloads->snapshot() : QJsonObject());
    return;
  }
  if (m_content->dispatch(path, q, cb) || m_account->dispatch(path, q, cb)) return;
  qWarning() << "[BiliBackendRouter] Unknown endpoint:" << path;
  if (cb) cb(false, -404, QStringLiteral("接口不存在"), QJsonObject());
}

void BiliBackendRouter::handleVideoMerge(const Params &q, Callback cb) {
  m_merger->mergeAsync(
      q.value(QStringLiteral("video_path")), q.value(QStringLiteral("audio_path")),
      q.value(QStringLiteral("output_path")), true,
      [cb = std::move(cb)](const MergeResult &res) {
        if (!res.ok) {
          if (cb) cb(false, -1, res.error, {});
          return;
        }
        QJsonObject data;
        data.insert(QStringLiteral("output_path"), res.outputPath);
        data.insert(QStringLiteral("size"), res.size);
        if (cb) cb(true, 0, QStringLiteral("合并完成"), data);
      });
}

} // namespace BiliBackend
