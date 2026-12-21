#include "api/ApiService.h"
#include "api/UpstreamClient.h"

#include <QJsonArray>
#include <utility>

namespace BiliBackend {

bool ApiService::getIntParam(const Params &q, const QString &key, int minVal, int defVal,
                                    bool hasMin, int *out, QString *errOut) {
  const QString raw = q.value(key);
  if (raw.isEmpty()) {
    *out = defVal;
    return true;
  }
  bool ok = false;
  const int v = raw.toInt(&ok);
  if (!ok) {
    if (errOut) *errOut = QStringLiteral("参数必须为整数，收到: ") + raw;
    return false;
  }
  if (hasMin && v < minVal) {
    if (errOut) *errOut = QStringLiteral("参数不得小于 %1，收到: %2").arg(minVal).arg(v);
    return false;
  }
  *out = v;
  return true;
}

bool ApiService::getInt64Param(const Params &q, const QString &key, qint64 minVal,
                                      qint64 defVal, bool hasMin, qint64 *out, QString *errOut) {
  const QString raw = q.value(key).trimmed();
  if (raw.isEmpty()) {
    *out = defVal;
    return true;
  }
  bool ok = false;
  const qint64 v = raw.toLongLong(&ok);
  if (!ok) {
    if (errOut) *errOut = QStringLiteral("参数必须为整数，收到: ") + raw;
    return false;
  }
  if (hasMin && v < minVal) {
    if (errOut) *errOut = QStringLiteral("参数不得小于 %1，收到: %2").arg(minVal).arg(v);
    return false;
  }
  *out = v;
  return true;
}

bool ApiService::requireInt64Param(const Params &q, const QString &key, qint64 *out,
                                          QString *errOut) {
  if (!getInt64Param(q, key, 1, 0, true, out, errOut)) return false;
  if (*out == 0) {
    if (errOut) *errOut = key + QStringLiteral(" 为必填参数");
    return false;
  }
  return true;
}

qint64 ApiService::getInt64Optional(const Params &q, const QStringList &keys,
                                           bool *validOut, QString *errOut) {
  if (validOut) *validOut = true;
  for (const QString &key : keys) {
    const QString raw = q.value(key).trimmed();
    if (raw.isEmpty()) continue;
    bool ok = false;
    const qint64 v = raw.toLongLong(&ok);
    if (!ok) {
      if (validOut) *validOut = false;
      if (errOut) *errOut = QStringLiteral("参数必须为整数，收到: ") + raw;
      return 0;
    }
    return v;
  }
  return 0;
}

bool ApiService::requireAidOrBvid(const Params &q, qint64 *aidOut, QString *bvidOut,
                                         QString *errOut) {
  if (!getInt64Param(q, QStringLiteral("aid"), 1, 0, true, aidOut, errOut)) return false;
  *bvidOut = q.value(QStringLiteral("bvid"));
  if (*aidOut == 0 && bvidOut->isEmpty()) {
    if (errOut) *errOut = QStringLiteral("aid 或 bvid 至少提供一个");
    return false;
  }
  return true;
}

void ApiService::replyUpstreamJson(const UpstreamResponse &resp, Callback cb) {
  if (!cb) return;
  if (!resp.networkOk) {
    cb(false, resp.networkError != 0 ? resp.networkError : -1,
       resp.errorMessage.isEmpty() ? QStringLiteral("网络请求失败") : resp.errorMessage,
       QJsonObject());
    return;
  }
  QJsonObject root;
  QString err;
  if (!BiliUpstreamClient::parseBiliJson(resp.body, &root, &err)) {
    cb(false, -1, err, QJsonObject());
    return;
  }
  const int code = root.value(QStringLiteral("code")).toInt(0);
  QString msg = root.value(QStringLiteral("message")).toString();
  if (msg.isEmpty()) msg = root.value(QStringLiteral("msg")).toString();
  QJsonObject dataObj;
  const QJsonValue dv = root.value(QStringLiteral("data"));
  if (dv.isObject()) {
    dataObj = dv.toObject();
  } else if (dv.isArray()) {
    dataObj.insert(QStringLiteral("list"), dv.toArray());
  }
  cb(code == 0, code, msg, dataObj);
}

void ApiService::replyUpstreamListWrapped(const UpstreamResponse &resp, Callback cb) {
  // replyUpstreamJson 已经自动将数组型 data 包为 {"list": [...]}
  replyUpstreamJson(resp, std::move(cb));
}


} // namespace BiliBackend
