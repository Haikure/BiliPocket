import QtQuick 2.12
import BiliPlugin 1.0
import "../components" as Components
import ".."

Rectangle {
    id: settingsPage
    width: Theme.screenW
    height: Math.max(0, Theme.screenH - Theme.titleBarHeight)
    anchors.fill: parent
    color: Theme.bgPrimary

    property var controller: null
    // 4=设置列表, 5=字幕设置, 6=偏好设置, 8=播放线路
    property int viewMode: 4

    signal requestSubtitleSettings()
    signal requestPreferenceSettings()
    signal requestCdnSettings()
    signal cdnViewReady()
    readonly property bool cdnReady: cdnSettingsLoader.status === Loader.Ready

    property bool restartConfirmVisible: false

    // ── 设置页 ──
    Item {
        id: settingsView
        anchors.fill: parent
        visible: viewMode === 4
        Grid {
            anchors.centerIn: parent
            width: Theme.wide ? Math.min(parent.width - Theme.px(24), 720) : Math.max(0, parent.width - 12)
            height: Math.max(0, parent.height - Theme.py(12))
            columns: 2
            spacing: Theme.px(6)
            readonly property real cardW: Math.max(0, (width - spacing) / 2)
            readonly property real cardH: Math.max(0, (height - spacing) / 2)
            Repeater {
                model: [
                    { title: "偏好设置", icon: "sliders-horizontal", hint: "播放与界面习惯", action: "preference" },
                    { title: "字幕设置", icon: "captions", hint: "样式、大小与位置", action: "subtitle" },
                    { title: "播放线路", icon: "activity", hint: "自动选择与测速", action: "cdn" },
                    { title: "刷新后端", icon: "refresh-cw", hint: "重新连接服务", action: "restart" }
                ]
                Rectangle {
                    width: parent.cardW
                    height: parent.cardH
                    radius: Theme.px(9)
                    color: entry.pressed ? Theme.bgCardHover : Theme.bgSecondary
                    border.color: Theme.border
                    scale: entry.pressed ? 0.97 : 1
                    Behavior on scale { NumberAnimation { duration: 130; easing.type: Easing.OutCubic } }
                    Column {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.leftMargin: Theme.px(10)
                        anchors.rightMargin: Theme.px(10)
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.py(6)
                        Row {
                            width: parent.width
                            spacing: Theme.px(7)
                            Components.Glyph {
                                width: Theme.px(18)
                                name: modelData.icon
                                ink: Theme.primaryLight
                                anchors.verticalCenter: parent.verticalCenter
                            }
                            Text {
                                width: Math.max(0, parent.width - Theme.px(25))
                                text: modelData.title
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontMedium
                                color: Theme.textPrimary
                                elide: Text.ElideRight
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }
                        Text {
                            width: parent.width
                            text: modelData.hint
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontBody
                            color: Theme.textTertiary
                            elide: Text.ElideRight
                        }
                    }
                    MouseArea {
                        id: entry
                        anchors.fill: parent
                        onClicked: {
                            if (modelData.action === "subtitle") settingsPage.requestSubtitleSettings()
                            else if (modelData.action === "preference") settingsPage.requestPreferenceSettings()
                            else if (modelData.action === "cdn") settingsPage.requestCdnSettings()
                            else settingsPage.restartConfirmVisible = true
                        }
                    }
                }
            }
        }
    }

    Loader {
        id: cdnSettingsLoader
        objectName: "cdnSettingsLoader"
        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.topMargin: Theme.spacingSmall
        anchors.bottomMargin: Theme.spacingSmall
        width: Theme.wide ? Math.min(parent.width - Theme.px(24), 680) : Math.max(0, parent.width - Theme.spacingSmall * 2)
        property bool initialized: false
        asynchronous: true
        active: initialized || (settingsPage.visible && settingsPage.viewMode === 8)
        visible: settingsPage.visible && settingsPage.viewMode === 8 && status === Loader.Ready
        onLoaded: {
            initialized = true
            settingsPage.cdnViewReady()
        }
        sourceComponent: Components.CdnSettingsView {
            playback: settingsPage.controller ? settingsPage.controller.playback : null
        }
    }

    Components.ListSkeleton {
        anchors.fill: cdnSettingsLoader
        variant: "settingsList"
        count: 3
        visible: settingsPage.visible && settingsPage.viewMode === 8 && cdnSettingsLoader.status !== Loader.Ready
    }

    // ── 偏好设置 ──
    Item {
        id: preferenceSettingsView
        anchors.fill: parent
        visible: viewMode === 6

        Flickable {
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.topMargin: Theme.spacingSmall
            anchors.bottomMargin: Theme.spacingSmall
            width: Theme.wide ? Math.min(parent.width - Theme.px(24), 760) : Math.max(0, parent.width - Theme.spacingSmall * 2)
            contentHeight: preferenceSettingsGrid.height
            clip: true
            boundsBehavior: Flickable.DragOverBounds

            Grid {
                id: preferenceSettingsGrid
                width: parent.width
                columns: Theme.wide ? 2 : 1
                spacing: Theme.spacingSmall
                readonly property real itemW: columns > 1 ? Math.max(0, (width - spacing) / 2) : width

                Components.ToggleRow {
                    width: parent.itemW
                    label: "离屏占位"
                    description: "滑出屏幕后显示简洁占位，减少资源占用"
                    checked: controller ? controller.videoCardOffscreenPlaceholderEnabled : undefined
                    onToggled: { if (controller) controller.playback.setVideoCardOffscreenPlaceholderEnabled(value) }
                }

                Components.ToggleRow {
                    width: parent.itemW
                    label: "启用预加载"
                    description: "详情预热评论/字幕/推荐，UP页预取视频"
                    checked: controller ? controller.videoDetailPreloadEnabled : undefined
                    onToggled: { if (controller) controller.playback.setVideoDetailPreloadEnabled(value) }
                }

                Components.ToggleRow {
                    width: parent.itemW
                    label: "默认字幕"
                    description: "打开视频时自动选中第一个中文字幕"
                    checked: controller ? controller.defaultSubtitleEnabled : undefined
                    onToggled: { if (controller) controller.playback.setDefaultSubtitleEnabled(value) }
                }

                Components.ToggleRow {
                    width: parent.itemW
                    label: "使用嵌入播放器"
                    description: "在应用内播放，支持暂停和拖动进度"
                    checked: controller ? controller.useEmbeddedPlayer : false
                    onToggled: { if (controller) controller.playback.setUseEmbeddedPlayer(value) }
                }

                Components.ToggleRow {
                    width: parent.itemW
                    label: "优先使用MP4流"
                    description: "优先使用MP4流，不可用时回退DASH双流"
                    checked: controller ? controller.preferMp4Stream : undefined
                    onToggled: { if (controller) controller.playback.setPreferMp4Stream(value) }
                }
            }
        }
    }

    // ── 字幕设置 ──
    Item {
        id: subtitleSettingsView
        anchors.fill: parent
        visible: viewMode === 5

        Flickable {
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.topMargin: Theme.spacingSmall
            anchors.bottomMargin: Theme.spacingSmall
            width: Theme.wide ? Math.min(parent.width - Theme.px(24), 760) : Math.max(0, parent.width - Theme.spacingSmall * 2)
            contentHeight: subtitleSettingsColumn.height
            clip: true
            boundsBehavior: Flickable.DragOverBounds

            Grid {
                id: subtitleSettingsColumn
                width: parent.width
                columns: Theme.wide ? 2 : 1
                spacing: Theme.spacingSmall
                readonly property real itemW: columns > 1 ? Math.max(0, (width - spacing) / 2) : width

                function round1(v) { return Math.round(v * 10) / 10 }

                Components.StepperRow {
                    width: parent.itemW
                    label: "字体大小"
                    valueText: controller ? String(controller.subtitleFontSize) : "0"
                    onDecreased: { if (controller) controller.playback.setSubtitleFontSize(controller.subtitleFontSize - 1) }
                    onIncreased: { if (controller) controller.playback.setSubtitleFontSize(controller.subtitleFontSize + 1) }
                }

                Components.StepperRow {
                    width: parent.itemW
                    label: "字重"
                    valueWidth: Theme.px(40)
                    valueText: controller ? String(controller.subtitleWeight) : "700"
                    onDecreased: { if (controller) controller.playback.setSubtitleWeight(controller.subtitleWeight - 100) }
                    onIncreased: { if (controller) controller.playback.setSubtitleWeight(controller.subtitleWeight + 100) }
                }

                Rectangle {
                    width: parent.itemW
                    height: Theme.py(36)
                    radius: Theme.px(9)
                    color: Theme.bgSecondary
                    border.color: Theme.border
                    border.width: 1

                    Row {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.px(10)
                        anchors.rightMargin: Theme.px(6)
                        spacing: Theme.px(6)

                        Text {
                            text: "字幕颜色"
                            color: Theme.textPrimary
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontMedium
                            width: Math.max(Theme.px(56), parent.width - Theme.px(38) * 4 - Theme.px(6) * 4)
                            elide: Text.ElideRight
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        Repeater {
                            model: [
                                { key: "white", label: "白", color: "#FFFFFF" },
                                { key: "yellow", label: "黄", color: "#FFD54A" },
                                { key: "cyan", label: "青", color: "#7DD3FC" },
                                { key: "black", label: "黑", color: "#000000" }
                            ]

                            Rectangle {
                                width: Theme.px(38)
                                height: Theme.py(24)
                                radius: Theme.px(6)
                                color: controller && controller.subtitleColorPreset === modelData.key
                                       ? Theme.withAlpha(Theme.primary, 0.25)
                                       : Theme.bgTertiary
                                border.width: 1
                                border.color: controller && controller.subtitleColorPreset === modelData.key
                                              ? Theme.primary
                                              : Theme.withAlpha(Theme.primary, 0.16)
                                anchors.verticalCenter: parent.verticalCenter

                                Row {
                                    anchors.centerIn: parent
                                    spacing: Theme.px(3)

                                    Rectangle {
                                        width: Theme.px(9)
                                        height: Theme.px(9)
                                        radius: height / 2
                                        color: modelData.color
                                        border.width: modelData.key === "white" ? 1 : 0
                                        border.color: Theme.withAlpha(Theme.textPrimary, 0.4)
                                        anchors.verticalCenter: parent.verticalCenter
                                    }

                                    Text {
                                        text: modelData.label
                                        color: Theme.textPrimary
                                        font.family: Theme.fontFamily
                                        font.pixelSize: Theme.fontBody
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    onClicked: { if (controller) controller.playback.setSubtitleColorPreset(modelData.key) }
                                }
                            }
                        }
                    }
                }

                Components.ToggleRow {
                    width: parent.itemW
                    label: "描边"
                    checked: controller ? controller.subtitleOutlineEnabled : undefined
                    onToggled: { if (controller) controller.playback.setSubtitleOutlineEnabled(value) }
                }

                Components.ToggleRow {
                    width: parent.itemW
                    label: "灰底背景"
                    checked: controller ? controller.subtitleBackgroundEnabled : undefined
                    onToggled: { if (controller) controller.playback.setSubtitleBackgroundEnabled(value) }
                }

                Components.StepperRow {
                    width: parent.itemW
                    label: "背景不透明"
                    valueWidth: Theme.px(40)
                    valueText: controller ? Math.round(controller.subtitleBackgroundOpacity * 100) + "%" : "50%"
                    onDecreased: { if (controller) controller.playback.setSubtitleBackgroundOpacity((Math.round(controller.subtitleBackgroundOpacity * 10) - 1) / 10) }
                    onIncreased: { if (controller) controller.playback.setSubtitleBackgroundOpacity((Math.round(controller.subtitleBackgroundOpacity * 10) + 1) / 10) }
                }

                Components.StepperRow {
                    width: parent.itemW
                    label: "描边粗细"
                    valueText: controller ? String(controller.subtitleOutlineWidth) : "1"
                    onDecreased: { if (controller) controller.playback.setSubtitleOutlineWidth(controller.subtitleOutlineWidth - 1) }
                    onIncreased: { if (controller) controller.playback.setSubtitleOutlineWidth(controller.subtitleOutlineWidth + 1) }
                }

                Components.StepperRow {
                    width: parent.itemW
                    label: "底边距离"
                    valueText: controller ? String(controller.subtitleMarginV) : "0"
                    onDecreased: { if (controller) controller.playback.setSubtitleMarginV(controller.subtitleMarginV - 1) }
                    onIncreased: { if (controller) controller.playback.setSubtitleMarginV(controller.subtitleMarginV + 1) }
                }

                Components.StepperRow {
                    width: parent.itemW
                    label: "字间距"
                    valueWidth: Theme.px(40)
                    valueText: controller ? subtitleSettingsColumn.round1(controller.subtitleSpacing).toFixed(1) : "0.0"
                    onDecreased: { if (controller) controller.playback.setSubtitleSpacing(subtitleSettingsColumn.round1(controller.subtitleSpacing - 0.1)) }
                    onIncreased: { if (controller) controller.playback.setSubtitleSpacing(subtitleSettingsColumn.round1(controller.subtitleSpacing + 0.1)) }
                }
            }
        }
    }

    // ── 重启确认 ──
    Components.ConfirmDialog {
        id: restartConfirmDialog
        objectName: "restartConfirmDialog"
        z: 92
        open: settingsPage.restartConfirmVisible
        icon: "refresh-cw"
        title: "刷新后端服务？"
        detail: "将重新连接进程内接口与会话"
        singleLineDetail: false
        confirmText: "刷新"
        cancelText: "取消"
        onClosed: settingsPage.restartConfirmVisible = false
        onConfirmed: {
            settingsPage.restartConfirmVisible = false
            if (controller) controller.up.refreshBackend()
        }
    }
}
