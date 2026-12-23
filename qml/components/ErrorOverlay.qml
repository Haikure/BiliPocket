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
    cardWidth: Theme.wide ? 380 : Theme.px(236)
    contentPadding: Theme.py(11)
    cardBorderColor: Theme.withAlpha(Theme.error, 0.36)

    Column {
        width: parent.width
        spacing: Theme.py(9)

        Row {
            width: parent.width
            spacing: Theme.px(8)

            Rectangle {
                id: errIconBox
                width: Theme.py(24)
                height: Theme.py(24)
                radius: Theme.px(7)
                color: Theme.withAlpha(Theme.error, 0.14)
                border.color: Theme.withAlpha(Theme.error, 0.3)
                border.width: 1
                anchors.verticalCenter: parent.verticalCenter

                Components.Glyph {
                    anchors.centerIn: parent
                    width: Theme.py(14)
                    name: "alert-triangle"
                    ink: Theme.error
                }
            }

            Text {
                width: Math.max(0, parent.width - errIconBox.width - parent.spacing)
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
            spacing: Theme.px(6)

            Components.Action {
                objectName: "errorOverlayDismiss"
                width: (parent.width - parent.spacing) / 2
                height: Theme.py(26)
                textSize: Theme.fontNormal
                label: errorRoot.dismissText
                ink: Theme.textSecondary
                color: pressed ? Theme.border : Theme.bgTertiary
                border.color: Theme.border
                onClicked: errorRoot.dismissed()
            }

            Components.Action {
                objectName: "errorOverlayRetry"
                width: (parent.width - parent.spacing) / 2
                height: Theme.py(26)
                textSize: Theme.fontNormal
                iconSize: Theme.px(12)
                icon: "refresh-cw"
                label: errorRoot.retryText
                primary: true
                onClicked: errorRoot.retryClicked()
            }
        }
    }
}
