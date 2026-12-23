#include "api/AuthStore.h"
#include "api/ApiConfig.h"
#include "core/StoragePaths.h"
#include "core/FileUtils.h"

#include <QCryptographicHash>
#include <QDateTime>
#include <QDebug>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMessageAuthenticationCode>
#include <QMutexLocker>
#include <QNetworkAccessManager>
#include <QNetworkCookie>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QPointer>
#include <QRegularExpression>
#include <QUrl>
#include <QUrlQuery>

#include <dlfcn.h>

namespace BiliBackend {

namespace {

constexpr int kMixinKeyEncTab[64] = {
    46, 47, 18, 2,  53, 8,  23, 32, 15, 50, 10, 31, 58, 3,  45, 35,
    27, 43, 5,  49, 33, 9,  42, 19, 29, 28, 14, 39, 12, 38, 41, 13,
    37, 48, 7,  16, 24, 55, 40, 61, 26, 17, 0,  1,  60, 51, 30, 4,
    22, 25, 54, 21, 56, 59, 6,  63, 57, 62, 11, 36, 20, 34, 44, 52,
};

QString mixinKeyConcat(const QString &imgKey, const QString &subKey) {
  const QByteArray combined = (imgKey + subKey).toLatin1();
  QByteArray out;
  out.reserve(32);
  for (int idx : kMixinKeyEncTab) {
    if (idx >= 0 && idx < combined.size()) {
      out.append(combined.at(idx));
      if (out.size() == 32) {
        break;
      }
    }
  }
  return QString::fromLatin1(out);
}

QString stripWbiForbiddenChars(QString value) {
  value.remove(QLatin1Char('!'));
  value.remove(QLatin1Char('\''));
  value.remove(QLatin1Char('('));
  value.remove(QLatin1Char(')'));
  value.remove(QLatin1Char('*'));
  return value;
}

QString extractKeyFromUrl(const QString &rawUrl) {
  if (rawUrl.isEmpty()) return QString();
  const int slash = rawUrl.lastIndexOf(QLatin1Char('/'));
  const QString file = slash >= 0 ? rawUrl.mid(slash + 1) : rawUrl;
  const int dot = file.indexOf(QLatin1Char('.'));
  return dot >= 0 ? file.left(dot) : file;
}

QString hmacSha256Hex(const QByteArray &key, const QByteArray &message) {
  return QString::fromLatin1(
      QMessageAuthenticationCode::hash(message, key, QCryptographicHash::Sha256).toHex());
}

void applyAuthHeaders(QNetworkRequest &req, const QString &cookieHeader) {
  useManualCookies(req);
  req.setRawHeader("User-Agent", kDefaultUserAgent);
  req.setRawHeader("Referer", kDefaultReferer);
  if (!cookieHeader.isEmpty()) {
    req.setRawHeader("Cookie", cookieHeader.toUtf8());
  }
  req.setAttribute(QNetworkRequest::RedirectPolicyAttribute,
                   QNetworkRequest::NoLessSafeRedirectPolicy);
  req.setTransferTimeout(10000);
}

// 动态解析宿主已加载的 libcrypto.so.1.1（或 libcrypto.so），零编译期 OpenSSL 依赖。
struct OpenSslApi {
  using RSA = struct rsa_st;
  using BIGNUM = struct bignum_st;
  using EVP_PKEY = struct evp_pkey_st;
  using EVP_PKEY_CTX = struct evp_pkey_ctx_st;
  using ENGINE = struct engine_st;

  RSA *(*rsaNew)() = nullptr;
  void (*rsaFree)(RSA *) = nullptr;
  int (*rsaSet0Key)(RSA *, BIGNUM *, BIGNUM *, BIGNUM *) = nullptr;
  BIGNUM *(*bnNew)() = nullptr;
  BIGNUM *(*bnBin2bn)(const unsigned char *, int, BIGNUM *) = nullptr;
  int (*bnSetWord)(BIGNUM *, unsigned long) = nullptr;
  void (*bnFree)(BIGNUM *) = nullptr;
  EVP_PKEY *(*evpPkeyNew)() = nullptr;
  int (*evpPkeySet1Rsa)(EVP_PKEY *, RSA *) = nullptr;
  void (*evpPkeyFree)(EVP_PKEY *) = nullptr;
  EVP_PKEY_CTX *(*evpPkeyCtxNew)(EVP_PKEY *, ENGINE *) = nullptr;
  void (*evpPkeyCtxFree)(EVP_PKEY_CTX *) = nullptr;
  int (*evpPkeyEncryptInit)(EVP_PKEY_CTX *) = nullptr;
  int (*evpPkeyCtxCtrlStr)(EVP_PKEY_CTX *, const char *, const char *) = nullptr;
  int (*evpPkeyEncrypt)(EVP_PKEY_CTX *, unsigned char *, size_t *, const unsigned char *,
                        size_t) = nullptr;
  bool loaded = false;

  static const OpenSslApi &instance() {
    static OpenSslApi api = load();
    return api;
  }

private:
  static OpenSslApi load() {
    OpenSslApi api;
    auto tryHandle = [&](void *handle) -> bool {
      if (!handle) return false;
      auto sym = [&](const char *name) { return dlsym(handle, name); };
      api.rsaNew = reinterpret_cast<decltype(api.rsaNew)>(sym("RSA_new"));
      api.rsaFree = reinterpret_cast<decltype(api.rsaFree)>(sym("RSA_free"));
      api.rsaSet0Key = reinterpret_cast<decltype(api.rsaSet0Key)>(sym("RSA_set0_key"));
      api.bnNew = reinterpret_cast<decltype(api.bnNew)>(sym("BN_new"));
      api.bnBin2bn = reinterpret_cast<decltype(api.bnBin2bn)>(sym("BN_bin2bn"));
      api.bnSetWord = reinterpret_cast<decltype(api.bnSetWord)>(sym("BN_set_word"));
      api.bnFree = reinterpret_cast<decltype(api.bnFree)>(sym("BN_free"));
      api.evpPkeyNew = reinterpret_cast<decltype(api.evpPkeyNew)>(sym("EVP_PKEY_new"));
      api.evpPkeySet1Rsa =
          reinterpret_cast<decltype(api.evpPkeySet1Rsa)>(sym("EVP_PKEY_set1_RSA"));
      api.evpPkeyFree = reinterpret_cast<decltype(api.evpPkeyFree)>(sym("EVP_PKEY_free"));
      api.evpPkeyCtxNew = reinterpret_cast<decltype(api.evpPkeyCtxNew)>(sym("EVP_PKEY_CTX_new"));
      api.evpPkeyCtxFree =
          reinterpret_cast<decltype(api.evpPkeyCtxFree)>(sym("EVP_PKEY_CTX_free"));
      api.evpPkeyEncryptInit =
          reinterpret_cast<decltype(api.evpPkeyEncryptInit)>(sym("EVP_PKEY_encrypt_init"));
      api.evpPkeyCtxCtrlStr =
          reinterpret_cast<decltype(api.evpPkeyCtxCtrlStr)>(sym("EVP_PKEY_CTX_ctrl_str"));
      api.evpPkeyEncrypt =
          reinterpret_cast<decltype(api.evpPkeyEncrypt)>(sym("EVP_PKEY_encrypt"));
      return api.rsaNew && api.rsaFree && api.rsaSet0Key && api.bnNew && api.bnBin2bn &&
             api.bnSetWord && api.bnFree && api.evpPkeyNew && api.evpPkeySet1Rsa &&
             api.evpPkeyFree && api.evpPkeyCtxNew && api.evpPkeyCtxFree &&
             api.evpPkeyEncryptInit && api.evpPkeyCtxCtrlStr && api.evpPkeyEncrypt;
    };

    // 优先尝试全局符号表（宿主进程已加载 libcrypto.so.1.1），再显式 dlopen 常见 soname
    if (tryHandle(RTLD_DEFAULT)) {
      api.loaded = true;
      return api;
    }
    for (const char *soname : {"libcrypto.so.1.1", "libcrypto.so.3", "libcrypto.so"}) {
      void *h = dlopen(soname, RTLD_LAZY | RTLD_LOCAL);
      if (tryHandle(h)) {
        api.loaded = true;
        return api;
      }
      if (h) dlclose(h);
    }
    return api;
  }
};

} // namespace

BiliAuthStore::BiliAuthStore(QObject *parent)
    : QObject(parent), m_cookiePath(cookieFilePath()) {
  setDefaultWbiKeys();
}

void BiliAuthStore::loadFromDisk() {
  setDefaultWbiKeys();

  QFile file(m_cookiePath);
  if (!file.open(QIODevice::ReadOnly)) {
    qInfo() << "[BiliAuth] No local cookies.json found at" << m_cookiePath;
    return;
  }
  const QJsonDocument doc = QJsonDocument::fromJson(file.readAll());
  if (!doc.isObject()) {
    qWarning() << "[BiliAuth] Invalid cookies.json format";
    return;
  }
  const QJsonObject obj = doc.object();
  QMutexLocker locker(&m_mutex);
  m_state.sessdata = obj.value(QStringLiteral("sessdata")).toString();
  m_state.buvid3 = obj.value(QStringLiteral("buvid3")).toString();
  m_state.buvid4 = obj.value(QStringLiteral("buvid4")).toString();
  m_state.biliJct = obj.value(QStringLiteral("bili_jct")).toString();
  m_state.dedeUserID = obj.value(QStringLiteral("dedeuserid")).toString();
  m_state.dedeUserIDCkMd5 = obj.value(QStringLiteral("dedeuserid_ckmd5")).toString();
  m_state.refreshToken = obj.value(QStringLiteral("refresh_token")).toString();
  rebuildCookieHeaderLocked();
  qInfo() << "[BiliAuth] Loaded local cookie cache, loggedIn=" << !m_state.sessdata.isEmpty();
}

bool BiliAuthStore::saveToDisk(const CookieStore &store) const {
  QJsonObject obj;
  obj.insert(QStringLiteral("sessdata"), store.sessdata);
  obj.insert(QStringLiteral("buvid3"), store.buvid3);
  obj.insert(QStringLiteral("buvid4"), store.buvid4);
  obj.insert(QStringLiteral("bili_jct"), store.biliJct);
  obj.insert(QStringLiteral("dedeuserid"), store.dedeUserID);
  obj.insert(QStringLiteral("dedeuserid_ckmd5"), store.dedeUserIDCkMd5);
  obj.insert(QStringLiteral("refresh_token"), store.refreshToken);

  QString err;
  if (!atomicWriteJson(m_cookiePath, obj, &err, QJsonDocument::Indented)) {
    qWarning() << "[BiliAuth] Failed to persist cookies:" << err;
    return false;
  }
  return true;
}

void BiliAuthStore::rebuildCookieHeaderLocked() {
  QStringList parts;
  auto add = [&](const QString &name, const QString &val) {
    if (!val.isEmpty()) {
      parts.append(name + QLatin1Char('=') + val);
    }
  };
  add(QStringLiteral("SESSDATA"), m_state.sessdata);
  add(QStringLiteral("buvid3"), m_state.buvid3);
  add(QStringLiteral("buvid4"), m_state.buvid4);
  add(QStringLiteral("bili_jct"), m_state.biliJct);
  add(QStringLiteral("DedeUserID"), m_state.dedeUserID);
  add(QStringLiteral("DedeUserID__ckMd5"), m_state.dedeUserIDCkMd5);
  add(QStringLiteral("bili_ticket"), m_state.biliTicket);
  m_state.cookieHeader = parts.join(QStringLiteral("; "));
}

AuthSnapshot BiliAuthStore::snapshot() const {
  QMutexLocker locker(&m_mutex);
  return m_state;
}

void BiliAuthStore::updateAuth(const QString &sessdata, const QString &buvid3,
                               const QString &biliJct, const QString &refreshToken,
                               const QString &dedeUserID, const QString &dedeUserIDCkMd5) {
  CookieStore toSave;
  bool changed = false;
  {
    QMutexLocker locker(&m_mutex);
    auto updateField = [&](QString &dst, const QString &src) {
      if (!src.isEmpty() && src != dst) {
        dst = src;
        changed = true;
      }
    };
    updateField(m_state.sessdata, sessdata);
    updateField(m_state.buvid3, buvid3);
    updateField(m_state.biliJct, biliJct);
    updateField(m_state.dedeUserID, dedeUserID);
    updateField(m_state.dedeUserIDCkMd5, dedeUserIDCkMd5);
    updateField(m_state.refreshToken, refreshToken);
    if (changed) {
      rebuildCookieHeaderLocked();
      toSave.sessdata = m_state.sessdata;
      toSave.buvid3 = m_state.buvid3;
      toSave.buvid4 = m_state.buvid4;
      toSave.biliJct = m_state.biliJct;
      toSave.dedeUserID = m_state.dedeUserID;
      toSave.dedeUserIDCkMd5 = m_state.dedeUserIDCkMd5;
      toSave.refreshToken = m_state.refreshToken;
    }
  }
  if (changed) {
    saveToDisk(toSave);
    qInfo() << "[BiliAuth] Updated and persisted global cookies";
  }
}

void BiliAuthStore::updateBuvid(const QString &buvid3, const QString &buvid4) {
  CookieStore toSave;
  bool changed = false;
  {
    QMutexLocker locker(&m_mutex);
    auto updateField = [&](QString &dst, const QString &src) {
      if (!src.isEmpty() && src != dst) {
        dst = src;
        changed = true;
      }
    };
    updateField(m_state.buvid3, buvid3);
    updateField(m_state.buvid4, buvid4);
    if (changed) {
      rebuildCookieHeaderLocked();
      toSave.sessdata = m_state.sessdata;
      toSave.buvid3 = m_state.buvid3;
      toSave.buvid4 = m_state.buvid4;
      toSave.biliJct = m_state.biliJct;
      toSave.dedeUserID = m_state.dedeUserID;
      toSave.dedeUserIDCkMd5 = m_state.dedeUserIDCkMd5;
      toSave.refreshToken = m_state.refreshToken;
    }
  }
  if (changed) {
    saveToDisk(toSave);
    qInfo() << "[BiliAuth] Updated and persisted buvid cookies";
  }
}

void BiliAuthStore::clearAuth() {
  CookieStore toSave;
  {
    QMutexLocker locker(&m_mutex);
    m_state.sessdata.clear();
    m_state.biliJct.clear();
    m_state.dedeUserID.clear();
    m_state.dedeUserIDCkMd5.clear();
    m_state.refreshToken.clear();
    // 保留设备指纹 buvid3/buvid4，确保退出登录后匿名推荐刷新与风控字段仍然有效
    toSave.buvid3 = m_state.buvid3;
    toSave.buvid4 = m_state.buvid4;
    rebuildCookieHeaderLocked();
  }
  saveToDisk(toSave);
  qInfo() << "[BiliAuth] Cleared login state and persisted";
}

void BiliAuthStore::setWbiKeys(const QString &imgKey, const QString &subKey) {
  QMutexLocker locker(&m_mutex);
  m_state.imgKey = imgKey;
  m_state.subKey = subKey;
}

void BiliAuthStore::setDefaultWbiKeys() {
  setWbiKeys(QStringLiteral("7cd084941338484aae1ad9425b84077c"),
             QStringLiteral("4932caff0ff746eab6f01bf08b70ac45"));
}

void BiliAuthStore::setBiliTicket(const QString &ticket) {
  QMutexLocker locker(&m_mutex);
  m_state.biliTicket = ticket;
  rebuildCookieHeaderLocked();
}

bool BiliAuthStore::requireLogin(QString *sessdataOut, QString *biliJctOut,
                                 QString *errorOut) const {
  const AuthSnapshot s = snapshot();
  if (s.sessdata.isEmpty() || s.biliJct.isEmpty()) {
    if (errorOut) *errorOut = QStringLiteral("登录信息不完整");
    return false;
  }
  if (sessdataOut) *sessdataOut = s.sessdata;
  if (biliJctOut) *biliJctOut = s.biliJct;
  return true;
}

bool BiliAuthStore::requireRiskAuth(QString *sessdataOut, QString *buvid3Out,
                                    QString *biliJctOut, QString *errorOut) const {
  const AuthSnapshot s = snapshot();
  if (s.sessdata.isEmpty() || s.biliJct.isEmpty()) {
    if (errorOut) *errorOut = QStringLiteral("登录信息不完整");
    return false;
  }
  if (s.buvid3.isEmpty()) {
    if (errorOut) *errorOut = QStringLiteral("缺少 buvid3，按文档该字段异常会触发风控");
    return false;
  }
  if (sessdataOut) *sessdataOut = s.sessdata;
  if (buvid3Out) *buvid3Out = s.buvid3;
  if (biliJctOut) *biliJctOut = s.biliJct;
  return true;
}

QMap<QString, QString> BiliAuthStore::signWbiParams(const QMap<QString, QString> &params) const {
  const AuthSnapshot s = snapshot();
  const QString mixinKey = mixinKeyConcat(s.imgKey, s.subKey);

  QMap<QString, QString> filtered;
  for (auto it = params.constBegin(); it != params.constEnd(); ++it) {
    filtered.insert(it.key(), stripWbiForbiddenChars(it.value()));
  }
  filtered.insert(QStringLiteral("wts"), QString::number(QDateTime::currentSecsSinceEpoch()));

  QByteArray query = buildSortedQuery(filtered);
  query.append(mixinKey.toLatin1());
  const QByteArray wRid = QCryptographicHash::hash(query, QCryptographicHash::Md5).toHex();
  filtered.insert(QStringLiteral("w_rid"), QString::fromLatin1(wRid));
  return filtered;
}

QMap<QString, QString> BiliAuthStore::signAppParams(QMap<QString, QString> params,
                                                    const char *appKey, const char *appSec) {
  params.insert(QStringLiteral("appkey"), QString::fromLatin1(appKey));
  if (params.value(QStringLiteral("ts")).isEmpty()) {
    params.insert(QStringLiteral("ts"), QString::number(QDateTime::currentSecsSinceEpoch()));
  }
  QByteArray query = buildSortedQuery(params);
  query.append(appSec);
  const QByteArray sign = QCryptographicHash::hash(query, QCryptographicHash::Md5).toHex();
  params.insert(QStringLiteral("sign"), QString::fromLatin1(sign));
  return params;
}

QMap<QString, QString> BiliAuthStore::appSign(const QMap<QString, QString> &params) {
  return signAppParams(params, kAppKey, kAppSec);
}

QMap<QString, QString> BiliAuthStore::piliPlusAppSign(const QMap<QString, QString> &params) {
  return signAppParams(params, kPiliPlusAppKey, kPiliPlusAppSec);
}

QString BiliAuthStore::buildCorrespondPath(qint64 timestampMs, QString *errorOut) {
  const OpenSslApi &ossl = OpenSslApi::instance();
  if (!ossl.loaded) {
    if (errorOut) *errorOut = QStringLiteral("未加载到 OpenSSL libcrypto，无法生成 correspondPath");
    return QString();
  }

  static const QByteArray kModulusB64Url = QByteArrayLiteral(
      "y4HdjgJHBlbaBN04VERG4qNBIFHP6a3GozCl75AihQloSWCXC5HDNgyinEnhaQ_4-gaMud_GF50elYXLlCToR9se9Z8z"
      "433U3KjM-3Yx7ptKkmQNAMggQwAVKgq3zYAoidNEWuxpkY_mAitTSRLnsJW-NCTa0bqBFF6Wm1MxgfE");
  const QByteArray modBytes = QByteArray::fromBase64(kModulusB64Url, QByteArray::Base64UrlEncoding);
  if (modBytes.isEmpty()) {
    if (errorOut) *errorOut = QStringLiteral("RSA 公钥解码失败");
    return QString();
  }

  OpenSslApi::RSA *rsa = ossl.rsaNew();
  OpenSslApi::BIGNUM *n =
      ossl.bnBin2bn(reinterpret_cast<const unsigned char *>(modBytes.constData()), modBytes.size(),
                    nullptr);
  OpenSslApi::BIGNUM *e = ossl.bnNew();
  if (!rsa || !n || !e || ossl.bnSetWord(e, 65537UL) != 1 || ossl.rsaSet0Key(rsa, n, e, nullptr) != 1) {
    if (rsa) ossl.rsaFree(rsa);
    if (n) ossl.bnFree(n);
    if (e) ossl.bnFree(e);
    if (errorOut) *errorOut = QStringLiteral("构造 RSA 公钥失败");
    return QString();
  }
  // rsaSet0Key 成功接管了 n 与 e 的所有权

  OpenSslApi::EVP_PKEY *pkey = ossl.evpPkeyNew();
  if (!pkey || ossl.evpPkeySet1Rsa(pkey, rsa) != 1) {
    ossl.rsaFree(rsa);
    if (pkey) ossl.evpPkeyFree(pkey);
    if (errorOut) *errorOut = QStringLiteral("构造 EVP_PKEY 失败");
    return QString();
  }
  ossl.rsaFree(rsa);

  OpenSslApi::EVP_PKEY_CTX *ctx = ossl.evpPkeyCtxNew(pkey, nullptr);
  ossl.evpPkeyFree(pkey);
  if (!ctx) {
    if (errorOut) *errorOut = QStringLiteral("创建 EVP_PKEY_CTX 失败");
    return QString();
  }

  const QByteArray msg = QByteArrayLiteral("refresh_") + QByteArray::number(timestampMs);
  size_t outLen = 0;
  QByteArray cipher;
  bool ok = ossl.evpPkeyEncryptInit(ctx) > 0 &&
            ossl.evpPkeyCtxCtrlStr(ctx, "rsa_padding_mode", "oaep") > 0 &&
            ossl.evpPkeyCtxCtrlStr(ctx, "rsa_oaep_md", "sha256") > 0 &&
            ossl.evpPkeyCtxCtrlStr(ctx, "rsa_mgf1_md", "sha256") > 0 &&
            ossl.evpPkeyEncrypt(ctx, nullptr, &outLen,
                                reinterpret_cast<const unsigned char *>(msg.constData()),
                                static_cast<size_t>(msg.size())) > 0;
  if (ok && outLen > 0) {
    cipher.resize(static_cast<int>(outLen));
    ok = ossl.evpPkeyEncrypt(ctx, reinterpret_cast<unsigned char *>(cipher.data()), &outLen,
                             reinterpret_cast<const unsigned char *>(msg.constData()),
                             static_cast<size_t>(msg.size())) > 0;
    if (ok) {
      cipher.resize(static_cast<int>(outLen));
    }
  }
  ossl.evpPkeyCtxFree(ctx);

  if (!ok) {
    if (errorOut) *errorOut = QStringLiteral("RSA-OAEP-SHA256 加密失败");
    return QString();
  }
  return QString::fromLatin1(cipher.toHex().toLower());
}

void BiliAuthStore::initAsync(QNetworkAccessManager *nam, std::function<void()> onDone) {
  if (!nam) {
    if (onDone) onDone();
    return;
  }
  QPointer<BiliAuthStore> self(this);
  QPointer<QNetworkAccessManager> safeNam(nam);
  qInfo() << "[BiliAuth] Initializing auth state asynchronously...";
  ensureBuvid3Async(nam, [self, safeNam, onDone]() {
    if (!self || !safeNam) return;
    self->fetchBiliTicketAsync(safeNam, [self, safeNam, onDone]() {
      if (!self || !safeNam) return;
      self->updateWbiKeysAsync(safeNam, [self, safeNam, onDone]() {
        if (!self || !safeNam) return;
        self->refreshCookiesAsync(safeNam, [onDone]() {
          qInfo() << "[BiliAuth] Initialization completed";
          if (onDone) onDone();
        });
      });
    });
  });
}

void BiliAuthStore::fetchBiliTicketAsync(QNetworkAccessManager *nam, std::function<void()> next) {
  const QString ts = QString::number(QDateTime::currentSecsSinceEpoch());
  const QString hexsign = hmacSha256Hex(QByteArrayLiteral("XgwSnGZ1p"),
                                        QByteArrayLiteral("ts") + ts.toLatin1());
  QUrl url(QStringLiteral(
      "https://api.bilibili.com/bapis/bilibili.api.ticket.v1.Ticket/GenWebTicket"));
  QUrlQuery q;
  q.addQueryItem(QStringLiteral("key_id"), QStringLiteral("ec02"));
  q.addQueryItem(QStringLiteral("hexsign"), hexsign);
  q.addQueryItem(QStringLiteral("context[ts]"), ts);
  q.addQueryItem(QStringLiteral("csrf"), QString());
  url.setQuery(q);

  QNetworkRequest req(url);
  useManualCookies(req);
  req.setRawHeader("User-Agent", kDefaultUserAgent);
  req.setTransferTimeout(5000);
  QNetworkReply *reply = nam->post(req, QByteArray());
  if (!reply) {
    if (next) next();
    return;
  }

  QPointer<BiliAuthStore> self(this);
  connect(reply, &QNetworkReply::finished, this, [self, reply, next]() {
    const QByteArray body = reply->readAll();
    const auto err = reply->error();
    reply->deleteLater();
    if (self && err == QNetworkReply::NoError) {
      const QJsonObject root = QJsonDocument::fromJson(body).object();
      if (root.value(QStringLiteral("code")).toInt(-1) == 0) {
        const QString ticket =
            root.value(QStringLiteral("data")).toObject().value(QStringLiteral("ticket")).toString();
        if (!ticket.isEmpty()) {
          self->setBiliTicket(ticket);
          qInfo() << "[BiliAuth] bili_ticket acquired";
        }
      }
    }
    if (next) next();
  });
}

void BiliAuthStore::updateWbiKeysAsync(QNetworkAccessManager *nam, std::function<void()> next) {
  QNetworkRequest req(QUrl(QStringLiteral("https://api.bilibili.com/x/web-interface/nav")));
  applyAuthHeaders(req, snapshot().cookieHeader);
  QNetworkReply *reply = nam->get(req);
  if (!reply) {
    if (next) next();
    return;
  }

  QPointer<BiliAuthStore> self(this);
  connect(reply, &QNetworkReply::finished, this, [self, reply, next]() {
    const QByteArray body = reply->readAll();
    const auto err = reply->error();
    reply->deleteLater();
    if (self && err == QNetworkReply::NoError) {
      const QJsonObject root = QJsonDocument::fromJson(body).object();
      const QJsonObject wbiImg =
          root.value(QStringLiteral("data")).toObject().value(QStringLiteral("wbi_img")).toObject();
      const QString imgKey = extractKeyFromUrl(wbiImg.value(QStringLiteral("img_url")).toString());
      const QString subKey = extractKeyFromUrl(wbiImg.value(QStringLiteral("sub_url")).toString());
      if (!imgKey.isEmpty() && !subKey.isEmpty()) {
        self->setWbiKeys(imgKey, subKey);
        qInfo() << "[BiliAuth] WBI keys updated";
      } else {
        self->setDefaultWbiKeys();
      }
    }
    if (next) next();
  });
}

void BiliAuthStore::ensureBuvid3Async(QNetworkAccessManager *nam, std::function<void()> next) {
  const AuthSnapshot s = snapshot();
  if (!nam || (!s.buvid3.isEmpty() && !s.buvid4.isEmpty())) {
    if (next) next();
    return;
  }

  if (next) {
    m_buvidWaiters.append(std::move(next));
  }
  if (m_buvidInFlight) {
    return;
  }
  m_buvidInFlight = true;

  auto finishAll = [this]() {
    m_buvidInFlight = false;
    auto waiters = std::move(m_buvidWaiters);
    m_buvidWaiters.clear();
    for (auto &fn : waiters) {
      if (fn) fn();
    }
  };

  QNetworkRequest req(QUrl(QStringLiteral("https://api.bilibili.com/x/frontend/finger/spi")));
  applyAuthHeaders(req, s.cookieHeader);
  req.setTransferTimeout(5000);
  QNetworkReply *reply = nam->get(req);
  if (!reply) {
    finishAll();
    return;
  }

  QPointer<BiliAuthStore> self(this);
  connect(reply, &QNetworkReply::finished, this, [self, reply]() {
    const QByteArray body = reply->readAll();
    const auto err = reply->error();
    reply->deleteLater();
    if (!self) return;

    if (err == QNetworkReply::NoError) {
      const QJsonObject root = QJsonDocument::fromJson(body).object();
      if (root.value(QStringLiteral("code")).toInt(-1) == 0) {
        const QJsonObject data = root.value(QStringLiteral("data")).toObject();
        const QString b3 = data.value(QStringLiteral("b_3")).toString().trimmed();
        const QString b4 = data.value(QStringLiteral("b_4")).toString().trimmed();
        if (!b3.isEmpty() || !b4.isEmpty()) {
          self->updateBuvid(b3, b4);
          qInfo() << "[BiliAuth] buvid3/buvid4 acquired via spi";
        }
      }
    } else {
      qWarning() << "[BiliAuth] spi request failed:" << err;
    }

    self->m_buvidInFlight = false;
    auto waiters = std::move(self->m_buvidWaiters);
    self->m_buvidWaiters.clear();
    for (auto &fn : waiters) {
      if (fn) fn();
    }
  });
}

void BiliAuthStore::fetchRefreshCsrfAsync(QNetworkAccessManager *nam, const QString &sessdata,
                                          const QString &biliJct, qint64 tsMilli,
                                          std::function<void(const QString &)> onDone) {
  QString err;
  const QString correspondPath = buildCorrespondPath(tsMilli, &err);
  if (correspondPath.isEmpty()) {
    qWarning() << "[BiliAuth] buildCorrespondPath failed:" << err;
    if (onDone) onDone(QString());
    return;
  }

  QNetworkRequest req(
      QUrl(QStringLiteral("https://www.bilibili.com/correspond/1/") + correspondPath));
  applyAuthHeaders(req, QStringLiteral("SESSDATA=%1; bili_jct=%2").arg(sessdata, biliJct));
  QNetworkReply *reply = nam->get(req);
  if (!reply) {
    if (onDone) onDone(QString());
    return;
  }

  connect(reply, &QNetworkReply::finished, this, [reply, onDone]() {
    const QString text = QString::fromUtf8(reply->readAll());
    reply->deleteLater();
    QString csrf;
    static const QRegularExpression re0(QStringLiteral(R"re(<div\s+id="1-name"\s*>([^<]+)</div>)re"));
    static const QRegularExpression re1(QStringLiteral(R"re(refresh_csrf"\s*:\s*"([^"]+)")re"));
    static const QRegularExpression re2(
        QStringLiteral(R"re(name="refresh_csrf"\s+value="([^"]+)")re"));
    for (const QRegularExpression *re : {&re0, &re1, &re2}) {
      const auto m = re->match(text);
      if (m.hasMatch()) {
        csrf = m.captured(1).trimmed();
        break;
      }
    }
    if (onDone) onDone(csrf);
  });
}

void BiliAuthStore::refreshCookiesAsync(QNetworkAccessManager *nam, std::function<void()> next) {
  const AuthSnapshot s = snapshot();
  if (s.sessdata.isEmpty() || s.biliJct.isEmpty() || s.refreshToken.isEmpty()) {
    if (next) next();
    return;
  }

  QUrl infoUrl(QStringLiteral("https://passport.bilibili.com/x/passport-login/web/cookie/info"));
  QUrlQuery q;
  q.addQueryItem(QStringLiteral("csrf"), s.biliJct);
  infoUrl.setQuery(q);

  QNetworkRequest req(infoUrl);
  applyAuthHeaders(req, QStringLiteral("SESSDATA=%1; bili_jct=%2").arg(s.sessdata, s.biliJct));
  QNetworkReply *reply = nam->get(req);
  if (!reply) {
    if (next) next();
    return;
  }

  QPointer<BiliAuthStore> self(this);
  QPointer<QNetworkAccessManager> safeNam(nam);
  connect(reply, &QNetworkReply::finished, this, [self, safeNam, reply, next, s]() {
    const QByteArray body = reply->readAll();
    const auto err = reply->error();
    reply->deleteLater();
    if (!self || !safeNam || err != QNetworkReply::NoError) {
      if (next) next();
      return;
    }

    const QJsonObject root = QJsonDocument::fromJson(body).object();
    if (root.value(QStringLiteral("code")).toInt(-1) != 0) {
      if (next) next();
      return;
    }
    const QJsonObject data = root.value(QStringLiteral("data")).toObject();
    if (!data.value(QStringLiteral("refresh")).toBool(false)) {
      qInfo() << "[BiliAuth] Cookie does not need refresh";
      if (next) next();
      return;
    }
    const qint64 tsMilli = data.value(QStringLiteral("timestamp")).toVariant().toLongLong();
    if (tsMilli <= 0) {
      if (next) next();
      return;
    }

    self->fetchRefreshCsrfAsync(
        safeNam, s.sessdata, s.biliJct, tsMilli,
        [self, safeNam, next, s](const QString &refreshCsrf) {
          if (!self || !safeNam || refreshCsrf.isEmpty()) {
            if (next) next();
            return;
          }

          QMap<QString, QString> form;
          form.insert(QStringLiteral("csrf"), s.biliJct);
          form.insert(QStringLiteral("refresh_csrf"), refreshCsrf);
          form.insert(QStringLiteral("refresh_token"), s.refreshToken);
          form.insert(QStringLiteral("source"), QStringLiteral("main_web"));

          QNetworkRequest refreshReq(QUrl(
              QStringLiteral("https://passport.bilibili.com/x/passport-login/web/cookie/refresh")));
          applyAuthHeaders(refreshReq,
                           QStringLiteral("SESSDATA=%1; bili_jct=%2").arg(s.sessdata, s.biliJct));
          refreshReq.setHeader(QNetworkRequest::ContentTypeHeader,
                               QStringLiteral("application/x-www-form-urlencoded"));

          QNetworkReply *refreshReply = safeNam->post(refreshReq, buildSortedQuery(form));
          if (!refreshReply) {
            if (next) next();
            return;
          }
          connect(refreshReply, &QNetworkReply::finished, self,
                  [self, safeNam, refreshReply, next, s]() {
                    const QByteArray rBody = refreshReply->readAll();
                    const auto rErr = refreshReply->error();
                    const QList<QNetworkCookie> setCookies = qvariant_cast<QList<QNetworkCookie>>(
                        refreshReply->header(QNetworkRequest::SetCookieHeader));
                    refreshReply->deleteLater();
                    if (!self || !safeNam || rErr != QNetworkReply::NoError) {
                      if (next) next();
                      return;
                    }

                    const QJsonObject rRoot = QJsonDocument::fromJson(rBody).object();
                    if (rRoot.value(QStringLiteral("code")).toInt(-1) != 0) {
                      if (next) next();
                      return;
                    }

                    QString newSess = s.sessdata;
                    QString newJct = s.biliJct;
                    QString newUid = s.dedeUserID;
                    QString newCkMd5 = s.dedeUserIDCkMd5;
                    QString newRt = s.refreshToken;
                    for (const QNetworkCookie &ck : setCookies) {
                      if (ck.name() == "SESSDATA") newSess = QString::fromUtf8(ck.value());
                      else if (ck.name() == "bili_jct") newJct = QString::fromUtf8(ck.value());
                      else if (ck.name() == "DedeUserID") newUid = QString::fromUtf8(ck.value());
                      else if (ck.name() == "DedeUserID__ckMd5")
                        newCkMd5 = QString::fromUtf8(ck.value());
                    }
                    const QString rt = rRoot.value(QStringLiteral("data"))
                                           .toObject()
                                           .value(QStringLiteral("refresh_token"))
                                           .toString();
                    if (!rt.isEmpty()) newRt = rt;

                    self->updateAuth(newSess, s.buvid3, newJct, newRt, newUid, newCkMd5);
                    qInfo() << "[BiliAuth] Cookie refreshed successfully";

                    // 确认刷新，使旧 refresh_token 失效
                    QMap<QString, QString> confirmForm;
                    confirmForm.insert(QStringLiteral("csrf"), newJct);
                    confirmForm.insert(QStringLiteral("refresh_token"), s.refreshToken);
                    QNetworkRequest confirmReq(
                        QUrl(QStringLiteral("https://passport.bilibili.com/x/passport-login/web/"
                                            "confirm/refresh")));
                    applyAuthHeaders(
                        confirmReq,
                        QStringLiteral("SESSDATA=%1; bili_jct=%2").arg(newSess, newJct));
                    confirmReq.setHeader(QNetworkRequest::ContentTypeHeader,
                                         QStringLiteral("application/x-www-form-urlencoded"));
                    QNetworkReply *confirmReply =
                        safeNam->post(confirmReq, buildSortedQuery(confirmForm));
                    if (!confirmReply) {
                      if (next) next();
                      return;
                    }
                    connect(confirmReply, &QNetworkReply::finished, self, [confirmReply, next]() {
                      confirmReply->deleteLater();
                      if (next) next();
                    });
                  });
        });
  });
}

} // namespace BiliBackend
