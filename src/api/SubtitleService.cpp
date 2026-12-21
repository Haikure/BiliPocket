#include "api/SubtitleService.h"
#include "core/FileUtils.h"
#include "api/UpstreamClient.h"

#include <QDir>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QPointer>
#include <QRegularExpression>
#include <QVector>
#include <QtMath>

namespace BiliBackend {

namespace {

bool parseIntOpt(const QString &val, int minVal, int defVal, bool hasMin, int *out,
                 QString *errOut) {
  if (val.isEmpty()) {
    *out = defVal;
    return true;
  }
  bool ok = false;
  const int n = val.toInt(&ok);
  if (!ok) {
    if (errOut) *errOut = QStringLiteral("参数必须为整数，收到: ") + val;
    return false;
  }
  if (hasMin && n < minVal) {
    if (errOut) {
      *errOut = QStringLiteral("参数不得小于 %1，收到: %2").arg(minVal).arg(n);
    }
    return false;
  }
  *out = n;
  return true;
}

bool parseDoubleOpt(const QString &val, double defVal, double *out, QString *errOut) {
  if (val.isEmpty()) {
    *out = defVal;
    return true;
  }
  bool ok = false;
  const double d = val.toDouble(&ok);
  if (!ok) {
    if (errOut) *errOut = QStringLiteral("参数必须为数字，收到: ") + val;
    return false;
  }
  *out = d;
  return true;
}

QString formatAssTime(double sec) {
  if (sec < 0.0) sec = 0.0;
  const int whole = static_cast<int>(sec);
  const int h = whole / 3600;
  const int m = (whole % 3600) / 60;
  const int s = whole % 60;
  int cs = static_cast<int>((sec - static_cast<double>(whole)) * 100.0);
  if (cs < 0) cs = 0;
  if (cs > 99) cs = 99;
  return QStringLiteral("%1:%2:%3.%4")
      .arg(h)
      .arg(m, 2, 10, QLatin1Char('0'))
      .arg(s, 2, 10, QLatin1Char('0'))
      .arg(cs, 2, 10, QLatin1Char('0'));
}

QString unescapeHtml(QString text) {
  if (!text.contains(QLatin1Char('&'))) {
    return text;
  }
  static const QRegularExpression numRe(QStringLiteral(R"(&#(?:x([0-9a-fA-F]+)|(\d+));)"));
  QString out;
  out.reserve(text.size());
  int lastPos = 0;
  auto it = numRe.globalMatch(text);
  while (it.hasNext()) {
    const auto m = it.next();
    out.append(text.midRef(lastPos, m.capturedStart() - lastPos));
    bool ok = false;
    uint cp = 0;
    if (!m.captured(1).isEmpty()) {
      cp = m.captured(1).toUInt(&ok, 16);
    } else {
      cp = m.captured(2).toUInt(&ok, 10);
    }
    if (ok && cp > 0 && cp <= 0x10FFFF) {
      out.append(QString::fromUcs4(&cp, 1));
    } else {
      out.append(m.captured(0));
    }
    lastPos = m.capturedEnd();
  }
  out.append(text.midRef(lastPos));

  out.replace(QStringLiteral("&quot;"), QStringLiteral("\""));
  out.replace(QStringLiteral("&apos;"), QStringLiteral("'"));
  out.replace(QStringLiteral("&lt;"), QStringLiteral("<"));
  out.replace(QStringLiteral("&gt;"), QStringLiteral(">"));
  out.replace(QStringLiteral("&nbsp;"), QStringLiteral(" "));
  out.replace(QStringLiteral("&amp;"), QStringLiteral("&"));
  return out;
}

double subtitleDisplayWidth(uint cp) {
  if (cp == '\t') return 2.0;
  if (cp <= 0x7F) {
    if (cp == ' ') return 0.5;
    if (QChar::isSpace(cp)) return 0.0;
    return 0.5;
  }
  return 1.0;
}

QStringList wrapSubtitleLine(const QString &line, double maxWidth) {
  if (line.isEmpty()) {
    return {QString()};
  }
  if (maxWidth <= 0.0) {
    maxWidth = 24.0;
  }
  const QVector<uint> cps = line.toUcs4();
  QStringList lines;
  QString current;
  double currentWidth = 0.0;

  for (uint cp : cps) {
    const double w = subtitleDisplayWidth(cp);
    if (!current.isEmpty() && currentWidth + w > maxWidth) {
      lines.append(current);
      current.clear();
      currentWidth = 0.0;
      if (QChar::isSpace(cp)) {
        continue;
      }
    }
    current.append(QString::fromUcs4(&cp, 1));
    currentWidth += w;
  }
  if (!current.isEmpty()) {
    lines.append(current);
  }
  if (lines.isEmpty()) {
    lines.append(QString());
  }
  return lines;
}

QString wrapSubtitleText(QString text, double maxWidth) {
  text.replace(QStringLiteral("\r\n"), QStringLiteral("\n"));
  text.replace(QLatin1Char('\r'), QLatin1Char('\n'));
  const QStringList rawLines = text.split(QLatin1Char('\n'));
  QStringList wrapped;
  wrapped.reserve(rawLines.size());
  for (const QString &rawLine : rawLines) {
    wrapped.append(wrapSubtitleLine(rawLine, maxWidth));
  }
  return wrapped.join(QLatin1Char('\n'));
}

QString sanitizeAssText(QString text) {
  text.replace(QStringLiteral("\r\n"), QStringLiteral("\\N"));
  text.replace(QLatin1Char('\n'), QStringLiteral("\\N"));
  text.replace(QLatin1Char('\r'), QStringLiteral("\\N"));
  text.replace(QLatin1Char('{'), QStringLiteral("（"));
  text.replace(QLatin1Char('}'), QStringLiteral("）"));
  return text;
}

int safeMarginV(const SubtitleStyleOptions &s) {
  int lineHeight = s.fontSize + static_cast<int>(s.spacing + 0.999);
  if (lineHeight < s.fontSize) {
    lineHeight = s.fontSize;
  }
  int minMargin = lineHeight / 3;
  if (minMargin < 4) minMargin = 4;
  if (s.outlineEnabled) minMargin += s.outlineWidth;
  if (s.backgroundEnabled) minMargin += 2;
  return qMax(s.marginV, minMargin);
}

QString assColorWithOpacity(const QString &bgrHex, double opacity) {
  opacity = qBound(0.0, opacity, 1.0);
  const int alpha = 255 - static_cast<int>(opacity * 255.0 + 0.5);
  return QStringLiteral("&H%1%2")
      .arg(alpha, 2, 16, QLatin1Char('0'))
      .toUpper()
      .arg(bgrHex);
}

void assColors(const QString &preset, QString *primary, QString *outline, QString *back) {
  const QString norm = BiliSubtitleService::normalizeColorPreset(preset);
  if (norm == QLatin1String("yellow")) {
    *primary = QStringLiteral("&H004AD5FF");
    *outline = QStringLiteral("&H00404040");
    *back = QStringLiteral("&H88404040");
  } else if (norm == QLatin1String("cyan")) {
    *primary = QStringLiteral("&H00FCD37D");
    *outline = QStringLiteral("&H00404040");
    *back = QStringLiteral("&H88404040");
  } else if (norm == QLatin1String("black")) {
    *primary = QStringLiteral("&H00000000");
    *outline = QStringLiteral("&H00FFFFFF");
    *back = QStringLiteral("&H88FFFFFF");
  } else {
    *primary = QStringLiteral("&H00FFFFFF");
    *outline = QStringLiteral("&H00404040");
    *back = QStringLiteral("&H88404040");
  }
}

} // namespace

bool SubtitleStyleOptions::fromQueryMap(const QMap<QString, QString> &query,
                                        SubtitleStyleOptions *out, QString *errorOut) {
  SubtitleStyleOptions s;
  if (!parseIntOpt(query.value(QStringLiteral("font_size")), 6, 10, true, &s.fontSize, errorOut)) {
    return false;
  }
  if (!parseIntOpt(query.value(QStringLiteral("margin_v")), 0, 2, false, &s.marginV, errorOut)) {
    return false;
  }
  if (!parseDoubleOpt(query.value(QStringLiteral("spacing")), 2.0, &s.spacing, errorOut)) {
    return false;
  }
  if (!parseIntOpt(query.value(QStringLiteral("weight")), 100, 700, true, &s.weight, errorOut)) {
    return false;
  }
  if (s.weight > 900) s.weight = 900;
  s.colorPreset = BiliSubtitleService::normalizeColorPreset(query.value(QStringLiteral("color_preset")));

  int outlineFlag = 0;
  if (!parseIntOpt(query.value(QStringLiteral("outline_enabled")), 0, 0, true, &outlineFlag,
                   errorOut)) {
    return false;
  }
  s.outlineEnabled = (outlineFlag != 0);

  if (!parseIntOpt(query.value(QStringLiteral("outline_width")), 1, 1, true, &s.outlineWidth,
                   errorOut)) {
    return false;
  }
  if (s.outlineWidth > 6) s.outlineWidth = 6;

  int bgFlag = 0;
  if (!parseIntOpt(query.value(QStringLiteral("background_enabled")), 0, 0, true, &bgFlag,
                   errorOut)) {
    return false;
  }
  s.backgroundEnabled = (bgFlag != 0);

  if (!parseDoubleOpt(query.value(QStringLiteral("background_opacity")), 0.5,
                      &s.backgroundOpacity, errorOut)) {
    return false;
  }
  s.backgroundOpacity = qBound(0.0, s.backgroundOpacity, 1.0);

  if (out) *out = s;
  return true;
}

BiliSubtitleService::BiliSubtitleService(BiliUpstreamClient *client, QObject *parent)
    : QObject(parent), m_client(client) {}

QString BiliSubtitleService::normalizeSubtitleUrl(const QString &url) {
  if (url.startsWith(QLatin1String("//"))) {
    return QStringLiteral("https:") + url;
  }
  return url;
}

QString BiliSubtitleService::normalizeColorPreset(const QString &preset) {
  if (preset == QLatin1String("white") || preset == QLatin1String("yellow") ||
      preset == QLatin1String("cyan") || preset == QLatin1String("black")) {
    return preset;
  }
  return QStringLiteral("white");
}

QString BiliSubtitleService::findSubtitleUrl(const QJsonArray &subtitles, qint64 sid) {
  for (const QJsonValue &val : subtitles) {
    if (!val.isObject()) continue;
    const QJsonObject obj = val.toObject();
    bool matches = false;
    for (const char *key : {"id", "subtitle_id", "id_str"}) {
      const QJsonValue v = obj.value(QLatin1String(key));
      if (v.isDouble() && static_cast<qint64>(v.toDouble()) == sid) {
        matches = true;
        break;
      }
      if (v.isString()) {
        bool ok = false;
        const qint64 parsed = v.toString().toLongLong(&ok);
        if (ok && parsed == sid) {
          matches = true;
          break;
        }
      }
    }
    if (matches) {
      QString url = obj.value(QStringLiteral("subtitle_url")).toString();
      if (url.isEmpty()) url = obj.value(QStringLiteral("url")).toString();
      return normalizeSubtitleUrl(url);
    }
  }
  return QString();
}

QString BiliSubtitleService::buildAssFromBody(const QJsonArray &body,
                                              const SubtitleStyleOptions &style) {
  constexpr int kPlayResX = 320;
  constexpr int kPlayResY = 170;
  constexpr int kSideMargin = 8;
  constexpr double kMaxSubtitleWidth = 24.0;

  const int effectiveMarginV = safeMarginV(style);
  QString primaryColor, outlineColor, backColor;
  assColors(style.colorPreset, &primaryColor, &outlineColor, &backColor);

  int borderStyle = 1;
  int outline = style.outlineEnabled ? style.outlineWidth : 0;
  if (style.backgroundEnabled) {
    borderStyle = 3;
    outlineColor = assColorWithOpacity(QStringLiteral("404040"), style.backgroundOpacity);
    backColor = outlineColor;
    outline = 2;
  }

  QString sb;
  sb.reserve(body.size() * 96 + 512);
  sb += QStringLiteral(
      "[Script Info]\n"
      "ScriptType: v4.00+\n"
      "PlayResX: %1\n"
      "PlayResY: %2\n"
      "WrapStyle: 2\n"
      "ScaledBorderAndShadow: no\n\n"
      "[V4+ Styles]\n"
      "Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, "
      "BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, "
      "BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding\n"
      "Style: Default,Arial,%3,%4,%5,%6,%7,0,0,0,0,100,100,%8,0,%9,%10,0,2,%11,%12,%13,1\n\n"
      "[Events]\n"
      "Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\n")
            .arg(kPlayResX)
            .arg(kPlayResY)
            .arg(style.fontSize)
            .arg(primaryColor, primaryColor, outlineColor, backColor)
            .arg(QString::number(style.spacing, 'f', 1))
            .arg(borderStyle)
            .arg(outline)
            .arg(kSideMargin)
            .arg(kSideMargin)
            .arg(effectiveMarginV);

  for (const QJsonValue &val : body) {
    if (!val.isObject()) continue;
    const QJsonObject obj = val.toObject();
    const double from = obj.value(QStringLiteral("from")).toDouble(0.0);
    double to = obj.value(QStringLiteral("to")).toDouble(0.0);
    if (to <= from) to = from + 2.0;
    const QString content = obj.value(QStringLiteral("content")).toString();
    const QString wrapped = wrapSubtitleText(unescapeHtml(content), kMaxSubtitleWidth);
    const QString text = sanitizeAssText(wrapped);
    sb += QStringLiteral("Dialogue: 0,%1,%2,Default,,0,0,0,,{\\b%3}%4\n")
              .arg(formatAssTime(from), formatAssTime(to))
              .arg(style.weight)
              .arg(text);
  }
  return sb;
}

void BiliSubtitleService::fetchSubtitleList(
    qint64 aid, qint64 cid, const QString &bvid,
    std::function<void(bool ok, const QJsonArray &subtitles, const QString &error)> cb) {
  if (!m_client) {
    if (cb) cb(false, QJsonArray(), QStringLiteral("上游客户端未初始化"));
    return;
  }
  QMap<QString, QString> params;
  params.insert(QStringLiteral("aid"), QString::number(aid));
  params.insert(QStringLiteral("cid"), QString::number(cid));
  if (!bvid.isEmpty()) {
    params.insert(QStringLiteral("bvid"), bvid);
  }
  m_client->wbiRequest(
      QStringLiteral("https://api.bilibili.com/x/player/wbi/v2"), params, "GET",
      [cb = std::move(cb)](const UpstreamResponse &resp) {
        if (!resp.networkOk) {
          if (cb) cb(false, QJsonArray(), resp.errorMessage);
          return;
        }
        QJsonObject root;
        if (!BiliUpstreamClient::parseBiliJson(resp.body, &root)) {
          if (cb) cb(false, QJsonArray(), QStringLiteral("字幕列表解析失败"));
          return;
        }
        const int code = root.value(QStringLiteral("code")).toInt(-1);
        if (code != 0) {
          QString msg = root.value(QStringLiteral("message")).toString();
          if (msg.isEmpty()) msg = QStringLiteral("获取字幕列表失败");
          if (cb) cb(false, QJsonArray(), msg);
          return;
        }
        const QJsonArray subs = root.value(QStringLiteral("data"))
                                    .toObject()
                                    .value(QStringLiteral("subtitle"))
                                    .toObject()
                                    .value(QStringLiteral("subtitles"))
                                    .toArray();
        if (cb) cb(true, subs, QString());
      });
}

void BiliSubtitleService::fetchBodyAndBuildAss(
    const QString &subtitleUrl, const SubtitleStyleOptions &style,
    std::function<void(bool ok, int httpStatus, const QString &assContent,
                       const QString &error)> cb) {
  if (!m_client) {
    if (cb) cb(false, 500, QString(), QStringLiteral("上游客户端未初始化"));
    return;
  }
  m_client->rawGet(
      subtitleUrl, {},
      [style, cb = std::move(cb)](const UpstreamResponse &resp) {
        if (!resp.networkOk) {
          if (cb) {
            cb(false, 500, QString(), QStringLiteral("字幕下载失败: ") + resp.errorMessage);
          }
          return;
        }
        QJsonObject subRoot;
        if (!BiliUpstreamClient::parseBiliJson(resp.body, &subRoot)) {
          if (cb) cb(false, 500, QString(), QStringLiteral("字幕内容解析失败"));
          return;
        }
        const QJsonArray body = subRoot.value(QStringLiteral("body")).toArray();
        if (body.isEmpty()) {
          if (cb) cb(false, 404, QString(), QStringLiteral("该字幕内容为空"));
          return;
        }
        const QString ass = buildAssFromBody(body, style);
        if (cb) cb(true, 200, ass, QString());
      });
}

void BiliSubtitleService::fetchAssContent(
    qint64 aid, qint64 cid, qint64 sid, const QString &bvid, const QString &subtitleUrlHint,
    const SubtitleStyleOptions &style,
    std::function<void(bool ok, int httpStatus, const QString &assContent,
                       const QString &error)> cb) {
  const QString hint = normalizeSubtitleUrl(subtitleUrlHint);
  if (!hint.isEmpty()) {
    fetchBodyAndBuildAss(hint, style, std::move(cb));
    return;
  }
  QPointer<BiliSubtitleService> self(this);
  fetchSubtitleList(aid, cid, bvid,
                    [self, sid, style, cb = std::move(cb)](bool ok, const QJsonArray &subs,
                                                           const QString &err) mutable {
                      if (!self) return;
                      if (!ok) {
                        if (cb) cb(false, 500, QString(), err);
                        return;
                      }
                      const QString url = findSubtitleUrl(subs, sid);
                      if (url.isEmpty()) {
                        if (cb) cb(false, 404, QString(), QStringLiteral("未找到指定字幕"));
                        return;
                      }
                      self->fetchBodyAndBuildAss(url, style, std::move(cb));
                    });
}

void BiliSubtitleService::fetchAssToFile(
    qint64 aid, qint64 cid, qint64 sid, const QString &bvid, const QString &subtitleUrlHint,
    const SubtitleStyleOptions &style, const QString &destPath,
    std::function<void(bool ok, int httpStatus, const QString &filePath,
                       const QString &error)> cb) {
  const QString targetPath =
      destPath.isEmpty()
          ? QDir::temp().filePath(
                QStringLiteral("bili_cc_%1_%2_%3.ass").arg(aid).arg(cid).arg(sid))
          : destPath;
  fetchAssContent(
      aid, cid, sid, bvid, subtitleUrlHint, style,
      [targetPath, cb = std::move(cb)](bool ok, int httpStatus, const QString &ass,
                                       const QString &err) {
        if (!ok) {
          if (cb) cb(false, httpStatus, QString(), err);
          return;
        }
        QString writeErr;
        if (!atomicWriteFile(targetPath, ass.toUtf8(), &writeErr)) {
          if (cb) cb(false, 500, QString(), QStringLiteral("字幕文件写入失败: ") + writeErr);
          return;
        }
        if (cb) cb(true, 200, targetPath, QString());
      });
}

} // namespace BiliBackend
