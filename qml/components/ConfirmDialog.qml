import QtQuick 2.12
import ".."

PopupSheet {
    id: dialog
    property string detail: ""
    property string confirmText: "确认"
    property string cancelText: "取消"
    property string confirmIcon: ""
    property bool danger: false
    property bool singleLineDetail: true

    signal confirmed()
    signal canceled()

    showHeader: false
    showClose: false
    cardWidth: Theme.wide ? 360 : Theme.px(212)
    contentPadding: Theme.py(11)
    cardBorderColor: danger ? Theme.withAlpha(Theme.error, 0.38) : Theme.borderLight

    Column {
        width: parent.width
        spacing: Theme.py(9)

        Row {
            width: parent.width
            spacing: Theme.px(7)

            Rectangle {
                id: iconBadge
                visible: dialog.icon.length > 0 || dialog.danger
                width: Theme.py(24)
                height: Theme.py(24)
                radius: Theme.px(7)
                color: dialog.danger ? Theme.withAlpha(Theme.error, 0.14) : Theme.accentTint
                border.color: dialog.danger ? Theme.withAlpha(Theme.error, 0.3) : Theme.accentLine
                border.width: 1
                anchors.verticalCenter: parent.verticalCenter

                Glyph {
                    anchors.centerIn: parent
                    width: Theme.py(14)
                    name: dialog.icon.length > 0 ? dialog.icon : "alert-triangle"
                    ink: dialog.danger ? Theme.error : Theme.primaryLight
                }
            }

            Column {
                width: Math.max(0, parent.width - (iconBadge.visible ? iconBadge.width + Theme.px(7) : 0))
                anchors.verticalCenter: parent.verticalCenter
                spacing: Theme.py(3)

                Text {
                    width: parent.width
                    text: dialog.title
                    visible: text.length > 0
                    color: Theme.bright
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontMedium
                    font.weight: Font.Medium
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                }

                Text {
                    width: parent.width
                    text: dialog.detail
                    visible: text.length > 0
                    color: Theme.textSecondary
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontBody
                    wrapMode: dialog.singleLineDetail ? Text.NoWrap : Text.Wrap
                    maximumLineCount: dialog.singleLineDetail ? 1 : 3
                    elide: Text.ElideRight
                    lineHeight: 1.25
                }
            }
        }

        Row {
            width: parent.width
            spacing: Theme.px(6)

            Action {
                objectName: "confirmDialogCancel"
                width: (parent.width - parent.spacing) / 2
                height: Theme.py(26)
                textSize: Theme.fontNormal
                label: dialog.cancelText
                ink: Theme.textSecondary
                color: pressed ? Theme.border : Theme.bgTertiary
                border.color: Theme.border
                onClicked: {
                    if (!dialog.open) return
                    dialog.canceled()
                    dialog.requestClose()
                }
            }

            Action {
                objectName: "confirmDialogConfirm"
                width: (parent.width - parent.spacing) / 2
                height: Theme.py(26)
                textSize: Theme.fontNormal
                iconSize: Theme.px(12)
                icon: dialog.confirmIcon
                label: dialog.confirmText
                primary: !dialog.danger
                ink: dialog.danger ? Theme.error : Theme.textOnPrimary
                color: dialog.danger
                       ? (pressed ? Theme.withAlpha(Theme.error, 0.3) : Theme.withAlpha(Theme.error, 0.16))
                       : (pressed ? Theme.primaryDark : Theme.primary)
                border.color: dialog.danger ? Theme.withAlpha(Theme.error, 0.38) : "transparent"
                onClicked: {
                    if (!dialog.open) return
                    dialog.confirmed()
                    if (dialog.open) dialog.requestClose()
                }
            }
        }
    }
}
