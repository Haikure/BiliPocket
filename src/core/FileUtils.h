#pragma once

#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QString>
#include <cerrno>
#include <cstdio>
#include <cstring>
#include <fcntl.h>
#include <unistd.h>

namespace BiliBackend {

inline bool pwriteAll(int fd, const char *data, qint64 len, qint64 offset, QString *errOut) {
  qint64 written = 0;
  while (written < len) {
    const ssize_t n =
        ::pwrite(fd, data + written, static_cast<size_t>(len - written), offset + written);
    if (n < 0) {
      if (errno == EINTR) continue;
      if (errOut) *errOut = QString::fromLocal8Bit(std::strerror(errno));
      return false;
    }
    if (n == 0) {
      if (errOut) *errOut = QStringLiteral("写入磁盘返回 0 字节");
      return false;
    }
    written += n;
  }
  return true;
}

// 原子写入文件（先写 .tmp + fsync + rename + 目录 fsync），避免断电/崩溃损坏状态文件。
inline bool atomicWriteFile(const QString &path, const QByteArray &data,
                            QString *errorOut = nullptr) {
  const QString tmpPath = path + QStringLiteral(".tmp");
  const QByteArray nativeTmp = QFile::encodeName(tmpPath);
  const QByteArray nativeDst = QFile::encodeName(path);

  const int fd = ::open(nativeTmp.constData(), O_CREAT | O_TRUNC | O_WRONLY | O_CLOEXEC, 0600);
  if (fd < 0) {
    if (errorOut) *errorOut = QStringLiteral("无法打开临时文件: %1").arg(tmpPath);
    return false;
  }

  qint64 offset = 0;
  bool ok = true;
  while (offset < data.size()) {
    const ssize_t n = ::write(fd, data.constData() + offset,
                              static_cast<size_t>(data.size() - offset));
    if (n < 0) {
      if (errno == EINTR) continue;
      ok = false;
      break;
    }
    offset += n;
  }
  if (ok && ::fsync(fd) != 0) {
    ok = false;
  }
  if (::close(fd) != 0) {
    ok = false;
  }
  if (!ok) {
    ::unlink(nativeTmp.constData());
    if (errorOut) *errorOut = QStringLiteral("写入临时文件失败: %1").arg(path);
    return false;
  }

  if (::rename(nativeTmp.constData(), nativeDst.constData()) != 0) {
    ::unlink(nativeTmp.constData());
    if (errorOut) *errorOut = QStringLiteral("原子替换文件失败: %1").arg(path);
    return false;
  }

  const QByteArray nativeDir = QFile::encodeName(QFileInfo(path).absolutePath());
  const int dirFd = ::open(nativeDir.constData(), O_RDONLY | O_CLOEXEC);
  if (dirFd >= 0) {
    ::fsync(dirFd);
    ::close(dirFd);
  }
  return true;
}

inline bool atomicWriteJson(const QString &path, const QJsonObject &obj,
                            QString *errorOut = nullptr,
                            QJsonDocument::JsonFormat format = QJsonDocument::Compact) {
  return atomicWriteFile(path, QJsonDocument(obj).toJson(format), errorOut);
}

} // namespace BiliBackend
