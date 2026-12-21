#pragma once

#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QStandardPaths>
#include <QString>
#include <dlfcn.h>

namespace BiliBackend {

inline constexpr const char *kDefaultPluginDir = "/userdisk/PenMods/plugins/bili_plugin";
inline constexpr const char *kDefaultMediaOutputDir = "/userdisk/Music/bili";

// 通过 dladdr 自动定位当前 libbili_plugin.so 所在目录，兼容自定义安装路径与旧 cookies.json / .downloads
inline QString pluginDir() {
  static QString cached;
  if (!cached.isEmpty()) {
    return cached;
  }
  Dl_info info{};
  if (dladdr(reinterpret_cast<const void *>(&pluginDir), &info) != 0 && info.dli_fname &&
      info.dli_fname[0] != '\0') {
    const QFileInfo fi(QFile::decodeName(info.dli_fname));
    const QString dir = fi.absolutePath();
    if (!dir.isEmpty() && QDir(dir).exists()) {
      cached = dir;
      return cached;
    }
  }
  if (QDir(QString::fromLatin1(kDefaultPluginDir)).exists()) {
    cached = QString::fromLatin1(kDefaultPluginDir);
    return cached;
  }
  const QString appData = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
  if (!appData.isEmpty()) {
    QDir().mkpath(appData);
    cached = appData;
    return cached;
  }
  cached = QDir::currentPath();
  return cached;
}

inline QString cookieFilePath() {
  return QDir(pluginDir()).filePath(QStringLiteral("cookies.json"));
}

inline QString downloadsRootDir() {
  return QDir(pluginDir()).filePath(QStringLiteral(".downloads"));
}

inline QString mediaOutputDir() {
  return QString::fromLatin1(kDefaultMediaOutputDir);
}

} // namespace BiliBackend
