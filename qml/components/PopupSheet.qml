import QtQuick 2.12
import ".."

Item {
    id: sheet
    anchors.fill: parent
    z: 95

    property bool open: false
    property string title: ""
    property string subtitle: ""
    property string icon: ""
    property color iconInk: Theme.primaryLight
    property color cardBorderColor: Theme.borderLight
    property bool showHeader: title.length > 0 || subtitle.length > 0 || icon.length > 0 || showClose
    property bool showClose: true
    property bool closeOnBackdrop: true
    property int cardWidth: Theme.px(218)
    property int cardHeight: -1
    property int maxCardHeight: Math.max(Theme.py(92), height - Theme.py(16))
    property int contentPadding: Theme.px(10)
    property int headerSpacing: Theme.py(7)

    default property alias contentData: bodySlot.data

    signal closed()

    property bool _ready: false
    property real _backdropOpacity: 0
    property real _cardOpacity: 0
    property real _cardScale: 0.93
    property real _cardY: Theme.py(6)

    readonly property bool showing: open || enterAnim.running || exitAnim.running || _backdropOpacity > 0.001
    visible: showing
    enabled: showing

    function requestClose() {
        if (!open) return
        // Emit closed() without mutating `open`, so declarative `open: xxxVisible`
        // bindings in callers stay intact across repeated open/close cycles.
        closed()
    }

    function _syncAnimation() {
        if (open) {
            exitAnim.stop()
            if (_cardOpacity <= 0.01) {
                _cardScale = 0.93
                _cardY = Theme.py(6)
            }
            enterAnim.restart()
        } else {
            enterAnim.stop()
            if (_backdropOpacity > 0.001 || _cardOpacity > 0.001) {
                exitAnim.restart()
            } else {
                _backdropOpacity = 0
                _cardOpacity = 0
                _cardScale = 0.93
                _cardY = Theme.py(6)
            }
        }
    }

    onOpenChanged: if (_ready) _syncAnimation()
    Component.onCompleted: {
        _ready = true
        if (open) _syncAnimation()
    }

    ParallelAnimation {
        id: enterAnim
        NumberAnimation {
            target: sheet; property: "_backdropOpacity"
            to: 1.0; duration: 165
            easing.type: Easing.OutQuad
        }
        NumberAnimation {
            target: sheet; property: "_cardOpacity"
            to: 1.0; duration: 150
            easing.type: Easing.OutQuad
        }
        NumberAnimation {
            target: sheet; property: "_cardScale"
            to: 1.0; duration: 195
            easing.type: Easing.OutCubic
        }
        NumberAnimation {
            target: sheet; property: "_cardY"
            to: 0; duration: 195
            easing.type: Easing.OutCubic
        }
    }

    ParallelAnimation {
        id: exitAnim
        NumberAnimation {
            target: sheet; property: "_backdropOpacity"
            to: 0.0; duration: 135
            easing.type: Easing.InQuad
        }
        NumberAnimation {
            target: sheet; property: "_cardOpacity"
            to: 0.0; duration: 120
            easing.type: Easing.InQuad
        }
        NumberAnimation {
            target: sheet; property: "_cardScale"
            to: 0.95; duration: 135
            easing.type: Easing.InQuad
        }
        NumberAnimation {
            target: sheet; property: "_cardY"
            to: Theme.py(4); duration: 135
            easing.type: Easing.InQuad
        }
    }

    Rectangle {
        id: backdrop
        objectName: "popupBackdrop"
        anchors.fill: parent
        color: Theme.bgOverlay
        opacity: sheet._backdropOpacity
    }

    MouseArea {
        id: backdropHit
        objectName: "popupBackdropHit"
        anchors.fill: parent
        enabled: sheet.showing
        onClicked: {
            if (sheet.closeOnBackdrop && sheet.open) {
                sheet.requestClose()
            }
        }
    }

    Rectangle {
        id: card
        objectName: "popupCard"
        anchors.centerIn: parent
        width: Math.max(Theme.px(120), Math.min(sheet.cardWidth, Math.max(Theme.px(120), sheet.width - Theme.px(20))))
        readonly property real headerBlockHeight: headerBar.visible ? (headerBar.height + sheet.headerSpacing) : 0
        readonly property real autoHeight: sheet.contentPadding * 2 + headerBlockHeight + bodySlot.childrenRect.height
        height: Math.min(sheet.maxCardHeight, sheet.cardHeight > 0 ? sheet.cardHeight : autoHeight)
        radius: Theme.radiusLarge
        color: Theme.bgSecondary
        border.color: sheet.cardBorderColor
        border.width: 1
        clip: true
        antialiasing: true

        opacity: sheet._cardOpacity
        scale: sheet._cardScale
        transform: Translate { y: sheet._cardY }

        MouseArea {
            anchors.fill: parent
            enabled: sheet.showing
        }

        Item {
            id: headerBar
            visible: sheet.showHeader
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.topMargin: sheet.contentPadding - 1
            anchors.leftMargin: sheet.contentPadding
            anchors.rightMargin: sheet.contentPadding - 2
            height: visible ? Theme.py(20) : 0

            Row {
                id: titleRow
                anchors.left: parent.left
                anchors.right: closeBtn.visible ? closeBtn.left : parent.right
                anchors.rightMargin: closeBtn.visible ? Theme.px(6) : 0
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.px(5)

                Glyph {
                    id: headerGlyph
                    visible: sheet.icon.length > 0
                    width: Theme.py(14)
                    name: sheet.icon
                    ink: sheet.iconInk
                    anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                    id: titleLabel
                    text: sheet.title
                    visible: text.length > 0
                    color: Theme.bright
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontMedium
                    font.weight: Font.Medium
                    elide: Text.ElideRight
                    width: Math.min(implicitWidth,
                                    Math.max(0, titleRow.width
                                             - (headerGlyph.visible ? headerGlyph.width + titleRow.spacing : 0)
                                             - (subtitlePill.visible ? subtitlePill.width + titleRow.spacing : 0)))
                    anchors.verticalCenter: parent.verticalCenter
                }

                Rectangle {
                    id: subtitlePill
                    visible: sheet.subtitle.length > 0
                    height: Theme.py(16)
                    width: Math.min(subtitleLabel.implicitWidth + Theme.px(10),
                                    Math.max(Theme.px(32), titleRow.width
                                             - (headerGlyph.visible ? headerGlyph.width + titleRow.spacing : 0)
                                             - (titleLabel.visible ? titleLabel.width + titleRow.spacing : 0)))
                    radius: height / 2
                    color: Theme.accentTint
                    border.color: Theme.accentLine
                    border.width: 1
                    anchors.verticalCenter: parent.verticalCenter

                    Text {
                        id: subtitleLabel
                        anchors.centerIn: parent
                        width: parent.width - Theme.px(8)
                        text: sheet.subtitle
                        color: Theme.primaryLight
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSmall
                        elide: Text.ElideRight
                        horizontalAlignment: Text.AlignHCenter
                    }
                }
            }

            Rectangle {
                id: closeBtn
                objectName: "popupCloseButton"
                visible: sheet.showClose
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: Theme.py(22)
                height: Theme.py(22)
                radius: Theme.px(7)
                color: closeHit.pressed ? Theme.border : "transparent"
                scale: closeHit.pressed ? 0.9 : 1.0
                Behavior on color { ColorAnimation { duration: 95 } }
                Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

                Glyph {
                    anchors.centerIn: parent
                    width: Theme.py(13)
                    name: "x"
                    ink: closeHit.pressed ? Theme.bright : Theme.textSecondary
                }

                MouseArea {
                    id: closeHit
                    anchors.fill: parent
                    anchors.margins: -Theme.px(4)
                    enabled: sheet.open
                    Accessible.role: Accessible.Button
                    Accessible.name: "关闭弹窗"
                    onClicked: sheet.requestClose()
                }
            }
        }

        Rectangle {
            id: headerDivider
            visible: headerBar.visible
            anchors.top: headerBar.bottom
            anchors.topMargin: Theme.py(3)
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: sheet.contentPadding
            anchors.rightMargin: sheet.contentPadding
            height: 1
            color: Theme.divider
        }

        Item {
            id: bodySlot
            anchors.top: headerBar.visible ? headerBar.bottom : parent.top
            anchors.topMargin: headerBar.visible ? sheet.headerSpacing : sheet.contentPadding
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: sheet.cardHeight > 0 ? parent.bottom : undefined
            anchors.leftMargin: sheet.contentPadding
            anchors.rightMargin: sheet.contentPadding
            anchors.bottomMargin: sheet.cardHeight > 0 ? sheet.contentPadding : 0
            height: sheet.cardHeight > 0 ? undefined : childrenRect.height
            enabled: sheet.open
        }
    }
}
