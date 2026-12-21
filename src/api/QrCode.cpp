#include "api/QrCode.h"

#include <QBuffer>
#include <QColor>
#include <QPainter>
#include <qrcodegen.hpp>

namespace BiliBackend {

QImage encodeQrCodeImage(const QString &text, int sizePx) {
  if (text.isEmpty() || sizePx <= 0) {
    return QImage();
  }

  const QByteArray utf8 = text.toUtf8();
  const qrcodegen::QrCode qr =
      qrcodegen::QrCode::encodeText(utf8.constData(), qrcodegen::QrCode::Ecc::MEDIUM);

  const int modules = qr.getSize();
  constexpr int kQuietZone = 4;
  const int totalModules = modules + kQuietZone * 2;

  // 先在精确模块网格上绘制，再最近邻缩放到目标像素尺寸，确保边缘锐利无模糊。
  QImage grid(totalModules, totalModules, QImage::Format_RGB32);
  grid.fill(Qt::white);
  for (int y = 0; y < modules; ++y) {
    for (int x = 0; x < modules; ++x) {
      if (qr.getModule(x, y)) {
        grid.setPixelColor(x + kQuietZone, y + kQuietZone, Qt::black);
      }
    }
  }

  QImage out(sizePx, sizePx, QImage::Format_RGB32);
  out.fill(Qt::white);
  const int scale = qMax(1, sizePx / totalModules);
  const int drawSize = totalModules * scale;
  const int offset = (sizePx - drawSize) / 2;

  QPainter painter(&out);
  painter.setRenderHint(QPainter::SmoothPixmapTransform, false);
  painter.drawImage(QRect(offset, offset, drawSize, drawSize), grid);
  return out;
}

QString encodeQrCodeDataUri(const QString &text, int sizePx) {
  const QImage img = encodeQrCodeImage(text, sizePx);
  if (img.isNull()) {
    return QString();
  }
  QByteArray pngBytes;
  QBuffer buf(&pngBytes);
  if (!buf.open(QIODevice::WriteOnly) || !img.save(&buf, "PNG")) {
    return QString();
  }
  return QStringLiteral("data:image/png;base64,") + QString::fromLatin1(pngBytes.toBase64());
}

} // namespace BiliBackend
