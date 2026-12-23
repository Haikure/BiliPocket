import QtQuick 2.12
import "qrc:/qml/commons"

// 虚拟键盘输入弹层：封装 YInputPage 的 incubate + YPagePopHelper 样板。
// 跨代兼容（2代 320x170 / 3代 800x254）：
//   - 优先沿用 2 代宿主 qmlCreateComponent("YInputPage")；若未提供则按
//     qrc:/qml/YInputPage.qml → qrc:/qml/input/YInputPage.qml 回退创建；
//   - 2 代通过 qmlGlobal.inputPageShowing 暴露开合状态，3 代无该全局属性，
//     故由插件本地 keyboardOpen 兜底并在存在时同步 qmlGlobal。
// accepted 的 content 是原始文本，是否 trim/空串处理由页面决定。
YPagePopHelper {
    id: helper
    z: 99

    property string initialText: ""
    property bool keyboardOpen: false

    signal accepted(string content)
    signal dismissed()

    function setHostInputShowing(showing) {
        if (typeof qmlGlobal !== "undefined" && qmlGlobal && qmlGlobal.inputPageShowing !== undefined) {
            qmlGlobal.inputPageShowing = showing
        }
    }

    isShowing: (typeof qmlGlobal !== "undefined" && qmlGlobal && qmlGlobal.inputPageShowing !== undefined)
               ? (qmlGlobal.inputPageShowing || keyboardOpen)
               : keyboardOpen

    function open(prefill) {
        if (prefill !== undefined && prefill !== null) initialText = String(prefill)
        var component = null
        if (typeof qmlCreateComponent === "function") {
            component = qmlCreateComponent("YInputPage")
        }
        if (!component || component.status === Component.Error) {
            if (component && component.destroy) component.destroy()
            component = Qt.createComponent("qrc:/qml/YInputPage.qml")
        }
        if (component.status === Component.Error) {
            component.destroy()
            component = Qt.createComponent("qrc:/qml/input/YInputPage.qml")
        }
        if (component.status === Component.Error) {
            console.error("VirtualKeyboardInput: 创建 YInputPage 失败: " + component.errorString())
            component.destroy()
            return
        }
        if (Component.Ready === component.status) {
            var incubator = component.incubateObject(helper.containerItem)
            if (incubator.status !== Component.Ready) {
                incubator.onStatusChanged = function(status) {
                    if (status === Component.Ready)
                        helper.inputPageCreated(incubator.object)
                    else if (status === Component.Error)
                        console.error("VirtualKeyboardInput: YInputPage 孵化失败: " + component.errorString())
                }
            } else {
                helper.inputPageCreated(incubator.object)
            }
        }
    }

    function inputPageCreated(keyboardPage) {
        keyboardPage.backButtonClicked.connect(function() {
            keyboardOpen = false
            setHostInputShowing(false)
            if (keyboardPage.todoDestroy) keyboardPage.todoDestroy()
            keyboardPage = null
            helper.dismissed()
        })

        keyboardPage.inputFinished.connect(function(content) {
            keyboardOpen = false
            setHostInputShowing(false)
            if (keyboardPage.todoDestroy) keyboardPage.todoDestroy()
            helper.accepted(content)
        })

        keyboardPage.enterText(helper.initialText)
        if (keyboardPage.show) keyboardPage.show()
        keyboardOpen = true
        setHostInputShowing(true)
    }
}
