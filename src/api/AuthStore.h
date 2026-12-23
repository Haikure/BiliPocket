#pragma once

#include <QMap>
#include <QMutex>
#include <QObject>
#include <QString>
#include <QVector>
#include <functional>

class QNetworkAccessManager;

namespace BiliBackend {

struct CookieStore {
  QString sessdata;
  QString buvid3;
  QString buvid4;
  QString biliJct;
  QString dedeUserID;
  QString dedeUserIDCkMd5;
  QString refreshToken;
};

struct AuthSnapshot {
  QString sessdata;
  QString buvid3;
  QString buvid4;
  QString biliJct;
  QString dedeUserID;
  QString dedeUserIDCkMd5;
  QString refreshToken;
  QString biliTicket;
  QString imgKey;
  QString subKey;
  QString cookieHeader;
};

class BiliAuthStore : public QObject {
  Q_OBJECT

public:
  explicit BiliAuthStore(QObject *parent = nullptr);

  // 加载磁盘 cookies.json 并初始化默认 WBI keys
  void loadFromDisk();

  // 异步后台初始化：补齐 buvid3/buvid4 -> 获取 bili_ticket -> 更新 WBI keys -> 检查并刷新 Cookie
  void initAsync(QNetworkAccessManager *nam, std::function<void()> onDone = nullptr);
  void ensureBuvid3Async(QNetworkAccessManager *nam, std::function<void()> onDone = nullptr);

  AuthSnapshot snapshot() const;

  void updateAuth(const QString &sessdata, const QString &buvid3, const QString &biliJct,
                  const QString &refreshToken, const QString &dedeUserID,
                  const QString &dedeUserIDCkMd5);
  void updateBuvid(const QString &buvid3, const QString &buvid4);
  void clearAuth();

  void setWbiKeys(const QString &imgKey, const QString &subKey);
  void setDefaultWbiKeys();
  void setBiliTicket(const QString &ticket);

  bool requireLogin(QString *sessdataOut, QString *biliJctOut, QString *errorOut) const;
  bool requireRiskAuth(QString *sessdataOut, QString *buvid3Out, QString *biliJctOut,
                       QString *errorOut) const;

  // WBI & APP 签名工具
  QMap<QString, QString> signWbiParams(const QMap<QString, QString> &params) const;
  static QMap<QString, QString> signAppParams(QMap<QString, QString> params,
                                              const char *appKey, const char *appSec);
  static QMap<QString, QString> appSign(const QMap<QString, QString> &params);
  static QMap<QString, QString> piliPlusAppSign(const QMap<QString, QString> &params);

  // RSA-OAEP-SHA256 生成 Cookie 刷新用 correspondPath
  static QString buildCorrespondPath(qint64 timestampMs, QString *errorOut = nullptr);

private:
  void rebuildCookieHeaderLocked();
  bool saveToDisk(const CookieStore &store) const;

  void fetchBiliTicketAsync(QNetworkAccessManager *nam, std::function<void()> next);
  void updateWbiKeysAsync(QNetworkAccessManager *nam, std::function<void()> next);
  void refreshCookiesAsync(QNetworkAccessManager *nam, std::function<void()> next);
  void fetchRefreshCsrfAsync(QNetworkAccessManager *nam, const QString &sessdata,
                             const QString &biliJct, qint64 tsMilli,
                             std::function<void(const QString &)> onDone);

  mutable QMutex m_mutex;
  AuthSnapshot m_state;
  QString m_cookiePath;
  bool m_buvidInFlight = false;
  QVector<std::function<void()>> m_buvidWaiters;
};

} // namespace BiliBackend
