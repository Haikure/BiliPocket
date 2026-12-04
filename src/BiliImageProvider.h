#pragma once

#include <QAtomicInt>
#include <QByteArray>
#include <QCache>
#include <QImage>
#include <QMutex>
#include <QNetworkAccessManager>
#include <QPointer>
#include <QQuickAsyncImageProvider>
#include <QQuickImageResponse>
#include <QReadWriteLock>
#include <QRunnable>
#include <QSharedPointer>
#include <QThread>
#include <QThreadPool>

class BiliNetwork;
struct BiliImageRequest;

// Each QML consumer has its own response; only the shared task performs I/O.
class BiliImageResponse : public QQuickImageResponse {
  Q_OBJECT
public:
  explicit BiliImageResponse(const QImage &image);
  explicit BiliImageResponse(const QSharedPointer<BiliImageRequest> &request);
  ~BiliImageResponse() override;

  QQuickTextureFactory *textureFactory() const override;
  void cancel() override;
  void complete(const QImage &image);

private:
  QImage m_image;
  QSharedPointer<BiliImageRequest> m_request;
  QAtomicInt m_cancelled;
};

class BiliImageTask : public QRunnable {
public:
  BiliImageTask(const QString &id, const QSize &requestedSize,
                QCache<QString, QImage> *cache, QReadWriteLock *cacheLock,
                const QSharedPointer<BiliImageRequest> &request);
  ~BiliImageTask() override;
  void run() override;

private:
  QString m_id;
  QSize m_requestedSize;
  QImage m_image;
  QCache<QString, QImage> *m_cache;
  QReadWriteLock *m_cacheLock;
  QSharedPointer<BiliImageRequest> m_request;
  QString m_cacheKey;
  bool m_finished = false;

  bool cancelled() const;
  void finish();
  QImage downloadImage(const QString &url);
  QImage scaledForRequestedSize(const QImage &image) const;
  static QImage createPlaceholder(int w = 160, int h = 100);
  static bool isValidImageData(const QByteArray &data);
  QImage decodeImageData(const QByteArray &data) const;
  static QImage roundCropped(const QImage &image);
};

class BiliImageProvider : public QQuickAsyncImageProvider {
public:
  explicit BiliImageProvider(BiliNetwork *network);
  ~BiliImageProvider() override;

  QQuickImageResponse *
  requestImageResponse(const QString &id, const QSize &requestedSize) override;

  static QImage cachedImage(const QString &source, const QSize &requestedSize);
  static QByteArray cachedImageData(const QString &source);
  static constexpr int MAX_CACHE_COST = 20 * 1024 * 1024;
  static constexpr int MAX_CONCURRENT = 4;

private:
  QPointer<BiliNetwork> m_network;
  QThreadPool m_threadPool;
};
