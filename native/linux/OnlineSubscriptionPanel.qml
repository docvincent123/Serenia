import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "CareTheme.js" as Theme

ColumnLayout {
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
        if (phase === "subscription_unreachable") return "Служба підписки недоступна"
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
        return "Сервер готовий до підключення"
    }

    spacing: 11
    onVisibleChanged: if (visible) bridge.loadSubscription()
    Timer {
        interval: panel.phase === "pairing" ? 3000 : 15000
        running: panel.visible
        repeat: true
        onTriggered: panel.bridge.loadSubscription()
    }

    CareStatus {
        text: panel.statusText
        tone: panel.access.status === "active" ? "success" :
              ["unsupported", "subscription_unreachable"].includes(panel.phase) || panel.subscription.fetch_error ? "attention" : "neutral"
    }

    Label {
        Layout.fillWidth: true; wrapMode: Text.WordWrap; textFormat: Text.PlainText; color: Theme.muted
        visible: !!text
        text: {
            if (panel.phase === "unsupported")
                return (panel.bridge.serverVersion ? "Сервер " + panel.bridge.serverVersion + ". " : "") +
                    "На серверному ПК запустіть інсталятор із нового комплекту з параметром --upgrade."
            if (panel.phase === "subscription_unreachable")
                return "Сервер " + panel.bridge.serverVersion + " відповідає. Перевірте серверний пакет або адресу підключення."
            if (!panel.phase) return panel.subscription.fetch_error || ""
            if (!panel.configured) return panel.localSetup ?
                "Для отримання коду потрібна адреса Company Control." :
                "Укажіть адресу Company Control у Lemvori Care Admin на серверному ПК, підключеному через https://localhost:8443."
            if (panel.phase === "pairing") return panel.subscription.code ?
                "Введіть цей код у Company Control." :
                "Запитуємо код у Company Control…"
            if (panel.paired && panel.grantState === "pending") return "Оператор може призначити цьому центру план і строк дії."
            if (panel.access.status === "subscription_limited") return "Картки, прийоми та клінічна робота доступні. Додаткові модулі потребують чинної підписки."
            if (panel.access.status === "subscription_grace") return "Центр працює зі збереженим планом до відновлення зв’язку."
            return ""
        }
    }

    ColumnLayout {
        Layout.fillWidth: true
        spacing: 7
        visible: panel.phase === "unpaired" && !panel.configured
        Label { visible: panel.localSetup; text: "HTTPS-адреса Company Control"; color: Theme.ink; font.bold: true }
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
            Layout.fillWidth: true; wrapMode: Text.Wrap; font.family: "monospace"; color: Theme.muted
            text: "sudo lemvori-carectl subscription-hub HTTPS_АДРЕСА"
        }
    }

    RowLayout {
        Layout.fillWidth: true
        visible: !!panel.subscription.code
        spacing: 9
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4
            Label {
                objectName: "subscription-pairing-code"
                text: panel.subscription.code || ""
                font.family: "monospace"; font.bold: true; font.pixelSize: 29; font.letterSpacing: 1
                color: Theme.ink
            }
            Label {
                Layout.fillWidth: true; wrapMode: Text.WordWrap
                text: panel.subscription.pair_expires ?
                    "Діє до " + Qt.formatTime(new Date(Number(panel.subscription.pair_expires) * 1000), "HH:mm") : ""
                color: Theme.muted
            }
        }
        CareButton {
            text: "Скопіювати код"
            onClicked: panel.bridge.copySubscriptionCode()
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
            visible: !panel.configured || !!panel.subscription.last_error || !!panel.subscription.fetch_error
            text: "Перевірити сервер"
            onRail: true
            enabled: !panel.bridge.working
            onClicked: panel.bridge.loadSubscription()
        }
        CareButton {
            objectName: "subscription-open-portal"
            visible: panel.configured
            text: "Відкрити Company Control"
            onRail: true
            onClicked: Qt.openUrlExternally(panel.subscription.origin)
        }
    }
}
