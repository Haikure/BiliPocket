#pragma once

#include "api/ApiTypes.h"
#include <QObject>
#include <QStringList>

namespace BiliBackend {
class BiliAuthStore;
class BiliUpstreamClient;
struct UpstreamResponse;

// 协议服务共享的参数校验和 B 站响应解析，不依赖应用控制器或媒体队列。
class ApiService : public QObject {
public:
  using Callback = ApiCallback;
  using Params = ApiParams;
  ApiService(BiliAuthStore *auth, BiliUpstreamClient *upstream, QObject *parent = nullptr)
      : QObject(parent), m_auth(auth), m_upstream(upstream) {}

protected:
  static bool getIntParam(const Params &q, const QString &key, int minVal, int defVal, bool hasMin,
                          int *out, QString *errOut);
  static bool getInt64Param(const Params &q, const QString &key, qint64 minVal, qint64 defVal,
                           bool hasMin, qint64 *out, QString *errOut);
  static bool requireInt64Param(const Params &q, const QString &key, qint64 *out, QString *errOut);
  static qint64 getInt64Optional(const Params &q, const QStringList &keys, bool *validOut = nullptr,
                                 QString *errOut = nullptr);
  static bool requireAidOrBvid(const Params &q, qint64 *aidOut, QString *bvidOut, QString *errOut);
  static void replyUpstreamJson(const UpstreamResponse &resp, Callback cb);
  static void replyUpstreamListWrapped(const struct UpstreamResponse &resp, Callback cb);


  BiliAuthStore *m_auth = nullptr;
  BiliUpstreamClient *m_upstream = nullptr;
};
}
