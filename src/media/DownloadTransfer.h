#pragma once

#include <QObject>
#include <QSet>
#include <QString>
#include <functional>
#include <memory>

class QNetworkAccessManager;
class QNetworkReply;

namespace BiliBackend {

// 只负责媒体字节传输、Range 校验和断点检查点，不解析 B 站协议或管理队列。
class BiliDownloadTransfer : public QObject {
public:
  BiliDownloadTransfer(QNetworkAccessManager *network, QSet<QNetworkReply *> &activeReplies,
                       std::function<bool()> canceled, QObject *parent = nullptr);
  ~BiliDownloadTransfer() override;
  bool downloadOnce(const QString &url, const QString &path, const QString &identity,
                    const std::function<void(qint64, qint64)> &onProgress,
                    bool *isIdleError, QString *error);

private:
  class Impl;
  std::unique_ptr<Impl> m_impl;
};
}
