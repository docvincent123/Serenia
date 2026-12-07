import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts
import "CareTheme.js" as Theme

Item {
    id: root
    required property var bridge
    property bool showFileActivation: false
    anchors.fill: parent
    z: 100
    onVisibleChanged: if (visible) {
        showFileActivation = false
        bridge.clearLicenseFeedback()
        bridge.loadSubscription()
    }

    Rectangle { anchors.fill: parent; color: Theme.canvas }
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }
    ScrollView {
        id: scroll
        anchors.fill: parent
        anchors.margins: 18
        contentWidth: availableWidth
        clip: true
        ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
        ColumnLayout {
            width: Math.min(690, scroll.availableWidth)
            x: Math.max(0, (scroll.availableWidth - width) / 2)
            spacing: 14

            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 22
                Layout.bottomMargin: 10
                Label {
                    Layout.fillWidth: true; wrapMode: Text.WordWrap; text: "Активація центру"
                    font.pixelSize: 24; font.bold: true; color: Theme.ink
                }
                CareButton { text: "Вийти"; onRail: true; enabled: !root.bridge.working; onClicked: root.bridge.logout() }
            }

            RowLayout {
                Layout.fillWidth: true
                CareButton {
                    text: "Онлайн-підписка"; primary: !root.showFileActivation
                    onClicked: root.showFileActivation = false
                }
                CareButton {
                    text: "Файл ліцензії"; primary: root.showFileActivation
                    visible: !root.bridge.subscription.configured
                    onClicked: root.showFileActivation = true
                }
            }
            Frame {
                Layout.fillWidth: true; padding: 20
                visible: !root.showFileActivation || root.bridge.subscription.configured
                background: Rectangle { radius: 14; color: "white"; border.color: Theme.line }
                contentItem: OnlineSubscriptionPanel { bridge: root.bridge }
            }

            Label {
                Layout.fillWidth: true
                visible: !!text; wrapMode: Text.WordWrap; textFormat: Text.PlainText
                text: root.bridge.licenseError || root.bridge.licenseNotice
                color: root.bridge.licenseError ? "#8D342C" : "#155B49"
            }

            Frame {
                Layout.fillWidth: true
                visible: root.showFileActivation && !root.bridge.subscription.configured
                padding: 20
                background: Rectangle { radius: 14; color: "white"; border.color: Theme.line }
                contentItem: ColumnLayout {
                    spacing: 10
                    Label {
                        Layout.fillWidth: true; wrapMode: Text.WordWrap; color: Theme.muted
                        text: "Створіть у Lemvori Control підписану ліцензію для цього ID. Для тесту можна задати короткий строк дії."
                    }
                    Label {
                        Layout.fillWidth: true; wrapMode: Text.WrapAnywhere; textFormat: Text.PlainText
                        text: root.bridge.licenseStatus.server_id || "Очікуємо ідентифікатор сервера"
                        font.family: "monospace"; color: Theme.muted
                    }
                    PublisherKeySetup {
                        bridge: root.bridge; Layout.fillWidth: true
                        visible: root.bridge.licenseStatus.status === "publisher_key_required"
                    }
                    Flow {
                        Layout.fillWidth: true; spacing: 8
                        CareButton { text: "Скопіювати ID"; enabled: !!root.bridge.licenseStatus.server_id; onClicked: root.bridge.copyLicenseServerId() }
                        CareButton { text: "Експортувати запит центру"; enabled: !root.bridge.working; onClicked: requestFile.open() }
                        CareButton { text: "Вибрати файл ліцензії"; enabled: !root.bridge.working; primary: true; onClicked: licenseFile.open() }
                    }
                    CareTextArea {
                        id: licenseText
                        Layout.fillWidth: true; implicitHeight: 92
                        selectByMouse: true; wrapMode: TextEdit.WrapAnywhere
                        placeholderText: "Або вставте вміст підписаного файла"
                        font.family: "monospace"
                    }
                    CareButton {
                        text: "Активувати підписаний файл"
                        enabled: !root.bridge.working && licenseText.text.trim().length > 20
                        onClicked: root.bridge.activateLicenseText(licenseText.text)
                    }
                }
            }
        }
    }
    FileDialog {
        id: licenseFile
        title: "Підписана ліцензія Lemvori Control"
        nameFilters: ["Ліцензія (*.lemvori-license *.json)"]
        onAccepted: root.bridge.importLicense(selectedFile)
    }
    FileDialog {
        id: requestFile
        title: "Зберегти запит на ліцензію"
        fileMode: FileDialog.SaveFile
        defaultSuffix: "json"
        nameFilters: ["JSON (*.json)"]
        onAccepted: root.bridge.exportCenterRequest(selectedFile)
    }
    Connections {
        target: root.bridge
        function onOperationCompleted(name) {
            if (name === "license") licenseText.clear()
        }
    }
}
