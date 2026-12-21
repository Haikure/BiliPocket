#pragma once

#include <QMutex>
#include <QList>
#include <QObject>
#include <QSet>
#include <QString>
#include <QThreadPool>
#include <atomic>
#include <functional>
#include <memory>

namespace BiliBackend {

struct MergeResult {
  bool ok = false;
  int httpStatus = 200;
  QString outputPath;
  qint64 size = 0;
  QString error;
};

// 基于设备内置 /usr/bin/ffmpeg -c copy 的流式 m4s 合并器（不把媒体文件拷进内存）
class BiliMediaMerger : public QObject {
  Q_OBJECT

public:
  explicit BiliMediaMerger(QObject *parent = nullptr);
  ~BiliMediaMerger() override;

  // 停止请求立即返回；最终卸载前再等待所有后台任务结束。
  void requestStop();
  void waitForFinished();

  static QString ffmpegBinary();
  static bool diskFreeBytes(const QString &dir, quint64 *outBytes, QString *errorOut = nullptr);
  static bool validateMergePath(const QString &root, const QString &path,
                                const QString &allowedExt, QString *cleanOut,
                                QString *errorOut = nullptr);

  // 同步执行（供后台下载工作线程直接调用），支持原子取消标志
  MergeResult mergeSync(const QString &videoPath, const QString &audioPath,
                        const QString &outputPath, bool enforceDownloadRoot,
                        std::atomic<bool> *cancelFlag = nullptr);

  // 异步执行（供 /video/merge 接口在主线程发起，不阻塞 UI）
  void mergeAsync(const QString &videoPath, const QString &audioPath, const QString &outputPath,
                  bool enforceDownloadRoot, std::function<void(const MergeResult &)> cb);

private:
  bool tryLockOutput(const QString &outputPath);
  void unlockOutput(const QString &outputPath);

  QMutex m_lockMutex;
  QSet<QString> m_activeOutputs;
  QThreadPool m_pool;
  QList<std::shared_ptr<std::atomic<bool>>> m_cancelFlags;
  bool m_stopping = false;
};

} // namespace BiliBackend
