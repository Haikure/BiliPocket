#pragma once

#include <QObject>
#include <QtGlobal>

class BiliController;

class BiliLoginModule : public QObject {
  Q_OBJECT
  Q_PROPERTY(QString smsLoginUrl READ smsLoginUrl NOTIFY smsLoginChanged)
  Q_PROPERTY(bool smsLoginRunning READ smsLoginRunning NOTIFY smsLoginChanged)
  Q_PROPERTY(bool generatingQrcode READ generatingQrcode NOTIFY qrcodeGeneratingChanged)
public:
  explicit BiliLoginModule(BiliController *controller);

  QString smsLoginUrl() const { return m_smsLoginUrl; }
  bool smsLoginRunning() const { return m_smsLoginRunning; }
  bool generatingQrcode() const { return m_generatingQrcode; }

  Q_INVOKABLE void generateQrcode();
  Q_INVOKABLE void pollQrcode();
  Q_INVOKABLE void cancelLogin();
  Q_INVOKABLE void checkLoginStatus();
  Q_INVOKABLE void refreshUserInfo();
  Q_INVOKABLE void refreshUserInfoIfStale();
  Q_INVOKABLE void refreshSmsLoginUrl();
  void refreshLoginInfo();
  void fetchUserInfo(qint64 mid);
  Q_INVOKABLE void logout();

signals:
  void smsLoginChanged();
  void qrcodeGeneratingChanged();

private:
  void startSmsLogin();
  void setSmsLoginState(bool running, const QString &url);
  void setGeneratingQrcode(bool generating);
  void resetQrcode();
  void finishLogin();
  void requestLoginInfo(bool interactive);

  BiliController *m_controller;
  quint64 m_qrGeneration = 0;
  quint64 m_loginInfoGeneration = 0;
  bool m_generatingQrcode = false;
  bool m_smsLoginRunning = false;
  QString m_smsLoginUrl;
};
