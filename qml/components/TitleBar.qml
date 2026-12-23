import QtQuick 2.12
import BiliPlugin 1.0
import ".."
import "." as Components

Rectangle {
    id: titleBar
    width: parent ? parent.width : Theme.screenW
    height: Theme.titleBarHeight
    color: "transparent"
    z: 10

    property string title: ""
    property string titleSuffix: ""
    property bool showBack: true
    property bool showSearch: false
    property bool showHome: true
    property int titleSideReserve: showBack ? Theme.px(42) : Theme.px(12)
    property int titleRightReserve: (showSearch ? Theme.px(36) : 0) + (showHome ? Theme.px(36) : Theme.px(4))

    signal backClicked()
    signal searchClicked()
    signal homeClicked()

    Rectangle {
        id: backCore
        visible: titleBar.showBack
        x: Theme.px(4)
        anchors.verticalCenter: parent.verticalCenter
        width: Theme.px(30)
        height: Math.max(Theme.py(24), titleBar.height - 2)
        radius: height / 2
        color: backArea.pressed ? Theme.withAlpha(Theme.primary, 0.22) : Theme.bgSecondary
        border.color: backArea.pressed ? Theme.primary : Theme.border
        border.width: 1
        scale: backArea.pressed ? 0.92 : 1
        Behavior on color { ColorAnimation { duration: Theme.animFast } }
        Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }

        Components.Glyph {
            anchors.centerIn: parent
            width: Theme.py(16)
            name: "chevron-left"
            ink: Theme.primaryLight
        }

        MouseArea {
            id: backArea
            anchors.fill: parent
            anchors.margins: -Theme.px(5)
            onClicked: titleBar.backClicked()
        }
    }

    Row {
        id: titleGroup
        property int maxWidth: Math.max(0, titleBar.width - titleBar.titleSideReserve - titleBar.titleRightReserve)
        anchors.verticalCenter: parent.verticalCenter
        x: titleBar.titleSideReserve + (maxWidth - width) / 2
        width: Math.min(maxWidth, titleText.implicitWidth + (suffixText.visible ? Theme.px(4) + suffixText.implicitWidth : 0))
        height: parent.height
        spacing: suffixText.visible ? Theme.px(4) : 0

        Text {
            id: titleText
            width: Math.max(0, titleGroup.width - (suffixText.visible ? titleGroup.spacing + suffixText.implicitWidth : 0))
            text: titleBar.title
            color: Theme.textPrimary
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontMedium
            font.weight: Font.Medium
            anchors.verticalCenter: parent.verticalCenter
            elide: Text.ElideRight
            horizontalAlignment: suffixText.visible ? Text.AlignRight : Text.AlignHCenter
        }

        Text {
            id: suffixText
            visible: titleBar.titleSuffix.length > 0
            text: titleBar.titleSuffix
            color: Theme.textSecondary
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontSmall
            anchors.verticalCenter: parent.verticalCenter
        }
    }

    Rectangle {
        id: searchCore
        visible: titleBar.showSearch
        anchors.right: homeCore.left
        anchors.rightMargin: titleBar.showHome ? Theme.px(2) : 0
        anchors.verticalCenter: parent.verticalCenter
        width: Theme.px(30)
        height: Math.max(Theme.py(24), titleBar.height - 2)
        radius: height / 2
        color: searchArea.pressed ? Theme.withAlpha(Theme.primary, 0.22) : Theme.bgSecondary
        border.color: searchArea.pressed ? Theme.primary : Theme.border
        border.width: 1
        scale: searchArea.pressed ? 0.92 : 1
        Behavior on color { ColorAnimation { duration: Theme.animFast } }
        Behavior on scale { NumberAnimation { duration: Theme.animFast; easing.type: Easing.OutCubic } }

        Components.Glyph {
            anchors.centerIn: parent
            width: Theme.py(15)
            name: "search"
            ink: Theme.primaryLight
        }

        MouseArea {
            id: searchArea
            anchors.fill: parent
            anchors.margins: -Theme.px(5)
            onClicked: titleBar.searchClicked()
        }
    }

    // A geometry-only anchor keeps the search button beside the home button.
    Item {
        id: homeCore
        visible: false
        anchors.right: parent.right
        anchors.rightMargin: Theme.px(4)
        anchors.verticalCenter: parent.verticalCenter
        width: titleBar.showHome ? Theme.px(30) : 0
        height: Math.max(Theme.py(24), titleBar.height - 2)
    }

    Components.HomeButton {
        id: homeButton
        visible: titleBar.showHome
        anchors.right: parent.right
        anchors.rightMargin: Theme.px(4)
        anchors.verticalCenter: parent.verticalCenter
        height: titleBar.height
        onClicked: titleBar.homeClicked()
    }

    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: 1
        color: Theme.withAlpha(Theme.border, 0.58)
    }
}
