import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Dialog {
    id: root
    required property var bridge
    property var goal: ({})
    readonly property bool updating: !!goal.id
    readonly property var states: [
        {code:"planned", label:"Заплановано"}, {code:"in_progress", label:"У процесі"},
        {code:"achieved", label:"Досягнуто"}, {code:"paused", label:"Призупинено"}
    ]

    title: updating ? "Оновити прогрес" : "Нова ціль реабілітації"
    modal: true
    anchors.centerIn: Overlay.overlay
    width: Math.min(540, Overlay.overlay.width - 32)
    height: Math.min(590, Overlay.overlay.height - 32)
    closePolicy: bridge.working ? Popup.NoAutoClose : Popup.CloseOnEscape

    function edit(entry) {
        goal = entry || ({})
        goalName.clear()
        measure.clear()
        baseline.clear()
        target.clear()
        deadline.clear()
        progress.text = String(goal.progress_value || "")
        note.clear()
        stateChoice.currentIndex = Math.max(0, states.findIndex(item => item.code === goal.state))
        open()
    }

    onClosed: { goal = ({}); note.clear(); progress.clear() }

    contentItem: ScrollView {
        id: editorScroll
        clip: true
        contentWidth: availableWidth
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
        ColumnLayout {
            width: editorScroll.availableWidth
            spacing: 9
            Label {
                visible: root.updating
                text: root.goal.title || ""
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
                Layout.fillWidth: true
                font.bold: true
            }
            ColumnLayout {
                visible: !root.updating
                Layout.fillWidth: true
                Label { text: "Назва цілі"; font.bold: true }
                CareTextField { id: goalName; objectName: "rehab-goal-title"; Layout.fillWidth: true; maximumLength: 100 }
                Label { text: "Як вимірюємо прогрес" }
                CareTextField { id: measure; Layout.fillWidth: true; maximumLength: 160 }
                Label { text: "Початковий показник" }
                CareTextField { id: baseline; Layout.fillWidth: true; maximumLength: 160 }
                Label { text: "Очікуваний результат" }
                CareTextField { id: target; Layout.fillWidth: true; maximumLength: 160 }
                Label { text: "Дата перегляду (РРРР-ММ-ДД)" }
                CareTextField { id: deadline; Layout.fillWidth: true; maximumLength: 10; placeholderText: "Необов’язково" }
            }
            ColumnLayout {
                visible: root.updating
                Layout.fillWidth: true
                Label { text: "Стан"; font.bold: true }
                CareComboBox {
                    id: stateChoice
                    Layout.fillWidth: true
                    model: root.states; textRole: "label"; valueRole: "code"
                }
                Label { text: "Поточний показник" }
                CareTextField { id: progress; Layout.fillWidth: true; maximumLength: 160 }
                Label { text: "Що змінилося"; font.bold: true }
                CareTextArea {
                    id: note
                    objectName: "rehab-goal-progress-note"
                    Layout.fillWidth: true
                    Layout.preferredHeight: 105
                    wrapMode: TextEdit.Wrap
                    readOnly: root.bridge.working
                }
            }
            Label {
                visible: !!text
                text: root.bridge.error
                textFormat: Text.PlainText
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: "#8C3632"
            }
        }
    }
    footer: DialogButtonBox {
        CareButton {
            objectName: "save-rehab-goal"
            text: "Зберегти"
            primary: true
            enabled: !root.bridge.working && (root.updating ? !!note.text.trim() : !!goalName.text.trim())
            onClicked: {
                const body = root.updating ?
                    {revision:Number(root.goal.revision), state:stateChoice.currentValue,
                     progress_value:progress.text.trim(), note:note.text.trim()} :
                    {title:goalName.text.trim(), measurement:measure.text.trim(), baseline:baseline.text.trim(),
                     target_value:target.text.trim(), target_date:deadline.text.trim()}
                root.bridge.savePatientRehabilitation(Number(root.goal.id || 0), body)
            }
        }
        CareButton { text: "Скасувати"; enabled: !root.bridge.working; onClicked: root.close() }
    }
    Connections {
        target: root.bridge
        function onOperationCompleted(operation) { if (operation === "patientRehabilitation") root.close() }
        function onStateChanged() { if (!root.bridge.authenticated) root.close() }
        function onDataChanged() { if (!root.bridge.moduleEnabled("rehabilitation")) root.close() }
    }
}
