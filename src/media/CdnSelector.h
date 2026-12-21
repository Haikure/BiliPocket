#pragma once

#include <QObject>
#include <QStringList>
#include <functional>
#include <memory>

struct BiliCdnProbeResult {
  QString url;
  QString error;
  bool ok = false;
  int status = 0;
  qint64 received = 0;
  qint64 firstByteMs = -1;
  qint64 elapsedMs = 0;
  qint64 bytesPerSecond = 0;
};

struct BiliCdnSelection {
  bool ok = false;
  QString videoUrl;
  QString audioUrl;
  QString error;
};

// 只探测媒体链接。与 BiliNetwork 的协议请求、加载计数和取消通道分开。
class BiliCdnSelector : public QObject {
public:
  struct Options {
    int concurrency = 3;
    int probeTimeoutMs = 4000;
    int selectionTimeoutMs = 12000;
    int sampleBytes = 16 * 1024;
    int speedSampleBytes = 1024 * 1024;
    int speedWindowMs = 2000;
  };
  using Callback = std::function<void(const BiliCdnSelection &)>;
  using TestCallback = std::function<void(int, const BiliCdnProbeResult &)>;

  explicit BiliCdnSelector(QObject *parent = nullptr);
  BiliCdnSelector(const Options &options, QObject *parent = nullptr);
  ~BiliCdnSelector() override;
  void select(const QStringList &video, const QStringList &audio, Callback callback,
              bool preferFirst = false);
  void select(const QStringList &video, const QStringList &audio, Callback callback,
              bool preferVideoFirst, bool preferAudioFirst);
  void testUrls(const QStringList &urls, TestCallback onResult, std::function<void()> onFinished);
  void markFailed(const QString &url);
  void cancel();

private:
  class Impl;
  std::unique_ptr<Impl> m_impl;
};
