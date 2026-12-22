pragma Singleton
import QtQuick 2.12

Item {
    // ── YDP02X neutral / azure palette ──
    // The blue is deliberately quiet so covers and playback controls remain the
    // visual focus on a small screen.
    readonly property color primary: "#3676B3"
    readonly property color primaryLight: "#8BB0D6"
    readonly property color primaryDark: "#2B5E91"
    readonly property color primaryGlow: "#263676B3"
    readonly property color accent: "#6F9EC8"
    readonly property color accentDark: "#4E7FAE"
    readonly property color accentTint: "#25303C"
    readonly property color accentLine: "#335C84"
    readonly property color bright: "#EBECF2"
    readonly property color biliPink: "#B67A8D"
    readonly property color biliPinkTint: "#261C22"
    readonly property color biliPinkLine: "#46303B"

    // ── 背景色 ──
    readonly property color bgPrimary: "#0D0E14"
    readonly property color bgSecondary: "#1A1B21"
    readonly property color bgTertiary: "#24262D"
    readonly property color bgCard: "#1A1B21"
    readonly property color bgCardHover: "#252832"
    readonly property color bgInput: "#23252C"
    readonly property color bgOverlay: "#C20D0E14"

    // ── 文字颜色 ──
    readonly property color textPrimary: "#D2D4DC"
    readonly property color textSecondary: "#A5A7B0"
    readonly property color textTertiary: "#777A84"
    readonly property color textOnPrimary: "#FFFFFF"
    readonly property color textLink: "#8BB0D6"

    // ── 边框/分割线 ──
    readonly property color border: "#2C2D34"
    readonly property color borderLight: "#3A3C46"
    readonly property color divider: "#24262D"

    // ── 状态色 ──
    readonly property color error: "#FF5252"
    readonly property color success: "#66BB6A"
    readonly property color warning: "#FFA726"

    // ── 详情页配色 ──
    readonly property color detailAccent: "#6F9EC8"
    readonly property color detailAccentLight: "#A8C5E1"
    readonly property color detailAccentDark: "#4E7FAE"
    readonly property color detailBg: bgPrimary
    readonly property color detailSurface: bgSecondary
    readonly property color detailTextBright: "#E2E6EE"
    readonly property color detailTextSecondary: "#A1A9B8"
    // 与 RichText.js 的 DEFAULT_LINK_COLOR 保持一致
    readonly property string richTextLinkColor: "#8BB0D6"

    // ── 字体尺寸（320x170 优化）──
    readonly property int fontTiny: 7
    readonly property int fontSmall: 8
    readonly property int fontBody: 9
    readonly property int fontNormal: 10
    readonly property int fontMedium: 11
    readonly property int fontLarge: 13
    readonly property int fontTitle: 14
    readonly property int fontHuge: 18

    // ── 间距 ──
    readonly property int spacingTiny: 2
    readonly property int spacingSmall: 4
    readonly property int spacingNormal: 6
    readonly property int spacingMedium: 8
    readonly property int spacingLarge: 12
    readonly property int spacingXL: 16

    // ── 圆角体系 ──
    readonly property int radiusTiny: 2
    readonly property int radiusSmall: 4
    readonly property int radiusMedium: 6
    readonly property int radiusLarge: 10
    readonly property int radiusXL: 14
    readonly property int radiusRound: 999

    // ── 列表/卡片布局 ──
    readonly property int cardWidth: 105
    readonly property int listCacheBuffer: 640
    readonly property int listDisplayMargin: 160

    // ── 触摸最小点击区域 ──
    readonly property int touchMinSize: 28
    readonly property int buttonHeight: 24
    readonly property int buttonHeightLarge: 30

    // ── 标题栏 ──
    readonly property int titleBarHeight: 28

    // ── 动画时长 ──
    readonly property int animFast: 120
    readonly property int animNormal: 200
    readonly property int animSlow: 350
    readonly property int animPage: 300

    // ── 字体族 ──
    readonly property string fontFamily: typeof qmlGlobal !== "undefined" && qmlGlobal.fontFamily
                                         ? qmlGlobal.fontFamily
                                         : "sans-serif"

    // ── 工具函数 ──
    function withAlpha(c, a) {
        return Qt.rgba(c.r, c.g, c.b, a);
    }

    function lighten(c, factor) {
        return Qt.lighter(c, 1.0 + factor);
    }

    function darken(c, factor) {
        return Qt.darker(c, 1.0 + factor);
    }
}
