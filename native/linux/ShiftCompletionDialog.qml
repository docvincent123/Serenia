import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "CareTheme.js" as Theme

Dialog {
    id: dialog
    objectName: "shift-completion-dialog"
    required property var bridge
    signal endPersonalShift()
    property bool closeCenter: false
    property bool finishAfterSave: false
    property bool initialized: false
    readonly property var report: bridge.shiftCompletion
    readonly property var pending: report.pending || []
    readonly property var own: report.own || ({})
    readonly property bool saved: !!own.submitted_at && summary.text.trim() === own.summary
        && incidents.text === own.incidents && handover.text === own.handover

    title: closeCenter ? "Завершення зміни закладу" : "Звіт за зміну"
    anchors.centerIn: Overlay.overlay
    width: Math.min(650, Overlay.overlay.width - 36)
    height: Math.min(565, Overlay.overlay.height - 28)
    modal: true
    closePolicy: bridge.working ? Popup.NoAutoClose : Popup.CloseOnEscape

    function show(center) {
        closeCenter = center
        finishAfterSave = false
        initialized = false
        summary.clear()
        incidents.clear()
        handover.clear()
        open()
        bridge.loadShiftCompletion()
    }

    function save(finish) {
        finishAfterSave = finish
        bridge.submitShiftCompletion({summary:summary.text,incidents:incidents.text,handover:handover.text})
    }

    contentItem: ScrollView {
        id: scroll
        contentWidth: availableWidth
        clip: true
        ColumnLayout {
            width: scroll.availableWidth
            spacing: 7
            Label {
                Layout.fillWidth: true; wrapMode: Text.WordWrap
                text: bridge.working && !dialog.initialized ? "Завантажуємо поточну зміну…" :
                      !dialog.report.open ? "Робоча зміна закрита." :
                      dialog.report.shift_date + (dialog.own.submitted_at ? " · Звіт подано" : " · Звіт очікується")
                color: Theme.muted
            }
            Label {
                Layout.fillWidth: true; visible: dialog.report.open === true; wrapMode: Text.WordWrap
                text: "Вкажіть підсумок, службові події та завдання наступній зміні. Уникайте персональних і медичних даних пацієнтів."
                color: Theme.muted
            }
            CareTextArea {
                id: summary
                objectName: "shift-report-summary"
                visible: dialog.report.open === true
                Layout.fillWidth: true; implicitHeight: 76; wrapMode: TextEdit.Wrap
                placeholderText: "Підсумок роботи *"; readOnly: bridge.working
            }
            CareTextArea {
                id: incidents; visible: dialog.report.open === true
                Layout.fillWidth: true; implicitHeight: 63; wrapMode: TextEdit.Wrap
                placeholderText: "Службові події"; readOnly: bridge.working
            }
            CareTextArea {
                id: handover; visible: dialog.report.open === true
                Layout.fillWidth: true; implicitHeight: 63; wrapMode: TextEdit.Wrap
                placeholderText: "Що передати наступній зміні"; readOnly: bridge.working
            }
            Label {
                visible: dialog.closeCenter && dialog.report.open === true
                Layout.fillWidth: true; wrapMode: Text.WordWrap
                text: dialog.pending.length ? "Очікуємо звіти (" + dialog.pending.length + ")" :
                      "Звіти подані. Сервер перевірить прийоми та синхронізацію перед закриттям."
                font.bold: dialog.pending.length > 0
            }
            Repeater {
                model: dialog.closeCenter ? dialog.pending : []
                delegate: Label {
                    required property var modelData
                    Layout.fillWidth: true; wrapMode: Text.WordWrap
                    textFormat: Text.PlainText; text: modelData.name; color: Theme.muted
                }
            }
            Label {
                visible: !!bridge.error || !!bridge.notice
                Layout.fillWidth: true; wrapMode: Text.WordWrap; textFormat: Text.PlainText
                text: bridge.error || bridge.notice
                color: bridge.error ? "#9A302D" : "#256540"
            }
        }
    }

    footer: DialogButtonBox {
        CareButton { text: "Закрити"; enabled: !bridge.working; onClicked: dialog.close() }
        CareButton {
            text: "Поновити список"
            visible: dialog.closeCenter; enabled: !bridge.working
            onClicked: bridge.loadShiftCompletion()
        }
        CareButton {
            text: "Подати звіт"; visible: dialog.report.open === true
            objectName: "submit-shift-report"
            enabled: dialog.initialized && !bridge.working && !!summary.text.trim()
            onClicked: dialog.save(false)
        }
        CareButton {
            text: dialog.closeCenter ? "Закрити зміну" : "Подати звіт і вийти"
            visible: dialog.report.open === true
            primary: true
            enabled: dialog.initialized && !bridge.working && (dialog.closeCenter
                ? dialog.pending.length === 0 && dialog.saved : !!summary.text.trim())
            onClicked: dialog.closeCenter ? bridge.setShift(false) : dialog.save(true)
        }
    }

    Connections {
        target: bridge
        function onShiftCompletionChanged() {
            if (!dialog.visible || dialog.initialized || !dialog.report.open) return
            summary.text = dialog.own.summary || ""
            incidents.text = dialog.own.incidents || ""
            handover.text = dialog.own.handover || ""
            dialog.initialized = true
        }
        function onOperationCompleted(name) {
            if (!dialog.visible) return
            if (name === "shift-report" && dialog.finishAfterSave) { dialog.close(); dialog.endPersonalShift() }
            if (name === "shift") dialog.close()
        }
        function onStateChanged() { if (!bridge.authenticated) dialog.close() }
    }
}
