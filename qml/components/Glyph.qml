import QtQuick 2.12
import "Icons.js" as Icons
import ".."

Image {
    id: glyph
    property string name: ""
    property color ink: Theme.textPrimary
    property bool filled: false
    property color cutoutInk: Theme.textOnPrimary
    property bool spinning: false
    property real baseRotation: 0
    property real arcHead: 0
    property real arcTail: 0
    property int spinCycle: 0
    readonly property bool arcIcon: name === "loader-circle"
    readonly property real arcSweep: Math.max(10, arcHead - arcTail)

    width: Theme.px(18)
    height: width
    visible: name.length > 0
    smooth: true
    mipmap: true
    antialiasing: true
    source: !arcIcon && name.length > 0 && width > 0 ? Icons.source(name, ink, filled, cutoutInk, width) : ""
    sourceSize.width: Math.max(1, Math.ceil(width * 2))
    sourceSize.height: Math.max(1, Math.ceil(height * 2))

    Loader {
        anchors.fill: parent
        active: glyph.arcIcon
        sourceComponent: Component {
            Canvas {
                id: arc
                anchors.fill: parent
                rotation: -90
                smooth: true
                antialiasing: true
                readonly property real angle: Math.max(0, Math.min(360, glyph.arcSweep))
                onAngleChanged: requestPaint()
                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()
                onVisibleChanged: if (visible) requestPaint()
                onAvailableChanged: if (available) requestPaint()
                Connections { target: glyph; function onInkChanged() { arc.requestPaint() } }
                onPaint: {
                    var ctx = getContext("2d")
                    ctx.clearRect(0, 0, width, height)
                    if (angle <= 0 || width <= 0 || height <= 0) return
                    ctx.beginPath()
                    ctx.lineWidth = width / 12
                    ctx.lineCap = "round"
                    ctx.strokeStyle = glyph.ink
                    ctx.arc(width / 2, height / 2, width * 3 / 8, 0, angle * Math.PI / 180, false)
                    ctx.stroke()
                }
            }
        }
    }
    // Match video_plugin: the head leads, then the tail catches up.
    // 286 + 290 = 576 degrees per cycle; the 216-degree offset keeps loops continuous.
    rotation: spinning ? (spinCycle * 216 + baseRotation + arcTail) % 360 : 0
    SequentialAnimation {
        running: glyph.spinning && glyph.visible && glyph.arcIcon
        loops: Animation.Infinite
        PropertyAction { target: glyph; property: "arcHead"; value: 0 }
        PropertyAction { target: glyph; property: "arcTail"; value: 0 }
        ParallelAnimation {
            NumberAnimation {
                target: glyph; property: "baseRotation"
                from: 0; to: 286; duration: 1332
                easing.type: Easing.Linear
            }
            SequentialAnimation {
                NumberAnimation {
                    target: glyph; property: "arcHead"
                    from: 0; to: 290; duration: 666
                    easing.type: Easing.Bezier
                    easing.bezierCurve: [0.4, 0, 0.2, 1, 1, 1]
                }
                NumberAnimation {
                    target: glyph; property: "arcTail"
                    from: 0; to: 290; duration: 666
                    easing.type: Easing.Bezier
                    easing.bezierCurve: [0.4, 0, 0.2, 1, 1, 1]
                }
            }
        }
        ScriptAction { script: glyph.spinCycle = (glyph.spinCycle + 1) % 5 }
        onStopped: {
            glyph.spinCycle = 0
            glyph.baseRotation = 0
            glyph.arcHead = 0
            glyph.arcTail = 0
        }
    }
}
