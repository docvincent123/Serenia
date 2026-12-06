import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ColumnLayout {
    id: panel
    required property var bridge
    readonly property var subscription: bridge.subscription
    readonly property var access: subscription.access || ({})
    readonly property string phase: String(subscription.state || "")
    readonly property string grantState: String(subscription.subscription_state || "")
    readonly property bool paired: phase === "paired"

    onVisibleChanged: if (visible) bridge.loadSubscription()
    Timer {
        interval: panel.phase === "pairing" ? 5000 : 20000
        running: panel.visible
        repeat: true
        onTriggered: panel.bridge.loadSubscription()
    }
    Label { text: "Онлайн-підписка"; font.bold: true; font.pixelSize: 18; color: "#172437" }
    Label {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        textFormat: Text.PlainText
        color: "#43536A"
        text: !panel.subscription.configured
            ? "Для підключення вкажіть HTTPS-адресу Company Control на Linux-сервері через lemvori-carectl subscription-hub."
            : panel.phase === "revoked"
            ? "Підключення відкликано. Створіть новий код."
            : panel.phase === "pairing_expired"
            ? "Строк коду завершився. Створіть новий код, якщо підключення ще не підтвердили."
            : panel.paired && panel.access.status === "subscription_limited" && panel.grantState === "active"
            ? "Потрібне підтвердження чинної підписки."
            : panel.paired
            ? ({active:"Підписка активна", pending:"Сервер підключено. Оператор має призначити план і строк.", paused:"Оператор призупинив підписку.", expired:"Строк підписки завершився."})[panel.grantState] || "Сервер підключено."
            : panel.phase === "pairing"
            ? panel.subscription.code ? "Передайте цей код оператору LemvoriLab для підтвердження в Company Control." : "Очікуємо одноразовий код від Company Control…"
            : "Створіть код, щоб підключити цей сервер до Company Control."
    }
    RowLayout {
        visible: !!panel.subscription.code
        Layout.fillWidth: true
        TextField {
            objectName: "subscription-pairing-code"
            Layout.preferredWidth: 135
            readOnly: true
            selectByMouse: true
            font.bold: true
            font.pixelSize: 23
            text: panel.subscription.code || ""
        }
        Label {
            visible: !!panel.subscription.pair_expires
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            text: "Діє до " + new Date(Number(panel.subscription.pair_expires || 0)*1000).toLocaleTimeString()
            color: "#43536A"
        }
    }
    Label {
        visible: !!panel.access.plan
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        textFormat: Text.PlainText
        text: [panel.access.plan, panel.access.expires_at ? "до " + new Date((panel.access.expires_at-1)*1000).toLocaleDateString() : "",
               panel.access.max_users ? "працівників до " + panel.access.max_users : ""].filter(Boolean).join(" · ")
    }
    Label {
        Layout.fillWidth: true
        visible: !!text
        wrapMode: Text.WordWrap
        color: "#85511F"
        text: panel.access.status === "subscription_limited"
            ? "Картки, прийоми та клінічна робота доступні. Додаткові модулі потребують чинної підписки."
            : panel.access.status === "subscription_grace"
            ? "Працюємо зі збереженим планом, доки Company Control недоступний."
            : panel.subscription.last_error ? "Зараз немає відповіді від Company Control. Сервер повторить перевірку." : ""
    }
    Flow {
        Layout.fillWidth: true
        spacing: 8
        Button {
            objectName: "subscription-start-pairing"
            visible: !!panel.subscription.configured && ["unpaired","pairing_expired","revoked"].includes(panel.phase)
            text: panel.phase === "unpaired" ? "Створити код" : "Створити новий код"
            highlighted: true
            enabled: !panel.bridge.working
            onClicked: panel.bridge.startSubscription()
        }
        Button {
            visible: !!panel.subscription.configured
            text: "Відкрити Company Control"
            onClicked: Qt.openUrlExternally(panel.subscription.origin)
        }
    }
}
