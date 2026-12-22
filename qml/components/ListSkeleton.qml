import QtQuick 2.12
import ".."

// 纯圆角矩形轻骨架占位（零 Canvas / 零持续动画），用于各列表与设置页首帧占位
Item {
    id: skeleton
    // "feed" | "comment" | "folder" | "hotSearch" | "settingsGrid" | "settingsList" | "downloads"
    property string variant: "feed"
    property int count: variant === "hotSearch" ? 4
                      : variant === "settingsGrid" ? 4
                      : variant === "settingsList" ? 3
                      : 2
    clip: true

    readonly property color barStrong: Theme.withAlpha(Theme.textSecondary, 0.22)
    readonly property color barNormal: Theme.withAlpha(Theme.textSecondary, 0.16)
    readonly property color barSoft: Theme.withAlpha(Theme.textSecondary, 0.11)

    Grid {
        visible: skeleton.variant === "settingsGrid"
        anchors.fill: parent
        columns: 2
        spacing: 6

        Repeater {
            model: skeleton.visible && skeleton.variant === "settingsGrid" ? skeleton.count : 0

            Rectangle {
                width: Math.max(0, (skeleton.width - 6) / 2)
                height: Math.max(0, (skeleton.height - 6) / 2)
                radius: 9
                color: Theme.bgSecondary
                border.width: 1
                border.color: Theme.border

                Rectangle { x: 10; y: 9; width: 18; height: 18; radius: 5; color: Theme.accentTint }
                Rectangle { x: 35; y: 13; width: Math.max(36, (parent.width - 48) * 0.68); height: 9; radius: 4.5; color: skeleton.barStrong }
                Rectangle { x: 10; y: 36; width: Math.max(48, (parent.width - 20) * 0.72); height: 7; radius: 3.5; color: skeleton.barSoft }
            }
        }
    }

    Column {
        visible: skeleton.variant === "downloads"
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: 6

        Item {
            width: parent.width
            height: 28

            Rectangle { x: 0; anchors.verticalCenter: parent.verticalCenter; width: 68; height: 9; radius: 4.5; color: skeleton.barNormal }
            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 4
                Repeater {
                    model: 3
                    Rectangle { width: 52; height: 26; radius: 8; color: Theme.bgSecondary; border.width: 1; border.color: Theme.border }
                }
            }
        }

        Repeater {
            model: skeleton.visible && skeleton.variant === "downloads" ? skeleton.count : 0

            Rectangle {
                width: parent.width
                height: 46
                radius: 9
                color: Theme.bgSecondary
                border.width: 1
                border.color: Theme.border

                Rectangle { x: 8; y: 9; width: Math.max(60, (parent.width - 68) * 0.74); height: 9; radius: 4.5; color: skeleton.barStrong }
                Rectangle { x: 8; y: 24; width: Math.max(44, (parent.width - 68) * 0.44); height: 7; radius: 3.5; color: skeleton.barSoft }
                Rectangle { x: 8; y: 36; width: Math.max(50, parent.width - 64); height: 3; radius: 1.5; color: Theme.bgTertiary }
                Rectangle { anchors.right: parent.right; anchors.rightMargin: 8; anchors.verticalCenter: parent.verticalCenter; width: 26; height: 26; radius: 8; color: Theme.bgTertiary }
            }
        }
    }

    Column {
        visible: skeleton.variant !== "settingsGrid" && skeleton.variant !== "downloads"
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: skeleton.variant === "hotSearch" ? 2 : 5

        Repeater {
            model: skeleton.visible && skeleton.variant !== "settingsGrid" && skeleton.variant !== "downloads" ? skeleton.count : 0

            Loader {
                property int rowIndex: index
                width: parent.width
                sourceComponent: skeleton.variant === "comment" ? commentCardComp
                               : skeleton.variant === "folder" ? folderRowComp
                               : skeleton.variant === "hotSearch" ? hotSearchRowComp
                               : skeleton.variant === "settingsList" ? settingsRowComp
                               : feedCardComp
            }
        }
    }

    Component {
        id: feedCardComp
        Rectangle {
            width: parent ? parent.width : 304
            height: 76
            radius: 9
            color: Theme.bgCard
            border.width: 1
            border.color: Theme.border

            // 头部：头像圆点 + 作者 + 时间
            Rectangle { x: 6; y: 6; width: 14; height: 14; radius: 7; color: Theme.bgTertiary }
            Rectangle { x: 24; y: 9; width: Math.min(86, parent.width * 0.30); height: 8; radius: 4; color: skeleton.barStrong }
            Rectangle { anchors.right: parent.right; anchors.rightMargin: 6; y: 10; width: 42; height: 6; radius: 3; color: skeleton.barSoft }

            // 右侧媒体占位框
            Rectangle {
                id: mediaPlaceholder
                anchors.right: parent.right; anchors.rightMargin: 6
                y: 24; width: 64; height: 38; radius: Theme.radiusSmall
                color: Theme.bgTertiary
            }

            // 左侧正文两行 + 底部互动条
            Rectangle {
                x: 6; y: 26
                width: Math.max(40, mediaPlaceholder.x - 16)
                height: 8; radius: 4; color: skeleton.barNormal
            }
            Rectangle {
                x: 6; y: 39
                width: Math.max(30, (mediaPlaceholder.x - 16) * 0.72)
                height: 8; radius: 4; color: skeleton.barSoft
            }
            Row {
                x: 6; y: 58; spacing: 10
                Rectangle { width: 22; height: 6; radius: 3; color: skeleton.barSoft }
                Rectangle { width: 22; height: 6; radius: 3; color: skeleton.barSoft }
                Rectangle { width: 22; height: 6; radius: 3; color: skeleton.barSoft }
            }
        }
    }

    Component {
        id: commentCardComp
        Rectangle {
            width: parent ? parent.width : 308
            height: 62
            radius: 8
            color: Theme.bgCard
            border.width: 1
            border.color: Theme.border

            Rectangle { x: 8; y: 8; width: 20; height: 20; radius: 10; color: Theme.bgTertiary }
            Rectangle { x: 34; y: 10; width: Math.min(72, parent.width * 0.28); height: 7; radius: 3.5; color: skeleton.barStrong }
            Rectangle { x: 34; y: 22; width: Math.max(60, parent.width - 46); height: 7; radius: 3.5; color: skeleton.barNormal }
            Rectangle { x: 34; y: 34; width: Math.max(40, (parent.width - 46) * 0.68); height: 7; radius: 3.5; color: skeleton.barSoft }
            Row {
                x: 34; y: 48; spacing: 10
                Rectangle { width: 28; height: 6; radius: 3; color: skeleton.barSoft }
                Rectangle { width: 36; height: 6; radius: 3; color: skeleton.barSoft }
            }
        }
    }

    Component {
        id: folderRowComp
        Rectangle {
            width: parent ? parent.width : 312
            height: 54
            radius: Theme.radiusMedium
            color: Theme.bgSecondary
            border.width: 1
            border.color: Theme.withAlpha(Theme.primary, 0.12)

            Rectangle { x: 6; y: 7; width: 72; height: 40; radius: Theme.radiusSmall; color: Theme.bgTertiary }
            Rectangle { x: 86; y: 14; width: Math.max(50, (parent.width - 102) * 0.72); height: 9; radius: 4.5; color: skeleton.barStrong }
            Rectangle { x: 86; y: 30; width: Math.max(36, (parent.width - 102) * 0.38); height: 7; radius: 3.5; color: skeleton.barSoft }
        }
    }

    Component {
        id: hotSearchRowComp
        Item {
            width: parent ? parent.width : 300
            height: 26

            Rectangle {
                x: 6; anchors.verticalCenter: parent.verticalCenter
                width: 18; height: 18; radius: 4
                color: Theme.bgSecondary
            }
            Rectangle {
                x: 34; anchors.verticalCenter: parent.verticalCenter
                readonly property int idx: parent && parent.parent && parent.parent.rowIndex !== undefined ? parent.parent.rowIndex : 0
                width: Math.max(60, (parent.width - 44) * (0.76 - (idx % 3) * 0.14))
                height: 9; radius: 4.5
                color: idx % 2 === 0 ? skeleton.barNormal : skeleton.barSoft
            }
        }
    }

    Component {
        id: settingsRowComp
        Rectangle {
            width: parent ? parent.width : 304
            height: 38
            radius: Theme.radiusMedium
            color: Theme.bgSecondary
            border.width: 1
            border.color: Theme.border

            readonly property int idx: parent && parent.rowIndex !== undefined ? parent.rowIndex : 0
            Rectangle {
                x: 10; y: 9
                width: Math.max(54, (parent.width - 76) * (0.58 - (parent.idx % 2) * 0.12))
                height: 9; radius: 4.5
                color: skeleton.barStrong
            }
            Rectangle {
                x: 10; y: 23
                width: Math.max(66, (parent.width - 76) * (0.82 - (parent.idx % 3) * 0.10))
                height: 7; radius: 3.5
                color: skeleton.barSoft
            }
            Rectangle {
                anchors.right: parent.right
                anchors.rightMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                width: 34; height: 18; radius: 9
                color: Theme.bgTertiary
            }
        }
    }
}
