import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "CareTheme.js" as Theme

ColumnLayout {
    id: root
    required property var bridge
    required property var statusLabel
    signal openSection(string section)
    readonly property var timeline: bridge.patientTimeline
    readonly property string filter: timeline.filter || "all"
    readonly property int page: timeline.page || 1
    readonly property var filterNames: ({all:"Усі події", visits:"Прийоми", documents:"Документи", care:"Супровід"})
    readonly property var eventNames: ({
        registration:"Картку створено", course_opened:"Курс відкрито", course_closed:"Курс завершено",
        visit:"Прийом", document:"Документ", referral:"Направлення", consultation:"Консультацію проведено",
        rehab:"Оновлено ціль реабілітації", order:"Додано призначення"
    })
    readonly property var eventSections: ({
        course_opened:"courses", course_closed:"courses", visit:"visits", document:"documents", referral:"referrals",
        consultation:"clinical", rehab:"rehab", order:"orders"
    })
    readonly property var sectionNames: ({
        courses:"Курси", visits:"Прийоми", documents:"Документи", referrals:"Направлення",
        clinical:"Консультації", rehab:"Реабілітація", orders:"Призначення"
    })
    spacing: 12

    function displayDate(value) {
        const stamp = String(value || "")
        const date = stamp.slice(0, 10)
        if (date.length !== 10) return stamp
        return bridge.localizedDay(date) + " " + date.slice(0, 4) + (stamp.length >= 16 ? " · " + stamp.slice(11, 16) : "")
    }

    Label { text: "Історія пацієнта"; font.bold: true; font.pixelSize: 19; color: Theme.ink }
    Flow {
        Layout.fillWidth: true
        spacing: 7
        Repeater {
            model: root.timeline.filters || ["all"]
            delegate: CareButton {
                required property string modelData
                objectName: "timeline-filter-" + modelData
                text: root.filterNames[modelData]
                primary: root.filter === modelData
                onClicked: root.bridge.loadPatientTimeline(modelData, 1)
            }
        }
    }
    Label {
        visible: root.timeline.loading || !!root.timeline.error || !(root.timeline.items || []).length
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
        color: root.timeline.error ? "#8C3632" : Theme.muted
        text: root.timeline.loading ? "Завантажуємо історію…" : root.timeline.error || "У цій категорії немає подій."
    }
    CareButton {
        visible: !!root.timeline.error && !root.timeline.loading
        text: "Спробувати ще раз"
        onClicked: root.bridge.loadPatientTimeline(root.filter, root.page)
    }
    Repeater {
        model: root.visible ? root.timeline.items || [] : []
        delegate: Frame {
            id: eventCard
            required property var modelData
            Layout.fillWidth: true
            padding: 14
            background: Rectangle { radius: 7; color: "white"; border.color: Theme.line }
            ColumnLayout {
                width: parent.width
                spacing: 5
                Label {
                    text: root.displayDate(eventCard.modelData.at)
                    textFormat: Text.PlainText
                    color: Theme.muted
                    Layout.fillWidth: true
                }
                Label {
                    text: root.eventNames[eventCard.modelData.kind] || "Подія"
                    textFormat: Text.PlainText
                    font.bold: true
                    color: Theme.ink
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                }
                Label {
                    readonly property var entry: eventCard.modelData
                    text: [entry.title, entry.detail, entry.status ? root.statusLabel(entry.status) : ""].filter(Boolean).join(" · ")
                    visible: !!text
                    textFormat: Text.PlainText
                    color: Theme.muted
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                }
                CareButton {
                    readonly property string section: root.eventSections[eventCard.modelData.kind] || ""
                    visible: !!section
                    text: root.sectionNames[section] || ""
                    onClicked: root.openSection(section)
                }
            }
        }
    }
    RowLayout {
        Layout.fillWidth: true
        visible: root.page > 1 || !!root.timeline.has_more
        CareButton {
            text: "Попередня"
            enabled: root.page > 1 && !root.timeline.loading
            onClicked: root.bridge.loadPatientTimeline(root.filter, root.page - 1)
        }
        Label { text: "Сторінка " + root.page; color: Theme.muted; Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter }
        CareButton {
            text: "Наступна"
            enabled: !!root.timeline.has_more && !root.timeline.loading
            onClicked: root.bridge.loadPatientTimeline(root.filter, root.page + 1)
        }
    }
}
