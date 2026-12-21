#include "media/MediaMerger.h"
#include "core/StoragePaths.h"

#include <QDebug>
#include <QDir>
#include <QEventLoop>
#include <QFile>
#include <QFileInfo>
#include <QMetaObject>
#include <QMutexLocker>
#include <QProcess>
#include <QRunnable>
#include <QStandardPaths>
#include <QTimer>

#include <cerrno>
#include <cstring>
#include <utility>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <unistd.h>

namespace BiliBackend {

namespace {

// std::function 留在插件内部，避免 QRunnable::create 的跨标准库 ABI 依赖。
class MergeTask final : public QRunnable {
public:
  explicit MergeTask(std::function<void()> work) : m_work(std::move(work)) {}

  void run() override { m_work(); }

private:
  std::function<void()> m_work;
};

} // namespace

BiliMediaMerger::BiliMediaMerger(QObject *parent) : QObject(parent) {
  m_pool.setMaxThreadCount(1);
}

BiliMediaMerger::~BiliMediaMerger() {
  requestStop();
  waitForFinished();
}

void BiliMediaMerger::requestStop() {
  m_stopping = true;
  for (const auto &flag : m_cancelFlags) flag->store(true);
}

void BiliMediaMerger::waitForFinished() {
  // 所有任务使用本对象的锁；析构必须等 run() 返回后才销毁这些成员。
  m_pool.waitForDone();
  m_cancelFlags.clear();
}

QString BiliMediaMerger::ffmpegBinary() {
  static const QStringList kCandidates = {
      QStringLiteral("/usr/bin/ffmpeg"),
      QStringLiteral("/bin/ffmpeg"),
      QStringLiteral("/usr/local/bin/ffmpeg"),
  };
  for (const QString &p : kCandidates) {
    if (QFileInfo::exists(p) && QFileInfo(p).isExecutable()) {
      return p;
    }
  }
  return QStandardPaths::findExecutable(QStringLiteral("ffmpeg"));
}

bool BiliMediaMerger::diskFreeBytes(const QString &dir, quint64 *outBytes, QString *errorOut) {
  struct statvfs st {};
  const QByteArray native = QFile::encodeName(dir);
  if (::statvfs(native.constData(), &st) != 0) {
    if (errorOut) *errorOut = QString::fromLocal8Bit(std::strerror(errno));
    return false;
  }
  if (outBytes) {
    *outBytes = static_cast<quint64>(st.f_bavail) * static_cast<quint64>(st.f_frsize);
  }
  return true;
}

bool BiliMediaMerger::validateMergePath(const QString &root, const QString &path,
                                        const QString &allowedExt, QString *cleanOut,
                                        QString *errorOut) {
  if (path.isEmpty()) {
    if (errorOut) *errorOut = QStringLiteral("缺少路径参数");
    return false;
  }
  const QString cleanRoot = QDir::cleanPath(root);
  const QString cleanPath = QDir::cleanPath(path);
  const QDir rootDir(cleanRoot);
  const QString rel = rootDir.relativeFilePath(cleanPath);
  if (rel == QLatin1String("..") || rel.startsWith(QLatin1String("../")) ||
      QDir::isAbsolutePath(rel)) {
    if (errorOut) *errorOut = QStringLiteral("路径不在下载目录内");
    return false;
  }
  if (!cleanPath.toLower().endsWith(allowedExt.toLower())) {
    if (errorOut) {
      *errorOut = QStringLiteral("文件类型不允许（需要 %1）").arg(allowedExt);
    }
    return false;
  }

  // 从 root 逐级 lstat 防符号链接逃逸；输出文件尚不存在时允许最后一级缺失
  const QStringList comps = rel.split(QLatin1Char('/'), Qt::SkipEmptyParts);
  QString cur = cleanRoot;
  for (int i = 0; i < comps.size(); ++i) {
    const QString &c = comps.at(i);
    if (c == QLatin1String(".")) continue;
    cur += QLatin1Char('/') + c;
    struct stat st {};
    const QByteArray native = QFile::encodeName(cur);
    if (::lstat(native.constData(), &st) != 0) {
      if (errno == ENOENT && i == comps.size() - 1) {
        break;
      }
      if (errorOut) *errorOut = QStringLiteral("路径无效");
      return false;
    }
    if (S_ISLNK(st.st_mode)) {
      if (errorOut) *errorOut = QStringLiteral("路径包含符号链接，已拒绝");
      return false;
    }
  }

  if (cleanOut) *cleanOut = cleanPath;
  return true;
}

bool BiliMediaMerger::tryLockOutput(const QString &outputPath) {
  QMutexLocker locker(&m_lockMutex);
  if (m_activeOutputs.contains(outputPath)) {
    return false;
  }
  m_activeOutputs.insert(outputPath);
  return true;
}

void BiliMediaMerger::unlockOutput(const QString &outputPath) {
  QMutexLocker locker(&m_lockMutex);
  m_activeOutputs.remove(outputPath);
}

MergeResult BiliMediaMerger::mergeSync(const QString &videoPathIn, const QString &audioPathIn,
                                       const QString &outputPathIn, bool enforceDownloadRoot,
                                       std::atomic<bool> *cancelFlag) {
  MergeResult res;
  if (cancelFlag && cancelFlag->load()) {
    res.httpStatus = 499;
    res.error = QStringLiteral("合并已取消");
    return res;
  }
  QString videoPath = QDir::cleanPath(videoPathIn);
  QString audioPath = QDir::cleanPath(audioPathIn);
  QString outputPath = QDir::cleanPath(outputPathIn);

  if (enforceDownloadRoot) {
    const QString root = mediaOutputDir();
    QString err;
    if (!validateMergePath(root, videoPath, QStringLiteral(".m4s"), &videoPath, &err) ||
        !validateMergePath(root, audioPath, QStringLiteral(".m4s"), &audioPath, &err) ||
        !validateMergePath(root, outputPath, QStringLiteral(".mp4"), &outputPath, &err)) {
      res.httpStatus = 400;
      res.error = err;
      return res;
    }
  }

  if (!tryLockOutput(outputPath)) {
    res.httpStatus = 409;
    res.error = QStringLiteral("该文件的合并任务正在进行中，请稍后重试");
    return res;
  }

  struct LockGuard {
    BiliMediaMerger *self;
    QString key;
    ~LockGuard() { self->unlockOutput(key); }
  } guard{this, outputPath};

  const QFileInfo vInfo(videoPath);
  const QFileInfo aInfo(audioPath);
  if (!vInfo.exists() || !vInfo.isFile()) {
    res.httpStatus = 400;
    res.error = QStringLiteral("输入文件不存在: ") + videoPath;
    return res;
  }
  if (!aInfo.exists() || !aInfo.isFile()) {
    res.httpStatus = 400;
    res.error = QStringLiteral("输入文件不存在: ") + audioPath;
    return res;
  }
  if (QFileInfo::exists(outputPath)) {
    res.httpStatus = 409;
    res.error = QStringLiteral("输出文件已存在: ") + outputPath;
    return res;
  }

  const QString outDir = QFileInfo(outputPath).absolutePath();
  QDir().mkpath(outDir);

  // 合并期间输入 m4s 与输出 mp4 并存，预留至少 2× 输入总大小（保证 faststart 安全）
  const quint64 totalIn =
      static_cast<quint64>(qMax<qint64>(0, vInfo.size())) +
      static_cast<quint64>(qMax<qint64>(0, aInfo.size()));
  quint64 freeBytes = 0;
  QString dfErr;
  if (!diskFreeBytes(outDir, &freeBytes, &dfErr)) {
    res.httpStatus = 500;
    res.error = QStringLiteral("磁盘空间检查失败: ") + dfErr;
    return res;
  }
  if (totalIn * 2ULL > freeBytes) {
    res.httpStatus = 507;
    res.error = QStringLiteral("磁盘空间不足，无法合并");
    return res;
  }

  const QString tmpPath = outputPath + QStringLiteral(".part");
  QFile::remove(tmpPath);

  if (cancelFlag && cancelFlag->load()) {
    res.httpStatus = 499;
    res.error = QStringLiteral("合并已取消");
    return res;
  }

  // 使用系统内置 ffmpeg 做零拷贝 remux：不转码、不将文件读进插件进程内存，
  // 显式指定 -f mp4 以支持 .part 临时后缀，-movflags +faststart 便于播放器秒开与拖动。
  QProcess proc;
  const QString executable = ffmpegBinary();
  if (executable.isEmpty()) {
    res.error = QStringLiteral("未找到 ffmpeg，无法合并音视频");
    return res;
  }
  proc.setProgram(executable);
  proc.setArguments({
      QStringLiteral("-hide_banner"),
      QStringLiteral("-loglevel"),
      QStringLiteral("error"),
      QStringLiteral("-nostdin"),
      QStringLiteral("-y"),
      QStringLiteral("-i"),
      videoPath,
      QStringLiteral("-i"),
      audioPath,
      QStringLiteral("-c"),
      QStringLiteral("copy"),
      QStringLiteral("-map"),
      QStringLiteral("0:v:0"),
      QStringLiteral("-map"),
      QStringLiteral("1:a:0"),
      QStringLiteral("-f"),
      QStringLiteral("mp4"),
      QStringLiteral("-movflags"),
      QStringLiteral("+faststart"),
      tmpPath,
  });
  proc.setProcessChannelMode(QProcess::MergedChannels);
  auto cancelMerge = [&]() {
    if (proc.state() != QProcess::NotRunning) {
      proc.kill();
      proc.waitForFinished(-1);
    }
    QFile::remove(tmpPath);
    res.httpStatus = 499;
    res.error = QStringLiteral("合并已取消");
    return res;
  };
  // Keep this thread's event loop available for queued download commands during remux.
  QEventLoop processLoop;
  QTimer startupTimer;
  startupTimer.setSingleShot(true);
  QTimer cancelTimer;
  cancelTimer.setInterval(100);
  bool started = false;
  bool startupTimedOut = false;
  QByteArray outputLog;
  connect(&proc, &QProcess::started, &processLoop, [&]() {
    started = true;
    startupTimer.stop();
  });
  connect(&proc, QOverload<int, QProcess::ExitStatus>::of(&QProcess::finished),
          &processLoop, &QEventLoop::quit);
  connect(&proc, &QProcess::errorOccurred, &processLoop, [&]() {
    if (proc.state() == QProcess::NotRunning) processLoop.quit();
  });
  connect(&proc, &QProcess::readyRead, &processLoop, [&]() {
    const QByteArray chunk = proc.readAll();
    if (!chunk.isEmpty() && outputLog.size() < 4096) {
      outputLog.append(chunk.left(4096 - outputLog.size()));
    }
  });
  connect(&startupTimer, &QTimer::timeout, &processLoop, [&]() {
    startupTimedOut = true;
    proc.kill();
    if (proc.state() == QProcess::NotRunning) processLoop.quit();
  });
  connect(&cancelTimer, &QTimer::timeout, &processLoop, [&]() {
    if (cancelFlag && cancelFlag->load()) {
      proc.kill();
      if (proc.state() == QProcess::NotRunning) processLoop.quit();
    }
  });
  startupTimer.start(5000);
  cancelTimer.start();
  proc.start();
  if (proc.state() != QProcess::NotRunning) processLoop.exec();
  startupTimer.stop();
  cancelTimer.stop();
  if (cancelFlag && cancelFlag->load()) return cancelMerge();
  if (!started || startupTimedOut) {
    QFile::remove(tmpPath);
    res.httpStatus = 500;
    res.error = QStringLiteral("启动 ffmpeg 失败: ") +
                (startupTimedOut ? QStringLiteral("启动超时") : proc.errorString());
    return res;
  }
  const QByteArray tail = proc.readAll();
  if (!tail.isEmpty() && outputLog.size() < 4096) {
    outputLog.append(tail.left(4096 - outputLog.size()));
  }

  if (proc.exitStatus() != QProcess::NormalExit || proc.exitCode() != 0) {
    QFile::remove(tmpPath);
    const QString detail = QString::fromUtf8(outputLog).trimmed();
    res.httpStatus = 500;
    res.error = detail.isEmpty()
                    ? QStringLiteral("ffmpeg 合并失败 (exit=%1)").arg(proc.exitCode())
                    : QStringLiteral("ffmpeg 合并失败: %1").arg(detail);
    return res;
  }

  if (QFileInfo::exists(outputPath)) {
    QFile::remove(tmpPath);
    res.httpStatus = 409;
    res.error = QStringLiteral("输出文件已存在: ") + outputPath;
    return res;
  }

  if (::rename(QFile::encodeName(tmpPath).constData(),
               QFile::encodeName(outputPath).constData()) != 0) {
    const int errNo = errno;
    QFile::remove(tmpPath);
    res.httpStatus = 500;
    res.error = QStringLiteral("合并结果落盘失败: ") + QString::fromLocal8Bit(std::strerror(errNo));
    return res;
  }

  res.ok = true;
  res.httpStatus = 200;
  res.outputPath = outputPath;
  res.size = QFileInfo(outputPath).size();
  return res;
}

void BiliMediaMerger::mergeAsync(const QString &videoPath, const QString &audioPath,
                                 const QString &outputPath, bool enforceDownloadRoot,
                                 std::function<void(const MergeResult &)> cb) {
  if (m_stopping) {
    MergeResult canceled;
    canceled.httpStatus = 499;
    canceled.error = QStringLiteral("合并已取消");
    if (cb) cb(canceled);
    return;
  }
  auto canceled = std::make_shared<std::atomic<bool>>(false);
  m_cancelFlags.append(canceled);
  m_pool.start(new MergeTask([this, canceled, videoPath, audioPath, outputPath,
                             enforceDownloadRoot, cb = std::move(cb)]() mutable {
    const MergeResult res = mergeSync(videoPath, audioPath, outputPath, enforceDownloadRoot,
                                      canceled.get());
    QMetaObject::invokeMethod(
        this, [this, canceled, res, cb = std::move(cb)]() {
          m_cancelFlags.removeOne(canceled);
          if (!m_stopping && cb) cb(res);
        },
        Qt::QueuedConnection);
  }));
}

} // namespace BiliBackend
