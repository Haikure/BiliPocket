#include "media/CdnSelector.h"
#include "media/PlaybackSource.h"
#include "api/ApiConfig.h"

#include <QDateTime>
#include <QElapsedTimer>
#include <QHash>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QPointer>
#include <QRegularExpression>
#include <QTimer>
#include <QUrl>
#include <algorithm>
#include <utility>

namespace {

class Probe : public QObject {
public:
  using Done = std::function<void(Probe *, const BiliCdnProbeResult &)>;
  Probe(QNetworkAccessManager *network, const QString &url, int bytes, int timeoutMs,
        int windowMs, Done done, QObject *parent)
      : QObject(parent), m_network(network), m_target(bytes), m_timeoutMs(timeoutMs),
        m_windowMs(windowMs), m_done(std::move(done)) {
    m_result.url = url;
    m_timeout.setSingleShot(true);
    m_window.setSingleShot(true);
    connect(&m_timeout, &QTimer::timeout, this, [this]() {
      finish(m_windowMs > 0 && m_result.received > 0, QStringLiteral("连接或读取超时"));
    });
    connect(&m_window, &QTimer::timeout, this, [this]() { finish(m_result.received > 0, {}); });
  }

  void start() {
    m_clock.start();
    if (!BiliPlaybackSource::validHttpUrl(m_result.url)) {
      QTimer::singleShot(0, this, [this]() { finish(false, QStringLiteral("此视频不支持该线路")); });
      return;
    }
    QNetworkRequest request(QUrl::fromEncoded(m_result.url.toUtf8(), QUrl::StrictMode));
    BiliBackend::useManualCookies(request);
    request.setRawHeader("Referer", BiliBackend::kDefaultReferer);
    request.setRawHeader("User-Agent", BiliBackend::kDefaultUserAgent);
    request.setRawHeader("Accept-Encoding", "identity");
    request.setRawHeader("Range", "bytes=0-" + QByteArray::number(m_target - 1));
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::NoLessSafeRedirectPolicy);
    request.setMaximumRedirectsAllowed(5);
    m_reply = m_network->get(request);
    m_reply->setReadBufferSize(64 * 1024);
    connect(m_reply, &QNetworkReply::readyRead, this, [this]() { drain(); });
    connect(m_reply, &QNetworkReply::finished, this, [this]() {
      drain();
      if (m_finished || !m_reply) return;
      if (m_reply->error() != QNetworkReply::NoError) {
        finish(false, m_reply->errorString());
      } else {
        const bool complete = m_result.received > 0 &&
            (!m_lengthKnown || m_result.received >= m_expected);
        finish(complete, complete ? QString() : QStringLiteral("媒体响应为空或不完整"));
      }
    });
    m_timeout.start(m_timeoutMs);
    if (m_reply->isFinished()) QTimer::singleShot(0, this, [this]() { drain(); });
  }

  void cancel() {
    if (m_finished) return;
    m_finished = true;
    m_done = {};
    closeReply();
    deleteLater();
  }

private:
  bool validateHeaders() {
    if (m_headersValid) return true;
    if (!m_reply) return false;
    const int status = m_reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
    // Qt 跟随重定向之后才判断最终状态、Range 与响应数据。
    if (status == 0 || (status >= 300 && status < 400)) return false;
    m_result.status = status;
    if (status != 200 && status != 206) {
      finish(false, QStringLiteral("HTTP %1").arg(status));
      return false;
    }
    const QByteArray type = m_reply->rawHeader("Content-Type").toLower();
    if (type.startsWith("text/") || type.startsWith("application/json") || type.startsWith("application/xml")) {
      finish(false, QStringLiteral("服务器返回了非媒体内容"));
      return false;
    }
    m_expected = m_target;
    if (status == 206) {
      static const QRegularExpression range(QStringLiteral("^bytes\\s+0-(\\d+)/(\\d+)$"));
      const auto match = range.match(QString::fromLatin1(m_reply->rawHeader("Content-Range")).trimmed());
      bool endOk = false, totalOk = false;
      const qint64 end = match.captured(1).toLongLong(&endOk);
      const qint64 total = match.captured(2).toLongLong(&totalOk);
      if (!match.hasMatch() || !endOk || !totalOk || end < 0 || total <= end) {
        finish(false, QStringLiteral("媒体 Range 响应无效"));
        return false;
      }
      m_expected = qMin<qint64>(m_target, end + 1);
      m_lengthKnown = true;
    } else {
      bool ok = false;
      const qint64 length = m_reply->rawHeader("Content-Length").toLongLong(&ok);
      if (ok && length >= 0) { m_expected = qMin<qint64>(m_target, length); m_lengthKnown = true; }
    }
    m_headersValid = true;
    return true;
  }

  void drain() {
    if (m_finished || !m_reply || !validateHeaders()) return;
    while (m_reply && m_reply->bytesAvailable() > 0 && m_result.received < m_target) {
      const QByteArray data = m_reply->read(qMin<qint64>(32 * 1024, m_target - m_result.received));
      if (data.isEmpty()) break;
      if (m_result.firstByteMs < 0) {
        m_result.firstByteMs = m_clock.elapsed();
        if (m_windowMs > 0) m_window.start(m_windowMs);
      }
      m_result.received += data.size();
    }
    if (m_result.received > 0 && m_result.received >= m_expected) finish(true, {});
  }

  void closeReply() {
    m_timeout.stop();
    m_window.stop();
    if (!m_reply) return;
    QObject::disconnect(m_reply, nullptr, this, nullptr);
    if (m_reply->isRunning()) m_reply->abort();
    m_reply->deleteLater();
    m_reply = nullptr;
  }

  void finish(bool ok, const QString &error) {
    if (m_finished) return;
    m_finished = true;
    m_result.ok = ok;
    m_result.error = ok ? QString() : error;
    m_result.elapsedMs = m_clock.elapsed();
    m_result.bytesPerSecond = m_result.received * 1000 /
        qMax<qint64>(1, m_result.elapsedMs - qMax<qint64>(0, m_result.firstByteMs));
    closeReply();
    const BiliCdnProbeResult result = m_result;
    Done done = std::move(m_done);
    deleteLater();
    if (done) done(this, result);
  }

  QNetworkAccessManager *m_network;
  QPointer<QNetworkReply> m_reply;
  QTimer m_timeout, m_window;
  QElapsedTimer m_clock;
  BiliCdnProbeResult m_result;
  qint64 m_target, m_expected = 0;
  int m_timeoutMs, m_windowMs;
  bool m_finished = false, m_headersValid = false, m_lengthKnown = false;
  Done m_done;
};
}

class BiliCdnSelector::Impl : public QObject {
public:
  Impl(const Options &options, QObject *parent) : QObject(parent), m_options(options) {
    m_options.concurrency = qBound(1, m_options.concurrency, 3);
    m_options.probeTimeoutMs = qBound(20, m_options.probeTimeoutMs, 20000);
    m_options.selectionTimeoutMs = qMax(m_options.probeTimeoutMs, m_options.selectionTimeoutMs);
    m_options.sampleBytes = qBound(1, m_options.sampleBytes, 64 * 1024);
    m_options.speedSampleBytes = qBound(1, m_options.speedSampleBytes, 1024 * 1024);
    m_network = new QNetworkAccessManager(this);
    m_deadline.setParent(this);
    m_deadline.setSingleShot(true);
    connect(&m_deadline, &QTimer::timeout, this, [this]() {
      finishSelection(false, QStringLiteral("播放线路连接超时，请重试或更换线路"));
    });
  }
  ~Impl() override { cancel(); }

  void select(const QStringList &video, const QStringList &audio, Callback callback,
              bool preferVideoFirst, bool preferAudioFirst) {
    cancel();
    m_busy = true;
    m_testing = false;
    m_callback = std::move(callback);
    m_tracks[0] = Track(); m_tracks[1] = Track();
    m_tracks[0].preferFirst = preferVideoFirst;
    m_tracks[1].preferFirst = preferAudioFirst;
    m_tracks[0].urls = ranked(video, !preferVideoFirst);
    m_tracks[1].urls = ranked(audio, !preferAudioFirst);
    m_tracks[0].required = true;
    m_tracks[1].required = !audio.isEmpty();
    m_turn = 0;
    m_deadline.start(m_options.selectionTimeoutMs);
    pumpSelection();
  }

  void testUrls(const QStringList &urls, TestCallback onResult, std::function<void()> onFinished) {
    cancel();
    m_busy = true; m_testing = true;
    m_testUrls = urls;
    m_nextTest = m_completedTests = 0;
    m_onTestResult = std::move(onResult);
    m_onTestFinished = std::move(onFinished);
    pumpTests();
  }

  void cancel() {
    ++m_generation;
    m_busy = false;
    m_callback = {}; m_onTestResult = {}; m_onTestFinished = {};
    m_deadline.stop();
    cancelProbes();
  }

  void markFailed(const QString &url) {
    const QString host = QUrl(url).host();
    if (host.isEmpty()) return;
    m_success.remove(host);
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    for (auto it = m_failedUntil.begin(); it != m_failedUntil.end();) {
      if (it.value() <= now) it = m_failedUntil.erase(it);
      else ++it;
    }
    if (m_failedUntil.size() >= 64) m_failedUntil.clear();
    m_failedUntil.insert(host, QDateTime::currentMSecsSinceEpoch() + 30000);
  }

private:
  struct Track {
    QStringList urls;
    QString selected, error;
    int next = 0;
    bool required = false, firstFinished = false, preferFirst = false;
  };

  QStringList ranked(const QStringList &input, bool history) {
    QStringList urls;
    for (const QString &url : input) if (BiliPlaybackSource::validHttpUrl(url) && !urls.contains(url)) urls.append(url);
    if (urls.size() > 8) urls = urls.mid(0, 8);
    if (!history) return urls;
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    const auto rank = [&](const QString &url) {
      const QString host = QUrl(url).host();
      if (m_failedUntil.value(host) > now) return 2;
      const qint64 last = m_success.value(host);
      return last > 0 && now >= last && now - last < 5 * 60 * 1000 ? 0 : 1;
    };
    std::stable_sort(urls.begin(), urls.end(), [&](const QString &a, const QString &b) { return rank(a) < rank(b); });
    return urls;
  }

  int activeFor(int index) const {
    int count = 0;
    for (int track : m_probes) if (track == index) ++count;
    return count;
  }

  void launch(int index, const QString &url, bool speed) {
    const quint64 generation = m_generation;
    auto *probe = new Probe(m_network, url,
        speed ? m_options.speedSampleBytes : m_options.sampleBytes, m_options.probeTimeoutMs,
        speed ? m_options.speedWindowMs : 0,
        [this, generation, index](Probe *finished, const BiliCdnProbeResult &result) {
          if (!m_busy || generation != m_generation) return;
          m_probes.remove(finished);
          if (m_testing) {
            ++m_completedTests;
            TestCallback cb = m_onTestResult;
            if (cb) cb(index, result);
            if (m_busy && generation == m_generation) pumpTests();
            return;
          }
          Track &track = m_tracks[index];
          track.firstFinished = true;
          if (result.ok) {
            track.selected = result.url;
            if (m_success.size() > 64) m_success.clear();
            m_success.insert(QUrl(result.url).host(), QDateTime::currentMSecsSinceEpoch());
            const auto probes = m_probes;
            for (auto it = probes.begin(); it != probes.end(); ++it) if (it.value() == index) {
              m_probes.remove(it.key()); it.key()->cancel();
            }
          } else {
            track.error = result.error;
          }
          pumpSelection();
        }, this);
    m_probes.insert(probe, index);
    probe->start();
  }

  void pumpSelection() {
    if (!m_busy || m_testing) return;
    if (!m_tracks[0].selected.isEmpty() && (!m_tracks[1].required || !m_tracks[1].selected.isEmpty())) {
      finishSelection(true, {}); return;
    }
    for (int index = 0; index < 2; ++index) {
      const Track &track = m_tracks[index];
      if (track.required && track.selected.isEmpty() && track.next >= track.urls.size() && activeFor(index) == 0) {
        finishSelection(false, (index == 0 ? QStringLiteral("视频线路不可用：") : QStringLiteral("音频线路不可用：")) + track.error);
        return;
      }
    }
    while (m_probes.size() < m_options.concurrency) {
      int picked = -1;
      for (int offset = 0; offset < 2; ++offset) {
        const int index = (m_turn + offset) % 2;
        const Track &track = m_tracks[index];
        if (!track.required || !track.selected.isEmpty() || track.next >= track.urls.size()) continue;
        if (track.preferFirst && track.next > 0 && !track.firstFinished) continue;
        picked = index; break;
      }
      if (picked < 0) break;
      Track &track = m_tracks[picked];
      const QString url = track.urls.at(track.next++);
      m_turn = (picked + 1) % 2;
      launch(picked, url, false);
    }
  }

  void pumpTests() {
    if (!m_busy || !m_testing) return;
    if (m_completedTests >= m_testUrls.size()) {
      m_busy = false; m_onTestResult = {};
      auto cb = std::move(m_onTestFinished);
      const quint64 generation = m_generation;
      QPointer<Impl> self(this);
      QTimer::singleShot(0, this, [self, generation, cb = std::move(cb)]() {
        if (self && self->m_generation == generation && cb) cb();
      });
      return;
    }
    while (m_probes.size() < m_options.concurrency && m_nextTest < m_testUrls.size()) {
      const int index = m_nextTest++;
      launch(index, m_testUrls.at(index), true);
    }
  }

  void cancelProbes() {
    const auto probes = m_probes;
    m_probes.clear();
    for (Probe *probe : probes.keys()) probe->cancel();
  }

  void finishSelection(bool ok, const QString &error) {
    if (!m_busy || m_testing) return;
    m_busy = false; m_deadline.stop(); cancelProbes();
    BiliCdnSelection result;
    result.ok = ok; result.error = error;
    result.videoUrl = m_tracks[0].selected; result.audioUrl = m_tracks[1].selected;
    auto cb = std::move(m_callback);
    const quint64 generation = m_generation;
    QPointer<Impl> self(this);
    QTimer::singleShot(0, this, [self, generation, cb = std::move(cb), result]() {
      if (self && self->m_generation == generation && cb) cb(result);
    });
  }

  Options m_options;
  QNetworkAccessManager *m_network;
  QTimer m_deadline;
  Track m_tracks[2];
  QHash<Probe *, int> m_probes;
  QHash<QString, qint64> m_success, m_failedUntil;
  quint64 m_generation = 0;
  int m_turn = 0, m_nextTest = 0, m_completedTests = 0;
  bool m_busy = false, m_testing = false;
  Callback m_callback;
  TestCallback m_onTestResult;
  std::function<void()> m_onTestFinished;
  QStringList m_testUrls;
};

BiliCdnSelector::BiliCdnSelector(QObject *parent) : BiliCdnSelector(Options(), parent) {}
BiliCdnSelector::BiliCdnSelector(const Options &options, QObject *parent)
    : QObject(parent), m_impl(new Impl(options, this)) {}
BiliCdnSelector::~BiliCdnSelector() = default;
void BiliCdnSelector::select(const QStringList &video, const QStringList &audio, Callback callback, bool preferFirst) {
  m_impl->select(video, audio, std::move(callback), preferFirst, preferFirst);
}
void BiliCdnSelector::select(const QStringList &video, const QStringList &audio, Callback callback,
                             bool preferVideoFirst, bool preferAudioFirst) {
  m_impl->select(video, audio, std::move(callback), preferVideoFirst, preferAudioFirst);
}
void BiliCdnSelector::testUrls(const QStringList &urls, TestCallback onResult, std::function<void()> onFinished) {
  m_impl->testUrls(urls, std::move(onResult), std::move(onFinished));
}
void BiliCdnSelector::markFailed(const QString &url) { m_impl->markFailed(url); }
void BiliCdnSelector::cancel() { m_impl->cancel(); }
