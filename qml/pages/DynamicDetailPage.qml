import QtQuick 2.12
import "../components" as Components
import "../js/ImageUrl.js" as ImageUrl
import ".."

Rectangle {
    id: detailPage
    width: Theme.screenW
    height: Theme.screenH
    color: Theme.bgPrimary
    clip: true

    property var controller: null
    property var dynamicData: ({})
    property string fullscreenImageUrl: ""
    property bool imageFullscreenVisible: false
    property bool imageOpenPending: false
    onVisibleChanged: if (!visible) imageOpenPending = false

    signal backClicked()
    signal homeRequested()
    signal videoSelected(string bvid)
    signal upRequested(var mid)
    signal commentsRequested(var context)

    function value(key, fallback) {
        if (!dynamicData) return fallback
        var v = dynamicData[key]
        return (v === undefined || v === null) ? fallback : v
    }

    function asArray(value) {
        if (!value) return []
        if (value.length === undefined) return []
        var arr = []
        for (var i = 0; i < value.length; ++i) {
            if (value[i]) arr.push(value[i])
        }
        return arr
    }

    function commentContext() {
        var oid = String(value("commentOid", "") || "").trim()
        var type = Number(value("commentType", 0) || 0)
        if ((oid.length === 0 || oid === "0") && Number(value("majorAid", 0) || 0) > 0) {
            oid = String(value("majorAid", 0))
            type = 1
        }
        if ((oid.length === 0 || oid === "0") && Number(value("origAid", 0) || 0) > 0) {
            oid = String(value("origAid", 0))
            type = 1
        }
        return {
            oid: oid,
            type: type,
            key: oid.length > 0 && oid !== "0" && type > 0
                 ? "dynamic:" + value("idStr", "") + ":" + type + ":" + oid : "",
            title: titleText || bodyText || "动态评论",
            bvid: openBvid
        }
    }

    function openComments() {
        var ctx = commentContext()
        if (String(ctx.oid || "").length > 0 && ctx.oid !== "0" && ctx.type > 0) {
            detailPage.commentsRequested(ctx)
        } else if (controller) {
            controller.toastMessage("暂不支持查看该动态评论")
        }
    }

    function picturePreviewSource(url) {
        return Theme.wide ? ImageUrl.sizedProviderSource(url, 640, 340) : ImageUrl.previewSource(url)
    }

    function openPicture(url) {
        var original = ImageUrl.originalUrl(url)
        if (!original) return
        if (controller) controller.toastMessage("正在打开图片...")
        if (controller && typeof imageViewer !== "undefined" && imageViewer) {
            imageOpenPending = true
            controller.viewer.prepareImageForViewer(original, picturePreviewSource(url), Qt.size(Math.round(Theme.screenW), Math.round(Theme.screenH)))
            return
        }
        fullscreenImageUrl = original
        imageFullscreenVisible = !!fullscreenImageUrl
    }

    function openSystemImageViewer(localPath) {
        if (!localPath) return
        if (typeof imageViewer !== "undefined" && imageViewer) {
            imageViewer.open(localPath)
            id_pop_container.show("qrc:/qml/audiopages/FileManagerImageViewer.qml")
        } else {
            fullscreenImageUrl = localPath
            imageFullscreenVisible = true
        }
    }

    function displayPictures() {
        var pics = asArray(value("pictures", []))
        var cover = value("majorCover", "")
        if (pics.length === 0 && cover && !value("isVideo", false)) pics.push(cover)
        return pics
    }

    readonly property string titleText: value("majorTitle", "")
    readonly property string bodyText: value("text", "")
    readonly property string openBvid: value("majorBvid", "") || value("origBvid", "")
    readonly property var pictureItems: displayPictures()

    Components.TitleBar {
        id: titleBar
        title: value("isArticle", false) ? "文章详情" : "动态详情"
        showBack: true
        anchors.top: parent.top
        onBackClicked: {
            if (detailPage.imageFullscreenVisible) {
                detailPage.imageFullscreenVisible = false
                detailPage.fullscreenImageUrl = ""
                return
            }
            detailPage.backClicked()
        }
        onHomeClicked: detailPage.homeRequested()
    }

    Flickable {
        id: flick
        anchors.top: titleBar.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        contentHeight: Math.max(height, contentColumn.childrenRect.height + Theme.spacingMedium)
        boundsBehavior: Flickable.StopAtBounds
        clip: true

        Column {
            id: contentColumn
            width: Theme.wide ? Math.min(flick.width - Theme.px(24), 660) : Math.max(0, flick.width - 12)
            anchors.horizontalCenter: parent.horizontalCenter
            y: Theme.py(6)
            spacing: Theme.py(6)

            Row {
                width: parent.width
                height: Theme.py(24)
                spacing: Theme.px(6)

                Rectangle {
                    id: authorAvatar
                    width: Theme.py(22)
                    height: Theme.py(22)
                    radius: height / 2
                    anchors.verticalCenter: parent.verticalCenter
                    color: Theme.bgTertiary
                    clip: true

                    // 圆形裁剪由 image provider 的 round/ 前缀完成，无需 OpacityMask
                    Image {
                        id: authorAvatarImage
                        anchors.fill: parent
                        sourceSize: Qt.size(48, 48)
                        source: {
                            var s = String(value("authorFace", "") || "")
                            if (!s) return ""
                            if (s.indexOf("image://") === 0 || s.indexOf("data:image/") === 0) return s
                            return "image://bili/round/size/48x48/" + encodeURIComponent(s)
                        }
                        fillMode: Image.PreserveAspectCrop
                        asynchronous: true
                        smooth: true
                    }

                    MouseArea {
                        anchors.fill: parent
                        anchors.margins: -Theme.px(4)
                        enabled: Number(value("authorMid", 0) || 0) > 0
                        onClicked: detailPage.upRequested(Number(value("authorMid", 0)))
                    }
                }

                Column {
                    width: Math.max(0, parent.width - authorAvatar.width - parent.spacing)
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.py(1)

                    Text {
                        width: parent.width
                        text: value("authorName", "动态")
                        color: Theme.textPrimary
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontBody
                        font.bold: true
                        elide: Text.ElideRight
                    }

                    Text {
                        width: parent.width
                        text: (value("pubAction", "") ? value("pubAction", "") + " · " : "") + value("pubTime", "")
                        color: Theme.textTertiary
                        font.family: Theme.fontFamily
                        font.pixelSize: Theme.fontSmall
                        elide: Text.ElideRight
                    }
                }
            }

            Text {
                visible: titleText.length > 0 && titleText !== bodyText
                width: parent.width
                text: titleText
                color: Theme.textPrimary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontLarge
                font.bold: true
                wrapMode: Text.Wrap
            }

            Text {
                width: parent.width
                text: bodyText.length > 0 ? bodyText : (titleText.length > 0 ? "" : "这条动态暂时没有文字内容")
                color: Theme.textSecondary
                font.family: Theme.fontFamily
                font.pixelSize: Theme.fontMedium
                lineHeight: 1.18
                wrapMode: Text.Wrap
                visible: text.length > 0
            }

            Rectangle {
                visible: value("isForward", false) && (value("origTitle", "") || value("origSummary", ""))
                width: parent.width
                height: Math.max(Theme.py(30), forwardText.implicitHeight + Theme.py(12))
                radius: Theme.radiusSmall
                color: Theme.bgSecondary
                border.width: 1
                border.color: Theme.border

                Text {
                    id: forwardText
                    anchors.fill: parent
                    anchors.margins: Theme.px(6)
                    text: value("origTitle", "") || value("origSummary", "")
                    color: Theme.textSecondary
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontBody
                    wrapMode: Text.Wrap
                    maximumLineCount: 3
                    elide: Text.ElideRight
                }
            }

            Grid {
                visible: pictureItems.length > 0
                width: contentColumn.width
                columns: Theme.wide && pictureItems.length > 1 ? Math.min(3, pictureItems.length) : 1
                spacing: Theme.px(6)

                Repeater {
                    model: pictureItems
                    delegate: Rectangle {
                        width: parent.columns > 1
                               ? Math.max(0, (contentColumn.width - parent.spacing * (parent.columns - 1)) / parent.columns)
                               : contentColumn.width
                        height: Theme.wide && pictureItems.length > 1 ? Theme.py(112) : Theme.py(124)
                        radius: Theme.radiusSmall
                        color: Theme.bgTertiary
                        clip: true

                        Image {
                            anchors.fill: parent
                            sourceSize: Theme.wide ? Qt.size(640, 340) : Qt.size(320, 170)
                            source: ImageUrl.prioritizedSource(detailPage.picturePreviewSource(modelData), true)
                            fillMode: Image.PreserveAspectFit
                            asynchronous: true
                            smooth: true
                        }

                        MouseArea {
                            anchors.fill: parent
                            onClicked: detailPage.openPicture(modelData)
                        }
                    }
                }
            }

            Rectangle {
                visible: openBvid.length > 0
                width: parent.width
                height: Theme.py(28)
                radius: Theme.radiusSmall
                color: openVideoArea.pressed ? Theme.withAlpha(Theme.primary, 0.28)
                                             : Theme.withAlpha(Theme.primary, 0.14)
                border.width: 1
                border.color: Theme.withAlpha(Theme.primary, 0.35)

                Text {
                    anchors.centerIn: parent
                    text: "打开视频"
                    color: Theme.primary
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.fontSmall
                    font.bold: true
                }

                MouseArea {
                    id: openVideoArea
                    anchors.fill: parent
                    onClicked: detailPage.videoSelected(openBvid)
                }
            }

            Row {
                id: actionDock
                width: parent.width
                height: Theme.py(30)
                spacing: Theme.px(6)
                Item {
                    width: (parent.width - parent.spacing) / 2; height: parent.height
                    Row {
                        anchors.centerIn: parent; spacing: Theme.px(5)
                        Components.Glyph { width: Theme.px(15); name: "thumbs-up"; ink: Theme.textSecondary; anchors.verticalCenter: parent.verticalCenter }
                        Text {
                            text: "点赞 " + value("likeCountText", "0")
                            font.family: Theme.fontFamily; font.pixelSize: Theme.fontNormal
                            color: Theme.textSecondary
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                }
                Components.Action {
                    width: (parent.width - parent.spacing) / 2; height: parent.height
                    label: "评论 " + value("commentCountText", "0")
                    icon: "messages-square"
                    selected: true
                    onClicked: detailPage.openComments()
                }
            }
        }
    }

    Rectangle {
        id: dynamicFullscreenOverlay
        visible: opacity > 0
        enabled: detailPage.imageFullscreenVisible
        opacity: detailPage.imageFullscreenVisible ? 1 : 0
        anchors.fill: parent
        color: Theme.withAlpha(Theme.bgPrimary, 0.94)
        z: 100
        Behavior on opacity {
            NumberAnimation {
                duration: detailPage.imageFullscreenVisible ? 165 : 130
                easing.type: detailPage.imageFullscreenVisible ? Easing.OutQuad : Easing.InQuad
            }
        }
        onVisibleChanged: {
            if (!visible && !detailPage.imageFullscreenVisible) detailPage.fullscreenImageUrl = ""
        }

        function close() {
            detailPage.imageFullscreenVisible = false
        }

        MouseArea {
            anchors.fill: parent
            onClicked: dynamicFullscreenOverlay.close()
        }

        Image {
            anchors.fill: parent
            anchors.margins: Theme.px(8)
            scale: detailPage.imageFullscreenVisible ? 1.0 : 0.94
            Behavior on scale {
                NumberAnimation {
                    duration: detailPage.imageFullscreenVisible ? 190 : 130
                    easing.type: detailPage.imageFullscreenVisible ? Easing.OutCubic : Easing.InQuad
                }
            }
            // 大图查看：保留原图，不加 sourceSize 限制
            source: ImageUrl.prioritizedSource(ImageUrl.originalImageSource(detailPage.fullscreenImageUrl), true)
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            smooth: true
        }

        Rectangle {
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.topMargin: Theme.py(6)
            anchors.rightMargin: Theme.px(8)
            width: Theme.px(28)
            height: Theme.py(26)
            radius: Theme.px(8)
            color: dynCloseArea.pressed
                   ? Theme.border
                   : Theme.withAlpha(Theme.bgSecondary, 0.9)
            border.color: Theme.borderLight
            border.width: 1
            scale: dynCloseArea.pressed ? 0.92 : 1.0
            Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
            Behavior on color { ColorAnimation { duration: 95 } }

            Components.Glyph {
                anchors.centerIn: parent
                width: Theme.px(14)
                name: "x"
                ink: Theme.textPrimary
            }

            MouseArea {
                id: dynCloseArea
                anchors.fill: parent
                anchors.margins: -Theme.px(4)
                onClicked: dynamicFullscreenOverlay.close()
            }
        }
    }

    Connections {
        target: controller
        ignoreUnknownSignals: true
        function onCommentImageReadyForViewer(localPath) {
            if (!detailPage.visible || !detailPage.imageOpenPending) return
            detailPage.imageOpenPending = false
            detailPage.openSystemImageViewer(localPath)
        }
    }

    Components.PopupStack { id: id_pop_container }
}
