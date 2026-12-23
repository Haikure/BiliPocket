import QtQuick 2.15
import ".."
import "." as Components

ListView {
    id: cdnView
    property var playback: null
    clip: true
    model: playback ? playback.cdnOptions : []
    spacing: Theme.spacingSmall
    reuseItems: true
    cacheBuffer: 0
    boundsBehavior: Flickable.DragOverBounds

    function resultFor(id) {
        var results = playback ? playback.cdnSpeedResults : []
        for (var i = 0; i < results.length; ++i)
            if (results[i].id === id) return results[i]
        return null
    }
    function resultText(id) {
        var result = resultFor(id)
        if (!result) return ""
        if (result.status === "pending") return playback && playback.cdnSpeedTesting ? "等待测速" : "未测"
        if (result.status !== "ok") return "当前视频不可用"
        var speed = result.speed || 0
        var rate = speed >= 1024 * 1024 ? (speed / (1024 * 1024)).toFixed(1) + " MB/s"
                                      : (speed / 1024).toFixed(1) + " KB/s"
        return rate + " · 首包 " + result.firstByteMs + " ms"
    }
    onVisibleChanged: if (!visible && playback) playback.cancelCdnSpeedTest()
    Component.onDestruction: if (playback) playback.cancelCdnSpeedTest()

    header: Column {
        id: content
        width: cdnView.width
        spacing: Theme.spacingSmall
        bottomPadding: Theme.spacingSmall

        Text {
            width: parent.width
            text: "自动选择会优先检查官方备用。指定线路不可用时尝试其他线路，设置在下次打开视频时生效。"
            color: Theme.textSecondary
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontNormal
            wrapMode: Text.Wrap
        }

        Grid {
            width: parent.width
            columns: Theme.wide ? 2 : 1
            spacing: Theme.spacingSmall
            readonly property real colW: Theme.wide ? Math.max(0, (width - spacing) / 2) : width

            ToggleRow {
                width: parent.colW
                label: "音频跟随线路"
                description: "关闭后，音频始终自动选择"
                checked: cdnView.playback ? cdnView.playback.audioFollowsCdn : true
                onToggled: if (cdnView.playback) cdnView.playback.setAudioFollowsCdn(value)
            }

            StepperRow {
                width: parent.colW
                height: Theme.wide ? Theme.py(50) : Theme.py(36)
                label: "启动缓冲"
                valueWidth: Theme.px(44)
                valueText: (cdnView.playback ? cdnView.playback.networkBufferSeconds : 8) + " 秒"
                onDecreased: if (cdnView.playback) cdnView.playback.setNetworkBufferSeconds(cdnView.playback.networkBufferSeconds - 1)
                onIncreased: if (cdnView.playback) cdnView.playback.setNetworkBufferSeconds(cdnView.playback.networkBufferSeconds + 1)
            }
        }
        Text {
            width: parent.width
            text: "缓冲较少时启动更快，弱网下更容易卡顿；旧播放器保持原有缓冲方式。"
            color: Theme.textSecondary
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontNormal
            wrapMode: Text.Wrap
        }

        Rectangle {
            width: parent.width
            height: Theme.py(32)
            radius: Theme.radiusMedium
            color: speedArea.pressed ? Theme.withAlpha(Theme.primary, 0.18) : Theme.bgSecondary
            border.color: Theme.withAlpha(Theme.primary, 0.18)
            Text {
                anchors.centerIn: parent
                text: cdnView.playback && cdnView.playback.cdnSpeedTesting ? "正在测速 · 点击取消" : "测试线路速度"
                color: Theme.primary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontMedium
            }
            MouseArea {
                id: speedArea
                anchors.fill: parent
                enabled: !!cdnView.playback
                onClicked: {
                    if (cdnView.playback.cdnSpeedTesting) cdnView.playback.cancelCdnSpeedTest()
                    else cdnView.playback.testCdnSpeed()
                }
            }
        }
        Text {
            width: parent.width
            text: "测速使用当前视频或公开视频的短样本。各线路对不同视频的可用性可能不同。"
            color: Theme.textSecondary
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontNormal
            wrapMode: Text.Wrap
        }

        Text {
            width: parent.width
            visible: cdnView.playback && cdnView.playback.currentCdn.length > 0
            text: cdnView.playback ? "最近使用：" + cdnView.playback.currentCdn : ""
            color: Theme.textSecondary
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontNormal
            wrapMode: Text.Wrap
        }
    }

    delegate: Rectangle {
        objectName: "cdnOption_" + modelData.id
        width: cdnView.width
        height: Theme.py(42)
        radius: Theme.radiusMedium
        property bool selected: cdnView.playback && cdnView.playback.cdnMode === modelData.id
        color: selected ? Theme.withAlpha(Theme.primary, 0.12) : Theme.bgSecondary
        border.color: selected ? Theme.primary : Theme.withAlpha(Theme.primary, 0.12)
        Components.Glyph {
            anchors.left: parent.left
            anchors.leftMargin: Theme.px(8)
            anchors.verticalCenter: parent.verticalCenter
            width: Theme.px(15)
            name: selected ? "check" : "circle"
            ink: selected ? Theme.primaryLight : Theme.textSecondary
        }
        Column {
            anchors.left: parent.left
            anchors.leftMargin: Theme.px(28)
            anchors.right: parent.right
            anchors.rightMargin: Theme.px(8)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Theme.py(2)
            Text {
                width: parent.width
                text: modelData.label
                color: Theme.textPrimary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontMedium
                elide: Text.ElideRight
            }
            Text {
                width: parent.width
                text: cdnView.resultText(modelData.id)
                visible: text.length > 0
                color: Theme.textSecondary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontBody
                elide: Text.ElideRight
            }
        }
        MouseArea {
            anchors.fill: parent
            onClicked: if (cdnView.playback) cdnView.playback.setCdnMode(modelData.id)
        }
    }
}
