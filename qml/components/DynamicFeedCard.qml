import QtQuick 2.12
import ".."
import "../js/ImageUrl.js" as ImageUrl

Item {
    id: card
    width: Theme.px(304)
    height: Math.max(Theme.py(76), Math.min(Theme.py(116), contentColumn.implicitHeight + Theme.py(14)))

    property string authorName: ""
    property string authorFace: ""
    property string pubAction: ""
    property string pubTime: ""
    property string text: ""
    property string majorTitle: ""
    property string majorCover: ""
    property string majorBvid: ""
    property string majorDurationText: ""
    property var pictures: []
    property string origSummary: ""
    property string origTitle: ""
    property string origCover: ""
    property string repostCountText: "0"
    property string commentCountText: "0"
    property string likeCountText: "0"
    property bool isVideo: false
    property bool isImage: false
    property bool isArticle: false
    property bool isLive: false
    property bool isForward: false
    property bool imageActive: true
    property bool imagesInViewport: false
    readonly property bool clickable: (isVideo && majorBvid.length > 0)
                                      || isImage || isArticle || isForward
                                      || text.length > 0 || majorTitle.length > 0
    readonly property string typeLabel: isLive ? "直播"
                                               : (isArticle ? "文章"
                                                            : (isImage ? "图文" : "动态"))
    property string avatarSource: ""
    property string coverSource: ""
    property string origCoverSource: ""
    property string _loadedAuthorFace: ""
    property string _loadedMajorCover: ""
    property string _loadedOrigCover: ""
    property bool _picturesUnlocked: false

    signal clicked(string bvid)

    // 保留同名包装，兼容既有属性绑定与外部调用
    function cdnSizedUrl(url, suffix) {
        return ImageUrl.cdnSizedUrl(url, suffix)
    }

    function cdnImageSource(url, suffix) {
        return ImageUrl.prioritizedSource(ImageUrl.cdnImageSource(url, suffix), imagesInViewport)
    }

    function avatarProviderSource(faceUrl) {
        if (!faceUrl) return ""
        var s = String(faceUrl)
        if (s.indexOf("image://") === 0 || s.indexOf("data:image/") === 0) return s
        return ImageUrl.prioritizedSource("image://bili/round/size/48x48/" + encodeURIComponent(s),
                                          card.imagesInViewport)
    }

    function syncImages() {
        // 离开页面预加载下一页或动画期间不清空已加载的图，仅推迟新图加载；
        // 且同一 URL 已 Ready 时不再因 priority/ 前缀变化改写 source 引起闪烁。
        if (!authorFace) {
            avatarSource = ""
            _loadedAuthorFace = ""
        } else {
            if (_loadedAuthorFace.length > 0 && _loadedAuthorFace !== authorFace) {
                avatarSource = ""
                _loadedAuthorFace = ""
            }
            if (imageActive && (_loadedAuthorFace !== authorFace || avatarSource.length === 0 || avatarImage.status !== Image.Ready)) {
                var nextAvatar = avatarProviderSource(authorFace)
                if (avatarSource !== nextAvatar) avatarSource = nextAvatar
                _loadedAuthorFace = authorFace
            }
        }

        if (!majorCover) {
            coverSource = ""
            _loadedMajorCover = ""
        } else {
            if (_loadedMajorCover.length > 0 && _loadedMajorCover !== majorCover) {
                coverSource = ""
                _loadedMajorCover = ""
            }
            if (imageActive && (_loadedMajorCover !== majorCover || coverSource.length === 0 || mainCoverImage.status !== Image.Ready)) {
                var nextCover = cdnImageSource(majorCover, "@320w_170h")
                if (coverSource !== nextCover) coverSource = nextCover
                _loadedMajorCover = majorCover
            }
        }

        if (!origCover) {
            origCoverSource = ""
            _loadedOrigCover = ""
        } else {
            if (_loadedOrigCover.length > 0 && _loadedOrigCover !== origCover) {
                origCoverSource = ""
                _loadedOrigCover = ""
            }
            if (imageActive && (_loadedOrigCover !== origCover || origCoverSource.length === 0 || origCoverImage.status !== Image.Ready)) {
                var nextOrig = cdnImageSource(origCover, "@320w_170h")
                if (origCoverSource !== nextOrig) origCoverSource = nextOrig
                _loadedOrigCover = origCover
            }
        }

        if (imageActive) {
            _picturesUnlocked = true
        }
    }

    function updateImagePriority() {
        var view = ListView.view
        imagesInViewport = !view || (y + height >= view.contentY && y <= view.contentY + view.height)
        syncImages()
    }
    Component.onCompleted: updateImagePriority()
    onYChanged: updateImagePriority()
    onHeightChanged: updateImagePriority()
    onImageActiveChanged: syncImages()
    onAuthorFaceChanged: syncImages()
    onMajorCoverChanged: syncImages()
    onOrigCoverChanged: syncImages()
    onPicturesChanged: {
        if (!imageActive) _picturesUnlocked = false
        syncImages()
    }
    Connections {
        target: card.ListView.view
        function onMovementEnded() { card.updateImagePriority() }
        function onContentYChanged() {
            if (target && !target.moving) card.updateImagePriority()
        }
    }

    function pictureAt(i) {
        if (!pictures || pictures.length <= i) return ""
        return pictures[i]
    }

    Rectangle {
        id: bg
        anchors.fill: parent
        radius: Theme.px(9)
        color: cardArea.pressed && card.clickable ? Theme.bgCardHover : Theme.bgCard
        border.width: 1
        border.color: Theme.border

        Behavior on color { ColorAnimation { duration: Theme.animFast } }
        Behavior on border.color { ColorAnimation { duration: Theme.animFast } }

        Column {
            id: contentColumn
            anchors.fill: parent
            anchors.margins: Theme.px(6)
            spacing: Theme.py(3)

            Row {
                width: parent.width
                height: Theme.py(15)
                spacing: Theme.px(4)

                Rectangle {
                    id: avatarBox
                    width: Theme.py(14)
                    height: Theme.py(14)
                    radius: height / 2
                    anchors.verticalCenter: parent.verticalCenter
                    color: Theme.bgTertiary
                    clip: true
                    Glyph {
                        anchors.centerIn: parent
                        width: Theme.py(10); name: "user-round"; ink: Theme.textTertiary
                        visible: avatarImage.status !== Image.Ready
                    }
                    Image {
                        id: avatarImage
                        anchors.fill: parent
                        // 圆形裁剪由 image provider 的 round/ 前缀完成，无需 OpacityMask
                        source: card.avatarSource
                        sourceSize: Qt.size(48, 48)
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        smooth: true
                    }
                }

                Text {
                    width: Math.max(Theme.px(50), parent.width - avatarBox.width - pubTimeLabel.width - parent.spacing * 2)
                    anchors.verticalCenter: parent.verticalCenter
                    text: card.authorName || "动态"
                    color: Theme.textPrimary
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontBody
                    font.bold: true
                    elide: Text.ElideRight
                    maximumLineCount: 1
                }

                Text {
                    id: pubTimeLabel
                    width: Theme.wide ? Theme.px(120) : Theme.px(88)
                    anchors.verticalCenter: parent.verticalCenter
                    text: (card.pubAction ? card.pubAction + " · " : "") + card.pubTime
                    color: Theme.textTertiary
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSmall
                    elide: Text.ElideRight
                    horizontalAlignment: Text.AlignRight
                    maximumLineCount: 1
                }
            }

            Row {
                width: parent.width
                spacing: Theme.px(5)

                Column {
                    width: parent.width - (mediaBox.visible ? mediaBox.width + parent.spacing : 0)
                    spacing: Theme.py(3)

                    Text {
                        width: parent.width
                        text: card.text || card.majorTitle || card.origSummary || "这条动态暂时没有文字内容"
                        color: Theme.textPrimary
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontNormal
                        lineHeight: 1.08
                        wrapMode: Text.Wrap
                        maximumLineCount: 2
                        elide: Text.ElideRight
                    }

                    Rectangle {
                        visible: card.isForward && (card.origSummary.length > 0 || card.origTitle.length > 0)
                        width: parent.width
                        height: Theme.py(18)
                        radius: Theme.radiusSmall
                        color: Theme.withAlpha(Theme.bgTertiary, 0.72)
                        border.width: 1
                        border.color: Theme.withAlpha(Theme.borderLight, 0.45)

                        Row {
                            anchors.fill: parent
                            anchors.margins: Theme.py(3)
                            spacing: Theme.px(4)
                            Rectangle {
                                visible: card.origCover.length > 0
                                width: Theme.py(12)
                                height: Theme.py(12)
                                radius: Theme.px(3)
                                color: Theme.bgSecondary
                                clip: true
                                Image {
                                    id: origCoverImage
                                    anchors.fill: parent
                                    source: card.origCoverSource
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                }
                            }
                            Text {
                                width: parent.width - (card.origCover.length > 0 ? Theme.py(12) + parent.spacing : 0)
                                anchors.verticalCenter: parent.verticalCenter
                                text: card.origTitle || card.origSummary
                                color: Theme.textSecondary
                                font.family: Theme.fontFamily
                                font.pixelSize: Theme.fontSmall
                                elide: Text.ElideRight
                                maximumLineCount: 1
                            }
                        }
                    }

                    Row {
                        width: parent.width
                        height: Theme.py(12)
                        spacing: Theme.px(8)
                        Repeater {
                            model: [
                                { icon: "share-2", count: card.repostCountText },
                                { icon: "messages-square", count: card.commentCountText },
                                { icon: "thumbs-up", count: card.likeCountText }
                            ]
                            Row {
                                spacing: Theme.px(3)
                                Glyph { width: Theme.py(10); name: modelData.icon; ink: Theme.textTertiary; anchors.verticalCenter: parent.verticalCenter }
                                Text {
                                    text: modelData.count; color: Theme.textTertiary
                                    font.family: Theme.fontFamily; font.pixelSize: Theme.fontSmall
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    id: mediaBox
                    visible: card.majorCover.length > 0 || (card.pictures && card.pictures.length > 0)
                    width: card.isVideo ? Theme.px(72) : Theme.px(58)
                    height: card.isVideo ? Theme.py(42) : Theme.py(38)
                    radius: Theme.radiusSmall
                    color: Theme.bgTertiary
                    clip: true

                    Image {
                        id: mainCoverImage
                        visible: card.majorCover.length > 0 || card.isVideo
                        anchors.fill: parent
                        source: card.coverSource
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        smooth: true
                    }

                    Row {
                        visible: !card.isVideo && card.pictures && card.pictures.length > 1
                        anchors.fill: parent
                        spacing: 1
                        Repeater {
                            model: Math.min(3, card.pictures ? card.pictures.length : 0)
                            Rectangle {
                                width: (mediaBox.width - 2) / Math.min(3, card.pictures ? card.pictures.length : 1)
                                height: mediaBox.height
                                color: Theme.bgSecondary
                                clip: true
                                Image {
                                    anchors.fill: parent
                                    source: (card.imageActive || card._picturesUnlocked) ? card.cdnImageSource(card.pictureAt(index), "@320w_170h") : ""
                                    fillMode: Image.PreserveAspectCrop
                                    asynchronous: true
                                    smooth: true
                                }
                            }
                        }
                    }

                    Rectangle {
                        visible: card.isVideo && card.majorDurationText.length > 0
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.margins: Theme.px(2)
                        width: durationText.implicitWidth + Theme.px(6)
                        height: Theme.py(12)
                        radius: Theme.px(3)
                        color: "#CC000000"
                        Text {
                            id: durationText
                            anchors.centerIn: parent
                            text: card.majorDurationText
                            color: "#FFFFFF"
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontTiny
                            font.bold: true
                        }
                    }

                    Rectangle {
                        visible: !card.isVideo && card.typeLabel.length > 0
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.margins: Theme.px(2)
                        width: typeText.implicitWidth + Theme.px(6)
                        height: Theme.py(12)
                        radius: Theme.px(3)
                        color: Theme.withAlpha(card.isLive ? Theme.accent : Theme.primary, 0.88)
                        Text {
                            id: typeText
                            anchors.centerIn: parent
                            text: card.typeLabel
                            color: Theme.textOnPrimary
                            font.family: Theme.fontFamily
                            font.pixelSize: Theme.fontTiny
                            font.bold: true
                        }
                    }
                }
            }
        }
    }

    MouseArea {
        id: cardArea
        anchors.fill: parent
        anchors.margins: -2
        onClicked: {
            if (!card.clickable) return
            card.clicked(card.isVideo ? card.majorBvid : "")
        }
    }

    scale: cardArea.pressed && card.clickable ? 0.985 : 1.0
    Behavior on scale { NumberAnimation { duration: 80 } }
}
