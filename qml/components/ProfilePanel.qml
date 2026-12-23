import QtQuick 2.12
import ".."

Flickable {
    id: panel
    width: Theme.screenW
    height: Math.max(0, Theme.screenH - Theme.titleBarHeight)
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

    contentHeight: content.height + Theme.py(12)
    clip: true
    boundsBehavior: Flickable.StopAtBounds

    Column {
        id: content
        anchors.horizontalCenter: parent.horizontalCenter
        y: Theme.py(6)
        width: Theme.wide ? Math.min(panel.width - Theme.px(24), 720) : Math.max(0, panel.width - 16)
        spacing: Theme.py(6)

        Rectangle {
            id: profileCard
            width: parent.width
            height: Theme.wide
                    ? (panel.loggedIn ? Theme.py(84) : Theme.py(60))
                    : (panel.loggedIn ? 76 : 58)
            radius: Theme.px(10)
            color: Theme.bgSecondary
            border.color: Theme.border

            Rectangle {
                id: avatarCircle
                x: Theme.px(8)
                y: Theme.wide ? Math.round((parent.height - height) / 2) : 8
                width: Theme.py(40); height: Theme.py(40); radius: height / 2
                color: Theme.accentTint
                Glyph { anchors.centerIn: parent; width: Theme.py(23); name: "user-round"; ink: Theme.primaryLight }
                Image {
                    anchors.fill: parent
                    source: panel.imagesActive && panel.loggedIn && controller.userFace
                            ? "image://bili/round/size/80x80/" + encodeURIComponent(controller.userFace) : ""
                    sourceSize: Qt.size(80, 80)
                    asynchronous: true
                    fillMode: Image.PreserveAspectCrop
                }
            }

            readonly property int textLeft: avatarCircle.x + avatarCircle.width + Theme.px(10)
            readonly property int rightReserve: Theme.wide && panel.loggedIn
                                                ? (wideLogoutBtn.width + lvLabel.width + Theme.px(28))
                                                : (panel.loggedIn ? (lvLabel.width + Theme.px(18)) : Theme.px(32))

            Text {
                id: userNameLabel
                x: profileCard.textLeft
                y: Theme.py(8)
                width: Math.max(0, parent.width - x - profileCard.rightReserve)
                height: Theme.py(21)
                text: panel.loggedIn ? controller.userName : "登录哔哩哔哩"
                color: Theme.bright
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontLarge
                font.weight: Font.Medium
                elide: Text.ElideRight
                verticalAlignment: Text.AlignVCenter
            }

            Text {
                id: lvLabel
                visible: panel.loggedIn
                anchors.right: Theme.wide ? wideLogoutBtn.left : parent.right
                anchors.rightMargin: Theme.px(9)
                anchors.verticalCenter: userNameLabel.verticalCenter
                text: "LV" + (controller ? controller.userLevel : 0)
                color: Theme.primaryLight
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontBody
                font.bold: Theme.wide
            }

            Action {
                id: wideLogoutBtn
                visible: Theme.wide && panel.loggedIn
                anchors.right: parent.right
                anchors.rightMargin: Theme.px(10)
                anchors.top: parent.top
                anchors.topMargin: Theme.py(8)
                height: Theme.py(24)
                iconSize: Theme.px(12)
                textSize: Theme.fontBody
                label: "退出登录"
                icon: "log-out"
                ink: Theme.textSecondary
                color: pressed ? Theme.border : Theme.bgTertiary
                border.color: Theme.border
                onClicked: panel.actionRequested("logout")
            }

            Text {
                visible: !panel.statsSkeletonVisible
                x: profileCard.textLeft
                y: Theme.py(31)
                width: Math.max(0, parent.width - x - Theme.px(12))
                height: Theme.py(16)
                text: panel.loggedIn
                      ? (panel.userInfoLoaded
                         ? "粉丝 " + controller.userFans + "  ·  关注 " + controller.userFollowing + "  ·  硬币 " + controller.userCoins
                         : "粉丝 --  ·  关注 --  ·  硬币 " + controller.userCoins)
                      : "收藏、历史与稍后再看，随时接着看"
                color: Theme.textSecondary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontBody
                elide: Text.ElideRight
            }
            Row {
                visible: panel.statsSkeletonVisible
                x: profileCard.textLeft; y: Theme.py(34); height: Theme.py(10)
                spacing: Theme.px(8)
                Rectangle { width: Theme.px(42); height: Theme.py(8); radius: height / 2; color: Theme.withAlpha(Theme.textSecondary, 0.18) }
                Rectangle { width: Theme.px(42); height: Theme.py(8); radius: height / 2; color: Theme.withAlpha(Theme.textSecondary, 0.16) }
                Rectangle { width: Theme.px(46); height: Theme.py(8); radius: height / 2; color: Theme.withAlpha(Theme.textSecondary, 0.14) }
            }
            Text {
                objectName: "levelExperienceText"
                visible: panel.loggedIn
                x: profileCard.textLeft; y: Theme.py(49)
                width: Math.max(0, parent.width - x - Theme.px(12))
                height: Theme.py(15)
                verticalAlignment: Text.AlignVCenter
                text: !panel.loggedIn ? "" : panel.maxLevel
                      ? "等级已满 · " + controller.userExp + " 经验"
                      : controller.userExp + " / " + controller.userExpNext + " 经验"
                color: Theme.textSecondary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontBody
                elide: Text.ElideRight
            }
            Rectangle {
                objectName: "levelProgressTrack"
                visible: panel.loggedIn
                x: profileCard.textLeft; y: Theme.py(66)
                width: Math.max(0, parent.width - x - Theme.px(12))
                height: Theme.py(4)
                radius: height / 2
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
                anchors.right: parent.right; anchors.rightMargin: Theme.px(10)
                anchors.verticalCenter: parent.verticalCenter
                width: Theme.px(16); name: "chevron-right"; ink: Theme.primaryLight
            }
            MouseArea { anchors.fill: parent; enabled: !panel.loggedIn; onClicked: panel.loginRequested() }
        }

        Row {
            width: parent.width
            spacing: Theme.px(4)
            Repeater {
                model: [
                    { label: "缓存", icon: "download", action: "downloads" },
                    { label: "收藏夹", icon: "star", action: "favorites" },
                    { label: "历史", icon: "history", action: "history" },
                    { label: "稍后再看", icon: "clock-fading", action: "watchLater" },
                    { label: "设置", icon: "settings", action: "settings" }
                ]
                Rectangle {
                    width: Math.max(0, (content.width - parent.spacing * 4) / 5)
                    height: Theme.py(50)
                    radius: Theme.px(9)
                    color: entryHit.pressed ? Theme.border : Theme.bgSecondary
                    border.color: Theme.wide ? Theme.border : "transparent"
                    border.width: Theme.wide ? 1 : 0
                    scale: entryHit.pressed ? 0.94 : 1
                    Behavior on color { ColorAnimation { duration: 95 } }
                    Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
                    Glyph {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: Theme.py(7); width: Theme.px(18); name: modelData.icon
                        ink: panel.loggedIn || modelData.action === "downloads" || modelData.action === "settings"
                             ? Theme.primaryLight : Theme.textTertiary
                    }
                    Text {
                        anchors.left: parent.left; anchors.right: parent.right
                        y: Theme.py(31); height: Theme.py(14)
                        text: modelData.label
                        color: Theme.textPrimary
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontBody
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
            width: Math.max(Theme.px(80), parent.width * 0.64)
            height: Theme.py(9)
            radius: height / 2
            color: Theme.withAlpha(Theme.textSecondary, 0.14)
        }
        Text {
            visible: panel.loggedIn && panel.userInfoLoaded
            width: parent.width
            text: controller && controller.userSign ? controller.userSign : "这个人很懒，什么都没写~"
            color: Theme.textTertiary
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontNormal
            wrapMode: Text.Wrap
            maximumLineCount: Theme.wide ? 1 : 2
            elide: Text.ElideRight
        }
        Action {
            visible: !Theme.wide && panel.loggedIn
            width: parent.width
            label: "退出登录"
            icon: "log-out"
            ink: Theme.textSecondary
            onClicked: panel.actionRequested("logout")
        }
    }
}
