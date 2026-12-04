#pragma once

#include <QObject>
#include <QSize>
#include <QtGlobal>
#include <QString>

class BiliController;

class BiliViewerModule : public QObject {
  Q_OBJECT
public:
  explicit BiliViewerModule(BiliController *controller);
  Q_INVOKABLE void prepareImageForViewer(const QString &url,
                                        const QString &previewSource = QString(),
                                        const QSize &previewSize = QSize());

private:
  BiliController *m_controller;
  QString m_pendingImageUrl;
  quint64 m_imageRequestSerial = 0;
};
