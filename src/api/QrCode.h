#pragma once

#include <QImage>
#include <QString>

namespace BiliBackend {

// 将文本编码为二维码 QImage（默认 240px 上限按整数倍缩放，含紧凑静音区，纠错等级 Medium）
QImage encodeQrCodeImage(const QString &text, int sizePx = 240);

// 生成与原 Go 服务完全一致的 data:image/png;base64,... 字符串
QString encodeQrCodeDataUri(const QString &text, int sizePx = 240);

} // namespace BiliBackend
