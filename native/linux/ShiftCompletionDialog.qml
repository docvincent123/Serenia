import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Dialog {
    id: dialog
    objectName: "shift-completion-dialog"
    required property var bridge
    signal endPersonalShift()
    readonly property var report: bridge.personalShift
    title: "Завершення моєї зміни"
    anchors.centerIn: Overlay.overlay
    width: Math.min(620, Overlay.overlay.width - 36)
    height: Math.min(520, Overlay.overlay.height - 28)
    modal: true
    closePolicy: bridge.working ? Popup.NoAutoClose : Popup.CloseOnEscape

    function show(unused) {
        summary.clear(); incidents.clear(); handover.clear()
        open()
        bridge.loadPersonalShift()
    }

    contentItem: ScrollView {
        id: scroll
        contentWidth: availableWidth; clip: true
        ColumnLayout {
            width: scroll.availableWidth; spacing: 10
            Label { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: "#43536A"
                text: bridge.personalShiftLoading ? "Перевіряємо графік…" :
                    bridge.personalShiftError ? bridge.personalShiftError :
                    dialog.report.open === true ? String(dialog.report.starts_at || "").replace("T"," ") + " — " + String(dialog.report.ends_at || "").replace("T"," ") :
                    dialog.report.upcoming && dialog.report.upcoming.starts_at ? "Наступна зміна: " + String(dialog.report.upcoming.starts_at).replace("T"," ") : "Персональну зміну ще не призначено. Зверніться до адміністратора." }
            Label { Layout.fillWidth: true; wrapMode: Text.WordWrap; font.bold: true
                visible: dialog.report.open === true
                text: dialog.report.due === true ? "Час зміни завершився. Подайте звіт." : "Дострокове завершення зміни"
                color: "#172437" }
            Label { Layout.fillWidth: true; wrapMode: Text.WordWrap; visible: dialog.report.open === true
                text: "Вкажіть підсумок роботи та передачу наступній зміні. Заклад і колеги продовжать роботу. Не включайте приватні медичні дані."
                color: "#43536A" }
            CareTextArea { id: summary; objectName: "shift-report-summary"; visible: dialog.report.open === true
                Layout.fillWidth: true; implicitHeight: 100; wrapMode: TextEdit.Wrap; placeholderText: "Підсумок роботи *"; readOnly: bridge.working }
            CareTextArea { id: incidents; visible: dialog.report.open === true; Layout.fillWidth: true; implicitHeight: 68; wrapMode: TextEdit.Wrap; placeholderText: "Службові події"; readOnly: bridge.working }
            CareTextArea { id: handover; visible: dialog.report.open === true; Layout.fillWidth: true; implicitHeight: 68; wrapMode: TextEdit.Wrap; placeholderText: "Що передати наступній зміні"; readOnly: bridge.working }
            Label { visible: dialog.report.open === true && !!bridge.error; Layout.fillWidth: true; wrapMode: Text.WordWrap; textFormat: Text.PlainText; text: bridge.error; color: "#9A302D" }
        }
    }
    footer: DialogButtonBox {
        CareButton { text: "Повернутися"; enabled: !bridge.working; onClicked: dialog.close() }
        CareButton { text: "Перевірити стан"; enabled: !bridge.working && !bridge.personalShiftLoading; onClicked: bridge.loadPersonalShift() }
        CareButton { objectName: "submit-shift-report"; text: "Подати звіт і завершити"; primary: true
            visible: dialog.report.open === true
            enabled: !bridge.working && !bridge.personalShiftLoading && !!summary.text.trim()
            onClicked: bridge.finishPersonalShift({summary:summary.text.trim(),incidents:incidents.text,handover:handover.text}) }
    }
    Connections { target: bridge
        function onOperationCompleted(name) { if(name === "personal-shift") dialog.close() }
        function onStateChanged() { if(!bridge.authenticated) dialog.close() }
    }
}
