import QtQuick 2.12
import BiliPlugin 1.0
import ".."
import "." as Components

Components.PopupSheet {
    id: errorRoot
    z: 100

    property bool hasError: errorMessage.length > 0
    property string errorMessage: ""
    property string retryText: "重试"
    property string dismissText: "关闭"

    signal retryClicked()
    signal dismissed()

    open: hasError
    showHeader: false
    showClose: false
    closeOnBackdrop: false
    cardWidth: 236
    contentPadding: 11
    cardBorderColor: Theme.withAlpha(Theme.error, 0.36)

    Column {
        width: parent.width
        spacing: 9

        Row {
            width: parent.width
            spacing: 8

            Rectangle {
                width: 24
                height: 24
                radius: 7
                color: Theme.withAlpha(Theme.error, 0.14)
                border.color: Theme.withAlpha(Theme.error, 0.3)
                border.width: 1
                anchors.verticalCenter: parent.verticalCenter

                Components.Glyph {
                    anchors.centerIn: parent
                    width: 14
                    name: "alert-triangle"
                    ink: Theme.error
                }
            }

            Text {
                width: Math.max(0, parent.width - 32)
                anchors.verticalCenter: parent.verticalCenter
                text: errorRoot.errorMessage
                color: Theme.textPrimary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontBody
                wrapMode: Text.Wrap
                maximumLineCount: 3
                elide: Text.ElideRight
                lineHeight: 1.3
            }
        }

        Row {
            width: parent.width
            spacing: 6

            Components.Action {
                objectName: "errorOverlayDismiss"
                width: (parent.width - 6) / 2
                height: 26
                textSize: 10
                label: errorRoot.dismissText
                ink: Theme.textSecondary
                color: pressed ? Theme.border : Theme.bgTertiary
                border.color: Theme.border
                onClicked: errorRoot.dismissed()
            }

            Components.Action {
                objectName: "errorOverlayRetry"
                width: (parent.width - 6) / 2
                height: 26
                textSize: 10
                iconSize: 12
                icon: "refresh-cw"
                label: errorRoot.retryText
                primary: true
                onClicked: errorRoot.retryClicked()
            }
        }
    }
}
