import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "CareTheme.js" as Theme

ColumnLayout {
    id: root
    required property var bridge
    signal openPatient(int id)
    readonly property bool editing: visit.visible && (visit.changed || visit.pending)
    spacing: 14

    function saveForExit() { return !editing || visit.pending || visit.persist() }

    component VisitRow: Frame {
        Layout.fillWidth: true
        padding: 12
        background: Rectangle { color: Theme.surface; radius: 10; border.color: Theme.line }
    }

    Label { text: "Чернетки на цьому ПК"; visible: root.bridge.clinicalDrafts.length > 0; font.pixelSize: 18; font.bold: true }
    Repeater {
        model: root.bridge.clinicalDrafts
        delegate: VisitRow {
            required property var modelData
            RowLayout {
                width: parent.width
                ColumnLayout {
                    Layout.fillWidth: true
                    Label {
                        Layout.fillWidth: true
                        textFormat: Text.PlainText
                        text: modelData.patient || "Прийом №" + modelData.appointment_id
                        elide: Text.ElideRight
                        font.bold: true
                    }
                    Label {
                        text: modelData.pending ? "Очікує підтвердження сервера" : "Чернетка збережена на ПК"
                        color: modelData.pending ? "#8A5618" : Theme.muted
                    }
                }
                CareButton {
                    text: modelData.pending ? "Відкрити передавання" : "Продовжити"
                    enabled: !root.bridge.working
                    onClicked: visit.openVisit(modelData)
                }
            }
        }
    }

    Label { text: "Прийоми"; visible: root.bridge.clinicalDrafts.length > 0; font.pixelSize: 17; font.bold: true }
    RowLayout {
        Layout.fillWidth: true
        visible: root.bridge.moduleEnabled("clinical") && !root.bridge.clinicalDraftReady
        Label {
            Layout.fillWidth: true; wrapMode: Text.WordWrap
            text: "Сховище чернеток ПК недоступне. Відновіть зв’язок із сервером або закрийте інше вікно програми."
            color: "#8A5618"
        }
        CareButton { text: "Перевірити"; onClicked: root.bridge.unlockClinicalDrafts() }
    }
    Label { visible: !root.bridge.visits.length; text: "На сьогодні записів немає."; color: Theme.muted }
    Repeater {
        model: root.bridge.visits
        delegate: VisitRow {
            required property var modelData
            readonly property bool complete: !!modelData.completed_at || !!modelData.visit_status
            readonly property bool canRecord: root.bridge.moduleEnabled("clinical") && !complete &&
                                               ["scheduled", "confirmed"].includes(modelData.status)
            RowLayout {
                width: parent.width; spacing: 14
                Label { text: String(modelData.start || "").slice(11,16); font.pixelSize: 18; font.bold: true; color: Theme.accent }
                ColumnLayout {
                    Layout.fillWidth: true
                    Label { Layout.fillWidth: true; textFormat: Text.PlainText; text: modelData.patient || "Пацієнт"; elide: Text.ElideRight; font.bold: true }
                    Label {
                        Layout.fillWidth: true; textFormat: Text.PlainText; elide: Text.ElideRight
                        text: (modelData.room || "Кабінет не вказано") + " · " +
                              (modelData.completed_at ? "Завершено" : modelData.visit_status ? "Закрито" :
                               modelData.started_at ? "Триває" : modelData.arrived_at ? "Пацієнт прибув" : "Заплановано")
                        color: Theme.muted
                    }
                }
                CareButton { text: "Картка"; visible: root.bridge.workspaceAllowed("patient"); onClicked: root.openPatient(modelData.patient_id) }
                CareButton {
                    text: "Запис консультації"
                    primary: true
                    visible: canRecord
                    enabled: !root.bridge.working
                    onClicked: visit.openVisit(modelData)
                }
            }
        }
    }

    Dialog {
        id: visit
        objectName: "clinical-visit-editor"
        property var record: ({})
        property bool loading: false
        property bool changed: false
        property bool pending: false
        property string localStatus: ""
        readonly property int appointmentId: Number(record.appointment_id || 0)
        readonly property int patientId: Number(record.patient_id || 0)
        anchors.centerIn: Overlay.overlay
        title: pending ? "Передавання консультації" : "Запис консультації"
        width: Math.min(750, Overlay.overlay.width - 40)
        modal: true
        closePolicy: Popup.NoAutoClose

        function openVisit(row) {
            const draft = root.bridge.clinicalDraft(Number(row.appointment_id), Number(row.patient_id))
            loading = true
            record = row
            note.text = draft.note || ""
            result.text = draft.result_text || ""
            recommendations.text = draft.recommendations || ""
            duration.value = draft.duration_minutes || Math.max(10, Math.min(480, root.bridge.durationMinutes(row.start || "", row.end || "")))
            pending = draft.pending === true
            changed = false
            localStatus = pending ? "Очікує підтвердження сервера." : draft.note !== undefined ? "Чернетку відновлено." : ""
            open()
            loading = false
        }
        function fields() {
            return {patient: record.patient || "", start: record.start || "", end: record.end || "",
                    note: note.text, result_text: result.text, recommendations: recommendations.text,
                    duration_minutes: duration.value}
        }
        function edited() {
            if (!visible || loading || pending) return
            changed = true
            localStatus = "Зберігаємо чернетку…"
            debounce.restart()
        }
        function persist() {
            debounce.stop()
            if (!changed || pending) return true
            const saved = root.bridge.storeClinicalDraft(appointmentId, patientId, fields())
            localStatus = saved ? "Чернетку збережено на ПК." : "Чернетку не вдалося зберегти на ПК."
            return saved
        }
        onClosed: {
            debounce.stop()
            loading = true
            note.clear()
            result.clear()
            recommendations.clear()
            record = ({})
            changed = false
            pending = false
            localStatus = ""
            loading = false
        }
        Timer { id: debounce; interval: 250; onTriggered: visit.persist() }
        contentItem: ColumnLayout {
            spacing: 7
            Label { textFormat: Text.PlainText; text: visit.record.patient || ""; font.bold: true; font.pixelSize: 19 }
            Label { text: "Підсумок консультації"; font.bold: true }
            CareTextArea {
                id: note
                objectName: "clinical-visit-note"
                Layout.fillWidth: true; implicitHeight: 95
                wrapMode: TextEdit.Wrap; readOnly: visit.pending || root.bridge.working
                onTextChanged: visit.edited()
            }
            Label { text: "Результат"; font.bold: true }
            CareTextArea {
                id: result
                Layout.fillWidth: true; implicitHeight: 64
                wrapMode: TextEdit.Wrap; readOnly: visit.pending || root.bridge.working
                onTextChanged: visit.edited()
            }
            Label { text: "Рекомендації"; font.bold: true }
            CareTextArea {
                id: recommendations
                Layout.fillWidth: true; implicitHeight: 64
                wrapMode: TextEdit.Wrap; readOnly: visit.pending || root.bridge.working
                onTextChanged: visit.edited()
            }
            RowLayout {
                Layout.fillWidth: true
                Label { text: "Тривалість, хв" }
                SpinBox {
                    id: duration
                    objectName: "clinical-visit-duration"
                    from: 10; to: 480; editable: true; value: 60
                    enabled: !visit.pending && !root.bridge.working
                    onValueModified: visit.edited()
                }
                Label {
                    Layout.fillWidth: true; wrapMode: Text.WordWrap
                    text: visit.localStatus || (root.bridge.clinicalDraftReady ? "" : "Сховище чернеток недоступне. Збережіть запис на сервері перед виходом.")
                    color: visit.localStatus.includes("не вдалося") || visit.pending ? "#8A5618" : Theme.muted
                }
            }
            Label {
                visible: !!root.bridge.error
                textFormat: Text.PlainText; text: root.bridge.error; color: "#9A302D"
                Layout.fillWidth: true; wrapMode: Text.WordWrap
            }
            RowLayout {
                Layout.fillWidth: true
                CareButton {
                    text: "Видалити чернетку"
                    visible: !visit.pending && root.bridge.clinicalDraftReady && (visit.changed || !!visit.localStatus)
                    enabled: !root.bridge.working
                    onClicked: removeDraft.open()
                }
                Item { Layout.fillWidth: true }
                CareButton {
                    text: visit.changed && !visit.pending ? "Зберегти чернетку" : "Закрити"
                    enabled: !root.bridge.working
                    onClicked: { if (root.saveForExit()) visit.close() }
                }
                CareButton {
                    text: visit.pending ? "Повторити передавання" : "Завершити й передати"
                    primary: true
                    enabled: !!note.text.trim() && !root.bridge.working
                    onClicked: root.bridge.saveClinicalVisit(visit.appointmentId, visit.patientId, visit.fields())
                }
            }
        }
        Connections {
            target: root.bridge
            function onClinicalDraftsChanged() {
                if (!visit.visible) return
                const draft = root.bridge.clinicalDraft(visit.appointmentId, visit.patientId)
                if (draft.pending) {
                    visit.pending = true
                    debounce.stop()
                    visit.localStatus = "Очікує підтвердження сервера."
                }
            }
            function onOperationCompleted(name) { if (name === "clinicalVisit") visit.close() }
            function onDataChanged() { if (!root.bridge.moduleEnabled("clinical")) visit.close() }
            function onStateChanged() { if (!root.bridge.authenticated) visit.close() }
        }
    }

    Dialog {
        id: removeDraft
        anchors.centerIn: Overlay.overlay
        title: "Видалити локальну чернетку?"
        modal: true
        standardButtons: Dialog.Cancel | Dialog.Yes
        onAccepted: {
            if (root.bridge.discardClinicalDraft(visit.appointmentId, visit.patientId)) visit.close()
            else visit.localStatus = "Не вдалося видалити чернетку."
        }
    }
}
