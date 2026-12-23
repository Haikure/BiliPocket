// ListView.onPooled/onReused 需要 QtQuick 2.15（Qt 5.15）
import QtQuick 2.15
import QtGraphicalEffects 1.12
import ".."
import "." as Components
import "../js/ImageUrl.js" as ImageUrl

Item {
    id: card
    width: Theme.cardWidth
    height: parent.height

    property string videoTitle: ""
    property string coverUrl: ""
    property string upName: ""
    property string viewCount: ""
    property string durationText: ""
    property string bvid: ""
    property int rankIndex: 0
    // 多P视频选集角标：可直接传 partCount，也兼容外部显式 showCollection
    property int partCount: 1
    property bool showCollection: partCount > 1
    property bool showRank: false
    property bool isLastWatched: false
    property real fontScale: 1.0
    property real titleScale: 1.0
    property real subScale: 1.0
    property bool titleBold: true
    property bool imageActive: true
    property bool placeholder: false
    property bool preferOffscreenPlaceholder: false
    // 离屏占位不用绑定（绑 view.contentX 会在滚动时每帧重估），改为低频时机主动更新
    property bool offscreenPlaceholderActive: false
    readonly property bool effectivePlaceholder: placeholder || offscreenPlaceholderActive
    // 池化标记：入池后暂停加载与状态更新
    property bool _pooled: false
    // 标题与底部元信息行之间的最小间距（默认 2）
    property real infoSpacing: 2
    // 保留调用兼容；UP主行固定在卡片底部，不再使用垂直偏移。
    property real subYOffset: 0
    property string coverImageSource: ""
    property string _loadedCoverUrl: ""
    readonly property bool _coverReady: coverMediaLoader.item ? coverMediaLoader.item.ready : false

    signal clicked()

    FontMetrics { id: titleMetrics; font: titleLabel.font }
    FontMetrics { id: metadataMetrics; font: upLabel.font }
    TextMetrics { id: upNameMetrics; text: card.upName; font: upLabel.font }

    function normalizedCoverSource(url) {
        return ImageUrl.prioritizedSource(ImageUrl.sizedProviderSource(url, 320, 170), isNearViewport())
    }

    function isNearViewport() {
        var view = ListView.view
        if (!view) return true
        if (view.orientation === ListView.Vertical) {
            return y + height >= view.contentY && y <= view.contentY + view.height
        }
        return x + width >= view.contentX && x <= view.contentX + view.width
    }

    function applyCoverLoad(requested) {
        if (!imageActive || effectivePlaceholder || card._pooled || coverUrl !== requested) return
        // 同一封面已就绪（或已在加载且离开视口）时不再因 priority/ 前缀变化改写 source，避免闪一下
        if (_loadedCoverUrl === requested && coverImageSource.length > 0) {
            if (_coverReady) return
            if (!isNearViewport()) return
        }
        var nextSource = normalizedCoverSource(requested)
        if (_loadedCoverUrl === requested && coverImageSource === nextSource) return
        coverImageSource = nextSource
        _loadedCoverUrl = requested
    }

    function scheduleCoverLoad() {
        var requested = coverUrl
        var shouldLoad = imageActive && !effectivePlaceholder && !_pooled
        if (!requested) {
            coverImageSource = ""
            _loadedCoverUrl = ""
            return
        }
        if (_loadedCoverUrl.length > 0 && _loadedCoverUrl !== requested) {
            coverImageSource = ""
            _loadedCoverUrl = ""
        }
        if (!shouldLoad) return
        if (_loadedCoverUrl === requested && coverImageSource.length > 0 && _coverReady) {
            return
        }
        // 等 ListView 完成本帧 delegate 定位后再评估 isNearViewport()，避免离屏卡片误走 priority/
        Qt.callLater(function() {
            card.applyCoverLoad(requested)
        })
    }

    function updateOffscreenPlaceholder() {
        if (_pooled) return
        var next = preferOffscreenPlaceholder && !placeholder && !isNearViewport()
        if (offscreenPlaceholderActive !== next) offscreenPlaceholderActive = next
        scheduleCoverLoad()
    }

    Component.onCompleted: {
        updateOffscreenPlaceholder()
    }
    onCoverUrlChanged: scheduleCoverLoad()
    onImageActiveChanged: scheduleCoverLoad()
    onPreferOffscreenPlaceholderChanged: updateOffscreenPlaceholder()
    onPlaceholderChanged: updateOffscreenPlaceholder()
    onVisibleChanged: if (visible) updateOffscreenPlaceholder()
    onEffectivePlaceholderChanged: {
        scheduleCoverLoad()
        if (effectivePlaceholder) {
            Qt.callLater(function() {
                if (card.effectivePlaceholder && placeholderTextLoader.item) {
                    placeholderTextLoader.item.requestPaint()
                }
            })
        }
    }

    // 复用时要重估占位并重新调度封面：model 角色未变不会触发 onCoverUrlChanged
    ListView.onPooled: card._pooled = true
    ListView.onReused: {
        card._pooled = false
        card.updateOffscreenPlaceholder()
        card.scheduleCoverLoad()
    }

    // 也监听 contentX/Y：恢复滚动位置等程序化跳转不会发 movementEnded
    Connections {
        target: card.ListView.view
        function onMovementEnded() { card.updateOffscreenPlaceholder() }
        function onFlickEnded() { card.updateOffscreenPlaceholder() }
        function onContentXChanged() { if (target && !target.moving) card.updateOffscreenPlaceholder() }
        function onContentYChanged() { if (target && !target.moving) card.updateOffscreenPlaceholder() }
    }

    Rectangle {
        id: cardBg
        anchors.fill: parent
        radius: Theme.px(9)
        color: mouseArea.pressed ? Theme.bgCardHover : Theme.bgCard
        border.color: card.isLastWatched ? Theme.accent : (mouseArea.pressed ? Theme.primary : Theme.border)
        border.width: card.isLastWatched ? 2 : 1

        Behavior on border.color { ColorAnimation { duration: 80 } }
        Behavior on color { ColorAnimation { duration: 100 } }

        // 封面使用剩余高度，给两行标题和固定底部信息留足空间。
        Rectangle {
            id: coverContainer
            width: parent.width - Theme.px(4)
            height: Math.max(0, Math.min(parent.height * 0.58,
                        parent.height - titleLabel.height - metadataRow.height
                        - Math.max(0, card.infoSpacing * Theme.sv) - Theme.py(9)))
            anchors.top: parent.top
            anchors.topMargin: Theme.py(2)
            anchors.horizontalCenter: parent.horizontalCenter
            radius: Theme.px(7)
            color: Theme.bgTertiary
            clip: true

            // 骨架占位卡片不实例化 Image + OpacityMask（省掉 2 个离屏 FBO）
            Loader {
                id: coverMediaLoader
                anchors.fill: parent
                active: !card.placeholder
                sourceComponent: Component {
                    Item {
                        anchors.fill: parent
                        readonly property bool ready: coverImage.status === Image.Ready

                        Image {
                            id: coverImage
                            anchors.fill: parent
                            source: card.coverImageSource
                            sourceSize: Theme.wide ? Qt.size(320, 180) : Qt.size(210, 140)
                            cache: true
                            asynchronous: true
                            fillMode: Image.PreserveAspectCrop
                            smooth: true
                            mipmap: true
                            visible: false
                        }

                        OpacityMask {
                            anchors.fill: parent
                            source: coverImage
                            maskSource: Rectangle {
                                width: coverContainer.width
                                height: coverContainer.height
                                radius: coverContainer.radius
                                antialiasing: true
                                visible: false
                            }
                            opacity: coverImage.status === Image.Ready ? 1 : 0
                            Behavior on opacity { NumberAnimation { duration: 150 } }
                        }
                    }
                }
            }

            // 占位
            Components.Glyph {
                visible: !card._coverReady
                width: Theme.px(18)
                name: "monitor-play"
                ink: Theme.textTertiary
                opacity: 0.3
                anchors.centerIn: parent
            }

            // 时长
            Rectangle {
                visible: !effectivePlaceholder && durationText.length > 0
                anchors { right: parent.right; bottom: parent.bottom; margins: Theme.px(3) }
                width: durationLabel.width + Theme.px(8)
                height: Theme.py(14)
                radius: Theme.px(5)
                color: Theme.withAlpha(Theme.bgPrimary, 0.82)

                Text {
                    id: durationLabel
                    text: durationText
                    color: "#FFFFFF"
                    font.family: Theme.fontFamily
                    font.pixelSize: Math.max(1, Math.round(Theme.sp(9) * card.fontScale))
                    font.bold: true
                    anchors.centerIn: parent
                }
            }

            // 选集角标（多P视频）
            Rectangle {
                visible: !effectivePlaceholder && showCollection
                anchors { left: parent.left; bottom: parent.bottom; leftMargin: Theme.px(4); bottomMargin: Theme.py(4) }
                width: collectionText.implicitWidth + Theme.px(10)
                height: Theme.py(14)
                radius: Theme.px(6)
                color: Theme.withAlpha(Theme.bgPrimary, 0.76)
                border.width: 1
                border.color: Theme.withAlpha(Theme.textPrimary, 0.2)
                z: 2

                Text {
                    id: collectionText
                    text: "选集"
                    color: "#F8FAFC"
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSmall
                    font.bold: true
                    anchors.centerIn: parent
                }
            }

            // 上次观看标记
            Rectangle {
                visible: !effectivePlaceholder && card.isLastWatched
                anchors { left: parent.left; top: parent.top; margins: Theme.px(3) }
                width: lastWatchedLabel.implicitWidth + Theme.px(8)
                height: Theme.py(14)
                radius: height / 2
                color: Theme.withAlpha(Theme.accent, 0.92)
                border.width: 1
                border.color: Theme.withAlpha(Theme.textOnPrimary, 0.28)
                z: 3

                Text {
                    id: lastWatchedLabel
                    anchors.centerIn: parent
                    text: "上次"
                    color: Theme.textOnPrimary
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSmall
                    font.bold: true
                }
            }

            // 排名
            Rectangle {
                visible: !effectivePlaceholder && showRank && rankIndex > 0
                anchors { left: parent.left; top: parent.top; margins: Theme.px(3) }
                width: Theme.px(16); height: Theme.py(14)
                radius: Theme.px(3)
                color: rankIndex <= 3 ? Theme.accentDark : Theme.withAlpha(Theme.bgPrimary, 0.76)

                Text {
                    text: rankIndex
                    color: "#FFFFFF"
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontBody
                    font.bold: true
                    anchors.centerIn: parent
                }
            }
        }

        // 信息区（骨架占位：正常卡片未启用离屏占位时不创建 Canvas）
        Loader {
            id: placeholderTextLoader
            active: card.effectivePlaceholder
            visible: active
            anchors {
                top: coverContainer.bottom
                topMargin: Theme.py(4)
                left: parent.left
                right: parent.right
                leftMargin: Theme.px(5)
                rightMargin: Theme.px(5)
                bottom: parent.bottom
                bottomMargin: Theme.py(3)
            }
            sourceComponent: Component {
                SkeletonPill {
                    pills: [
                        { x: 0, y: 0, w: 0.92, h: Theme.py(8), color: Theme.withAlpha(Theme.textTertiary, 0.16) },
                        { x: 0, y: Theme.py(11), w: 0.78, h: Theme.py(8), color: Theme.withAlpha(Theme.textTertiary, 0.12) },
                        { x: 0, y: Theme.py(25), w: 0.56, h: Theme.py(7), color: Theme.withAlpha(Theme.textTertiary, 0.10) }
                    ]
                }
            }
        }

        Item {
            visible: !effectivePlaceholder
            anchors {
                top: coverContainer.bottom
                topMargin: Theme.py(4)
                left: parent.left
                right: parent.right
                leftMargin: Theme.px(5)
                rightMargin: Theme.px(5)
                bottom: parent.bottom
                bottomMargin: Theme.py(3)
            }
            // 标题
            Text {
                id: titleLabel
                width: parent.width
                height: lineHeight * 2
                text: videoTitle
                color: Theme.textPrimary
                font.family: Theme.fontFamily
                font.pixelSize: Math.max(1, Math.round(Theme.sp(10) * card.fontScale * card.titleScale))
                font.bold: titleBold
                maximumLineCount: 2
                wrapMode: Text.Wrap
                elide: Text.ElideRight
                lineHeightMode: Text.FixedHeight
                lineHeight: Math.ceil(titleMetrics.height)
            }

            // UP主固定在底部，播放量只使用名称之后的剩余宽度。
            Item {
                id: metadataRow
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: Math.ceil(metadataMetrics.height)

                Text {
                    id: upLabel
                    width: Math.min(parent.width, Math.ceil(upNameMetrics.advanceWidth))
                    height: parent.height
                    text: card.upName
                    textFormat: Text.PlainText
                    color: Theme.textSecondary
                    font.family: Theme.fontFamily
                    font.pixelSize: Math.max(1, Math.round(Theme.sp(8) * card.fontScale * card.subScale))
                    elide: Text.ElideRight
                    verticalAlignment: Text.AlignVCenter
                }

                Text {
                    anchors.right: parent.right
                    width: Math.max(0, parent.width - upLabel.width - (card.upName.length ? Theme.px(4) : 0))
                    height: parent.height
                    visible: card.viewCount.length > 0 && width >= font.pixelSize * 3
                    text: card.viewCount
                    textFormat: Text.PlainText
                    color: Theme.textTertiary
                    font.family: Theme.fontFamily
                    font.pixelSize: Math.max(1, Math.round(Theme.sp(8) * card.fontScale * card.subScale))
                    elide: Text.ElideRight
                    horizontalAlignment: Text.AlignRight
                    verticalAlignment: Text.AlignVCenter
                }
            }
        }

        MouseArea {
            id: mouseArea
            anchors.fill: parent
            enabled: !effectivePlaceholder
            onClicked: card.clicked()
        }
    }
}
