#include "app/LoginModule.h"

#include "app/BiliController.h"
#include "app/NetworkApi.h"
#include "api/AuthStore.h"
#include "app/BackendCore.h"
#include "api/UpstreamClient.h"
#include "api/SmsLoginServer.h"
#include "app/FeedModule.h"

#include <QDateTime>
#include <QDebug>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMap>
#include <QPointer>

static const quint16 SMS_LOGIN_PORT = 8666;
static const qint64 LOGIN_INFO_CACHE_TTL_MS = 60 * 1000;

static qint64 nowMs() { return QDateTime::currentMSecsSinceEpoch(); }

static bool isFresh(qint64 updatedAtMs, qint64 now) {
  return updatedAtMs > 0 && now - updatedAtMs >= 0 && now - updatedAtMs < LOGIN_INFO_CACHE_TTL_MS;
}

BiliLoginModule::BiliLoginModule(BiliController *controller)
    : QObject(controller), m_controller(controller) {
  connect(controller->m_network, &BiliNetwork::requestsCanceled, this, [this]() {
    if (m_generatingQrcode) resetQrcode();
  });
}

void BiliLoginModule::refreshUserInfo() {
  BiliController *controller = m_controller;
  if (!controller || !controller->m_loggedIn || controller->m_userId <= 0) return;
  refreshLoginInfo();
  fetchUserInfo(controller->m_userId);
}

void BiliLoginModule::refreshUserInfoIfStale() {
  BiliController *controller = m_controller;
  if (!controller || !controller->m_loggedIn || controller->m_userId <= 0) return;

  const qint64 now = nowMs();
  if (!controller->m_loginInfoRefreshPending &&
      !isFresh(controller->m_loginInfoUpdatedAtMs, now)) {
    refreshLoginInfo();
  }
  if (!controller->m_userInfoRefreshPending &&
      !isFresh(controller->m_userInfoUpdatedAtMs, now)) {
    fetchUserInfo(controller->m_userId);
  }
}

void BiliLoginModule::resetQrcode() {
  ++m_qrGeneration;
  if (m_generatingQrcode) {
    m_generatingQrcode = false;
    m_controller->setIsLoading(false);
  }
  if (!m_controller->m_qrcodeUrl.isEmpty() || !m_controller->m_qrcodeKey.isEmpty()) {
    m_controller->m_qrcodeUrl.clear();
    m_controller->m_qrcodeKey.clear();
    emit m_controller->qrcodeChanged();
  }
}

void BiliLoginModule::generateQrcode() {
  if (m_controller->m_loggedIn || m_generatingQrcode) return;
  resetQrcode();
  startSmsLogin();
  m_generatingQrcode = true;
  m_controller->setIsLoading(true);
  const auto generation = m_qrGeneration;
  QPointer<BiliLoginModule> self(this);
  m_controller->m_network->get(
      "/qrcode/generate", {},
      [self, generation](const QJsonObject &data) {
        if (!self || self->m_qrGeneration != generation) return;
        self->m_generatingQrcode = false;
        auto *controller = self->m_controller;
        controller->m_qrcodeUrl = data.value("qrcode").toString();
        controller->m_qrcodeKey = data.value("qrcode_key").toString();
        controller->setIsLoading(false);
        emit controller->qrcodeChanged();
      },
      [self, generation](int, const QString &msg) {
        if (!self || self->m_qrGeneration != generation) return;
        self->m_generatingQrcode = false;
        self->m_controller->setIsLoading(false);
        emit self->m_controller->toastMessage(QString("获取二维码失败：%1").arg(msg));
      });
}

void BiliLoginModule::pollQrcode() {
  BiliController *controller = m_controller;
  if (!controller) return;

  if (controller->m_qrcodeKey.isEmpty()) {
    emit controller->toastMessage("请先获取二维码");
    return;
  }

  if (controller->m_loggedIn) {
    return;
  }

  QMap<QString, QString> params;
  params["qrcode_key"] = controller->m_qrcodeKey;

  const auto generation = m_qrGeneration;
  QPointer<BiliController> self(controller);
  controller->m_network->get(
      "/qrcode/poll", params,
      [self, generation](const QJsonObject &data) {
        if (!self || self->m_loginModule->m_qrGeneration != generation || self->m_loggedIn) return;

        const int code = data.value("code").toInt(-1);
        switch (code) {
        case 0: {
          const auto session = data.value("SESSDATA").toString();
          const auto csrf = data.value("bili_jct").toString();
          const auto buvid = data.value("buvid3").toString();
          if (session.isEmpty() || csrf.isEmpty()) {
            self->m_loginModule->resetQrcode();
            emit self->toastMessage("扫码登录信息不完整，请刷新二维码");
            return;
          }
          auto *core = BiliBackend::BiliBackendCore::instance();
          core->auth()->updateAuth(session, buvid, csrf, data.value("refresh_token").toString(),
                                   data.value("DedeUserID").toString(),
                                   data.value("DedeUserID__ckMd5").toString());
          if (buvid.isEmpty()) core->auth()->ensureBuvid3Async(core->upstream()->nam());
          self->m_loginModule->finishLogin();
          break;
        }
        case 86038:
          qDebug() << "[BiliController] QR code expired";
          self->m_loginModule->resetQrcode();
          emit self->qrcodeNeedRefresh();
          emit self->toastMessage("二维码已过期，请刷新");
          break;
        case 86090:
          break;
        case 86101:
          break;
        default:
          qDebug() << "[BiliController] Unknown login code:" << code;
          emit self->toastMessage("登录状态未知");
          break;
        }
      },
      [self, generation](int, const QString &msg) {
        if (!self || self->m_loginModule->m_qrGeneration != generation) return;
        qDebug() << "[BiliController] pollQrcode error:" << msg;
        emit self->toastMessage(QString("轮询失败：%1").arg(msg));
      });
}

void BiliLoginModule::startSmsLogin() {
  auto *server = BiliBackend::BiliBackendCore::instance()->smsServer();
  connect(server, &BiliBackend::BiliSmsLoginServer::loginSucceeded, this,
          &BiliLoginModule::finishLogin, Qt::UniqueConnection);
  if (!server->start(SMS_LOGIN_PORT)) {
    emit m_controller->toastMessage(QStringLiteral("启动内置短信登录服务失败"));
  }
}

void BiliLoginModule::cancelLogin() {
  if (auto *core = BiliBackend::BiliBackendCore::existingInstance()) {
    core->smsServer()->stop();
  }
  resetQrcode();
}

void BiliLoginModule::finishLogin() {
  cancelLogin();
  requestLoginInfo(true);
}

void BiliLoginModule::checkLoginStatus() {
  requestLoginInfo(false);
}

void BiliLoginModule::requestLoginInfo(bool interactive) {
  BiliController *controller = m_controller;
  if (!controller) return;

  // 新登录必须重新校验，旧账号发出的查询可能还在路上。
  if (controller->m_loginInfoRefreshPending && !interactive) return;
  const auto generation = ++m_loginInfoGeneration;
  controller->m_loginInfoRefreshPending = true;

  QPointer<BiliController> self(controller);

  controller->m_network->get(
      "/login/info", {},
      [self, generation, interactive](const QJsonObject &data) {
        if (!self || self->m_loginModule->m_loginInfoGeneration != generation) return;

        qint64 mid = data.value("mid").toVariant().toLongLong();
        self->m_loginInfoRefreshPending = false;
        if (mid <= 0) {
          self->clearLocalLoginState();
          emit self->toastMessage("未登录，请先扫码登录");
          return;
        }

        self->m_loggedIn = true;
        self->m_userName = data.value("name").toString();
        if (self->m_userName.isEmpty()) {
          self->m_userName = data.value("uname").toString();
        }
        self->m_userFace = data.value("face").toString();
        self->m_userId = mid;

        QJsonObject levelInfo = data.value("level_info").toObject();
        self->m_userLevel = levelInfo.value("current_level").toInt(0);
        self->m_userExp = levelInfo.value("current_exp").toInt(0);
        self->m_userExpMin = levelInfo.value("current_min").toInt(0);
        self->m_userExpNext = levelInfo.value("next_exp").toInt(0);

        self->m_userCoins = data.value("money").toDouble(0);

        self->m_userIsVip = data.value("vipStatus").toInt(0) == 1;
        QJsonObject vipLabel = data.value("vip_label").toObject();
        self->m_userVipLabel = vipLabel.value("text").toString();
        self->m_loginInfoUpdatedAtMs = nowMs();

        emit self->loginStateChanged();
        if (interactive) {
          emit self->qrcodeLoginSuccess();
          emit self->toastMessage("登录成功！");
        }
        // 不再登录成功后自动刷新推荐和用户详情，避免启动/登录阶段连发多请求。
        // 需要详情时由页面显式调用 refreshUserInfo()/fetchUserInfo()。
      },
      [self, generation](int code, const QString &msg) {
        if (!self || self->m_loginModule->m_loginInfoGeneration != generation) return;
        self->m_loginInfoRefreshPending = false;

        qDebug() << "[BiliController] checkLoginStatus error, code:" << code
                 << "msg:" << msg;

        if (code == 401 || code == -101 || code == -401) {
          qDebug() << "[BiliController] Session expired (code=" << code << ")";
          self->clearLocalLoginState();
          emit self->toastMessage("登录已过期，请重新登录");
        } else {
          qDebug() << "[BiliController] checkLoginStatus failed (network), keeping local session:"
                   << msg;
          if (self->m_loggedIn) {
            emit self->toastMessage("登录状态验证失败，请稍后重试");
          }
        }
      });
}

void BiliLoginModule::refreshLoginInfo() {
  if (m_controller->m_loggedIn) requestLoginInfo(false);
}

void BiliLoginModule::fetchUserInfo(qint64 mid) {
  BiliController *controller = m_controller;
  if (!controller) return;
  if (mid <= 0)
    return;
  if (controller->m_userInfoRefreshPending) return;
  controller->m_userInfoRefreshPending = true;

  QPointer<BiliController> self(controller);
  QMap<QString, QString> params;
  params["mid"] = QString::number(mid);

  controller->m_network->get(
      "/user/info", params,
      [self, mid](const QJsonObject &data) {
        if (!self) {
          return;
        }
        self->m_userInfoRefreshPending = false;
        if (!self->m_loggedIn || self->m_userId != mid)
          return;

        QJsonObject dataObj = data.value("data").toObject();
        if (dataObj.isEmpty()) {
          dataObj = data;
        }

        qDebug() << "[BiliController] fetchUserInfo response:"
                 << QJsonDocument(dataObj).toJson();

        auto toIntSafe = [](const QJsonValue &v) -> int {
          if (v.isDouble()) return v.toInt();
          if (v.isString()) return v.toString().toInt();
          return 0;
        };

        int fans = toIntSafe(dataObj.value("fans"));
        if (fans <= 0) fans = toIntSafe(dataObj.value("follower"));
        if (fans <= 0) {
          QJsonObject statObj = dataObj.value("stat").toObject();
          fans = toIntSafe(statObj.value("follower"));
        }

        int following = toIntSafe(dataObj.value("following"));
        if (following <= 0) {
          QJsonObject statObj = dataObj.value("stat").toObject();
          following = toIntSafe(statObj.value("following"));
        }

        self->m_userFans = fans;
        self->m_userFollowing = following;
        self->m_userSign = dataObj.value("sign").toString();
        self->m_userInfoUpdatedAtMs = nowMs();

        emit self->loginStateChanged();
        qDebug() << "[BiliController] User info updated:"
                 << "fans=" << self->m_userFans
                 << "following=" << self->m_userFollowing;
      },
      [self](int code, const QString &msg) {
        if (!self)
          return;
        self->m_userInfoRefreshPending = false;
        if (code == -101 || code == -401 || code == 401) {
          self->clearLocalLoginState();
          emit self->toastMessage("登录已过期，请重新登录");
          return;
        }
        qDebug() << "[BiliController] fetchUserInfo failed:" << msg;
      });
}

void BiliLoginModule::logout() {
  BiliController *controller = m_controller;
  if (!controller) return;

  cancelLogin();

  if (controller->m_network) {
    controller->m_network->cancelAllRequests();
  }

  QPointer<BiliController> self(controller);
  auto doLocalLogout = [self]() {
    if (!self) return;
    self->clearLocalLoginState();
    emit self->toastMessage("已退出登录");
  };

  if (controller->m_network) {
    controller->m_network->get(
        "/logout", {},
        [doLocalLogout](const QJsonObject &) { doLocalLogout(); },
        [doLocalLogout](int, const QString &) { doLocalLogout(); });
  } else {
    doLocalLogout();
  }
}
