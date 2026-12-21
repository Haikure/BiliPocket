#pragma once

#include <QObject>
#include <QtGlobal>

class BiliController;

class BiliLoginModule : public QObject {
  Q_OBJECT
public:
  explicit BiliLoginModule(BiliController *controller);

  Q_INVOKABLE void generateQrcode();
  Q_INVOKABLE void pollQrcode();
  Q_INVOKABLE void cancelLogin();
  Q_INVOKABLE void checkLoginStatus();
  Q_INVOKABLE void refreshUserInfo();
  Q_INVOKABLE void refreshUserInfoIfStale();
  void refreshLoginInfo();
  void fetchUserInfo(qint64 mid);
  Q_INVOKABLE void logout();

private:
  void startSmsLogin();
  void resetQrcode();
  void finishLogin();
  void requestLoginInfo(bool interactive);

  BiliController *m_controller;
  quint64 m_qrGeneration = 0;
  quint64 m_loginInfoGeneration = 0;
  bool m_generatingQrcode = false;
};
