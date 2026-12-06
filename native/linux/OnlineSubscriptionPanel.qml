import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Frame {
    id: panel
    required property var bridge
    readonly property var subscription: bridge.subscription
    readonly property var access: subscription.access || ({})
    readonly property string phase: String(subscription.state || "")
    readonly property string grantState: String(subscription.subscription_state || "")
    readonly property bool paired: phase === "paired"
    readonly property bool configured: !!subscription.configured
    readonly property bool localSetup: bridge.localSubscriptionTools()
    readonly property bool canPair: configured && ["unpaired", "pairing_expired", "revoked"].includes(phase)
    readonly property string statusText: {
        if (phase === "unsupported") return "Потрібне оновлення сервера"
        if (!phase) return subscription.fetch_error ? "Збій перевірки" : "Перевіряємо сервер"
        if (!configured) return "Потрібна адреса"
        if (phase === "pairing") return subscription.code ? "Очікує підтвердження" : "Запит коду"
        if (phase === "pairing_expired") return "Код прострочено"
        if (phase === "revoked") return "Відкликано"
        if (access.status === "subscription_grace") return "Тимчасово офлайн"
        if (grantState === "paused") return "Призупинена"
        if (grantState === "expired") return "Строк завершився"
        if (access.status === "subscription_limited") return "Базовий доступ"
        if (paired && grantState === "active") return "Активна"
        if (paired) return "Очікує плану"
        return "Готова до підключення"
    }

    padding: 18
    background: Rectangle { color: "white"; border.color: "#D8E3F1"; radius: 14 }
    onVisibleChanged: if (visible) bridge.loadSubscription()
    Timer {
        interval: panel.phase === "pairing" ? 3000 : 15000
        running: panel.visible
        repeat: true
        onTriggered: panel.bridge.loadSubscription()
    }

    contentItem: ColumnLayout {
        spacing: 14

        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            Rectangle {
                Layout.preferredWidth: 39; Layout.preferredHeight: 39; radius: 10; color: "#E9F0FD"
                CareIcon { anchors.centerIn: parent; name: "network"; width: 20; height: 20 }
            }
            Label {
                Layout.fillWidth: true; text: "Онлайн-підписка"; font.bold: true; font.pixelSize: 19; color: "#172437"
                wrapMode: Text.WordWrap
            }
            CareStatus {
                text: panel.statusText
                tone: panel.access.status === "active" ? "success" :
                    panel.phase === "unsupported" || panel.subscription.fetch_error ? "attention" :
                    panel.configured ? "info" : "neutral"
            }
        }

        Label {
            Layout.fillWidth: true; wrapMode: Text.WordWrap; textFormat: Text.PlainText; color: "#43536A"
            visible: !!text
            text: {
                if (panel.phase === "unsupported")
                    return "Оновіть сервер Lemvori Care на серверному ПК. Після оновлення відкрийте цей екран і натисніть «Перевірити сервер»."
                if (!panel.phase) return panel.subscription.fetch_error || ""
                if (!panel.configured) return panel.localSetup ?
                    "Укажіть адресу вашого Company Control. Після системного підтвердження програма запросить одноразовий код." :
                    "Укажіть адресу Company Control у Lemvori Care Admin на серверному ПК, підключеному через https://localhost:8443."
                if (panel.phase === "pairing") return panel.subscription.code ?
                    "Передайте код оператору Company Control, щоб підтвердити цей сервер." :
                    "Сервер звертається до Company Control. Код з’явиться тут автоматично."
                if (panel.paired && panel.grantState === "pending") return "Оператор може призначити цьому центру план і строк дії."
                if (panel.access.status === "subscription_limited") return "Картки, прийоми та клінічна робота доступні. Додаткові модулі потребують чинної підписки."
                if (panel.access.status === "subscription_grace") return "Центр працює зі збереженим планом до відновлення зв’язку."
                if (panel.canPair) return "Створіть одноразовий код для підтвердження сервера в Company Control."
                return ""
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            spacing: 7
            visible: panel.phase === "unpaired" && !panel.configured
            Label { visible: panel.localSetup; text: "HTTPS-адреса Company Control"; color: "#172437"; font.bold: true }
            CareTextField {
                id: originInput
                objectName: "subscription-hub-address"
                visible: panel.localSetup
                enabled: !panel.bridge.working
                Layout.fillWidth: true; maximumLength: 271
                placeholderText: "https://control.example.com"
                inputMethodHints: Qt.ImhUrlCharactersOnly
                onAccepted: if (text.trim().length) panel.bridge.configureSubscriptionHub(text)
            }
            CareButton {
                visible: panel.localSetup
                text: "Зберегти адресу й отримати код"
                primary: true
                enabled: !!originInput.text.trim() && !panel.bridge.working
                onClicked: panel.bridge.configureSubscriptionHub(originInput.text)
            }
            Label {
                visible: !panel.localSetup
                Layout.fillWidth: true; wrapMode: Text.Wrap; font.family: "monospace"; color: "#405776"
                text: "sudo lemvori-carectl subscription-hub HTTPS_АДРЕСА"
            }
        }

        Frame {
            Layout.fillWidth: true
            visible: !!panel.subscription.code
            padding: 12
            background: Rectangle { radius: 10; color: "#EAF1FF"; border.color: "#CCDDF7" }
            contentItem: RowLayout {
                spacing: 9
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    Label { text: "Одноразовий код"; font.pixelSize: 12; font.bold: true; color: "#254C93" }
                    Label {
                        objectName: "subscription-pairing-code"
                        text: panel.subscription.code || ""
                        font.family: "monospace"; font.bold: true; font.pixelSize: 30; font.letterSpacing: 3
                        color: "#142D50"
                    }
                    Label {
                        Layout.fillWidth: true; wrapMode: Text.WordWrap
                        text: panel.subscription.pair_expires ?
                            "Діє до " + Qt.formatTime(new Date(Number(panel.subscription.pair_expires) * 1000), "HH:mm") : ""
                        color: "#405776"
                    }
                }
                CareButton {
                    text: "Скопіювати"; iconName: "file"
                    onClicked: { panel.bridge.copySubscriptionCode(); forceActiveFocus() }
                }
            }
        }

        GridLayout {
            Layout.fillWidth: true
            columns: width >= 460 ? 3 : 1
            rowSpacing: 7; columnSpacing: 7
            visible: !!panel.access.plan
            CareMetric { caption: "План"; value: String(panel.access.plan || "—") }
            CareMetric {
                caption: "Строк дії"
                value: panel.access.expires_at ? Qt.formatDate(new Date(Number(panel.access.expires_at)*1000), "dd.MM.yyyy") : "—"
            }
            CareMetric { caption: "Ліміт працівників"; value: String(panel.access.max_users || "—") }
        }

        Label {
            Layout.fillWidth: true; visible: !!text; wrapMode: Text.WordWrap; color: "#805019"
            text: panel.phase && (panel.subscription.last_error || panel.subscription.fetch_error)
                ? "Не вдалося отримати відповідь. Перевірте HTTPS-адресу та службу Company Control." : ""
        }
        Flow {
            Layout.fillWidth: true; spacing: 7
            CareButton {
                objectName: "subscription-start-pairing"
                visible: panel.canPair
                text: panel.phase === "unpaired" ? "Створити код" : "Створити новий код"
                primary: true
                enabled: !panel.bridge.working
                onClicked: panel.bridge.startSubscription()
            }
            CareButton {
                objectName: "subscription-refresh"
                text: "Перевірити сервер"; iconName: "update"
                enabled: !panel.bridge.working
                onClicked: panel.bridge.loadSubscription()
            }
            CareButton {
                visible: panel.configured
                text: "Відкрити Company Control"
                onClicked: Qt.openUrlExternally(panel.subscription.origin)
            }
        }
    }
}
