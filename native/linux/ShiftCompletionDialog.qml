import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Dialog {
    id: dialog
    objectName: "shift-completion-dialog"
    required property var bridge
    signal endPersonalShift()
    property bool closeCenter: false
    property bool finishAfterSave: false
    property bool initialized: false
    property bool closeAfterSave: false
    readonly property var readiness: report.readiness || ({})
    readonly property var unfinished: readiness.unfinished || []
    readonly property var unknown: readiness.unknown_psychologists || []
    readonly property var blockedDevices: (readiness.devices || []).filter(d => (!d.fresh && !d.reported) || Number(d.pending_count || 0)>0 || Number(d.blocked_count || 0)>0)
    readonly property var report: bridge.shiftCompletion
    readonly property var pending: report.pending || []
    readonly property var own: report.own || ({})
    readonly property bool saved: !!own.submitted_at && summary.text.trim() === String(own.summary || "")
        && incidents.text === String(own.incidents || "") && handover.text === String(own.handover || "")

    title: closeCenter ? "Завершення зміни закладу" : "Звіт за зміну"
    anchors.centerIn: Overlay.overlay
    width: Math.min(650, Overlay.overlay.width - 36)
    height: Math.min(565, Overlay.overlay.height - 28)
    modal: true
    closePolicy: bridge.working ? Popup.NoAutoClose : Popup.CloseOnEscape

    function show(center) {
        closeCenter = center
        finishAfterSave = false
        closeAfterSave = false
        initialized = false
        summary.clear()
        incidents.clear()
        handover.clear()
        open()
        bridge.loadShiftCompletion()
    }

    function save(finish, closeWhenReady) {
        finishAfterSave = finish
        closeAfterSave = !!closeWhenReady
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
                      !dialog.initialized ? (bridge.error ? "Не вдалося завантажити стан зміни." : "Перевіряємо стан зміни…") :
                      !dialog.report.open ? "Робоча зміна закрита." :
                      dialog.report.shift_date + (dialog.own.submitted_at ? " · Звіт подано" : " · Звіт очікується")
                color: "#43536A"
            }
            Label {
                Layout.fillWidth: true; visible: dialog.report.open === true; wrapMode: Text.WordWrap
                text: "Вкажіть підсумок, службові події та завдання наступній зміні. Уникайте персональних і медичних даних пацієнтів."
                color: "#43536A"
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
                      "Усі обов’язкові звіти подані."
                font.bold: dialog.pending.length > 0
            }
            Repeater {
                model: dialog.closeCenter ? dialog.pending : []
                delegate: Label {
                    required property var modelData
                    Layout.fillWidth: true; wrapMode: Text.WordWrap
                    textFormat: Text.PlainText; text: modelData.name; color: "#43536A"
                }
            }
            ColumnLayout {
                visible: dialog.closeCenter && dialog.report.open === true && dialog.initialized
                Layout.fillWidth: true; spacing: 6
                Label { Layout.fillWidth: true; wrapMode: Text.WordWrap; font.bold: true
                    text: dialog.readiness.ready === true ? "Прийоми та синхронізація: готово" :
                          dialog.readiness.ready === false ? "Перед закриттям усуньте блокування:" :
                          "Готовність не підтверджено. Остаточну перевірку виконує сервер."
                    color: dialog.readiness.ready === true ? "#256540" : "#8A5618" }
                Label { visible: dialog.unfinished.length > 0; text: "Незавершені прийоми: " + dialog.unfinished.length; font.bold: true; color: "#9A302D" }
                Repeater { model: dialog.unfinished; delegate: Label { required property var modelData; Layout.fillWidth: true; wrapMode: Text.WordWrap; textFormat: Text.PlainText; text: "Прийом №" + modelData.appointment_id + " · " + String(modelData.start || "") + " · " + String(modelData.psychologist || ""); color: "#43536A" } }
                Label { visible: dialog.blockedDevices.length > 0; text: "Пристрої з непідтвердженою синхронізацією: " + dialog.blockedDevices.length; font.bold: true; color: "#9A302D" }
                Repeater { model: dialog.blockedDevices; delegate: Label { required property var modelData; Layout.fillWidth: true; wrapMode: Text.WordWrap; textFormat: Text.PlainText; text: String(modelData.name || "Працівник") + " · " + String(modelData.device_name || "Пристрій") + " · очікує: " + Number(modelData.pending_count || 0) + ", помилки: " + Number(modelData.blocked_count || 0); color: "#43536A" } }
                Label { visible: dialog.unknown.length > 0; text: "Немає підтвердження від працівників: " + dialog.unknown.length; font.bold: true; color: "#9A302D" }
                Repeater { model: dialog.unknown; delegate: Label { required property var modelData; Layout.fillWidth: true; wrapMode: Text.WordWrap; textFormat: Text.PlainText; text: String(modelData.name || "Працівник"); color: "#43536A" } }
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
            text: "Перевірити стан"
            visible: dialog.closeCenter; enabled: !bridge.working
            onClicked: { dialog.closeAfterSave = false; bridge.loadShiftCompletion() }
        }
        CareButton {
            text: "Подати звіт"; visible: dialog.report.open === true
            objectName: "submit-shift-report"
            enabled: dialog.initialized && !bridge.working && !!summary.text.trim()
            onClicked: dialog.save(false, false)
        }
        CareButton {
            objectName: "finish-shift"
            text: dialog.closeCenter ? (dialog.saved ? "Закрити зміну" : "Подати звіт і закрити") : "Подати звіт і вийти"
            visible: dialog.report.open === true
            primary: true
            enabled: dialog.initialized && !bridge.working && (dialog.closeCenter
                ? (dialog.saved ? dialog.pending.length === 0 : !!summary.text.trim()) : !!summary.text.trim())
            onClicked: { if (!dialog.closeCenter) dialog.save(true, false); else if (dialog.saved) bridge.setShift(false); else dialog.save(false, true) }
        }
    }

    Connections {
        target: bridge
        function onShiftCompletionChanged() {
            if (!dialog.visible || dialog.initialized || !Object.keys(dialog.report).length) return
            summary.text = dialog.own.summary || ""
            incidents.text = dialog.own.incidents || ""
            handover.text = dialog.own.handover || ""
            dialog.initialized = true
        }
        function onOperationCompleted(name) {
            if (!dialog.visible) return
            if (name === "shift-report" && dialog.finishAfterSave) { dialog.close(); dialog.endPersonalShift(); return }
            if (name === "shift-report" && dialog.closeAfterSave) {
                dialog.closeAfterSave = false
                if (dialog.pending.length === 0 && dialog.readiness.ready !== false) bridge.setShift(false)
            }
            if (name === "shift") dialog.close()
        }
        function onStateChanged() { if (!bridge.authenticated) dialog.close() }
    }
}
