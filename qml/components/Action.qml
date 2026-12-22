import QtQuick 2.12
import ".."

Rectangle {
    id: control
    property string icon: ""
    property string label: ""
    property bool primary: false
    property bool flat: false
    property bool selected: false
    property bool iconFilled: false
    property bool busy: false
    property bool holdEnabled: false
    property int iconSize: label.length ? 14 : 18
    property int textSize: 11
    property color ink: primary ? Theme.textOnPrimary : selected ? Theme.primaryLight : Theme.textPrimary
    readonly property bool pressed: hit.pressed
    readonly property bool hasIcon: busy || icon.length > 0
    signal clicked()
    signal longPressed()

    implicitWidth: Math.max(28, Math.ceil(labelMetrics.advanceWidth) + (hasIcon ? iconSize + 5 : 0) + 16)
    implicitHeight: 28
    radius: 8
    color: pressed ? (primary ? Theme.primaryDark : Theme.border)
                   : primary ? Theme.primary : selected ? Theme.accentTint
                   : flat ? "transparent" : Theme.bgSecondary
    border.color: selected ? Theme.accentLine : "transparent"
    opacity: enabled || busy ? 1 : 0.42
    scale: pressed ? (width > 100 ? 0.98 : 0.93) : 1
    Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
    Behavior on color { ColorAnimation { duration: 95 } }
    Behavior on opacity { NumberAnimation { duration: 130 } }

    Accessible.role: Accessible.Button
    Accessible.name: label
    Accessible.onPressAction: if (enabled) clicked()

    TextMetrics { id: labelMetrics; text: control.label; font: caption.font }
    Row {
        anchors.centerIn: parent
        spacing: control.hasIcon && control.label.length ? 5 : 0
        Glyph {
            width: control.hasIcon ? control.iconSize : 0
            name: control.busy ? "loader-circle" : control.icon
            ink: control.ink
            filled: control.iconFilled && !control.busy
            spinning: control.busy
            anchors.verticalCenter: parent.verticalCenter
        }
        Text {
            id: caption
            width: control.label.length ? Math.max(0, Math.min(Math.ceil(labelMetrics.advanceWidth),
                         control.width - (control.hasIcon ? control.iconSize + 15 : 10))) : 0
            text: control.label
            textFormat: Text.PlainText
            font.family: Theme.fontFamily
            font.pixelSize: control.textSize
            font.weight: control.primary ? Font.Medium : Font.Normal
            color: control.ink
            elide: Text.ElideRight
            anchors.verticalCenter: parent.verticalCenter
        }
    }
    MouseArea {
        id: hit
        anchors.fill: parent
        pressAndHoldInterval: 550
        property bool holdTriggered: false
        onPressed: holdTriggered = false
        onPressAndHold: {
            if (!control.holdEnabled) { mouse.accepted = false; return }
            holdTriggered = true
            control.longPressed()
        }
        onClicked: if (!holdTriggered) control.clicked()
    }
}
