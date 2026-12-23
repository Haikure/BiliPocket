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
        spacing: Theme.px(6)

        Repeater {
            model: skeleton.visible && skeleton.variant === "settingsGrid" ? skeleton.count : 0

            Rectangle {
                width: Math.max(0, (skeleton.width - Theme.px(6)) / 2)
                height: Math.max(0, (skeleton.height - Theme.px(6)) / 2)
                radius: Theme.px(9)
                color: Theme.bgSecondary
                border.width: 1
                border.color: Theme.border

                Rectangle { x: Theme.px(10); y: Theme.py(9); width: Theme.px(18); height: Theme.px(18); radius: Theme.px(5); color: Theme.accentTint }
                Rectangle { x: Theme.px(35); y: Theme.py(13); width: Math.max(Theme.px(36), (parent.width - Theme.px(48)) * 0.68); height: Theme.py(9); radius: height / 2; color: skeleton.barStrong }
                Rectangle { x: Theme.px(10); y: Theme.py(36); width: Math.max(Theme.px(48), (parent.width - Theme.px(20)) * 0.72); height: Theme.py(7); radius: height / 2; color: skeleton.barSoft }
            }
        }
    }

    Column {
        visible: skeleton.variant === "downloads"
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: Theme.py(6)

        Item {
            width: parent.width
            height: Theme.py(28)

            Rectangle { x: 0; anchors.verticalCenter: parent.verticalCenter; width: Theme.px(68); height: Theme.py(9); radius: height / 2; color: skeleton.barNormal }
            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.px(4)
                Repeater {
                    model: 3
                    Rectangle { width: Theme.px(52); height: Theme.py(26); radius: Theme.px(8); color: Theme.bgSecondary; border.width: 1; border.color: Theme.border }
                }
            }
        }

        Repeater {
            model: skeleton.visible && skeleton.variant === "downloads" ? skeleton.count : 0

            Rectangle {
                width: parent.width
                height: Theme.py(46)
                radius: Theme.px(9)
                color: Theme.bgSecondary
                border.width: 1
                border.color: Theme.border

                Rectangle { x: Theme.px(8); y: Theme.py(9); width: Math.max(Theme.px(60), (parent.width - Theme.px(68)) * 0.74); height: Theme.py(9); radius: height / 2; color: skeleton.barStrong }
                Rectangle { x: Theme.px(8); y: Theme.py(24); width: Math.max(Theme.px(44), (parent.width - Theme.px(68)) * 0.44); height: Theme.py(7); radius: height / 2; color: skeleton.barSoft }
                Rectangle { x: Theme.px(8); y: Theme.py(36); width: Math.max(Theme.px(50), parent.width - Theme.px(64)); height: Theme.py(3); radius: height / 2; color: Theme.bgTertiary }
                Rectangle { anchors.right: parent.right; anchors.rightMargin: Theme.px(8); anchors.verticalCenter: parent.verticalCenter; width: Theme.py(26); height: Theme.py(26); radius: Theme.px(8); color: Theme.bgTertiary }
            }
        }
    }

    Column {
        visible: skeleton.variant !== "settingsGrid" && skeleton.variant !== "downloads"
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        spacing: skeleton.variant === "hotSearch" ? Theme.py(2) : Theme.py(5)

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
            width: parent ? parent.width : Theme.px(304)
            height: Theme.py(76)
            radius: Theme.px(9)
            color: Theme.bgCard
            border.width: 1
            border.color: Theme.border

            // 头部：头像圆点 + 作者 + 时间
            Rectangle { x: Theme.px(6); y: Theme.py(6); width: Theme.py(14); height: Theme.py(14); radius: height / 2; color: Theme.bgTertiary }
            Rectangle { x: Theme.px(24); y: Theme.py(9); width: Math.min(Theme.px(86), parent.width * 0.30); height: Theme.py(8); radius: height / 2; color: skeleton.barStrong }
            Rectangle { anchors.right: parent.right; anchors.rightMargin: Theme.px(6); y: Theme.py(10); width: Theme.px(42); height: Theme.py(6); radius: height / 2; color: skeleton.barSoft }

            // 右侧媒体占位框
            Rectangle {
                id: mediaPlaceholder
                anchors.right: parent.right; anchors.rightMargin: Theme.px(6)
                y: Theme.py(24); width: Theme.px(64); height: Theme.py(38); radius: Theme.radiusSmall
                color: Theme.bgTertiary
            }

            // 左侧正文两行 + 底部互动条
            Rectangle {
                x: Theme.px(6); y: Theme.py(26)
                width: Math.max(Theme.px(40), mediaPlaceholder.x - Theme.px(16))
                height: Theme.py(8); radius: height / 2; color: skeleton.barNormal
            }
            Rectangle {
                x: Theme.px(6); y: Theme.py(39)
                width: Math.max(Theme.px(30), (mediaPlaceholder.x - Theme.px(16)) * 0.72)
                height: Theme.py(8); radius: height / 2; color: skeleton.barSoft
            }
            Row {
                x: Theme.px(6); y: Theme.py(58); spacing: Theme.px(10)
                Rectangle { width: Theme.px(22); height: Theme.py(6); radius: height / 2; color: skeleton.barSoft }
                Rectangle { width: Theme.px(22); height: Theme.py(6); radius: height / 2; color: skeleton.barSoft }
                Rectangle { width: Theme.px(22); height: Theme.py(6); radius: height / 2; color: skeleton.barSoft }
            }
        }
    }

    Component {
        id: commentCardComp
        Rectangle {
            width: parent ? parent.width : Theme.px(308)
            height: Theme.py(62)
            radius: Theme.px(8)
            color: Theme.bgCard
            border.width: 1
            border.color: Theme.border

            Rectangle { x: Theme.px(8); y: Theme.py(8); width: Theme.py(20); height: Theme.py(20); radius: height / 2; color: Theme.bgTertiary }
            Rectangle { x: Theme.px(34); y: Theme.py(10); width: Math.min(Theme.px(72), parent.width * 0.28); height: Theme.py(7); radius: height / 2; color: skeleton.barStrong }
            Rectangle { x: Theme.px(34); y: Theme.py(22); width: Math.max(Theme.px(60), parent.width - Theme.px(46)); height: Theme.py(7); radius: height / 2; color: skeleton.barNormal }
            Rectangle { x: Theme.px(34); y: Theme.py(34); width: Math.max(Theme.px(40), (parent.width - Theme.px(46)) * 0.68); height: Theme.py(7); radius: height / 2; color: skeleton.barSoft }
            Row {
                x: Theme.px(34); y: Theme.py(48); spacing: Theme.px(10)
                Rectangle { width: Theme.px(28); height: Theme.py(6); radius: height / 2; color: skeleton.barSoft }
                Rectangle { width: Theme.px(36); height: Theme.py(6); radius: height / 2; color: skeleton.barSoft }
            }
        }
    }

    Component {
        id: folderRowComp
        Rectangle {
            width: parent ? parent.width : Theme.px(312)
            height: Theme.py(54)
            radius: Theme.radiusMedium
            color: Theme.bgSecondary
            border.width: 1
            border.color: Theme.withAlpha(Theme.primary, 0.12)

            Rectangle { x: Theme.px(6); y: Theme.py(7); width: Theme.px(72); height: parent.height - Theme.py(14); radius: Theme.radiusSmall; color: Theme.bgTertiary }
            Rectangle { x: Theme.px(86); y: Theme.py(14); width: Math.max(Theme.px(50), (parent.width - Theme.px(102)) * 0.72); height: Theme.py(9); radius: height / 2; color: skeleton.barStrong }
            Rectangle { x: Theme.px(86); y: Theme.py(30); width: Math.max(Theme.px(36), (parent.width - Theme.px(102)) * 0.38); height: Theme.py(7); radius: height / 2; color: skeleton.barSoft }
        }
    }

    Component {
        id: hotSearchRowComp
        Item {
            width: parent ? parent.width : Theme.px(300)
            height: Theme.py(26)

            Rectangle {
                x: Theme.px(6); anchors.verticalCenter: parent.verticalCenter
                width: Theme.py(18); height: Theme.py(18); radius: Theme.px(4)
                color: Theme.bgSecondary
            }
            Rectangle {
                x: Theme.px(34); anchors.verticalCenter: parent.verticalCenter
                readonly property int idx: parent && parent.parent && parent.parent.rowIndex !== undefined ? parent.parent.rowIndex : 0
                width: Math.max(Theme.px(60), (parent.width - Theme.px(44)) * (0.76 - (idx % 3) * 0.14))
                height: Theme.py(9); radius: height / 2
                color: idx % 2 === 0 ? skeleton.barNormal : skeleton.barSoft
            }
        }
    }

    Component {
        id: settingsRowComp
        Rectangle {
            width: parent ? parent.width : Theme.px(304)
            height: Theme.py(38)
            radius: Theme.radiusMedium
            color: Theme.bgSecondary
            border.width: 1
            border.color: Theme.border

            readonly property int idx: parent && parent.rowIndex !== undefined ? parent.rowIndex : 0
            Rectangle {
                x: Theme.px(10); y: Theme.py(9)
                width: Math.max(Theme.px(54), (parent.width - Theme.px(76)) * (0.58 - (parent.idx % 2) * 0.12))
                height: Theme.py(9); radius: height / 2
                color: skeleton.barStrong
            }
            Rectangle {
                x: Theme.px(10); y: Theme.py(23)
                width: Math.max(Theme.px(66), (parent.width - Theme.px(76)) * (0.82 - (parent.idx % 3) * 0.10))
                height: Theme.py(7); radius: height / 2
                color: skeleton.barSoft
            }
            Rectangle {
                anchors.right: parent.right
                anchors.rightMargin: Theme.px(10)
                anchors.verticalCenter: parent.verticalCenter
                width: Theme.px(34); height: Theme.py(18); radius: height / 2
                color: Theme.bgTertiary
            }
        }
    }
}
