import QtQuick 2.12
import ".."

Flickable {
    id: panel
    width: 320
    height: 142
    property var controller: null
    property bool imagesActive: true
    readonly property bool loggedIn: !!controller && controller.loggedIn
    readonly property bool userInfoLoaded: loggedIn && !!controller
                                           && (controller.userInfoLoaded === undefined ? true : !!controller.userInfoLoaded)
    readonly property bool userInfoLoading: loggedIn && !!controller && !!controller.userInfoLoading
    readonly property bool statsSkeletonVisible: loggedIn && !userInfoLoaded && userInfoLoading
    readonly property bool maxLevel: loggedIn && controller.userLevel >= 6
    readonly property real levelProgress: {
        if (!loggedIn) return 0
        if (maxLevel) return 1
        var progress = Number(controller.userExpProgress)
        return isFinite(progress) ? Math.max(0, Math.min(1, progress)) : 0
    }
    signal loginRequested()
    signal actionRequested(string action)

    contentHeight: content.height + 12
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    Column {
        id: content
        x: 8; y: 6
        width: panel.width - 16
        spacing: 6

        Rectangle {
            width: parent.width
            height: panel.loggedIn ? 76 : 58
            radius: 10
            color: Theme.bgSecondary
            border.color: Theme.border

            Rectangle {
                x: 8; y: 8; width: 40; height: 40; radius: 20
                color: Theme.accentTint
                Glyph { anchors.centerIn: parent; width: 23; name: "user-round"; ink: Theme.primaryLight }
                Image {
                    anchors.fill: parent
                    source: panel.imagesActive && panel.loggedIn && controller.userFace
                            ? "image://bili/round/size/80x80/" + encodeURIComponent(controller.userFace) : ""
                    sourceSize: Qt.size(80, 80)
                    asynchronous: true
                    fillMode: Image.PreserveAspectCrop
                }
            }
            Text {
                x: 58; y: 8; width: parent.width - 106; height: 21
                text: panel.loggedIn ? controller.userName : "登录哔哩哔哩"
                color: Theme.bright
                font.family: Theme.fontFamily
                font.pixelSize: 13
                font.weight: Font.Medium
                elide: Text.ElideRight
                verticalAlignment: Text.AlignVCenter
            }
            Text {
                visible: !panel.statsSkeletonVisible
                x: 58; y: 31; width: parent.width - 70; height: 16
                text: panel.loggedIn
                      ? (panel.userInfoLoaded
                         ? "粉丝 " + controller.userFans + "  ·  关注 " + controller.userFollowing + "  ·  硬币 " + controller.userCoins
                         : "粉丝 --  ·  关注 --  ·  硬币 " + controller.userCoins)
                      : "收藏、历史与稍后再看，随时接着看"
                color: Theme.textSecondary
                font.family: Theme.fontFamily
                font.pixelSize: 9
                elide: Text.ElideRight
            }
            Row {
                visible: panel.statsSkeletonVisible
                x: 58; y: 34; height: 10
                spacing: 8
                Rectangle { width: 42; height: 8; radius: 4; color: Theme.withAlpha(Theme.textSecondary, 0.18) }
                Rectangle { width: 42; height: 8; radius: 4; color: Theme.withAlpha(Theme.textSecondary, 0.16) }
                Rectangle { width: 46; height: 8; radius: 4; color: Theme.withAlpha(Theme.textSecondary, 0.14) }
            }
            Text {
                visible: panel.loggedIn
                anchors.right: parent.right; anchors.rightMargin: 9
                y: 12
                text: "LV" + (controller ? controller.userLevel : 0)
                color: Theme.primaryLight
                font.family: Theme.fontFamily
                font.pixelSize: 9
            }
            Text {
                objectName: "levelExperienceText"
                visible: panel.loggedIn
                x: 58; y: 49; width: parent.width - 70; height: 12
                text: !panel.loggedIn ? "" : panel.maxLevel
                      ? "等级已满 · " + controller.userExp + " 经验"
                      : controller.userExp + " / " + controller.userExpNext + " 经验"
                color: Theme.textSecondary
                font.family: Theme.fontFamily
                font.pixelSize: 9
                elide: Text.ElideRight
            }
            Rectangle {
                objectName: "levelProgressTrack"
                visible: panel.loggedIn
                x: 58; y: 65; width: Math.max(0, parent.width - 70); height: 4
                radius: 2
                color: Theme.bgTertiary
                Rectangle {
                    width: parent.width * panel.levelProgress
                    height: parent.height
                    radius: parent.radius
                    color: Theme.primaryLight
                }
            }
            Glyph {
                visible: !panel.loggedIn
                anchors.right: parent.right; anchors.rightMargin: 10
                anchors.verticalCenter: parent.verticalCenter
                width: 16; name: "chevron-right"; ink: Theme.primaryLight
            }
            MouseArea { anchors.fill: parent; enabled: !panel.loggedIn; onClicked: panel.loginRequested() }
        }

        Row {
            width: parent.width
            spacing: 4
            Repeater {
                model: [
                    { label: "缓存", icon: "download", action: "downloads" },
                    { label: "收藏夹", icon: "star", action: "favorites" },
                    { label: "历史", icon: "history", action: "history" },
                    { label: "稍后再看", icon: "clock-fading", action: "watchLater" },
                    { label: "设置", icon: "settings", action: "settings" }
                ]
                Rectangle {
                    width: Math.max(0, (content.width - 16) / 5)
                    height: 50
                    radius: 9
                    color: entryHit.pressed ? Theme.border : Theme.bgSecondary
                    scale: entryHit.pressed ? 0.94 : 1
                    Behavior on color { ColorAnimation { duration: 95 } }
                    Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
                    Glyph {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 7; width: 18; name: modelData.icon
                        ink: panel.loggedIn || modelData.action === "downloads" || modelData.action === "settings"
                             ? Theme.primaryLight : Theme.textTertiary
                    }
                    Text {
                        anchors.left: parent.left; anchors.right: parent.right
                        y: 31; height: 14
                        text: modelData.label
                        color: Theme.textPrimary
                        font.family: Theme.fontFamily
                        font.pixelSize: 9
                        horizontalAlignment: Text.AlignHCenter
                    }
                    MouseArea {
                        id: entryHit
                        anchors.fill: parent
                        onClicked: {
                            if (panel.loggedIn || modelData.action === "downloads" || modelData.action === "settings")
                                panel.actionRequested(modelData.action)
                            else panel.loginRequested()
                        }
                    }
                }
            }
        }
        Rectangle {
            visible: panel.statsSkeletonVisible
            width: Math.max(80, parent.width * 0.64)
            height: 9
            radius: 4.5
            color: Theme.withAlpha(Theme.textSecondary, 0.14)
        }
        Text {
            visible: panel.loggedIn && panel.userInfoLoaded
            width: parent.width
            text: controller && controller.userSign ? controller.userSign : "这个人很懒，什么都没写~"
            color: Theme.textTertiary
            font.family: Theme.fontFamily
            font.pixelSize: 10
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
        }
        Action {
            visible: panel.loggedIn
            width: parent.width
            label: "退出登录"
            icon: "log-out"
            ink: Theme.textSecondary
            onClicked: panel.actionRequested("logout")
        }
    }
}
