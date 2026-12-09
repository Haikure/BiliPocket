#include "modules/viewer/BiliViewerModule.h"
#include "BiliController.h"
#include "BiliImageProvider.h"
#include "BiliNetwork.h"

#include <QBuffer>
#include <QCryptographicHash>
#include <QDir>
#include <QFileInfo>
#include <QImageReader>
#include <QNetworkReply>
#include <QPointer>
#include <QSaveFile>
#include <QUrl>

namespace {

QString biliViewerImageExtFromUrl(const QString &url) {
  QString path = QUrl(url).path().toLower();
  if (path.endsWith(".jpg") || path.endsWith(".jpeg")) return ".jpg";
  if (path.endsWith(".png")) return ".png";
  if (path.endsWith(".webp")) return ".webp";
  if (path.endsWith(".gif")) return ".gif";
  if (path.endsWith(".bmp")) return ".bmp";
  return ".jpg";
}

bool saveViewerImage(const QString &path, const QByteArray &data) {
  QBuffer buffer;
  buffer.setData(data);
  buffer.open(QIODevice::ReadOnly);
  QImageReader reader(&buffer);
  if (!reader.canRead()) return false;
  QSaveFile file(path);
  if (!file.open(QIODevice::WriteOnly) || file.write(data) != data.size()) return false;
  return file.commit();
}

QString saveViewerPreview(const QString &path, const QString &source, const QSize &size) {
  if (source.isEmpty()) return QString();
  // Keep the CDN bytes when available, so the fallback is not a cropped thumbnail.
  const auto data = BiliImageProvider::cachedImageData(source);
  if (!data.isEmpty() && saveViewerImage(path, data)) return path;
  const auto image = BiliImageProvider::cachedImage(source, size);
  if (image.isNull()) return QString();
  QSaveFile file(path);
  if (!file.open(QIODevice::WriteOnly) || !image.save(&file, "PNG") || !file.commit())
    return QString();
  return path;
}

}  // namespace

BiliViewerModule::BiliViewerModule(BiliController *controller)
    : QObject(controller), m_controller(controller) {}

void BiliViewerModule::prepareImageForViewer(const QString &url,
                                            const QString &previewSource,
                                            const QSize &previewSize) {
  QString u = url.trimmed();
  if (u.isEmpty()) {
    emit m_controller->toastMessage("图片地址为空");
    return;
  }

  if (u.startsWith("//")) u = "https:" + u;
  if (!u.startsWith("http://") && !u.startsWith("https://") && !u.startsWith("file://") && !QFileInfo(u).isAbsolute()) {
    u = "https://" + u;
  }
  if (m_pendingImageUrl == u) return;
  const auto serial = ++m_imageRequestSerial;
  m_pendingImageUrl.clear();

  // 本地文件直接交给查看器
  if (u.startsWith("file://")) {
    emit m_controller->commentImageReadyForViewer(QUrl(u).toLocalFile());
    return;
  }
  if (QFileInfo(u).isAbsolute() && QFileInfo(u).exists()) {
    emit m_controller->commentImageReadyForViewer(u);
    return;
  }

  QUrl qurl(u);
  if (!qurl.isValid()) {
    emit m_controller->toastMessage("无效的图片地址");
    return;
  }

  QDir dir("/tmp/bili_plugin_images");
  if (!dir.exists() && !dir.mkpath(".")) {
    emit m_controller->toastMessage("无法创建图片缓存目录");
    return;
  }

  QByteArray hash = QCryptographicHash::hash(u.toUtf8(), QCryptographicHash::Md5).toHex();
  QString path = dir.absoluteFilePath(QString::fromLatin1(hash) + biliViewerImageExtFromUrl(u));

  if (QFileInfo(path).exists() && QFileInfo(path).size() > 0) {
    emit m_controller->commentImageReadyForViewer(path);
    return;
  }

  // The provider may already have downloaded the original through another view.
  const auto originalSource = QStringLiteral("image://bili/original/") +
                              QString::fromLatin1(QUrl::toPercentEncoding(u));
  const auto originalData = BiliImageProvider::cachedImageData(originalSource);
  if (!originalData.isEmpty() && saveViewerImage(path, originalData)) {
    emit m_controller->commentImageReadyForViewer(path);
    return;
  }

  m_pendingImageUrl = u;
  QPointer<BiliViewerModule> self(this);
  const QString previewPath = dir.absoluteFilePath(QString::fromLatin1(hash) + ".preview.png");
  m_controller->network()->downloadImage(
      qurl,
      [self, path, previewPath, previewSource, previewSize, serial](const QByteArray &data) {
        if (!self) return;
        const bool saved = saveViewerImage(path, data);
        if (self->m_imageRequestSerial != serial) return;
        self->m_pendingImageUrl.clear();
        if (saved) {
          emit self->m_controller->commentImageReadyForViewer(path);
        } else if (!saveViewerPreview(previewPath, previewSource, previewSize).isEmpty()) {
          emit self->m_controller->commentImageReadyForViewer(previewPath);
          emit self->m_controller->toastMessage("原图无法打开，已打开预览图");
        } else {
          emit self->m_controller->toastMessage("图片缓存失败或图片格式无效");
        }
      },
      [self, previewPath, previewSource, previewSize, serial](int code, const QString &message) {
        if (!self || self->m_imageRequestSerial != serial) return;
        self->m_pendingImageUrl.clear();
        if (code == QNetworkReply::OperationCanceledError) return;
        if (!saveViewerPreview(previewPath, previewSource, previewSize).isEmpty()) {
          emit self->m_controller->commentImageReadyForViewer(previewPath);
          emit self->m_controller->toastMessage("原图加载失败，已打开预览图");
        } else {
          emit self->m_controller->toastMessage("图片打开失败：" + message);
        }
      });
}
