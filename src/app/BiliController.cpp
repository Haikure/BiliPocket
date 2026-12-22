#include "app/BiliController.h"
#include "models/Models.h"
#include "app/NetworkApi.h"
#include "app/DownloadQueue.h"
#include "app/CommentModule.h"
#include "app/FavoriteModule.h"
#include "app/FeedModule.h"
#include "app/HistoryModule.h"
#include "app/LoginModule.h"
#include "app/PlaybackModule.h"
#include "app/SearchModule.h"
#include "app/SeasonModule.h"
#include "app/UpModule.h"
#include "app/VideoModule.h"
#include "app/ViewerModule.h"

#include <QVariantMap>

#include <QDateTime>
#include <QSettings>
#include <QStringListModel>
#include <QTimer>
#include <QUrl>
#include <QUrlQuery>
#include <QDebug>
#include <QNetworkReply>
#include <QTcpSocket>

namespace {

bool isChineseSubtitleItem(const QJsonObject &item) {
  const QString lan = item.value("lan").toString().toLower();
  const QString lanDoc = item.value("lan_doc").toString().toLower();
  const QString combined = lan + " " + lanDoc;
  return combined.contains("中文") || combined.contains("简体") ||
         combined.contains("繁体") || combined.contains("zh") ||
         combined.contains("chinese");
}

qint64 subtitleItemId(const QJsonObject &item) {
  qint64 id = item.value("id").toVariant().toLongLong();
  if (id <= 0) {
    id = item.value("subtitle_id").toVariant().toLongLong();
  }
  if (id <= 0) {
    id = item.value("id_str").toString().toLongLong();
  }
  return id;
}

bool hasSubtitleUrl(const QJsonObject &item) {
  QString url = item.value("subtitle_url").toString().trimmed();
  if (url.isEmpty()) {
    url = item.value("url").toString().trimmed();
  }
  return !url.isEmpty();
}

QString subtitleItemUrl(const QJsonObject &item) {
  QString url = item.value("subtitle_url").toString().trimmed();
  if (url.isEmpty()) {
    url = item.value("url").toString().trimmed();
  }
  return url;
}

QString subtitleItemLabel(const QJsonObject &item, int index) {
  QString label = item.value("lan_doc").toString().trimmed();
  if (label.isEmpty()) {
    label = item.value("lan").toString().trimmed();
  }
  if (label.isEmpty()) {
    label = QString("字幕%1").arg(index + 1);
  }
  return label;
}

} // namespace

BiliController::BiliController(QObject *parent)
    : QObject(parent), m_network(BiliNetwork::instance()),
      m_commentModule(std::make_unique<BiliCommentModule>(this)),
      m_favoriteModule(std::make_unique<BiliFavoriteModule>(this)),
      m_feedModule(std::make_unique<BiliFeedModule>(this)),
      m_playbackModule(std::make_unique<BiliPlaybackModule>(this)),
      m_searchModule(std::make_unique<BiliSearchModule>(this)),
      m_upModule(std::make_unique<BiliUpModule>(this)),
      m_videoModule(std::make_unique<BiliVideoModule>(this)),
      m_viewerModule(std::make_unique<BiliViewerModule>(this)),
      m_loginModule(std::make_unique<BiliLoginModule>(this)),
      m_historyModule(std::make_unique<BiliHistoryModule>(this)),
      m_seasonModule(std::make_unique<BiliSeasonModule>(this)),
      m_playQuality(64), m_loggedIn(false), m_isFavorited(false), m_isCoined(false), m_isLiked(false), m_isWatchLater(false),
      m_userName(""), m_userFace(""), m_qrcodeUrl(""), m_qrcodeKey(""),
      m_userId(0), m_userLevel(0), m_userExp(0), m_userExpMin(0), m_userExpNext(0), m_userCoins(0), m_userFans(0),
      m_userFollowing(0), m_userSign(""), m_userVipLabel(""),
      m_userIsVip(false), m_globalError(""),
      m_isLoading(false), m_loadingCount(0),
      m_popularModel(new VideoListModel(this)),
      m_rankingModel(new VideoListModel(this)),
      m_weeklyModel(new VideoListModel(this)),
      m_searchModel(new SearchResultModel(this)),
      m_upSearchModel(new SearchResultModel(this)),
      m_commentModel(new CommentListModel(this)),
      m_commentReplyModel(new CommentReplyListModel(this)),
      m_hotSearchModel(new HotSearchModel(this)),
      m_dynamicModel(new DynamicListModel(this)),
      m_upDynamicModel(new DynamicListModel(this)),
      m_videoPartModel(new VideoPartListModel(this)),
      m_searchHistoryModel(new QStringListModel(this)),
      m_favoriteFolderModel(new FavoriteFolderModel(this)),
      m_favoriteItemModel(new VideoListModel(this)),
      m_recentHistoryModel(new VideoListModel(this)),
      m_watchLaterModel(new VideoListModel(this)),
      m_upVideoModel(new VideoListModel(this)),
      m_seasonVideoModel(new VideoListModel(this)),
      m_relatedVideoModel(new VideoListModel(this)),
      m_upSeasonModel(new UpSeasonListModel(this)),
      m_destroying(false) {
  connect(BiliDownloadQueue::instance(), &BiliDownloadQueue::message, this, &BiliController::toastMessage);
  connect(m_network, &BiliNetwork::requestsCanceled, this, [this]() {
    m_loginInfoRefreshPending = false;
    const bool wasUserInfoPending = m_userInfoRefreshPending;
    m_userInfoRefreshPending = false;
    m_subtitleItemsLoadingKey.clear();
    if (wasUserInfoPending) emit userProfileStateChanged();
  });
  connect(m_network, &BiliNetwork::apiServerRestartFailed, this, [this]() {
    if (m_destroying) return;
    m_backendRestartRequired = true;
    setGlobalError(QStringLiteral("后端刷新失败，是否重试？"));
  });
  connect(m_network, &BiliNetwork::apiServerRecovered, this, [this]() {
    if (!m_destroying && m_backendRestartRequired)
      clearError();
  });

  // 默认可用清晰度
  m_acceptQualities = {16, 32, 64};

  loadLoginStatus();
  m_searchModule->loadSearchHistory();
  // 加载字幕样式设置
  QSettings settings("BiliPocket", "BiliPlugin");
  m_subtitleFontSize = settings.value("subtitleFontSize", m_subtitleFontSize).toInt();
  m_subtitleMarginV = settings.value("subtitleMarginV", m_subtitleMarginV).toInt();
  m_subtitleSpacing = settings.value("subtitleSpacing", m_subtitleSpacing).toDouble();
  m_subtitleWeight = settings.value("subtitleWeight",
                                    settings.value("subtitleBold", m_subtitleWeight)).toInt();
  m_subtitleColorPreset = settings.value("subtitleColorPreset", m_subtitleColorPreset).toString();
  m_subtitleOutlineEnabled = settings.value("subtitleOutlineEnabled", m_subtitleOutlineEnabled).toBool();
  m_subtitleOutlineWidth = settings.value("subtitleOutlineWidth", m_subtitleOutlineWidth).toInt();
  m_subtitleBackgroundEnabled = settings.value("subtitleBackgroundEnabled", m_subtitleBackgroundEnabled).toBool();
  m_subtitleBackgroundOpacity = settings.value("subtitleBackgroundOpacity", m_subtitleBackgroundOpacity).toDouble();
  m_videoCardOffscreenPlaceholderEnabled = settings.value("videoCardOffscreenPlaceholderEnabled", m_videoCardOffscreenPlaceholderEnabled).toBool();
  m_videoDetailPreloadEnabled = settings.value("videoDetailPreloadEnabled", m_videoDetailPreloadEnabled).toBool();
  m_defaultSubtitleEnabled = settings.value("defaultSubtitleEnabled", m_defaultSubtitleEnabled).toBool();
  m_preferMp4Stream = settings.value("preferMp4Stream", m_preferMp4Stream).toBool();
  m_useEmbeddedPlayer = settings.value("useEmbeddedPlayer", m_useEmbeddedPlayer).toBool();
}

BiliController::~BiliController() {
  m_destroying = true;

  // 停止短信服务并使未完成的二维码请求失效
  if (m_loginModule) m_loginModule->cancelLogin();

  // 取消所有正在进行的请求，防止回调访问已销毁的对象
  if (m_network) {
    m_network->cancelAllRequests();
  }
}

// ====== 加载状态管理（引用计数） ======

void BiliController::setIsLoading(bool loading) {
  if (loading) {
    m_loadingCount++;
  } else {
    m_loadingCount = qMax(0, m_loadingCount - 1);
  }

  bool newLoading = m_loadingCount > 0;
  if (m_isLoading != newLoading) {
    m_isLoading = newLoading;
    emit isLoadingChanged();
  }
}

// ====== Properties ======

QObject *BiliController::downloadQueue() const { return BiliDownloadQueue::instance(); }

QString BiliController::videoTitle() const { return m_currentVideo.title; }
QString BiliController::videoDesc() const { return m_currentVideo.desc; }
QString BiliController::videoPic() const { return m_currentVideo.pic; }
QString BiliController::videoOwner() const { return m_currentVideo.ownerName; }
QString BiliController::videoOwnerFace() const {
  return m_currentVideo.ownerFace;
}
qint64 BiliController::videoOwnerMid() const {
  return m_currentVideo.ownerMid;
}
QVariantList BiliController::videoStaff() const {
  QVariantList list;
  auto appendStaff = [&list](qint64 mid, const QString &name, const QString &face,
                             const QString &title) {
    if (mid <= 0 || name.isEmpty()) return;
    QVariantMap item;
    item["mid"] = mid;
    item["name"] = name;
    item["face"] = face;
    item["title"] = title;
    list.append(item);
  };

  if (!m_currentVideo.staff.isEmpty()) {
    for (const VideoStaffItem &staff : m_currentVideo.staff) {
      appendStaff(staff.mid, staff.name, staff.face, staff.title);
    }
  } else {
    appendStaff(m_currentVideo.ownerMid, m_currentVideo.ownerName,
                m_currentVideo.ownerFace, QString());
  }
  return list;
}
QString BiliController::videoViews() const {
  return VideoListModel::formatCount(m_currentVideo.views);
}
QString BiliController::videoLikes() const {
  return VideoListModel::formatCount(m_currentVideo.likes);
}
QString BiliController::videoCoins() const {
  return VideoListModel::formatCount(m_currentVideo.coins);
}
QString BiliController::videoFavorites() const {
  return VideoListModel::formatCount(m_currentVideo.favorites);
}
QString BiliController::videoDanmaku() const {
  return VideoListModel::formatCount(m_currentVideo.danmaku);
}
QString BiliController::videoDuration() const {
  return VideoListModel::formatDuration(m_currentVideo.duration);
}
QString BiliController::playbackProgressText() const {
  int progress = 0;
  if (m_playbackProgressCid > 0 && m_playbackProgressCid == m_currentVideo.cid && m_playbackProgressSeconds > 0) {
    progress = m_playbackProgressSeconds;
  }
  return QString("%1 / %2").arg(VideoListModel::formatDuration(progress), VideoListModel::formatDuration(m_currentVideo.duration));
}
QString BiliController::videoBvid() const { return m_currentVideo.bvid; }
qint64 BiliController::videoCid() const { return m_currentVideo.cid; }
qint64 BiliController::videoAid() const { return m_currentVideo.aid; }
QString BiliController::videoPubDate() const {
  if (m_currentVideo.pubdate <= 0) return "未知日期";
  QDateTime dt = QDateTime::fromSecsSinceEpoch(m_currentVideo.pubdate);
  return dt.toString("yyyy-MM-dd HH:mm");
}

QString BiliController::playUrl() const { return m_playUrl; }
int BiliController::playQuality() const { return m_playQuality; }

QVariantList BiliController::subtitleList() const {
  QVariantList list;
  for (const QJsonValue &v : m_subtitleItems) {
    if (v.isObject()) {
      const QJsonObject item = v.toObject();
      QVariantMap map = item.toVariantMap();
      map["subtitleId"] = subtitleItemId(item);
      list << map;
    }
  }
  return list;
}

QVariantList BiliController::acceptQualities() const {
  QVariantList list;
  for (int q : m_acceptQualities) {
    list << q;
  }
  return list;
}

bool BiliController::loggedIn() const { return m_loggedIn; }
QString BiliController::userName() const { return m_userName; }
QString BiliController::userFace() const { return m_userFace; }
QString BiliController::qrcodeUrl() const { return m_qrcodeUrl; }
qint64 BiliController::userId() const { return m_userId; }
int BiliController::userLevel() const { return m_userLevel; }
int BiliController::userExp() const { return m_userExp; }
int BiliController::userExpMin() const { return m_userExpMin; }
int BiliController::userExpNext() const { return m_userExpNext; }
double BiliController::userExpProgress() const {
  if (m_userExpNext > 0 && m_userExp >= 0) {
    double progress = m_userExp * 1.0 / m_userExpNext;
    return qBound(0.0, progress, 1.0);
  }
  return 0.0;
}
double BiliController::userCoins() const { return m_userCoins; }
int BiliController::userFans() const { return m_userFans; }
int BiliController::userFollowing() const { return m_userFollowing; }
QString BiliController::userSign() const { return m_userSign; }
QString BiliController::userVipLabel() const { return m_userVipLabel; }
bool BiliController::userIsVip() const { return m_userIsVip; }
bool BiliController::userInfoLoaded() const { return m_userInfoUpdatedAtMs > 0; }
bool BiliController::userInfoLoading() const { return m_userInfoRefreshPending; }

QString BiliController::globalError() const { return m_globalError; }
bool BiliController::isLoading() const { return m_isLoading; }

void BiliController::setGlobalError(const QString &error) {
  if (m_globalError != error) {
    m_globalError = error;
    emit globalErrorChanged();
  }
}

void BiliController::setFavoriteState(bool favorited) {
  if (m_isFavorited == favorited) return;
  m_isFavorited = favorited;
  emit favoriteStatusChanged();
}

void BiliController::setCoinState(bool coined) {
  if (m_isCoined == coined) return;
  m_isCoined = coined;
  emit coinStatusChanged();
}

void BiliController::setLikeState(bool liked) {
  if (m_isLiked == liked) return;
  m_isLiked = liked;
  emit likeStatusChanged();
}

void BiliController::setWatchLaterState(bool watchLater) {
  if (m_isWatchLater == watchLater) return;
  m_isWatchLater = watchLater;
  emit watchLaterStatusChanged();
}

void BiliController::clearPlayResult() {
  if (m_playUrl.isEmpty() && m_dashVideoUrl.isEmpty() &&
      m_dashAudioUrl.isEmpty()) return;
  m_playUrl.clear();
  m_dashVideoUrl.clear();
  m_dashAudioUrl.clear();
  emit playUrlChanged();
}

void BiliController::setPlayResult(const QString &playUrl, int playQuality,
                                   const QString &dashVideoUrl,
                                   const QString &dashAudioUrl) {
  if (m_playUrl == playUrl && m_playQuality == playQuality &&
      m_dashVideoUrl == dashVideoUrl && m_dashAudioUrl == dashAudioUrl) {
    return;
  }
  m_playUrl = playUrl;
  m_playQuality = playQuality;
  m_dashVideoUrl = dashVideoUrl;
  m_dashAudioUrl = dashAudioUrl;
  emit playUrlChanged();
}

void BiliController::clearAcceptQualities() {
  if (m_acceptQualities.isEmpty()) return;
  m_acceptQualities.clear();
  emit acceptQualitiesChanged();
}

void BiliController::setAcceptQualities(const QVector<int> &qualities) {
  if (qualities.isEmpty() || m_acceptQualities == qualities) return;
  m_acceptQualities = qualities;
  emit acceptQualitiesChanged();
}

void BiliController::clearSubtitleItems() {
  m_subtitleItemsKey.clear();
  m_subtitleItemsLoadingKey.clear();
  setSubtitleItems(QJsonArray());
}

void BiliController::setSubtitleItems(const QJsonArray &items) {
  if (m_subtitleItems == items) return;
  m_subtitleItems = items;
  emit subtitleListChanged();
  applyDefaultSubtitleSelection();
}

void BiliController::clearSelectedSubtitle() {
  setSelectedSubtitle(0, QString());
  m_subtitleSelectionOverridden = false;
}

void BiliController::setSelectedSubtitle(qint64 subtitleId,
                                         const QString &label) {
  if (m_selectedSubtitleId == subtitleId && m_selectedSubtitleLabel == label) return;
  m_selectedSubtitleId = subtitleId;
  m_selectedSubtitleLabel = label;
  emit selectedSubtitleChanged();
}

bool BiliController::applyDefaultSubtitleSelection() {
  if (!m_defaultSubtitleEnabled || m_subtitleSelectionOverridden ||
      m_selectedSubtitleId > 0 || m_subtitleItems.isEmpty()) {
    return false;
  }

  for (int i = 0; i < m_subtitleItems.size(); ++i) {
    const QJsonObject item = m_subtitleItems.at(i).toObject();
    if (!isChineseSubtitleItem(item) || !hasSubtitleUrl(item)) {
      continue;
    }
    const qint64 subtitleId = subtitleItemId(item);
    if (subtitleId <= 0) {
      continue;
    }
    setSelectedSubtitle(subtitleId, subtitleItemLabel(item, i));
    return true;
  }
  return false;
}

QString BiliController::currentSubtitleRequestKey() const {
  if (m_currentVideo.aid <= 0 || m_currentVideo.cid <= 0) {
    return QString();
  }
  return QString("%1:%2:%3")
      .arg(m_currentVideo.bvid)
      .arg(m_currentVideo.aid)
      .arg(m_currentVideo.cid);
}

QString BiliController::selectedSubtitleAssUrl() const {
  if (m_selectedSubtitleId <= 0) {
    return QString();
  }

  QUrl subtitleUrl(QStringLiteral("/video/subtitle/ass/file"));
  QUrlQuery query;
  query.addQueryItem("aid", QString::number(m_currentVideo.aid));
  query.addQueryItem("cid", QString::number(m_currentVideo.cid));
  query.addQueryItem("bvid", m_currentVideo.bvid);
  query.addQueryItem("sid", QString::number(m_selectedSubtitleId));
  for (const QJsonValue &value : m_subtitleItems) {
    const QJsonObject item = value.toObject();
    if (subtitleItemId(item) == m_selectedSubtitleId) {
      const QString url = subtitleItemUrl(item);
      if (!url.isEmpty()) {
        query.addQueryItem("subtitle_url", url);
      }
      break;
    }
  }
  query.addQueryItem("font_size", QString::number(m_subtitleFontSize));
  query.addQueryItem("margin_v", QString::number(m_subtitleMarginV));
  query.addQueryItem("spacing", QString::number(m_subtitleSpacing, 'f', 2));
  query.addQueryItem("weight", QString::number(m_subtitleWeight));
  query.addQueryItem("color_preset", m_subtitleColorPreset);
  query.addQueryItem("outline_enabled", m_subtitleOutlineEnabled ? "1" : "0");
  query.addQueryItem("outline_width", QString::number(m_subtitleOutlineWidth));
  query.addQueryItem("background_enabled", m_subtitleBackgroundEnabled ? "1" : "0");
  query.addQueryItem("background_opacity", QString::number(m_subtitleBackgroundOpacity, 'f', 2));
  subtitleUrl.setQuery(query);
  return subtitleUrl.toString();
}

// ====== Models ======

QObject *BiliController::feed() const { return m_feedModule.get(); }
QObject *BiliController::comments() const { return m_commentModule.get(); }
QObject *BiliController::history() const { return m_historyModule.get(); }
QObject *BiliController::search() const { return m_searchModule.get(); }
QObject *BiliController::favorite() const { return m_favoriteModule.get(); }
QObject *BiliController::auth() const { return m_loginModule.get(); }
QObject *BiliController::video() const { return m_videoModule.get(); }
QObject *BiliController::playback() const { return m_playbackModule.get(); }
QObject *BiliController::up() const { return m_upModule.get(); }
QObject *BiliController::season() const { return m_seasonModule.get(); }
QObject *BiliController::viewer() const { return m_viewerModule.get(); }

void BiliController::clearError() {
  m_backendRestartRequired = false;
  setGlobalError("");
}

void BiliController::cancelAll() {
  // 先落定状态再 abort：abort() 会同步触发 onError，避免取消被误报为失败

  // 立即重置前端可见加载状态，避免取消后卡在 loading UI
  m_loadingCount = 0;
  m_videoDetailLoadingBvid.clear();
  m_videoDetailPreloadingBvids.clear();
  m_playUrlLoadingKey.clear();
  m_acceptQualitiesLoadingKey.clear();
  m_favoriteModule->resetLoadingState();
  m_commentModule->resetReplyState();
  if (m_isLoading) {
    m_isLoading = false;
    emit isLoadingChanged();
  }

  // 重置各模型加载状态，避免它们因 abort 后未恢复而阻塞后续操作
  if (m_popularModel) m_popularModel->setLoading(false);
  if (m_rankingModel) m_rankingModel->setLoading(false);
  if (m_weeklyModel) m_weeklyModel->setLoading(false);
  if (m_searchModel) m_searchModel->setLoading(false);
  if (m_commentModel) m_commentModel->setLoading(false);
  if (m_commentReplyModel) m_commentReplyModel->setLoading(false);
  if (m_hotSearchModel) m_hotSearchModel->setLoading(false);
  if (m_dynamicModel) m_dynamicModel->setLoading(false);
  if (m_upDynamicModel) m_upDynamicModel->setLoading(false);
  if (m_favoriteFolderModel) m_favoriteFolderModel->setLoading(false);
  if (m_favoriteItemModel) m_favoriteItemModel->setLoading(false);
  if (m_recentHistoryModel) m_recentHistoryModel->setLoading(false);
  if (m_watchLaterModel) m_watchLaterModel->setLoading(false);
  if (m_upVideoModel) m_upVideoModel->setLoading(false);
  if (m_seasonVideoModel) m_seasonVideoModel->setLoading(false);
  if (m_upSeasonModel) m_upSeasonModel->setLoading(false);

  if (m_network) {
    m_network->cancelAllRequests();
  }

  emit toastMessage("已取消当前请求");
}


// ====== 登录状态持久化 ======

void BiliController::loadLoginStatus() {
  // 登录状态由内置后端维护，这里只做一次后台校验
  QTimer::singleShot(0, this, [this]() { m_loginModule->checkLoginStatus(); });
}

void BiliController::clearLocalLoginState() {
  m_loggedIn = false;
  m_userName = "";
  m_userFace = "";
  m_userId = 0;
  m_userLevel = 0;
  m_userExp = 0;
  m_userExpMin = 0;
  m_userExpNext = 0;
  m_userCoins = 0;
  m_userFans = 0;
  m_userFollowing = 0;
  m_userSign = "";
  m_userVipLabel = "";
  m_userIsVip = false;
  m_loginInfoUpdatedAtMs = 0;
  m_userInfoUpdatedAtMs = 0;
  m_loginInfoRefreshPending = false;
  m_userInfoRefreshPending = false;
  setFavoriteState(false);
  setCoinState(false);
  setLikeState(false);
  setWatchLaterState(false);
  emit loginStateChanged();
  emit userProfileStateChanged();
}

// ====== QML API delegates ======

void BiliController::fetchUserInfo(qint64 mid) { m_loginModule->fetchUserInfo(mid); }

void BiliController::setSeasonVideoTotal(int total) {
  total = qMax(0, total);
  if (m_seasonVideoTotal == total) return;
  m_seasonVideoTotal = total;
  emit seasonVideoTotalChanged();
}

void BiliController::setUpVideoTotal(int total) {
  total = qMax(0, total);
  if (m_upVideoTotal == total) return;
  m_upVideoTotal = total;
  emit upVideoTotalChanged();
}

// 状态在 BiliUpModule，这里只转调
int BiliController::upLastWatchedRank() const {
  return m_upModule->lastWatchedRank();
}
