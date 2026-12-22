import QtQuick 2.12
import BiliPlugin 1.0
import "../components" as Components
import ".."

Rectangle {
    id: searchPage
    width: 320
    height: 170
    color: Theme.bgPrimary

    property var controller: null
    // 由 main.qml 传入，用于跨页面（即使 SearchPage 被销毁重建也能恢复滚动位置）
    property var rootRef: null

    signal backClicked()
    signal homeRequested()
    signal videoSelected(string bvid)

    // 虚拟键盘弹层
    Components.VirtualKeyboardInput {
        id: searchKeyboard
        objectName: "from_SearchPage.qml"
        onAccepted: {
            searchInput.text = content.trim()
            if (searchInput.text.length > 0) doSearch()
        }
    }

    // ═══════════════════════════════════════════════════════════
    // 搜索栏
    // ═══════════════════════════════════════════════════════════
    Item {
        id: searchBar
        width: parent.width
        height: 38
        z: 10

        Components.Action {
            id: searchBack
            x: 8; y: 3; width: 31; height: 30; radius: 15
            icon: "chevron-left"
            onClicked: searchPage.backClicked()
            Accessible.name: "返回"
        }
        Components.HomeButton {
            id: searchHome
            anchors.right: parent.right; anchors.rightMargin: 7
            y: 3; height: 30
            onClicked: searchPage.homeRequested()
        }
        Components.Action {
            id: searchSubmit
            anchors.right: searchHome.left; anchors.rightMargin: 5
            y: 3; width: 48; height: 30
            primary: true
            label: "搜索"
            onClicked: searchPage.doSearch()
        }
        Rectangle {
            id: searchInputBox
            anchors.left: searchBack.right; anchors.leftMargin: 6
            anchors.right: searchSubmit.left; anchors.rightMargin: 5
            y: 3; height: 30; radius: 8
            color: Theme.bgSecondary
            border.color: searchInputArea.pressed ? Theme.accentLine : Theme.border
            Behavior on border.color { ColorAnimation { duration: 100 } }

            Components.Glyph { x: 9; anchors.verticalCenter: parent.verticalCenter; width: 14; name: "search"; ink: Theme.textTertiary }
            Text {
                id: displayText
                x: 29; width: parent.width - x - (searchInput.text.length ? 27 : 6)
                anchors.verticalCenter: parent.verticalCenter
                text: searchInput.text.length ? searchInput.text : "搜索视频、UP主"
                color: searchInput.text.length ? Theme.textPrimary : Theme.textTertiary
                font.family: Theme.fontFamily
                font.pixelSize: 11
                elide: Text.ElideRight
            }
            TextInput { id: searchInput; visible: false }
            MouseArea {
                id: searchInputArea
                anchors.fill: parent
                anchors.rightMargin: searchInput.text.length ? 26 : 0
                onClicked: searchKeyboard.open(searchInput.text)
            }
            Components.Action {
                visible: searchInput.text.length > 0
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                width: 26; height: 28
                flat: true; icon: "x"; iconSize: 12
                ink: Theme.textSecondary
                onClicked: { searchInput.text = ""; searchPage.showResults = false }
                Accessible.name: "清除关键词"
            }
        }
    }

    // ═══════════════════════════════════════════════════════════
    // 搜索逻辑
    // ═══════════════════════════════════════════════════════════
    property bool showResults: false
    property real viewOffsetX: 0
    readonly property bool pageTransitionActive: rootRef ? rootRef._animating : false

    NumberAnimation {
        id: searchViewTransition
        target: searchPage
        property: "viewOffsetX"
        to: 0
        duration: Theme.animNormal
        easing.type: Easing.OutCubic
    }

    function playSearchViewTransition(forward) {
        searchViewTransition.stop()
        viewOffsetX = forward ? 12 : -12
        searchViewTransition.from = viewOffsetX
        searchViewTransition.start()
    }
    property bool hotAreaAttached: false
    property bool hotSearchRequested: false
    property bool imagesUnlocked: false
    readonly property bool resultImagesActive: visible && showResults && imagesUnlocked

    function syncImagesUnlocked() {
        if (visible && !pageTransitionActive) imagesUnlocked = true
        else if (!visible) imagesUnlocked = false
    }
    property real savedResultContentX: (rootRef && rootRef.searchSavedResultX > 0) ? rootRef.searchSavedResultX : 0

    onSavedResultContentXChanged: {
        if (rootRef) rootRef.searchSavedResultX = savedResultContentX
    }

    // 上一次 count 变化前的条目数：用于区分“新搜索首批结果”与“加载更多追加”
    property int lastResultCountForRestore: 0

    function restoreSearchPosition() {
        if (!showResults) return;
        if (searchResultList.count <= 0) return;
        if (savedResultContentX <= 0) return;
        // 恢复滚动位置：双重延后，防止 visible/size/model 变化触发布局后覆盖 contentX
        Qt.callLater(function() {
            searchResultList.contentX = savedResultContentX;
            Qt.callLater(function() {
                searchResultList.contentX = savedResultContentX;
            });
        });
    }

    function doSearch() {
        var kw = searchInput.text.trim();
        if (kw.length === 0) return;
        var searchModel = controller ? controller.search.searchModel() : null;
        if (searchModel && searchModel.keyword === kw && searchModel.count > 0) {
            showResults = true;
            restoreSearchPosition();
            return;
        }
        savedResultContentX = 0;
        searchResultList.contentX = 0;
        if (controller) controller.search.search(kw);
        showResults = true;
    }

    // ═══════════════════════════════════════════════════════════
    // 热搜列表
    // ═══════════════════════════════════════════════════════════
    Flickable {
        id: hotSearchArea
        visible: !showResults
        transform: Translate { x: searchPage.viewOffsetX }
        anchors {
            top: searchBar.bottom
            bottom: parent.bottom
            left: parent.left
            right: parent.right
            topMargin: 4
            leftMargin: 8
            rightMargin: 8
            bottomMargin: 4
        }
        contentHeight: hotSearchCol.height
        clip: true
        flickableDirection: Flickable.VerticalFlick
        boundsBehavior: Flickable.StopAtBounds

        Column {
            id: hotSearchCol
            width: parent.width
            spacing: 2

            // ─────────────────────────────────────
            // 搜索历史
            // ─────────────────────────────────────
            Column {
                id: historyColumn
                width: parent.width
                spacing: 2
                visible: searchInput.text.length === 0 && historyRepeater.count > 0

                // 历史记录标题
                Item {
                    width: parent.width
                    height: 24
                
                    Row {
                        anchors.left: parent.left
                        anchors.leftMargin: 4
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 4
                
                        Components.Glyph { width: 14; name: "history"; ink: Theme.primaryLight; anchors.verticalCenter: parent.verticalCenter }
                        Text {
                            text: "搜索历史"
                            color: Theme.textSecondary
                            font.family: Theme.fontFamily
                            font.pixelSize: 12
                            font.weight: Font.DemiBold
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                
                    Rectangle {
                        id: clearHistoryBtn
                        anchors.right: parent.right
                        anchors.rightMargin: 4
                        anchors.verticalCenter: parent.verticalCenter
                        height: 18
                        width: clearHistoryText.implicitWidth + 10
                        radius: 9
                        visible: historyRepeater.count > 0
                        color: clearHistoryArea.pressed
                               ? Theme.bgCardHover : Theme.bgSecondary
                
                        Row {
                            id: clearHistoryText
                            anchors.centerIn: parent
                            spacing: 3
                            Components.Glyph { width: 12; name: "trash-2"; ink: Theme.textSecondary; anchors.verticalCenter: parent.verticalCenter }
                            Text { text: "清空"; color: Theme.textSecondary; font.family: Theme.fontFamily; font.pixelSize: 9; anchors.verticalCenter: parent.verticalCenter }
                        }
                
                        MouseArea {
                            id: clearHistoryArea
                            anchors.fill: parent
                            anchors.margins: -4
                            onClicked: {
                                if (controller) controller.search.clearSearchHistory()
                            }
                        }
                    }
                }

                // 历史记录项 (横向流动布局)
                Flow {
                    width: parent.width
                    spacing: 6
                    
                    Repeater {
                        id: historyRepeater
                        model: controller ? controller.search.searchHistoryModel() : null

                        Rectangle {
                            height: 24
                            width: historyText.implicitWidth + 22 + (historyItemArea.pressed ? 12 : 0)
                            radius: 8
                            color: historyItemArea.deleteArmed
                                   ? Theme.withAlpha(Theme.error, 0.13)
                                   : (historyItemArea.pressed ? Theme.bgCardHover : Theme.bgSecondary)
                            border.width: 1
                            border.color: historyItemArea.deleteArmed ? Theme.withAlpha(Theme.error, 0.35) : Theme.border
                            scale: historyItemArea.pressed ? 0.96 : 1.0

                            Behavior on width { NumberAnimation { duration: 100 } }
                            Behavior on scale { NumberAnimation { duration: 80 } }
                            Behavior on color { ColorAnimation { duration: 80 } }
                            Behavior on border.color { ColorAnimation { duration: 80 } }

                            Row {
                                anchors.centerIn: parent
                                spacing: 4

                                Text {
                                    id: historyText
                                    text: model.display
                                    color: Theme.textSecondary
                                    font.family: Theme.fontFamily
                                    font.pixelSize: 12
                                }

                                Components.Glyph {
                                    visible: historyItemArea.deleteArmed
                                    width: 12
                                    name: historyItemArea.deleteArmed ? "trash-2" : ""
                                    ink: Theme.error
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                            }

                            MouseArea {
                                id: historyItemArea
                                anchors.fill: parent
                                pressAndHoldInterval: 550
                                property bool longPressed: false
                                property bool deleteArmed: false
                                onPressed: {
                                    longPressed = false;
                                    deleteArmed = false;
                                }
                                onReleased: {
                                    var inside = mouse.x >= 0 && mouse.x <= width && mouse.y >= 0 && mouse.y <= height;
                                    if (deleteArmed && inside && controller) {
                                        controller.search.removeSearchHistory(model.display);
                                    }
                                    deleteArmed = false;
                                }
                                onCanceled: deleteArmed = false
                                onClicked: {
                                    if (longPressed) return;
                                    searchInput.text = model.display;
                                    doSearch();
                                }
                                onPressAndHold: {
                                    longPressed = true;
                                    deleteArmed = true;
                                }
                            }
                        }
                    }
                }
            }

            // ─────────────────────────────────────
            // 热搜榜
            // ─────────────────────────────────────
            // 标题
            Row {
                spacing: 4
                leftPadding: 4
                bottomPadding: 2

                Components.Glyph { width: 14; name: "flame"; ink: Theme.accent; anchors.verticalCenter: parent.verticalCenter }
                Text {
                    text: "热搜榜"
                    color: Theme.textSecondary
                    font.family: Theme.fontFamily
                    font.pixelSize: 12
                    font.weight: Font.DemiBold
                }
            }

            Components.ListSkeleton {
                id: hotSearchSkeleton
                width: hotSearchCol.width
                height: 112
                variant: "hotSearch"
                count: 4
                visible: hotSearchRepeater.count === 0
                         && (!searchPage.hotAreaAttached || !searchPage.hotSearchRequested || (controller && controller.isLoading))
            }

            // 热搜项目
            Repeater {
                id: hotSearchRepeater
                model: searchPage.hotAreaAttached && controller ? controller.search.hotSearchModel() : null

                Rectangle {
                    width: hotSearchCol.width
                    height: 26
                    radius: 6
                    color: hotItemArea.pressed
                    ? Theme.bgCardHover
                    : "transparent"

                    Behavior on color {
                        ColorAnimation { duration: 80 }
                    }

                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                        anchors.leftMargin: 6
                        spacing: 10

                        // 排名标签
                        Rectangle {
                            id: rankBadge
                            readonly property color rankColor: index === 0 ? "#FF6B6B"
                                                               : index === 1 ? "#FFA94D"
                                                               : index === 2 ? "#FFD43B"
                                                               : Theme.textTertiary
                            width: 18
                            height: 18
                            radius: 4
                            anchors.verticalCenter: parent.verticalCenter
                            color: index < 3 ? Theme.withAlpha(rankColor, 0.16) : Theme.bgSecondary

                            Text {
                                anchors.centerIn: parent
                                text: (index + 1).toString()
                                color: rankBadge.rankColor
                                font.family: Theme.fontFamily
                                font.pixelSize: 10
                                font.weight: Font.Bold
                            }
                        }

                        // 关键词
                        Text {
                            text: model.keyword || ""
                            color: Theme.textPrimary
                            font.family: Theme.fontFamily
                            font.pixelSize: 11
                            elide: Text.ElideRight
                            width: hotSearchCol.width - 44
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }

                    MouseArea {
                        id: hotItemArea
                        anchors.fill: parent
                        onClicked: {
                            searchInput.text = model.keyword;
                            doSearch();
                        }
                    }
                }
            }
        }
    }

    // ═══════════════════════════════════════════════════════════
    // 搜索结果
    // ═══════════════════════════════════════════════════════════
    Components.LoadMoreListView {
        id: searchResultList
        visible: showResults
        transform: Translate { x: searchPage.viewOffsetX }
        anchors {
            top: searchBar.bottom
            bottom: parent.bottom
            left: parent.left
            right: parent.right
            margins: 6
        }
        model: controller ? controller.search.searchModel() : null
        spacing: 10
        boundsBehavior: Flickable.StopAtBounds
        // 守卫用 controller.isLoading，而非 model.loading
        loading: controller ? controller.isLoading : false

        delegate: Components.VideoCardCompact {
            height: searchResultList.height
            videoTitle: model.title || ""
            coverUrl: model.pic || ""
            imageActive: searchPage.resultImagesActive
            preferOffscreenPlaceholder: controller && controller.videoCardOffscreenPlaceholderEnabled
            upName: model.ownerName || ""
            viewCount: model.views || ""
            durationText: model.durationText || ""
            bvid: model.bvid || ""
            partCount: model.partCount || 1

            // 标题稍微更小 + 标题与 UP 信息间距更小
            titleScale: 0.95
            infoSpacing: 0.5

            onClicked: {
                searchPage.savedResultContentX = searchResultList.contentX
                searchPage.videoSelected(bvid)
            }
        }

        Row {
            visible: showResults
                     && controller
                     && controller.search.searchModel()
                     && controller.search.searchModel().loading
                     && searchResultList.count === 0
            anchors.left: parent.left
            anchors.leftMargin: 2
            anchors.verticalCenter: parent.verticalCenter
            spacing: 10
            Repeater {
                model: 3
                Components.VideoCardCompact {
                    height: searchResultList.height
                    placeholder: true
                            titleScale: 0.95
                    infoSpacing: 0.5
                }
            }
        }

        onLoadMoreRequested: if (controller) controller.search.searchMore()

        onCountChanged: {
            // 仅当“新搜索首批结果”到达（上一次 count 为 0）时才恢复滚动位置；
            // 加载更多是向后追加，恢复会把 contentX 强制拉回旧值
            if (searchPage.showResults
                    && searchResultList.count > 0
                    && searchPage.lastResultCountForRestore <= 0) {
                searchPage.restoreSearchPosition();
            }
            searchPage.lastResultCountForRestore = searchResultList.count;
        }

        // ── 空状态提示 ──
        Column {
            visible: searchResultList.count === 0
            && showResults
            && controller
            && !controller.isLoading
            anchors.centerIn: parent
            spacing: 6

            Components.Glyph {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 24
                name: "inbox"
                ink: Theme.textTertiary
                opacity: 0.4
            }

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: {
                    var sm = controller ? controller.search.searchModel() : null;
                    if (sm && sm.errorMessage) return sm.errorMessage;
                    return "未找到相关视频";
                }
                color: Theme.textTertiary
                font.family: Theme.fontFamily
                font.pixelSize: 12
            }

            // 返回热搜按钮
            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 80
                height: 26
                radius: 13
                color: retryBtnArea.pressed
                ? Qt.rgba(0, 0, 0, 0.08)
                : Qt.rgba(0, 0, 0, 0.04)
                border.width: 1
                border.color: Qt.rgba(0, 0, 0, 0.1)

                Text {
                    anchors.centerIn: parent
                    text: "返回热搜"
                    color: Theme.textSecondary
                    font.family: Theme.fontFamily
                    font.pixelSize: 11
                }

                MouseArea {
                    id: retryBtnArea
                    anchors.fill: parent
                    onClicked: {
                        searchInput.text = "";
                        showResults = false;
                    }
                }
            }
        }
    }

    // ═══════════════════════════════════════════════════════════
    // 加载指示器
    // ═══════════════════════════════════════════════════════════
    Components.LoadingIndicator {
        anchors.centerIn: parent
        running: controller && controller.isLoading
                 && !(showResults && searchResultList.count === 0)
                 && !(!showResults && hotSearchSkeleton.visible)
        onCancelRequested: {
            if (controller) controller.cancelAll();
        }
    }

    // ═══════════════════════════════════════════════════════════
    // 初始化（等待切页动画结束后再挂热搜/历史与发起请求，避免动画掉帧）
    // ═══════════════════════════════════════════════════════════
    function prepareInitialSearchView() {
        if (!visible || pageTransitionActive) return
        if (!hotAreaAttached) hotAreaAttached = true
        if (!controller) return
        // 返回搜索页时，如果已有结果就直接恢复，不再触发新的请求
        var searchModel = controller.search.searchModel()
        if (searchModel && searchModel.keyword && searchModel.count > 0) {
            searchInput.text = searchModel.keyword
            showResults = true
            restoreSearchPosition()
        } else if (!hotSearchRequested) {
            hotSearchRequested = true
            controller.search.fetchHotSearch()
        }
    }

    onPageTransitionActiveChanged: {
        syncImagesUnlocked()
        if (!pageTransitionActive && visible) Qt.callLater(prepareInitialSearchView)
    }

    Component.onCompleted: {
        syncImagesUnlocked()
        if (visible && !pageTransitionActive) Qt.callLater(prepareInitialSearchView)
    }

    onVisibleChanged: {
        syncImagesUnlocked()
        if (visible) {
            if (!pageTransitionActive) Qt.callLater(prepareInitialSearchView)
            restoreSearchPosition()
        }
    }

    onShowResultsChanged: {
        if (showResults) restoreSearchPosition();
        if (visible && !pageTransitionActive) {
            playSearchViewTransition(showResults)
        }
    }
}
