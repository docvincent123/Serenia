import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts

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

    Rectangle { anchors.fill: parent; color: "#E8EFF8" }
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
            spacing: 12

            Frame {
                Layout.fillWidth: true
                padding: 18
                background: Rectangle { radius: 14; color: "#162C4A" }
                contentItem: RowLayout {
                    spacing: 12
                    Image {
                        source: "qrc:/brand.png"
                        fillMode: Image.PreserveAspectFit
                        Layout.preferredWidth: 44; Layout.preferredHeight: 44
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        Label { text: "Lemvori Care Admin"; color: "#C1D2EA"; font.pixelSize: 12 }
                        Label {
                            Layout.fillWidth: true; wrapMode: Text.WordWrap; text: "Активація центру"
                            font.pixelSize: 24; font.bold: true; color: "white"
                        }
                    }
                    CareButton { text: "Вийти"; enabled: !root.bridge.working; onClicked: root.bridge.logout() }
                }
            }

            OnlineSubscriptionPanel { bridge: root.bridge; Layout.fillWidth: true }

            Label {
                Layout.fillWidth: true
                visible: !!text; wrapMode: Text.WordWrap; textFormat: Text.PlainText
                text: root.bridge.licenseError || root.bridge.licenseNotice
                color: root.bridge.licenseError ? "#8D342C" : "#155B49"
            }

            CareButton {
                visible: !root.bridge.subscription.configured
                text: root.showFileActivation ? "Згорнути файлову активацію" : "У мене є файл ліцензії"
                onClicked: root.showFileActivation = !root.showFileActivation
            }

            Frame {
                Layout.fillWidth: true
                visible: root.showFileActivation && !root.bridge.subscription.configured
                padding: 16
                background: Rectangle { color: "white"; border.color: "#D8E3F1"; radius: 12 }
                contentItem: ColumnLayout {
                    spacing: 10
                    Label { text: "Файлова активація"; color: "#172437"; font.pixelSize: 17; font.bold: true }
                    Label {
                        Layout.fillWidth: true; wrapMode: Text.WrapAnywhere; textFormat: Text.PlainText
                        text: root.bridge.licenseStatus.server_id || "Очікуємо ідентифікатор сервера"
                        font.family: "monospace"; color: "#43536A"
                    }
                    PublisherKeySetup {
                        bridge: root.bridge; Layout.fillWidth: true
                        visible: root.bridge.licenseStatus.status === "publisher_key_required"
                    }
                    Flow {
                        Layout.fillWidth: true; spacing: 8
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
