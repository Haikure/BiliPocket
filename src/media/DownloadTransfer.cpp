#include "media/DownloadTransfer.h"
#include "api/ApiConfig.h"
#include "core/FileUtils.h"

#include <QEventLoop>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QRegularExpression>
#include <QTimer>
#include <QVector>
#include <cerrno>
#include <cstring>
#include <utility>

namespace BiliBackend {

namespace {
constexpr int kIdleTimeoutMs = 30000;
constexpr qint64 kParallelThresholdBytes = 4LL * 1024 * 1024;
constexpr qint64 kStreamBufferSize = 128 * 1024;
constexpr qint64 kReplyReadBufferCap = 256 * 1024;
struct DownloadRange {
  qint64 start = 0;
  qint64 end = 0;
  qint64 done = 0;
};

struct RangeCheckpoint {
  QString identity;
  qint64 size = 0;
  QString validator;
  QVector<DownloadRange> ranges;

  QJsonObject toJson() const {
    QJsonArray arr;
    for (const auto &r : ranges) {
      QJsonObject ro;
      ro.insert(QStringLiteral("Start"), r.start);
      ro.insert(QStringLiteral("End"), r.end);
      ro.insert(QStringLiteral("Done"), r.done);
      arr.append(ro);
    }
    QJsonObject o;
    o.insert(QStringLiteral("Identity"), identity);
    o.insert(QStringLiteral("Size"), size);
    o.insert(QStringLiteral("Validator"), validator);
    o.insert(QStringLiteral("Ranges"), arr);
    return o;
  }

  static bool fromJson(const QJsonObject &o, RangeCheckpoint *out) {
    RangeCheckpoint cp;
    cp.identity = o.value(QStringLiteral("Identity")).toString();
    cp.size = o.value(QStringLiteral("Size")).toVariant().toLongLong();
    cp.validator = o.value(QStringLiteral("Validator")).toString();
    const QJsonArray arr = o.value(QStringLiteral("Ranges")).toArray();
    for (const QJsonValue &v : arr) {
      if (!v.isObject()) return false;
      const QJsonObject ro = v.toObject();
      DownloadRange dr;
      dr.start = ro.value(QStringLiteral("Start")).toVariant().toLongLong();
      dr.end = ro.value(QStringLiteral("End")).toVariant().toLongLong();
      dr.done = ro.value(QStringLiteral("Done")).toVariant().toLongLong();
      cp.ranges.append(dr);
    }
    *out = cp;
    return true;
  }
};

bool parseContentRange(const QString &header, qint64 *start, qint64 *end, qint64 *total) {
  static const QRegularExpression re(QStringLiteral(R"(^bytes\s+(\d+)-(\d+)/(\d+)$)"));
  const auto m = re.match(header.trimmed());
  if (!m.hasMatch()) return false;
  bool ok1 = false, ok2 = false, ok3 = false;
  const qint64 s = m.captured(1).toLongLong(&ok1);
  const qint64 e = m.captured(2).toLongLong(&ok2);
  const qint64 t = m.captured(3).toLongLong(&ok3);
  if (!ok1 || !ok2 || !ok3 || s < 0 || e < s || t <= e) return false;
  *start = s;
  *end = e;
  *total = t;
  return true;
}

} // namespace

class BiliDownloadTransfer::Impl : public QObject {
public:
  Impl(QNetworkAccessManager *network, QSet<QNetworkReply *> &activeReplies,
       std::function<bool()> canceled, QObject *parent)
      : QObject(parent), m_nam(network), m_activeReplies(activeReplies),
        m_canceled(std::move(canceled)) {}
  bool isCanceled() const { return m_canceled && m_canceled(); }

  QNetworkRequest makeMediaRequest(const QString &url, const QByteArray &rangeHeader,
                                   const QString &validator) const {
    QNetworkRequest req(QUrl::fromEncoded(url.toUtf8(), QUrl::StrictMode));
    useManualCookies(req);
    req.setRawHeader("User-Agent", "Mozilla/5.0");
    req.setRawHeader("Referer", "https://www.bilibili.com/");
    req.setRawHeader("Accept-Encoding", "identity");
    if (!rangeHeader.isEmpty()) {
      req.setRawHeader("Range", rangeHeader);
    }
    if (!validator.isEmpty()) {
      req.setRawHeader("If-Range", validator.toUtf8());
    }
    req.setAttribute(QNetworkRequest::RedirectPolicyAttribute,
                     QNetworkRequest::NoLessSafeRedirectPolicy);
    return req;
  }

  bool downloadOnce(const QString &url, const QString &path, const QString &identity,
                    const std::function<void(qint64, qint64)> &onProgress, bool *isIdleErrOut,
                    QString *errOut) {
    *isIdleErrOut = false;

    // 1. 探测 Range 支持与总大小（bytes=0-0）
    QNetworkRequest probeReq = makeMediaRequest(url, "bytes=0-0", QString());
    QNetworkReply *probe = m_nam->get(probeReq);
    probe->setReadBufferSize(64 * 1024);
    m_activeReplies.insert(probe);

    bool probeIdle = false;
    QEventLoop probeLoop;
    QTimer probeTimer;
    probeTimer.setSingleShot(true);
    QTimer cancelWatch;
    cancelWatch.setInterval(120);
    connect(&probeTimer, &QTimer::timeout, &probeLoop, [&]() {
      probeIdle = true;
      if (probe->isRunning()) probe->abort();
    });
    connect(&cancelWatch, &QTimer::timeout, &probeLoop, [&]() {
      if (isCanceled() && probe->isRunning()) probe->abort();
    });
    connect(probe, &QNetworkReply::metaDataChanged, &probeLoop, [&]() {
      // 让 Qt 完成重定向，拿到最终响应头后再中止探测连接。
      const int status = probe->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
      if (status >= 300 && status < 400) return;
      probeTimer.stop();
      if (probe->isRunning()) probe->abort();
    });
    connect(probe, &QNetworkReply::finished, &probeLoop, &QEventLoop::quit);
    probeTimer.start(kIdleTimeoutMs);
    cancelWatch.start();
    probeLoop.exec();
    probeTimer.stop();
    cancelWatch.stop();

    m_activeReplies.remove(probe);
    const int status = probe->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
    const QString contentRange =
        QString::fromLatin1(probe->rawHeader("Content-Range"));
    QString validator = QString::fromLatin1(probe->rawHeader("ETag")).trimmed();
    if (validator.startsWith(QLatin1String("W/"))) validator.clear();
    if (validator.isEmpty()) {
      validator = QString::fromLatin1(probe->rawHeader("Last-Modified")).trimmed();
    }
    const auto probeErr = probe->error();
    const QString probeErrStr = probe->errorString();
    probe->deleteLater();

    if (isCanceled()) {
      *errOut = QStringLiteral("已取消");
      return false;
    }
    if (probeIdle) {
      *isIdleErrOut = true;
      *errOut = QStringLiteral("连接连续 30 秒无数据");
      return false;
    }
    if (status == 0 && probeErr != QNetworkReply::OperationCanceledError) {
      *errOut = probeErrStr;
      return false;
    }
    if (status != 200 && status != 206) {
      *errOut = QStringLiteral("媒体地址返回 HTTP %1").arg(status);
      return false;
    }

    qint64 rStart = 0, rEnd = 0, total = 0;
    const bool ranged = (status == 206) && parseContentRange(contentRange, &rStart, &rEnd, &total) &&
                        rStart == 0 && rEnd == 0;
    if (!ranged) {
      return downloadSingle(url, path, onProgress, isIdleErrOut, errOut);
    }

    bool rangeIgnored = false;
    const bool ok = downloadRanges(url, path, identity, validator, total, onProgress, &rangeIgnored,
                                   isIdleErrOut, errOut);
    if (!ok && rangeIgnored && !isCanceled()) {
      *isIdleErrOut = false;
      return downloadSingle(url, path, onProgress, isIdleErrOut, errOut);
    }
    return ok;
  }

  bool downloadRanges(const QString &url, const QString &path, const QString &identity,
                      const QString &validator, qint64 total,
                      const std::function<void(qint64, qint64)> &onProgress,
                      bool *rangeIgnoredOut, bool *isIdleErrOut, QString *errOut) {
    *rangeIgnoredOut = false;
    *isIdleErrOut = false;

    const QString cpPath = path + QStringLiteral(".json");
    RangeCheckpoint cp;
    cp.identity = identity;
    cp.size = total;
    cp.validator = validator;

    // 校验本地已有断点检查点
    bool valid = false;
    {
      QFile f(cpPath);
      RangeCheckpoint old;
      if (f.open(QIODevice::ReadOnly) &&
          RangeCheckpoint::fromJson(QJsonDocument::fromJson(f.readAll()).object(), &old) &&
          old.identity == identity && old.size == total && old.validator == validator &&
          !old.ranges.isEmpty() && old.ranges.size() <= 4) {
        const QFileInfo fi(path);
        qint64 next = 0;
        valid = true;
        for (const auto &r : old.ranges) {
          if (r.start != next || r.end < r.start || r.end >= total || r.done < 0 ||
              r.done > r.end - r.start + 1 ||
              (r.done > 0 && (!fi.exists() || fi.size() < r.start + r.done))) {
            valid = false;
            break;
          }
          next = r.end + 1;
        }
        if (valid && next == total) {
          cp = old;
        } else {
          valid = false;
        }
      }
    }

    if (!valid) {
      QFile::remove(cpPath);
      if (QFile::exists(path) && !QFile::remove(path)) {
        *errOut = QStringLiteral("清理旧缓存文件失败");
        return false;
      }
      const qint64 count = (total >= kParallelThresholdBytes) ? 4 : 1;
      for (qint64 i = 0; i < count; ++i) {
        DownloadRange dr;
        dr.start = total * i / count;
        dr.end = total * (i + 1) / count - 1;
        dr.done = 0;
        cp.ranges.append(dr);
      }
    }

    const int fd =
        ::open(QFile::encodeName(path).constData(), O_CREAT | O_RDWR, 0600);
    if (fd < 0) {
      *errOut = QString::fromLocal8Bit(std::strerror(errno));
      return false;
    }

    qint64 received = 0;
    for (const auto &r : cp.ranges) received += r.done;
    onProgress(received, total);

    auto saveCheckpoint = [&]() -> bool {
      if (::fsync(fd) != 0) {
        *errOut = QString::fromLocal8Bit(std::strerror(errno));
        return false;
      }
      return atomicWriteJson(cpPath, cp.toJson(), errOut);
    };

    if (!saveCheckpoint()) {
      ::close(fd);
      return false;
    }

    struct SegState {
      int index = 0;
      qint64 offset = 0;
      qint64 end = 0;
      QNetworkReply *reply = nullptr;
      QTimer *idleTimer = nullptr;
      bool headerValidated = false;
      bool finished = false;
    };

    QVector<SegState *> segs;
    bool failed = false;
    QString firstErr;
    bool idleHit = false;
    bool ignoredHit = false;
    int pending = 0;
    QEventLoop loop;

    auto abortAll = [&]() {
      for (SegState *s : segs) {
        if (s->idleTimer) s->idleTimer->stop();
        if (s->reply && s->reply->isRunning()) s->reply->abort();
      }
    };
    auto reportErr = [&](const QString &msg, bool isIdle, bool isIgnored) {
      if (!failed) {
        failed = true;
        firstErr = msg;
        idleHit = isIdle;
        ignoredHit = isIgnored;
      }
      abortAll();
    };

    QByteArray ioBuf;
    ioBuf.resize(static_cast<int>(kStreamBufferSize));

    for (int i = 0; i < cp.ranges.size(); ++i) {
      const DownloadRange &r = cp.ranges.at(i);
      if (r.done == r.end - r.start + 1) {
        continue;
      }
      auto *seg = new SegState();
      seg->index = i;
      seg->offset = r.start + r.done;
      seg->end = r.end;

      const QByteArray rangeHdr =
          "bytes=" + QByteArray::number(seg->offset) + "-" + QByteArray::number(seg->end);
      QNetworkReply *reply = m_nam->get(makeMediaRequest(url, rangeHdr, validator));
      reply->setReadBufferSize(kReplyReadBufferCap);
      m_activeReplies.insert(reply);
      seg->reply = reply;

      seg->idleTimer = new QTimer();
      seg->idleTimer->setSingleShot(true);
      connect(seg->idleTimer, &QTimer::timeout, &loop, [&, seg]() {
        if (!seg->finished) {
          reportErr(QStringLiteral("连接连续 30 秒无数据"), true, false);
        }
      });

      auto drainReply = [&, seg]() {
        if (failed || isCanceled() || !seg->reply) return;
        if (!seg->headerValidated) {
          const int status =
              seg->reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
          if (status == 200) {
            reportErr(QStringLiteral("服务器不支持分段请求"), false, true);
            return;
          }
          qint64 hs = 0, he = 0, ht = 0;
          const QString cr = QString::fromLatin1(seg->reply->rawHeader("Content-Range"));
          if (status != 206 || !parseContentRange(cr, &hs, &he, &ht) ||
              hs != (cp.ranges[seg->index].start + cp.ranges[seg->index].done) ||
              he != seg->end || ht != total) {
            reportErr(QStringLiteral("分段响应无效 (HTTP %1)").arg(status), false, false);
            return;
          }
          seg->headerValidated = true;
        }

        while (seg->reply->bytesAvailable() > 0) {
          const qint64 n = seg->reply->read(ioBuf.data(), ioBuf.size());
          if (n <= 0) break;
          seg->idleTimer->start(kIdleTimeoutMs);
          if (seg->offset + n > seg->end + 1) {
            reportErr(QStringLiteral("分段数据超过声明长度"), false, false);
            return;
          }
          QString wErr;
          if (!pwriteAll(fd, ioBuf.constData(), n, seg->offset, &wErr)) {
            reportErr(wErr, false, false);
            return;
          }
          seg->offset += n;
          cp.ranges[seg->index].done += n;
          received += n;
          onProgress(received, total);
        }
      };

      connect(reply, &QNetworkReply::readyRead, &loop, drainReply);
      connect(reply, &QNetworkReply::finished, &loop, [&, seg, drainReply]() {
        seg->idleTimer->stop();
        if (!failed && !isCanceled()) {
          drainReply();
        }
        m_activeReplies.remove(seg->reply);
        if (!failed && !isCanceled()) {
          if (seg->reply->error() != QNetworkReply::NoError) {
            reportErr(seg->reply->errorString(), false, false);
          } else if (seg->offset != seg->end + 1) {
            reportErr(QStringLiteral("分段连接提前结束"), false, false);
          }
        }
        seg->finished = true;
        seg->reply->deleteLater();
        seg->reply = nullptr;
        if (--pending <= 0) {
          loop.quit();
        }
      });

      seg->idleTimer->start(kIdleTimeoutMs);
      segs.append(seg);
      ++pending;
    }

    if (pending > 0) {
      QTimer checkpointTimer;
      checkpointTimer.setInterval(1000);
      connect(&checkpointTimer, &QTimer::timeout, &loop, [&]() {
        if (isCanceled()) {
          abortAll();
          return;
        }
        if (!failed && !saveCheckpoint()) {
          reportErr(*errOut, false, false);
        }
      });
      QTimer cancelWatch;
      cancelWatch.setInterval(120);
      connect(&cancelWatch, &QTimer::timeout, &loop, [&]() {
        if (isCanceled()) abortAll();
      });
      checkpointTimer.start();
      cancelWatch.start();
      loop.exec();
      checkpointTimer.stop();
      cancelWatch.stop();
    }

    for (SegState *s : segs) {
      delete s->idleTimer;
      delete s;
    }
    segs.clear();

    const bool saved = saveCheckpoint();
    ::close(fd);
    if (!saved && !failed && !isCanceled()) {
      return false;
    }
    if (isCanceled()) {
      *errOut = QStringLiteral("已取消");
      return false;
    }
    if (failed) {
      *isIdleErrOut = idleHit;
      *rangeIgnoredOut = ignoredHit;
      *errOut = firstErr;
      return false;
    }
    return true;
  }

  bool downloadSingle(const QString &url, const QString &path,
                      const std::function<void(qint64, qint64)> &onProgress, bool *isIdleErrOut,
                      QString *errOut) {
    *isIdleErrOut = false;
    QFile::remove(path + QStringLiteral(".json"));

    const int fd =
        ::open(QFile::encodeName(path).constData(), O_CREAT | O_TRUNC | O_WRONLY, 0600);
    if (fd < 0) {
      *errOut = QString::fromLocal8Bit(std::strerror(errno));
      return false;
    }

    QNetworkReply *reply = m_nam->get(makeMediaRequest(url, QByteArray(), QString()));
    reply->setReadBufferSize(kReplyReadBufferCap);
    m_activeReplies.insert(reply);

    qint64 total = 0;
    qint64 received = 0;
    bool headerChecked = false;
    bool failed = false;
    bool idleHit = false;
    QString firstErr;

    QByteArray ioBuf;
    ioBuf.resize(static_cast<int>(kStreamBufferSize));
    QEventLoop loop;
    QTimer idleTimer;
    idleTimer.setSingleShot(true);
    QTimer cancelWatch;
    cancelWatch.setInterval(120);

    auto fail = [&](const QString &msg, bool isIdle) {
      if (!failed) {
        failed = true;
        firstErr = msg;
        idleHit = isIdle;
      }
      idleTimer.stop();
      if (reply->isRunning()) reply->abort();
    };

    connect(&idleTimer, &QTimer::timeout, &loop, [&]() {
      fail(QStringLiteral("连接连续 30 秒无数据"), true);
    });
    connect(&cancelWatch, &QTimer::timeout, &loop, [&]() {
      if (isCanceled() && reply->isRunning()) reply->abort();
    });

    auto drain = [&]() {
      if (failed || isCanceled()) return;
      if (!headerChecked) {
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        if (status != 200) {
          fail(QStringLiteral("下载返回 HTTP %1").arg(status), false);
          return;
        }
        total = reply->header(QNetworkRequest::ContentLengthHeader).toLongLong();
        headerChecked = true;
        onProgress(0, total);
      }
      while (reply->bytesAvailable() > 0) {
        const qint64 n = reply->read(ioBuf.data(), ioBuf.size());
        if (n <= 0) break;
        idleTimer.start(kIdleTimeoutMs);
        QString wErr;
        if (!pwriteAll(fd, ioBuf.constData(), n, received, &wErr)) {
          fail(wErr, false);
          return;
        }
        received += n;
        onProgress(received, total);
      }
    };

    connect(reply, &QNetworkReply::readyRead, &loop, drain);
    connect(reply, &QNetworkReply::finished, &loop, [&]() {
      idleTimer.stop();
      if (!failed && !isCanceled()) {
        drain();
        if (!failed && reply->error() != QNetworkReply::NoError) {
          fail(reply->errorString(), false);
        } else if (!failed && total > 0 && received != total) {
          fail(QStringLiteral("下载数据长度不完整"), false);
        }
      }
      loop.quit();
    });

    idleTimer.start(kIdleTimeoutMs);
    cancelWatch.start();
    loop.exec();
    idleTimer.stop();
    cancelWatch.stop();

    m_activeReplies.remove(reply);
    reply->deleteLater();

    bool syncOk = true;
    if (!failed && !isCanceled() && ::fsync(fd) != 0) {
      syncOk = false;
      firstErr = QString::fromLocal8Bit(std::strerror(errno));
    }
    ::close(fd);

    if (isCanceled()) {
      *errOut = QStringLiteral("已取消");
      return false;
    }
    if (failed || !syncOk) {
      *isIdleErrOut = idleHit;
      *errOut = firstErr;
      return false;
    }
    return true;
  }

private:
  QNetworkAccessManager *m_nam;
  QSet<QNetworkReply *> &m_activeReplies;
  std::function<bool()> m_canceled;
};

BiliDownloadTransfer::BiliDownloadTransfer(QNetworkAccessManager *network,
    QSet<QNetworkReply *> &activeReplies, std::function<bool()> canceled, QObject *parent)
    : QObject(parent), m_impl(new Impl(network, activeReplies, std::move(canceled), this)) {}
BiliDownloadTransfer::~BiliDownloadTransfer() = default;

bool BiliDownloadTransfer::downloadOnce(const QString &url, const QString &path,
    const QString &identity, const std::function<void(qint64, qint64)> &onProgress,
    bool *isIdleError, QString *error) {
  return m_impl->downloadOnce(url, path, identity, onProgress, isIdleError, error);
}

} // namespace BiliBackend
