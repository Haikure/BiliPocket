#include "app/ImageProvider.h"
#include "app/NetworkApi.h"
#include <QBuffer>
#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDateTime>
#include <QDebug>
#include <QDir>
#include <QEventLoop>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QImageReader>
#include <QMetaObject>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QPainter>
#include <QPainterPath>
#include <QQuickTextureFactory>
#include <QSaveFile>
#include <QStringList>
#include <QThread>
#include <QTimer>
#include <QUrl>
#include <memory>

// 调试开关
#ifdef DEBUG_IMAGE_PROVIDER
#define IMG_DEBUG qDebug() << "[BiliImg]" << QThread::currentThread()
#else
#define IMG_DEBUG                                                              \
  if (0)                                                                       \
  qDebug()
#endif

struct BiliImageRequest {
  QAtomicInt consumers{0};
  QAtomicInt stopped{0};
  QList<QPointer<BiliImageResponse>> responses;
  QPointer<QNetworkReply> reply;
  QPointer<QThreadPool> pool;
  QRunnable *task = nullptr;
  int priority = 0;
};

namespace {

QMutex g_imageRequestsMutex;
QHash<QString, QSharedPointer<BiliImageRequest>> g_imageRequests;
QReadWriteLock g_imageCacheLock;
QCache<QString, QImage> g_imageCache(BiliImageProvider::MAX_CACHE_COST);

constexpr const char *kOriginalImagePrefix = "original/";
constexpr const char *kSizedImagePrefix = "size/";
constexpr const char *kRoundImagePrefix = "round/";

bool isNumericParam(const QString &param, QLatin1Char suffix) {
  if (!param.endsWith(suffix) || param.size() <= 1)
    return false;

  bool ok = false;
  param.left(param.size() - 1).toLongLong(&ok);
  return ok;
}

QString appendBiliSizeLimitToPath(const QString &path, int maxWidth,
                                  int maxHeight) {
  const int atIndex = path.lastIndexOf(QLatin1Char('@'));
  if (atIndex < 0)
    return path + QStringLiteral("@%1w_%2h").arg(maxWidth).arg(maxHeight);

  QString params = path.mid(atIndex + 1);
  QString format;
  const QStringList formats = {
      QStringLiteral(".avg_color"), QStringLiteral(".jpeg"),
      QStringLiteral(".jpg"),       QStringLiteral(".webp"),
      QStringLiteral(".avif"),      QStringLiteral(".png")};

  for (const QString &candidate : formats) {
    if (params.endsWith(candidate, Qt::CaseInsensitive)) {
      format = params.right(candidate.size());
      params.chop(candidate.size());
      break;
    }
  }

  QStringList keptParams;
  for (const QString &param : params.split(QLatin1Char('_'), Qt::SkipEmptyParts)) {
    if (isNumericParam(param, QLatin1Char('w')) ||
        isNumericParam(param, QLatin1Char('h'))) {
      continue;
    }
    keptParams.append(param);
  }

  keptParams.append(QStringLiteral("%1w").arg(maxWidth));
  keptParams.append(QStringLiteral("%1h").arg(maxHeight));

  return path.left(atIndex + 1) + keptParams.join(QLatin1Char('_')) + format;
}

QString withBiliImageSizeLimit(const QString &urlString, int maxWidth = 320,
                               int maxHeight = 170) {
  QUrl url(urlString);
  const QString host = url.host().toLower();
  const bool isBiliImageHost =
      host == QStringLiteral("hdslb.com") ||
      host.endsWith(QStringLiteral(".hdslb.com")) ||
      host == QStringLiteral("biliimg.com") ||
      host.endsWith(QStringLiteral(".biliimg.com"));

  if (!url.isValid() || !isBiliImageHost ||
      !url.path().startsWith(QStringLiteral("/bfs/"))) {
    return urlString;
  }

  url.setPath(appendBiliSizeLimitToPath(url.path(), maxWidth, maxHeight));
  return url.toString();
}

QString normalizedImageId(QString source) {
  const QString providerPrefix = QStringLiteral("image://bili/");
  if (source.startsWith(providerPrefix))
    source.remove(0, providerPrefix.size());
  if (source.startsWith(QLatin1String("priority/")))
    source.remove(0, 9);
  return source;
}

QString imageCacheKey(const QString &source, const QSize &size) {
  QString key = normalizedImageId(source);
  if (size.width() > 0 && size.height() > 0)
    key += QStringLiteral("@%1x%2").arg(size.width()).arg(size.height());
  return key;
}

struct ImageSource {
  QString url;
  bool round = false;
};

ImageSource resolveImageSource(const QString &id) {
  ImageSource source{normalizedImageId(id), false};
  source.round = source.url.startsWith(QLatin1String(kRoundImagePrefix));
  if (source.round)
    source.url.remove(0, QString::fromLatin1(kRoundImagePrefix).size());

  int limitWidth = 320;
  int limitHeight = 170;
  const bool original = source.url.startsWith(QLatin1String(kOriginalImagePrefix));
  if (original) {
    source.url.remove(0, QString::fromLatin1(kOriginalImagePrefix).size());
  } else if (source.url.startsWith(QLatin1String(kSizedImagePrefix))) {
    source.url.remove(0, QString::fromLatin1(kSizedImagePrefix).size());
    const int slash = source.url.indexOf(QLatin1Char('/'));
    if (slash > 0) {
      const QString spec = source.url.left(slash);
      const int x = spec.indexOf(QLatin1Char('x'));
      if (x > 0) {
        bool widthOk = false, heightOk = false;
        const int width = spec.left(x).toInt(&widthOk);
        const int height = spec.mid(x + 1).toInt(&heightOk);
        if (widthOk && heightOk && width > 0 && height > 0 && width <= 4096 && height <= 4096) {
          limitWidth = width;
          limitHeight = height;
        }
      }
      source.url.remove(0, slash + 1);
    }
  }

  if (source.url.startsWith(QLatin1String("data:image/")))
    return source;

  const int query = source.url.indexOf(QLatin1Char('?'));
  if (query >= 0)
    source.url.truncate(query);
  if (source.url.contains(QLatin1Char('%')))
    source.url = QUrl::fromPercentEncoding(source.url.toUtf8());
  if (source.url.startsWith(QLatin1String("//")))
    source.url.prepend(QLatin1String("https:"));
  if (!source.url.startsWith(QLatin1String("http://")) &&
      !source.url.startsWith(QLatin1String("https://"))) {
    source.url.clear();
    return source;
  }
  if (!original)
    source.url = withBiliImageSizeLimit(source.url, limitWidth, limitHeight);
  return source;
}

// ========== 磁盘缓存 ==========
// 键为最终下载 URL 的 SHA-1，存原始字节；圆形等后处理变体共用同一份数据。

constexpr qint64 kMaxDiskCacheBytes = 30LL * 1024 * 1024;      // 总上限 ~30MB
constexpr qint64 kMaxDiskCacheEntryBytes = 5LL * 1024 * 1024;  // 单文件上限

QString resolveDiskCacheDir() {
  // /userdisk 为持久存储，不可写时退回 /tmp（重启即失）
  const QStringList candidates = {
      QStringLiteral("/userdisk/PenMods/plugins/bili_plugin/image_cache"),
      QStringLiteral("/tmp/bili_plugin_image_cache")};
  for (const QString &path : candidates) {
    QDir dir(path);
    if ((dir.exists() || dir.mkpath(QStringLiteral("."))) &&
        QFileInfo(dir.absolutePath()).isWritable()) {
      return dir.absolutePath();
    }
  }
  return QString();
}

const QString &diskCacheDir() {
  static const QString dir = resolveDiskCacheDir(); // 线程安全的一次性初始化
  return dir;
}

QString diskCachePathForUrl(const QString &url) {
  const QString &dir = diskCacheDir();
  if (dir.isEmpty())
    return QString();
  const QByteArray hash =
      QCryptographicHash::hash(url.toUtf8(), QCryptographicHash::Sha1).toHex();
  return dir + QLatin1Char('/') + QString::fromLatin1(hash) +
         QStringLiteral(".img");
}

QByteArray readDiskCache(const QString &url) {
  const QString path = diskCachePathForUrl(url);
  if (path.isEmpty())
    return QByteArray();

  QByteArray data;
  {
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly))
      return QByteArray();
    data = file.readAll();
  }

  if (!data.isEmpty()) {
    // 刷新 mtime，让清理近似 LRU
    QFile touch(path);
    if (touch.open(QIODevice::ReadWrite)) {
      touch.setFileTime(QDateTime::currentDateTime(),
                        QFileDevice::FileModificationTime);
    }
  }
  return data;
}

void writeDiskCache(const QString &url, const QByteArray &data) {
  if (data.isEmpty() || (qint64)data.size() > kMaxDiskCacheEntryBytes)
    return;
  const QString path = diskCachePathForUrl(url);
  if (path.isEmpty())
    return;

  // QSaveFile 原子改名，避免留下半截文件；失败静默忽略
  QSaveFile file(path);
  if (!file.open(QIODevice::WriteOnly))
    return;
  if (file.write(data) != data.size()) {
    file.cancelWriting();
    return;
  }
  file.commit();
}

void pruneDiskCache() {
  const QString &dirPath = diskCacheDir();
  if (dirPath.isEmpty())
    return;

  QDir dir(dirPath);
  // QDir::Time 为最新在前，加 Reversed 后最旧在前
  const QFileInfoList files = dir.entryInfoList(
      QDir::Files | QDir::NoSymLinks, QDir::Time | QDir::Reversed);

  qint64 total = 0;
  for (const QFileInfo &info : files)
    total += info.size();

  for (const QFileInfo &info : files) {
    if (total <= kMaxDiskCacheBytes)
      break;
    if (QFile::remove(info.absoluteFilePath()))
      total -= info.size();
  }
}

// 不用 QRunnable::create：其参数为标准库类型且实现在 Qt 库内，
// 本项目用 libc++ 而设备上的 Qt 用 libstdc++，符号对不上
class PruneDiskCacheTask final : public QRunnable {
public:
  void run() override { pruneDiskCache(); }
};

// 每线程复用 NAM：下载由线程池线程内的局部 QEventLoop 同步驱动，
// 二者同线程满足亲和性要求，复用可保持 keep-alive 与 TLS 会话
QNetworkAccessManager *threadNetworkManager() {
  thread_local std::unique_ptr<QNetworkAccessManager> nam;
  if (!nam)
    nam.reset(new QNetworkAccessManager);
  return nam.get();
}

} // namespace

// ========== BiliImageResponse 实现 ==========

BiliImageResponse::BiliImageResponse(const QImage &image)
    : m_image(image), m_cancelled(0) {
  QTimer::singleShot(0, this, [this]() { emit finished(); });
}

BiliImageResponse::BiliImageResponse(const QSharedPointer<BiliImageRequest> &request)
    : m_request(request), m_cancelled(0) {
  m_request->consumers.fetchAndAddRelaxed(1);
}

BiliImageResponse::~BiliImageResponse() { cancel(); }

void BiliImageResponse::cancel() {
  if (m_cancelled.fetchAndStoreRelaxed(1) || !m_request)
    return;
  if (m_request->consumers.fetchAndAddRelaxed(-1) == 1) {
    QMutexLocker locker(&g_imageRequestsMutex);
    if (m_request->reply)
      QMetaObject::invokeMethod(m_request->reply.data(), "abort", Qt::QueuedConnection);
  }
}

void BiliImageResponse::complete(const QImage &image) {
  m_image = image;
  emit finished();
}

QQuickTextureFactory *BiliImageResponse::textureFactory() const {
  return QQuickTextureFactory::textureFactoryForImage(m_image);
}

BiliImageTask::BiliImageTask(const QString &id, const QSize &requestedSize,
                           QCache<QString, QImage> *cache, QReadWriteLock *cacheLock,
                           const QSharedPointer<BiliImageRequest> &request)
    : m_id(normalizedImageId(id)), m_requestedSize(requestedSize), m_cache(cache),
      m_cacheLock(cacheLock), m_request(request), m_cacheKey(imageCacheKey(id, requestedSize)) {}

BiliImageTask::~BiliImageTask() {
  if (!m_finished)
    finish();
}

bool BiliImageTask::cancelled() const {
  return m_request->stopped.loadRelaxed() || m_request->consumers.loadRelaxed() == 0;
}

void BiliImageTask::finish() {
  if (m_finished)
    return;
  m_finished = true;
  QList<QPointer<BiliImageResponse>> responses;
  {
    QMutexLocker locker(&g_imageRequestsMutex);
    if (g_imageRequests.value(m_cacheKey) == m_request)
      g_imageRequests.remove(m_cacheKey);
    responses.swap(m_request->responses);
    m_request->reply.clear();
    m_request->task = nullptr;
    m_request->pool.clear();
  }
  for (const auto &response : responses) {
    if (!response)
      continue;
    const QImage result = m_image;
    QMetaObject::invokeMethod(response.data(), [response, result]() {
      if (response)
        response->complete(result);
    }, Qt::QueuedConnection);
  }
}

QImage BiliImageTask::createPlaceholder(int w, int h) {
  if (w <= 0) w = 160;
  if (h <= 0) h = 100;
  QImage placeholder(w, h, QImage::Format_RGB32);
  placeholder.fill(QColor(50, 50, 50));
  return placeholder;
}

bool BiliImageTask::isValidImageData(const QByteArray &data) {
  if (data.size() < 4)
    return false;

  const uchar *d = reinterpret_cast<const uchar *>(data.constData());

  // JPEG: FF D8 FF
  if (d[0] == 0xFF && d[1] == 0xD8 && d[2] == 0xFF)
    return true;

  // PNG: 89 50 4E 47
  if (d[0] == 0x89 && d[1] == 0x50 && d[2] == 0x4E && d[3] == 0x47)
    return true;

  // GIF: 47 49 46
  if (d[0] == 'G' && d[1] == 'I' && d[2] == 'F')
    return true;

  // BMP: 42 4D
  if (d[0] == 'B' && d[1] == 'M')
    return true;

  // WebP: RIFF....WEBP
  if (data.size() >= 12 && d[0] == 'R' && d[1] == 'I' && d[2] == 'F' &&
      d[3] == 'F' && d[8] == 'W' && d[9] == 'E' && d[10] == 'B' &&
      d[11] == 'P') {
    return true;
  }

  return false;
}

QImage BiliImageTask::scaledForRequestedSize(const QImage &image) const {
  if (image.isNull() || m_requestedSize.width() <= 0 || m_requestedSize.height() <= 0)
    return image;

  if (image.width() <= m_requestedSize.width() &&
      image.height() <= m_requestedSize.height()) {
    return image;
  }

  return image.scaled(m_requestedSize, Qt::KeepAspectRatioByExpanding,
                      Qt::SmoothTransformation);
}

QImage BiliImageTask::decodeImageData(const QByteArray &data) const {
  if (data.isEmpty() || !isValidImageData(data))
    return QImage();
  QBuffer buffer;
  buffer.setData(data);
  buffer.open(QIODevice::ReadOnly);
  QImageReader reader(&buffer);
  const QSize originalSize = reader.size();
  QSize decodeSize = originalSize;
  if (decodeSize.width() > 1920 || decodeSize.height() > 1920)
    decodeSize.scale(1920, 1920, Qt::KeepAspectRatio);
  if (m_requestedSize.width() > 0 && m_requestedSize.height() > 0 &&
      decodeSize.width() > m_requestedSize.width() && decodeSize.height() > m_requestedSize.height()) {
    const QSize target = decodeSize.scaled(m_requestedSize, Qt::KeepAspectRatioByExpanding);
    if (target.width() < decodeSize.width() || target.height() < decodeSize.height())
      decodeSize = target;
  }
  if (decodeSize.isValid() && decodeSize != originalSize)
    reader.setScaledSize(decodeSize);

  QImage image = reader.read();
  if (!image.isNull() && (image.width() > 1920 || image.height() > 1920))
    image = image.scaled(1920, 1920, Qt::KeepAspectRatio, Qt::SmoothTransformation);
  return image;
}

QImage BiliImageTask::roundCropped(const QImage &image) {
  if (image.isNull())
    return image;

  const int side = qMin(image.width(), image.height());
  if (side <= 0)
    return QImage();

  // 裁出居中正方形后用圆形路径纹理填充；
  // setClipPath 不做抗锯齿，fillPath 才有平滑边缘
  const QRect squareRect((image.width() - side) / 2,
                         (image.height() - side) / 2, side, side);
  QImage square = image.copy(squareRect);
  if (square.format() != QImage::Format_ARGB32_Premultiplied)
    square = square.convertToFormat(QImage::Format_ARGB32_Premultiplied);

  QImage result(side, side, QImage::Format_ARGB32_Premultiplied);
  result.fill(Qt::transparent);

  QPainter painter(&result);
  painter.setRenderHint(QPainter::Antialiasing, true);
  painter.setRenderHint(QPainter::SmoothPixmapTransform, true);
  QPainterPath path;
  path.addEllipse(QRectF(0, 0, side, side));
  painter.fillPath(path, QBrush(square));
  painter.end();

  return result;
}

QImage BiliImageTask::downloadImage(const QString &url) {
  if (cancelled())
    return QImage();

  QNetworkAccessManager *nam = threadNetworkManager();

  QNetworkRequest request;
  request.setUrl(QUrl(url));
  request.setRawHeader("Referer", "https://www.bilibili.com");
  request.setRawHeader("User-Agent",
                       "Mozilla/5.0 (Linux; Android 11) BiliPocket/1.0");
  request.setMaximumRedirectsAllowed(3);
  request.setAttribute(QNetworkRequest::RedirectPolicyAttribute,
                       QNetworkRequest::NoLessSafeRedirectPolicy);
  // 超时后 abort 请求并触发 finished
  request.setTransferTimeout(30000);

  QNetworkReply *reply = nam->get(request);
  if (!reply)
    return QImage();

  QEventLoop loop;

  bool aborted = false;
  constexpr qint64 maxBytes = 10 * 1024 * 1024;

  QObject::connect(reply, &QNetworkReply::finished, &loop, &QEventLoop::quit);

  QObject::connect(reply, &QNetworkReply::downloadProgress,
                   [reply, this, &aborted](qint64 received, qint64 total) {
                     constexpr qint64 maxBytes = 10 * 1024 * 1024;
                     if (cancelled()) {
                       aborted = true;
                       reply->abort();
                       return;
                     }
                     if (received > maxBytes || total > maxBytes) {
                       aborted = true;
                       reply->abort();
                     }
                   });

  {
    QMutexLocker locker(&g_imageRequestsMutex);
    m_request->reply = reply;
  }
  if (cancelled())
    reply->abort();
  if (!reply->isFinished())
    loop.exec(QEventLoop::ExcludeUserInputEvents);

  QImage image;
  if (!aborted && reply->error() == QNetworkReply::NoError) {
    const QByteArray data = reply->readAll();
    if ((qint64)data.size() <= maxBytes) {
      image = decodeImageData(data);
      if (!image.isNull())
        writeDiskCache(url, data);
    }
  }

  {
    QMutexLocker locker(&g_imageRequestsMutex);
    m_request->reply.clear();
  }
  // NAM 被复用，reply 不能靠 NAM 析构清理；此处仍在 reply 所属线程内
  reply->disconnect();
  delete reply;

  return image;
}

void BiliImageTask::run() {
  {
    // QCache::object updates its LRU list, so cache hits need an exclusive lock.
    QWriteLocker locker(m_cacheLock);
    if (QImage *cached = m_cache->object(m_cacheKey)) {
      m_image = *cached;
      finish();
      return;
    }
  }
  if (cancelled()) {
    finish();
    return;
  }

  const ImageSource source = resolveImageSource(m_id);
  if (source.url.startsWith(QLatin1String("data:image/"))) {
    const int comma = source.url.indexOf(QLatin1Char(','));
    if (comma >= 0)
      m_image = scaledForRequestedSize(decodeImageData(QByteArray::fromBase64(source.url.mid(comma + 1).toUtf8())));
    if (m_image.isNull())
      m_image = createPlaceholder(m_requestedSize.width(), m_requestedSize.height());
    if (source.round)
      m_image = roundCropped(m_image);
    finish();
    return;
  }
  if (source.url.isEmpty()) {
    m_image = createPlaceholder(m_requestedSize.width(), m_requestedSize.height());
    finish();
    return;
  }

  QImage fetched = decodeImageData(readDiskCache(source.url));
  if (fetched.isNull())
    fetched = downloadImage(source.url);
  m_image = scaledForRequestedSize(fetched);
  if (source.round)
    m_image = roundCropped(m_image);

  if (!m_image.isNull()) {
    QWriteLocker locker(m_cacheLock);
    const qint64 bytes = qint64(m_image.bytesPerLine()) * m_image.height();
    const int cost = qMax(int(qMin(bytes, qint64(INT_MAX))), 1024);
    if (cost < 10 * 1024 * 1024)
      m_cache->insert(m_cacheKey, new QImage(m_image), cost);
  }
  if (m_image.isNull()) {
    m_image = createPlaceholder(m_requestedSize.width(), m_requestedSize.height());
    if (source.round)
      m_image = roundCropped(m_image);
  }
  finish();
}

// ========== BiliImageProvider 实现 ==========

// 解码后的图片内存缓存为进程级共享：插件页每次打开都会重建 provider 实例，
// 若缓存随实例销毁，重开时所有封面都要重新解码并逐个淡入（首页卡片闪烁）。

BiliImageProvider::BiliImageProvider(BiliNetwork *network)
    : QQuickAsyncImageProvider(), m_network(network) {
  m_threadPool.setMaxThreadCount(MAX_CONCURRENT);
  // 延长空闲线程存活，避免滚动间隙丢掉每线程 NAM 的 keep-alive 连接
  m_threadPool.setExpiryTimeout(60 * 1000);
  // 清理磁盘缓存中超限的旧文件
  m_threadPool.start(new PruneDiskCacheTask);
}

BiliImageProvider::~BiliImageProvider() {
  IMG_DEBUG << "Destroying...";

  {
    QMutexLocker locker(&g_imageRequestsMutex);
    for (const auto &request : g_imageRequests) {
      if (request->pool != &m_threadPool) continue;
      request->stopped.storeRelaxed(1);
      if (request->reply)
        QMetaObject::invokeMethod(request->reply.data(), "abort", Qt::QueuedConnection);
    }
  }
  m_threadPool.clear();           // 移除未开始的任务
  m_threadPool.waitForDone(5000); // 等待已运行任务完成

  // 共享内存缓存跨插件开合保留，这里不再清空

  IMG_DEBUG << "Destroyed";
}

QImage BiliImageProvider::cachedImage(const QString &source, const QSize &requestedSize) {
  QWriteLocker locker(&g_imageCacheLock);
  if (QImage *image = g_imageCache.object(imageCacheKey(source, requestedSize)))
    return *image;
  return QImage();
}

QByteArray BiliImageProvider::cachedImageData(const QString &source) {
  const ImageSource resolved = resolveImageSource(source);
  if (resolved.url.startsWith(QLatin1String("data:image/"))) {
    const int comma = resolved.url.indexOf(QLatin1Char(','));
    return comma >= 0 ? QByteArray::fromBase64(resolved.url.mid(comma + 1).toUtf8()) : QByteArray();
  }
  return resolved.url.isEmpty() ? QByteArray() : readDiskCache(resolved.url);
}

QQuickImageResponse *
BiliImageProvider::requestImageResponse(const QString &id, const QSize &requestedSize) {
  // Warm images bypass both the network queue and worker scheduling.
  const QImage cached = cachedImage(id, requestedSize);
  if (!cached.isNull())
    return new BiliImageResponse(cached);

  const QString key = imageCacheKey(id, requestedSize);
  QMutexLocker locker(&g_imageRequestsMutex);
  auto request = g_imageRequests.value(key);
  const int priority = id.startsWith(QLatin1String("priority/")) ? 1 : 0;
  if (request && !request->stopped.loadRelaxed() && request->consumers.loadRelaxed() > 0) {
    auto *response = new BiliImageResponse(request);
    request->responses.append(response);
    // A prefetched image can become visible while its shared task is still queued.
    if (priority > request->priority && request->pool && request->task &&
        request->pool->tryTake(request->task)) {
      request->priority = priority;
      request->pool->start(request->task, priority);
    }
    return response;
  }

  request = QSharedPointer<BiliImageRequest>::create();
  auto *response = new BiliImageResponse(request);
  request->responses.append(response);
  g_imageRequests.insert(key, request);
  request->priority = priority;
  request->pool = &m_threadPool;
  request->task = new BiliImageTask(id, requestedSize, &g_imageCache, &g_imageCacheLock, request);
  m_threadPool.start(request->task, priority);
  return response;
}
