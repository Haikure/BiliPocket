#pragma once

#include <QJsonArray>
#include <QMap>
#include <QObject>
#include <QString>
#include <functional>

namespace BiliBackend {

class BiliUpstreamClient;

struct SubtitleStyleOptions {
  int fontSize = 10;
  int marginV = 2;
  double spacing = 2.0;
  int weight = 700;
  QString colorPreset = QStringLiteral("white");
  bool outlineEnabled = false;
  int outlineWidth = 1;
  bool backgroundEnabled = false;
  double backgroundOpacity = 0.5;

  static bool fromQueryMap(const QMap<QString, QString> &query, SubtitleStyleOptions *out,
                           QString *errorOut = nullptr);
};

class BiliSubtitleService : public QObject {
  Q_OBJECT

public:
  explicit BiliSubtitleService(BiliUpstreamClient *client, QObject *parent = nullptr);

  static QString normalizeSubtitleUrl(const QString &url);
  static QString normalizeColorPreset(const QString &preset);
  static QString findSubtitleUrl(const QJsonArray &subtitles, qint64 sid);
  static QString buildAssFromBody(const QJsonArray &body, const SubtitleStyleOptions &style);

  // 拉取视频字幕轨道列表
  void fetchSubtitleList(qint64 aid, qint64 cid, const QString &bvid,
                         std::function<void(bool ok, const QJsonArray &subtitles,
                                            const QString &error)> cb);

  // 下载字幕 JSON 并转换为 ASS 文本
  void fetchAssContent(qint64 aid, qint64 cid, qint64 sid, const QString &bvid,
                       const QString &subtitleUrlHint, const SubtitleStyleOptions &style,
                       std::function<void(bool ok, int httpStatus, const QString &assContent,
                                          const QString &error)> cb);

  // 直接生成并写入指定路径（若 destPath 为空则写入 /tmp/bili_cc_<aid>_<cid>_<sid>.ass）
  void fetchAssToFile(qint64 aid, qint64 cid, qint64 sid, const QString &bvid,
                      const QString &subtitleUrlHint, const SubtitleStyleOptions &style,
                      const QString &destPath,
                      std::function<void(bool ok, int httpStatus, const QString &filePath,
                                         const QString &error)> cb);

private:
  void fetchBodyAndBuildAss(const QString &subtitleUrl, const SubtitleStyleOptions &style,
                            std::function<void(bool ok, int httpStatus, const QString &assContent,
                                               const QString &error)> cb);

  BiliUpstreamClient *m_client = nullptr;
};

} // namespace BiliBackend
