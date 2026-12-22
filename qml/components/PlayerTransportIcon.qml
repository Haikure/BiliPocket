import QtQuick 2.15
import ".."

Item {
    id: icon
    // -1: backward, 0: play/pause, 1: forward.
    property int direction: 0
    property bool playing: false
    Glyph {
        anchors.centerIn: parent
        width: 20
        name: icon.direction < 0 ? "rewind" : icon.direction > 0 ? "fast-forward" : icon.playing ? "pause" : "play"
        ink: Theme.textOnPrimary
    }
}
