import QtQuick 2.12
import ".."

Column {
    id: state
    property string icon: "inbox"
    property string title: "暂无内容"
    property string detail: ""
    width: parent ? Math.max(0, Math.min(parent.width - Theme.px(24), Theme.px(260))) : Theme.px(200)
    spacing: Theme.py(6)
    Glyph { anchors.horizontalCenter: parent.horizontalCenter; width: Theme.px(24); name: state.icon; ink: Theme.textTertiary }
    Text {
        width: parent.width
        text: state.title
        color: Theme.textPrimary
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontMedium
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
    }
    Text {
        visible: text.length > 0
        width: parent.width
        text: state.detail
        color: Theme.textTertiary
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontNormal
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
    }
}
