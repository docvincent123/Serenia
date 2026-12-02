import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts

ApplicationWindow {
    id: root
    visible: true
    // The workspace has light surfaces regardless of the operating-system theme.
    // Set both normal and highlighted roles: Basic delegates otherwise inherit
    // white system text while their custom backgrounds remain light.
    palette.window: "#F4F6F9"
    palette.windowText: "#172437"
    palette.base: "#FFFFFF"
    palette.alternateBase: "#EFF3F8"
    palette.text: "#172437"
    palette.button: "#E8EEF7"
    palette.buttonText: "#172437"
    palette.highlight: "#2454A6"
    palette.highlightedText: "#FFFFFF"
    palette.placeholderText: "#526A89"
    palette.toolTipBase: "#172437"
    palette.toolTipText: "#FFFFFF"
    palette.disabled.text: "#52637D"
    palette.disabled.windowText: "#52637D"
    palette.disabled.buttonText: "#52637D"
    property bool confirmedExit: false
    property bool exiting: false
    onClosing: function(event) {
        if (exiting && !confirmedExit || api.databaseWorking || (api.working && api.authenticated)) {
            event.accepted = false
            return
        }
        if (api.authenticated && !confirmedExit) {
            event.accepted = false
            exitDialog.signOut = false
            exitDialog.open()
        }
    }

    Dialog {
        id: exitDialog
        objectName: "care-exit-dialog"
        property bool signOut: false
        property bool saveError: false
        title: signOut ? "Вийти з облікового запису?" : "Закрити Lemvori Care?"
        anchors.centerIn: Overlay.overlay
        width: Math.min(480, Overlay.overlay.width - 40)
        modal: true
        onOpened: saveError = false
        contentItem: ColumnLayout {
            spacing: 14
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: exitDialog.saveError ? "Чернетку не вдалося зберегти. Залишіться у формі та перевірте сховище." :
                      clinicianWorkspace.editing ? "Консультація залишиться в чернетках на цьому ПК." :
                      "Щоб повернутися до роботи, увійдіть до свого облікового запису."
                color: exitDialog.saveError ? "#9A302D" : root.muted
            }
            RowLayout {
                Layout.fillWidth: true
                Item { Layout.fillWidth: true }
                SolviaButton { text: "Залишитися"; onClicked: exitDialog.close() }
                SolviaButton {
                    text: clinicianWorkspace.editing ? "Зберегти чернетку й вийти" : "Вийти"
                    primary: true
                    onClicked: {
                        if (!clinicianWorkspace.saveForExit()) { exitDialog.saveError = true; return }
                        exitDialog.close()
                        if (exitDialog.signOut) api.logout()
                        else {
                            root.exiting = true
                            api.logoutAndExit()
                        }
                    }
                }
            }
        }
    }
    width: 1400
    height: 890
    minimumWidth: 920
    minimumHeight: 640
    readonly property string centerName: String(api.centerConfiguration.center_name || api.licenseStatus.center || "Lemvori Care")
    Dialog {
        id: workstationNotice
        width: Math.min(480, Overlay.overlay.width - 36)
        title: "Код робочого ПК"
        anchors.centerIn: Overlay.overlay
        standardButtons: Dialog.Close
        modal: true
        contentItem: ColumnLayout {
            Label { text: "Передайте код адміністратору вашого закладу." }
            CareTextField { text: api.workstationCode; readOnly: true; selectByMouse: true; Layout.fillWidth: true }
        }
    }
    function navGroup(page) {
        if (["Головна","Адміністрування"].includes(page)) return "ОГЛЯД"
        if (["Прийоми","Календар","Електронна черга","Лист очікування","Передача зміни"].includes(page)) return "РОБОЧИЙ ДЕНЬ"
        if (["Пацієнти","Сім’ї","Архів","Архів зміни","Виписки"].includes(page)) return "ПАЦІЄНТИ ТА ДОКУМЕНТИ"
        if (["Психологи","Супервізії","Навантаження","Звіти","Звіти змін"].includes(page)) return "КОМАНДА"
        return "КОМУНІКАЦІЇ ТА СИСТЕМА"
    }
    property string adminExpandedGroup: ""
    readonly property var adminGroups: ({
        center: [
            {key:"center",label:"Профіль закладу"},
            {key:"rooms",label:"Кабінети"},
            {key:"services",label:"Напрямки роботи"},
            {key:"workflow",label:"Правила запису"}
        ],
        staff: [
            {key:"team",label:"Працівники"},
            {key:"personal-shifts",label:"Персональні зміни"},
            {key:"staff-availability",label:"Графіки й відпустки"},
            {key:"permissions",label:"Права доступу"},
            {key:"access",label:"Доступ реєстратури"}
        ],
        documents: [
            {key:"forms",label:"Бланки й підписи"},
            {key:"consent-policy",label:"Згоди пацієнтів"},
            {key:"templates",label:"Шаблони"}
        ],
        devices: [
            {key:"sessions",label:"Пристрої та сеанси"},
            {key:"kiosks",label:"Lemvori Kiosk"},
            {key:"tv-displays",label:"Електронне табло"},
            {key:"updates",label:"Оновлення пристроїв"}
        ],
        system: [
            {key:"license",label:"Ліцензія"},
            {key:"modules",label:"Модулі"},
            {key:"database",label:"База й копії"},
            {key:"audit",label:"Журнал дій"},
            {key:"service-state",label:"Режим сервера"}
        ],
        operations: []
    })
    readonly property var navigation: {
        if (api.role === "admin" && api.adminEdition) {
            const items = [
                {key:"overview",label:"Lemvori Control Center"},
                {key:"shift-reports",label:"Звіти змін"}
            ]
            const groups = [
                {key:"center",label:"Заклад",icon:"building"},
                {key:"staff",label:"Персонал",icon:"people"},
                {key:"documents",label:"Документи",icon:"file"},
                {key:"devices",label:"Пристрої",icon:"server"},
                {key:"system",label:"Система",icon:"settings"},
                {key:"operations",label:"Операційний нагляд",icon:"grid"}
            ]
            groups.forEach(function(group) {
                items.push({key:"group:"+group.key,label:group.label,icon:group.icon})
                if (root.adminExpandedGroup !== group.key) return
                root.adminGroups[group.key].forEach(item => items.push(Object.assign({},item,{nested:true})))
                if (group.key === "operations") {
                    const operations = ["Головна","Навантаження","Звіти","Пацієнти","Архів","Архів зміни","Виписки","Телефони","Синхронізація","Сервер"]
                    operations.filter(p => root.pageAllowed(p)).forEach(p => items.push({page:p,label:p === "Головна" ? "Операційний огляд" : p,nested:true}))
                }
            })
            return items
        }
        const pages = api.role === "director"
            ? ["Головна","Психологи","Навантаження","Супервізії","Виписки","Архів зміни","Звіти змін","Повідомлення"]
            : api.role === "reception"
            ? ["Головна","Календар","Електронна черга","Пацієнти","Психологи","Лист очікування","Передача зміни","Сім’ї","Звіти змін","Виклик на табло"]
            : api.role === "psychologist"
            ? ["Головна","Архів зміни","Звіти змін"]
            : ["Головна","Адміністрування","Прийоми","Календар","Електронна черга","Лист очікування","Передача зміни","Пацієнти","Сім’ї","Архів","Архів зміни","Виписки","Психологи","Супервізії","Звіти","Звіти змін","Навантаження","Повідомлення","Виклик на табло","Телефони","Синхронізація","Сервер"]
        const filtered = pages.filter(function(page){ return root.pageAllowed(page) })
        const groups = []
        let last = ""
        filtered.forEach(function(page) {
            const group = root.navGroup(page)
            groups.push({page:page,group:group,header:group!==last})
            last=group
        })
        return groups
    }
    title: api.editionName + (api.authenticated ? " · " + centerName : "")
    color: "#F8F9FB"
    font.pixelSize: 14
    property string page: "Головна"
    property bool homeOpened: false
    property int promptedPersonalShift: 0
    readonly property bool receptionToday: api.role === "reception" && (page === "Головна" || page === "Прийоми")
    readonly property bool todayWorkspace: receptionToday || page === "Прийоми"
    property var cancelledVisit: ({})
    property string suggestedSlot: ""
    readonly property var dayVisits: {
        if (calendarDay === today) return api.visits
        const rows = []
        for (const appointment of api.appointments) {
            if (String(appointment.start).slice(0,10) !== calendarDay) continue
            for (const patient of appointment.patients || []) {
                rows.push({appointment_id:appointment.id, patient_id:patient.id, patient:patient.name,
                           patient_no:patient.patient_no, start:appointment.start, end:appointment.end,
                           psychologist:appointment.psychologist, psychologist_id:appointment.psychologist_id,
                           room:appointment.room, room_id:appointment.room_id, status:appointment.status,
                           kind:appointment.kind, arrived_at:patient.arrived_at, started_at:patient.started_at,
                           completed_at:patient.completed_at, visit_status:patient.visit_status})
            }
        }
        return rows
    }
    readonly property var dayCounts: {
        const counts = {waiting:0, arrived:0, busy:0, completed:0, other:0}
        const booked = new Set()
        for (const item of dayVisits) {
            const status = root.visitStatus(item)
            counts[status]++
            if (status !== "other") booked.add(item.appointment_id)
        }
        counts.booked = booked.size
        return counts
    }
    property var visitMenuRow: ({})
    readonly property string pageTitle: page === "Адміністрування" && api.adminEdition ? (adminWorkspace.section === "overview" ? "Адміністрування" : adminWorkspace.currentSection.label) : page === "Головна" ? (api.role === "reception" ? "Реєстратура" :
        clinician ? "Мої прийоми" : api.role === "director" ? "Медичний нагляд" : "Огляд закладу") :
        page === "Календар" && registeringStaff ? "Записи на прийом" :
        page === "Психологи" && registeringStaff ? "Команда на зміні" : page
    property int bookingPatientId: 0
    property int bookingAssignedPsychId: 0
    property string selectedSlot: ""
    property var bookingOriginal: ({})
    property var waitingOriginal: ({})
    property var bookingParticipants: []
    readonly property var operationPages: ({"Електронна черга":"kioskQueue","Передача зміни":"handover","Лист очікування":"waiting","Сім’ї":"families","Архів":"archive","Архів зміни":"shiftArchive","Супервізії":"supervisions","Повідомлення":"messages","Навантаження":"workload","Звіти":"reports","Звіти змін":"shiftReports","Виклик на табло":"tv","Телефони":"devices","Синхронізація":"recovery"})
    property string calendarDay: today
    property string visitQuery: ""
    property string visitFilter: "all"
    readonly property bool shiftDateMismatch: api.shift.open === true &&
        !!api.shift.shift_date && api.shift.shift_date !== today
    readonly property var visibleVisits: {
        const needle = visitQuery.trim().toLowerCase()
        const items = root.dayVisits
        return items.filter(function(item) {
            const status = root.visitStatus(item)
            if (root.visitFilter !== "all" && status !== root.visitFilter) return false
            if (!needle) return true
            const text = [item.patient, item.patient_no, item.phone, item.psychologist,
                          item.room, item.category].map(function(value) { return String(value || "") }).join(" ").toLowerCase()
            return text.includes(needle)
        })
    }
    readonly property color ink: "#172437"
    readonly property color muted: "#43536A"
    readonly property color accent: "#2454A6"
    readonly property color line: "#D5DEE9"
    readonly property bool clinician: api.role === "psychologist"
    readonly property bool registeringStaff: api.role === "reception" || api.role === "admin"
    readonly property string roleLabel: api.role === "admin" ? "Адміністратор"
        : api.role === "director" ? "Медичний директор" : clinician ? "Клінічний працівник" : "Реєстратура"
    readonly property var pageDescriptions: ({
        "Головна": "Стан роботи центру та швидкий доступ до щоденних дій",
        "Прийоми": "Прибуття пацієнтів і статус консультацій",
        "Пацієнти": "Знайдіть картку за іменем, телефоном або номером",
        "Психологи": "Працівники на зміні та їхня доступність",
        "Календар": "Прийоми за обрану дату, перенесення та скасування",
        "Виписки": "Перегляд і погодження документів центру",
        "Сервер": "Стан серверних служб і робочих пристроїв"
    })
    property string today: Qt.formatDate(new Date(), "yyyy-MM-dd")
    readonly property string calendarLabel: (calendarDay === today ? "Сьогодні, " : "") +
        api.localizedDay(calendarDay)

    readonly property var bookableSlots: api.availableSlots.filter(slot => !waitingOriginal.id ||
        bookingDate.text >= waitingOriginal.date_from && bookingDate.text <= waitingOriginal.date_to &&
        slot >= waitingOriginal.time_from && api.endTime(slot,bookingDuration.value) <= waitingOriginal.time_to)
    function visitStatus(item) {
        if (item.completed_at || item.visit_status === "completed") return "completed"
        if (item.visit_status || item.status === "cancelled" || item.status === "no_show") return "other"
        if (item.started_at) return "busy"
        if (item.arrived_at) return "arrived"
        return "waiting"
    }
    function updateBookingSlots() {
        selectedSlot = ""
        if (bookingDialog.opened) slotDebounce.restart()
    }
    function pageAllowed(next) {
        if (next === "Архів") return api.adminEdition && api.role === "admin"
        if (next === "Електронна черга") return api.workspaceAllowed("kioskQueue") && api.moduleEnabled("appointments")
        if (next === "Звіти змін") return api.workspaceAllowed("shiftReports")
        if (next === "Архів зміни") return api.workspaceAllowed("shiftArchive")
        if (next === "Адміністрування") return api.adminEdition && api.role === "admin"
        if (root.clinician) return next === "Головна"
        const lookup = {
            "Прийоми":"appointments", "Пацієнти":"patients",
            "Психологи":"roster", "Календар":"appointments",
            "Виписки":"documents", "Лист очікування":"appointments", "Передача зміни":"appointments",
            "Сім’ї":"patients", "Архів":"patients", "Виклик на табло":"appointments",
            "Супервізії":"reports", "Навантаження":"reports", "Звіти":"reports", "Повідомлення":"messages"
        }
        const module = lookup[next]
        return !module || api.moduleEnabled(module)
    }
    function showAdminSection(key) {
        if (!api.adminEdition || api.role !== "admin") return
        if (key.indexOf("group:") === 0) { const group = key.slice(6); root.adminExpandedGroup = root.adminExpandedGroup === group ? "" : group; return }
        if (key === "shift-reports") { root.showPage("Звіти змін"); return }
        root.page = "Адміністрування"
        adminWorkspace.select(key)
    }
    function showPage(next) {
        if (!pageAllowed(next)) return
        if (api.adminEdition && api.role === "admin" && next !== "Адміністрування" && page === "Адміністрування") api.leaveAdminSection()
        page = next
        if (operationPages[next]) { operations.section = operationPages[next]; operations.load() }
        if (next === "Адміністрування") adminWorkspace.select("overview")
        if ((next === "Виписки" || next === "Головна" && api.role === "director") && api.moduleEnabled("documents")) api.loadDischarges()
        if (next === "Пацієнти") api.searchPatients(patientSearch.text)
        if (next === "Психологи" || next === "Прийоми" || next === "Календар") api.refresh()
    }
    // Start a real booking flow by selecting a patient from the live directory.
    // The server performs the actual slot and conflict checks in beginBooking().
    function openPatientDirectory(query) {
        if (!pageAllowed("Пацієнти")) return
        patientSearch.text = String(query || "")
        showPage("Пацієнти")
        patientSearch.forceActiveFocus()
    }
    function beginBooking(patient) {
        waitingOriginal = ({})
        bookingOriginal = ({})
        suggestedSlot = ""
        bookingParticipants = [{id:Number(patient.id),name:patient.name || "Пацієнт"}]
        bookingPatientId = Number(patient.id)
        bookingAssignedPsychId = Number(patient.psychologist_id)
        bookingName.text = patient.name || "Пацієнт"
        bookingDate.text = calendarDay
        bookingDuration.value = 60
        bookingRoom.currentIndex = -1
        bookingKind.currentIndex = Math.max(0, ["individual","child","crisis","family","group"].indexOf(patient.last_visit_kind))
        bookingPsych.currentIndex = bookingPsych.indexOfValue(bookingAssignedPsychId)
        bookingDialog.open()
        updateBookingSlots()
    }
    function beginWaiting(entry, freed) {
        beginBooking({id:entry.patient_id,psychologist_id:entry.psychologist_id,name:entry.patient})
        waitingOriginal = entry
        bookingDate.text = entry.date_from > today ? entry.date_from : today
        if (freed && freed.id) {
            bookingDate.text = String(freed.start).slice(0,10)
            bookingDuration.value = api.durationMinutes(freed.start, freed.end)
            bookingRoom.currentIndex = bookingRoom.indexOfValue(Number(freed.room_id))
            suggestedSlot = String(freed.start).slice(11,16)
        }
        updateBookingSlots()
    }
    function todayAppointment(row) {
        const id = Number(row.appointment_id)
        const participants = root.dayVisits.filter(person => Number(person.appointment_id) === id)
        return {id:id, start:row.start, end:row.end, room_id:row.room_id,
                psychologist_id:row.psychologist_id, status:row.status, kind:row.kind,
                patients:participants.map(person => ({name:person.patient, arrived_at:person.arrived_at,
                    started_at:person.started_at, completed_at:person.completed_at, visit_status:person.visit_status}))}
    }
    function askCancel(appointment) {
        cancelDialog.appointment = appointment
        cancelReason.clear()
        cancelDialog.open()
    }
    function canChange(appointment) {
        return ["scheduled","confirmed","draft"].includes(appointment.status) &&
            !(appointment.patients || []).some(person => person.arrived_at || person.started_at || person.completed_at || person.visit_status)
    }
    function beginMove(appointment) {
        waitingOriginal = ({})
        suggestedSlot = ""
        bookingOriginal = appointment
        bookingAssignedPsychId = Number(appointment.psychologist_id)
        bookingName.text = (appointment.patients || []).map(person => person.name).join(", ")
        bookingPatientId = 0
        bookingDate.text = String(appointment.start).slice(0,10)
        bookingDuration.value = api.durationMinutes(appointment.start, appointment.end)
        bookingPsych.currentIndex = bookingPsych.indexOfValue(bookingAssignedPsychId)
        bookingRoom.currentIndex = bookingRoom.indexOfValue(Number(appointment.room_id))
        bookingDialog.open()
        updateBookingSlots()
    }
    function changeCalendar(day) {
        if (!/^\d{4}-\d{2}-\d{2}$/.test(day) || isNaN(Date.parse(day))) return
        calendarDay = day
        calendarField.text = day
        api.setCalendarDate(day)
    }
    function stepCalendar(days) {
        const day = new Date(calendarDay + "T12:00:00Z")
        day.setUTCDate(day.getUTCDate() + days)
        changeCalendar(day.toISOString().slice(0, 10))
    }
    Connections {
        target: api
        function onExitReady() {
            root.confirmedExit = true
            root.close()
        }
        function onDataChanged() {
            if (!api.moduleEnabled("appointments")) {bookingDialog.close();participantsDialog.close()}
            if (!api.moduleEnabled("documents")) dischargeReview.close()
            if (!root.pageAllowed(root.page)) root.page = "Головна"
        }
        function onPersonalShiftChanged() {
            const shift = api.personalShift
            if (api.authenticated && shift.due === true && Number(shift.id)>0 && root.promptedPersonalShift !== Number(shift.id) && !api.working && !clinicianWorkspace.editing) {
                root.promptedPersonalShift = Number(shift.id)
                if (!closeShiftDialog.visible) closeShiftDialog.show(false)
            }
        }
        function onStateChanged() {
            if (api.authenticated && api.role === "admin" && !root.homeOpened) {
                root.homeOpened = true
                root.showPage("Адміністрування")
            }
            if (!api.authenticated) {
                root.homeOpened = false
                root.promptedPersonalShift = 0
                root.adminExpandedGroup = ""
                root.page = "Головна"
                root.changeCalendar(root.today)
                shellSearch.clear()
                root.visitQuery = ""
                root.visitFilter = "all"
                bookingDialog.close()
                newPatientDialog.close()
                dischargeReview.close()
                cancelDialog.close()
                waitingSuggestionsDialog.close()
                exitDialog.close()
                root.cancelledVisit = ({})
                participantsDialog.close()
            }
        }
        function onPatientRegistered(patient, bookAfter) {
            if (bookAfter && Number(patient.id) > 0) root.beginBooking(patient)
        }
        function onSlotsChanged() {
            if (!api.loadingSlots && root.suggestedSlot && bookingDialog.opened) {
                if (root.bookableSlots.includes(root.suggestedSlot)) root.selectedSlot = root.suggestedSlot
                root.suggestedSlot = ""
            }
        }
        function onOperationCompleted(name) {
            if (name === "booking" || name === "workspace" && root.waitingOriginal.id) { bookingDialog.close(); root.waitingOriginal = ({}) }
            if (name === "patient") newPatientDialog.close()
            if (name === "discharge") dischargeReview.close()
            if (name === "cancel") {
                root.cancelledVisit = cancelDialog.appointment
                cancelDialog.close()
                if (api.workspaceAllowed("waiting")) {
                    api.loadWaitingSuggestions(Number(root.cancelledVisit.id))
                    waitingSuggestionsDialog.open()
                }
            }
        }
    }
    Timer {
        id: slotDebounce; interval: 220
        onTriggered: api.loadSlots(bookingDate.text, Number(bookingPsych.currentValue || 0),
            Number(bookingRoom.currentValue || 0), bookingDuration.value, Number(root.bookingOriginal.id || 0))
    }
    Timer { interval:60000;running:root.visible&&api.authenticated;repeat:true;onTriggered:{if(!api.working)api.loadCenterConfiguration()} }
    Timer {
        interval: 15000
        running: root.visible && api.authenticated
        repeat: true
        onTriggered: {
            const previous = root.today
            root.today = Qt.formatDate(new Date(), "yyyy-MM-dd")
            if (root.calendarDay === previous && previous !== root.today) root.changeCalendar(root.today)
            api.refresh()
        }
    }

    function pageIcon(page) {
        const icons = {"Головна":"home","Адміністрування":"settings","Прийоми":"calendar","Календар":"calendar","Лист очікування":"people","Пацієнти":"patient","Сім’ї":"family","Архів":"archive","Архів зміни":"archive","Передача зміни":"swap","Психологи":"people","Супервізії":"shield","Повідомлення":"message","Звіти":"chart","Звіти змін":"file","Навантаження":"chart","Виписки":"file","Виклик на табло":"grid","Електронна черга":"grid","Телефони":"phone","Синхронізація":"update","Сервер":"server"}
        return icons[page] || "grid"
    }
    component SolviaButton: Button {
        id: btn
        property bool primary: false
        property bool subtle: false
        property bool onRail: false
        property bool iconOnly: false
        property string iconName: onRail ? root.pageIcon(text) : ""
        implicitHeight: onRail ? 39 : 36
        implicitWidth: iconOnly ? 42 : Math.max(98, contentItem.implicitWidth + 30)
        leftPadding:iconOnly?10:15; rightPadding:iconOnly?10:15
        font.pixelSize: 13; font.weight: Font.DemiBold
        Accessible.name: text
        contentItem: RowLayout {
            spacing: 12
            CareIcon {
                visible: !!btn.iconName
                name: btn.iconName; tone: btn.primary && !btn.onRail ? "white" : "ink"
                Layout.preferredWidth:22; Layout.preferredHeight:22
            }
            Text {
                visible:!btn.iconOnly
                textFormat:Text.PlainText; text:btn.text; font:btn.font
                color:!btn.enabled ? root.muted : btn.primary && !btn.onRail ? "#FFFFFF" : root.ink
                Layout.fillWidth:true
                horizontalAlignment:btn.onRail ? Text.AlignLeft : Text.AlignHCenter
                verticalAlignment:Text.AlignVCenter; elide:Text.ElideRight
            }
        }
        background: Rectangle {
            radius: 8
            color:!btn.enabled ? "#E8EEF7" : btn.onRail && btn.primary ? "#E9EDF4" : btn.primary ? (btn.hovered ? "#204992" : root.accent) : btn.onRail ? (btn.hovered ? "#F0F2F6" : "transparent")
                 : btn.subtle ? (btn.hovered ? "#EAF2FF" : "transparent") : "#FFFFFF"
            border.color:btn.visualFocus ? "#2454A6" : btn.onRail || btn.subtle || btn.primary ? "transparent" : root.line
            border.width:btn.visualFocus ? 2 : 1
        }
    }
    component CareField: CareTextField {
        id: field
        implicitHeight: 46
        leftPadding: 14; rightPadding: 14
        color: root.ink
        background: Rectangle {
            radius: 13
            color: "#FFFFFF"
            border.color: field.activeFocus ? root.accent : root.line
            border.width: field.activeFocus ? 2 : 1
        }
    }
    component CareSelect: CareComboBox {
        id: select
        implicitHeight: 40
        leftPadding: 12
        contentItem: Label { textFormat:Text.PlainText;
            text: select.displayText || "Оберіть"
            color: select.displayText ? root.ink : root.muted
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
        }
        background: Rectangle {
            radius: 10
            color: select.enabled ? "#FFFFFF" : "#EFF3F8"
            border.color: select.visualFocus ? root.accent : root.line
            border.width: select.visualFocus ? 2 : 1
        }
    }
    component DashboardMetric: Rectangle {
        id: metric
        property string heading: ""
        property string value: "—"
        property string iconName: ""
        property color iconBackground: "#F1F3F7"
        Layout.fillWidth: true
        Layout.minimumWidth: 0
        Layout.preferredWidth: 1
        implicitHeight: 78
        radius: 11
        color: "white"
        border.color: "#E2E6ED"
        RowLayout {
            anchors.fill: parent; anchors.margins: 12; spacing: 9
            Rectangle {
                Layout.preferredWidth: 34; Layout.preferredHeight: 34; radius: 10
                color: metric.iconBackground
                CareIcon { anchors.centerIn: parent; name: metric.iconName; width: 18; height: 18 }
            }
            ColumnLayout {
                Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 2
                Label { Layout.fillWidth: true; text: metric.heading; color: root.muted; font.pixelSize: 11; elide: Text.ElideRight }
                Label { text: metric.value; color: root.ink; font.pixelSize: 24; font.bold: true }
            }
        }
    }
    component QuickAction: Button {
        id: action
        property string iconName: ""
        Layout.fillWidth: true
        implicitHeight: 39
        leftPadding: 9; rightPadding: 9
        hoverEnabled: true
        contentItem: RowLayout {
            spacing: 7
            CareIcon { name: action.iconName; Layout.preferredWidth: 17; Layout.preferredHeight: 17 }
            Label {
                Layout.fillWidth: true; text: action.text; color: action.enabled ? root.ink : root.muted
                font.pixelSize: 12; font.weight: Font.DemiBold; elide: Text.ElideRight
            }
            CareIcon { name: "chevron"; Layout.preferredWidth: 12; Layout.preferredHeight: 12 }
        }
        background: Rectangle {
            radius: 7
            color: action.hovered ? "#EDF2FA" : "#F7F8FA"
            border.color: action.visualFocus ? root.accent : "#EDF0F4"
            border.width: action.visualFocus ? 2 : 1
        }
    }
    component MetricTile: Rectangle {
        property string figure: "—"
        property string heading: ""
        implicitWidth: 160
        implicitHeight: 114
        radius: 12
        color: "#ffffff"
        border.color: "#D5E1F1"
        Column {
            anchors.fill: parent; anchors.margins: 12; spacing: 3
            Text { textFormat:Text.PlainText; text: figure; color: root.ink; font.pixelSize: 25; font.bold: true }
            Text { textFormat:Text.PlainText; width: parent.width; text: heading; color: root.muted; font.pixelSize: 13; wrapMode: Text.WordWrap }
        }
    }
    component StatusChip: Rectangle {
        property string caption: ""
        property string state: "normal"
        implicitWidth: Math.max(100, chipText.implicitWidth + 22)
        implicitHeight: 30
        radius: 15
        color: state === "busy" || state === "waiting" ? "#E7EFFC"
              : state === "available" ? "#E6F3EA" : "#EEF1F6"
        Text { textFormat:Text.PlainText; id: chipText; anchors.centerIn: parent; font.pixelSize: 11; font.bold: true
               color: state === "busy" || state === "waiting" ? "#2454A6"
                : state === "available" ? "#256540" : "#445067"; text: caption }
    }
    component Panel: Rectangle {
        color: "white"
        radius: 12
        border.color: root.line
        implicitHeight: innerContent.implicitHeight + 34
        property alias panelContent: innerContent.data
        ColumnLayout { id: innerContent; x: 17; y: 17; width: parent.width - 34; spacing: 12 }
    }

    Component.onCompleted: api.verifySavedServer()

    // Session tokens intentionally stay in RAM only.
    Item {
        anchors.fill: parent
        visible: !api.authenticated
        id: loginPage
        objectName: "login-page"
        readonly property string installedVersion: Qt.application.version || "Не визначено"
        Rectangle {
            anchors.centerIn: parent
            width: Math.min(980, root.width - 48)
            height: Math.min(520, root.height - 82)
            radius: 18; color: "white"; border.color: root.line
            clip: true
            Rectangle {
                id: brandPanel
                width: Math.floor(parent.width * .43)
                height: parent.height
                color: "#F0F3F7"
                Rectangle { anchors.right: parent.right; width: 1; height: parent.height; color: root.line }
                ColumnLayout {
                    anchors.fill: parent; anchors.margins: 24; spacing: 12
                    RowLayout {
                        Layout.fillWidth: true; spacing: 10
                        Image { source: "qrc:/brand.png"; Layout.preferredWidth: 42; Layout.preferredHeight: 42; fillMode: Image.PreserveAspectFit }
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 3
                            Label { text: "Lemvori Care"; color: root.ink; font.pixelSize: 23; font.bold: true }
                            Label { text: "MED × CODE"; color: root.muted; font.pixelSize: 10; font.letterSpacing: 2 }
                        }
                    }
                    Label { Layout.fillWidth: true; text: api.editionName; color: root.ink; font.pixelSize: 19; font.bold: true; wrapMode: Text.WordWrap }
                    Label { Layout.fillWidth: true; text: "Єдиний простір роботи медичного закладу."; color: root.muted; font.pixelSize: 13; wrapMode: Text.WordWrap }
                    Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: root.line }
                    Label { objectName: "login-release-title"; text: "Останні зміни"; color: root.ink; font.pixelSize: 16; font.bold: true }
                    Repeater {
                        model: ["Окремі Admin та Reception", "Оновлена навігація адміністратора", "Реєстрація пацієнтів та звіти змін"]
                        delegate: RowLayout {
                            required property string modelData
                            Layout.fillWidth: true; spacing: 9
                            Rectangle { Layout.preferredWidth: 6; Layout.preferredHeight: 6; radius: 3; color: "#2454A6" }
                            Label { Layout.fillWidth: true; text: modelData; font.pixelSize: 12; color: root.ink; wrapMode: Text.WordWrap }
                        }
                    }
                    Item { Layout.fillHeight: true }
                    Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: root.line }
                    Label { objectName: "login-installed-version"; Layout.fillWidth: true; text: "Встановлена версія: " + loginPage.installedVersion; color: root.ink; font.pixelSize: 12; font.bold: true; wrapMode: Text.WordWrap }
                    Label { objectName: "login-developer"; text: "Розробник: LemvoriLab"; color: root.muted; font.pixelSize: 12; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                }
            }
            ScrollView {
                id: loginScroll
                anchors.left: brandPanel.right; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom
                leftPadding: 28; rightPadding: 28; topPadding: 26; bottomPadding: 24
                contentWidth: availableWidth; clip: true
                ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                ColumnLayout {
                    id: loginForm
                    width: loginScroll.availableWidth; spacing: 11
                    Label { text: "РОБОЧЕ МІСЦЕ"; color: root.muted; font.pixelSize: 10; font.letterSpacing: 1.6 }
                    Label { text: "Вітаємо у Lemvori Care"; color: root.ink; font.pixelSize: 26; font.bold: true; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                    Label { text: "Увійдіть з обліковим записом закладу"; color: root.muted; font.pixelSize: 13; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                    Label { text: "Логін"; color: root.ink; font.pixelSize: 13; font.bold: true; Layout.topMargin: 9 }
                    CareField {
                        id: username; Layout.fillWidth: true; Layout.preferredHeight: 45
                        Accessible.name: "Логін"; placeholderText: "Введіть логін"
                        selectByMouse: true; enabled: !api.working
                        onAccepted: password.forceActiveFocus()
                    }
                    Label { text: "Пароль"; color: root.ink; font.pixelSize: 13; font.bold: true }
                    CareField {
                        id: password; Layout.fillWidth: true; Layout.preferredHeight: 45
                        Accessible.name: "Пароль"; placeholderText: "Введіть пароль"
                        echoMode: TextInput.Password; enabled: !api.working
                        onAccepted: { if (enter.enabled) enter.clicked() }
                    }
                    SolviaButton {
                        id: enter; Layout.fillWidth: true; Layout.preferredHeight: 46; Layout.topMargin: 3
                        primary: true
                        text: api.working && api.connected ? "Входимо…" : "Увійти"
                        enabled: api.connected && !api.working && !!username.text.trim() && !!password.text
                        onClicked: { api.login(username.text, password.text); password.clear() }
                    }
                    Label { textFormat: Text.PlainText; visible: api.connected && !!api.error && !connectionDialog.visible
                        Layout.fillWidth: true; wrapMode: Text.WordWrap; color: "#8C3632"; font.pixelSize: 12; text: api.error }
                    Rectangle { Layout.fillWidth: true; implicitHeight: 1; Layout.topMargin: 6; color: root.line }
                    RowLayout {
                        Layout.fillWidth: true; spacing: 7
                        Rectangle { Layout.preferredWidth: 8; Layout.preferredHeight: 8; radius: 4; color: api.connected ? "#26845D" : "#94A3B8" }
                        Label { Layout.fillWidth: true; wrapMode: Text.WordWrap; font.pixelSize: 12; color: api.connected ? "#256540" : root.muted
                            text: api.connected ? "Сервер підключено" : api.working ? "Перевіряємо з’єднання…" : api.error ? "З’єднання не встановлено" : "Підключіть сервер центру" }
                    }
                    RowLayout {
                        Layout.fillWidth: true; spacing: 5
                        SolviaButton { Layout.fillWidth: true; visible: !api.adminEdition; text: "Код цього ПК"; subtle: true; onClicked: { api.copyWorkstationCode(); workstationNotice.open() } }
                        SolviaButton { Layout.fillWidth: true; text: "Підключення"; subtle: true; enabled: !api.working || !api.connected; onClicked: connectionDialog.open() }
                    }
                }
            }
        }
        Label {
            anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: 13
            text: "LemvoriLab  ·  Lemvori Care"; font.pixelSize: 11; color: root.muted
        }
    }

    RowLayout {
        anchors.fill: parent; spacing: 0
        visible: api.authenticated
        Rectangle {
            objectName: "care-sidebar"
            Layout.fillHeight: true
            Layout.preferredWidth: root.width < 1100 ? 174 : 222
            color: "#FFFFFF"
            Rectangle { anchors.right: parent.right; width: 1; height: parent.height; color: "#E3E7EE" }
            ColumnLayout {
                anchors.fill: parent; spacing: 0
                RowLayout {
                    Layout.fillWidth: true; Layout.preferredHeight: 64
                    Layout.leftMargin: 13; Layout.rightMargin: 10; spacing: 7
                    Image {
                        objectName: "care-brand-mark"; source: "qrc:/brand.png"
                        Layout.preferredWidth: 30; Layout.preferredHeight: 30
                        fillMode: Image.PreserveAspectFit
                    }
                    Label { Layout.fillWidth: true; text: api.adminEdition ? "Lemvori Care Admin" : "Lemvori Care"; font.pixelSize: api.adminEdition ? 14 : 16; font.bold: true; elide: Text.ElideRight; color: root.ink }
                }
                ScrollView {
                    id: railScroll
                    Layout.fillWidth: true; Layout.fillHeight: true
                    leftPadding: 9; rightPadding: 10; topPadding: 4; bottomPadding: 8
                    clip: true; contentWidth: availableWidth
                    ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                    ColumnLayout {
                        width: railScroll.availableWidth; spacing: 3
                        Repeater {
                            model: root.navigation
                            delegate: ColumnLayout {
                                required property var modelData
                                Layout.fillWidth: true; spacing: 3
                                Label {
                                    visible: modelData.header === true && !!modelData.group && api.role !== "reception" && modelData.group !== "ОГЛЯД"
                                    text: modelData.group || ""; color: root.muted; font.pixelSize: 9; font.bold: true
                                    Layout.fillWidth: true; Layout.leftMargin: 9; Layout.rightMargin: 4
                                    Layout.topMargin: 9; Layout.bottomMargin: 2; wrapMode: Text.WordWrap
                                }
                                SolviaButton {
                                    Layout.fillWidth: true
                                    text: modelData.label || (modelData.page === "Головна" ? (api.role === "reception" ? "Реєстратура" :
                                          root.clinician ? "Мої прийоми" : modelData.page) :
                                          modelData.page === "Календар" && root.registeringStaff ? (root.width < 1100 ? "Календар" : "Записи на прийом") :
                                          modelData.page === "Психологи" && root.registeringStaff ? "Команда на зміні" : modelData.page)
                                    iconName: modelData.icon || (modelData.key ? adminWorkspace.sectionIcon(modelData.key) : root.pageIcon(modelData.page))
                                    onRail: true
                                    primary: modelData.key ? (modelData.key === "shift-reports" ? root.page === "Звіти змін" : root.page === "Адміністрування" && adminWorkspace.section === modelData.key) : root.page === modelData.page
                                    enabled: !api.working
                                    leftPadding: modelData.nested ? 20 : 9; rightPadding: 6
                                    ToolTip.visible: hovered && (modelData.label || text).length > 18
                                    ToolTip.text: text
                                    onClicked: modelData.key ? root.showAdminSection(modelData.key) : root.showPage(modelData.page)
                                }
                            }
                        }
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true; Layout.margins: 12; spacing: 5
                    Label {
                        Layout.fillWidth: true; textFormat: Text.PlainText; text: root.centerName
                        elide: Text.ElideRight; color: root.ink; font.pixelSize: 12; font.bold: true
                    }
                    Label {
                        Layout.fillWidth: true
                        text: api.shift.open ? "●  Заклад працює" : "○  Заклад не активований"
                        color: api.shift.open ? "#22633D" : root.muted; font.pixelSize: 11
                    }
                    Label {
                        visible: api.personalShift.open === true; Layout.fillWidth: true
                        text: "Моя зміна до: " + String(api.personalShift.ends_at || "").replace("T"," ")
                        color: root.muted; font.pixelSize: 11; wrapMode: Text.WordWrap
                    }
                    SolviaButton {
                        Layout.fillWidth: true; enabled: !api.working
                        text: "Завершити зміну"; onClicked: closeShiftDialog.show(false)
                    }
                    SolviaButton {
                        Layout.fillWidth: true; visible: api.role === "admin" && api.shift.open === false; enabled: !api.working
                        text: "Активувати роботу закладу"
                        onClicked: api.setShift(true)
                    }
                }
            }
        }
        ColumnLayout {
            Layout.fillWidth: true; Layout.fillHeight: true; spacing: 0
            Rectangle {
                Layout.fillWidth: true; Layout.preferredHeight: 64
                color: "white"
                Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: "#E3E7EE" }
                RowLayout {
                    anchors.fill: parent; anchors.leftMargin: 18; anchors.rightMargin: 15; spacing: 8
                    Label {
                        Layout.fillWidth: true; Layout.minimumWidth: 0; objectName: root.page === "Головна" && !root.clinician ? "homepage-welcome" : ""
                        text: root.pageTitle; color: root.ink; font.pixelSize: 20; font.bold: true; elide: Text.ElideRight
                    }
                    CareField {
                        id: shellSearch
                        objectName: "care-global-search"
                        visible: root.registeringStaff && root.pageAllowed("Пацієнти")
                        Layout.minimumWidth: 142; Layout.preferredWidth: root.width >= 1100 ? 268 : 176
                        Layout.preferredHeight: 34
                        placeholderText: "Пошук пацієнта…"
                        Accessible.name: "Глобальний пошук карток пацієнтів"
                        selectByMouse: true
                        leftPadding: 31
                        onAccepted: root.openPatientDirectory(text.trim())
                        Item {
                            x: 10; y: (shellSearch.height - 14) / 2; width: 15; height: 14
                            Rectangle { width: 10; height: 10; radius: 5; color: "transparent"; border.color: root.muted }
                            Rectangle { x: 8; y: 9; width: 5; height: 1; rotation: 45; color: root.muted }
                        }
                        background: Rectangle { radius: 8; color: "#F4F6F9"; border.color: shellSearch.activeFocus ? root.accent : "#E8EBF1" }
                    }
                    Label {
                        visible: !api.online
                        text: "Офлайн"; color: "#9A302D"; font.pixelSize: 11; font.bold: true
                        Accessible.name: "Сервер недоступний"
                    }
                    SolviaButton { text: "Сповіщення"; iconName: "bell"; iconOnly: true; subtle: true; onClicked: statusDialog.open() }
                    Button {
                        id: accountButton
                        text: api.displayName || "Профіль"
                        Accessible.name: text + " · " + root.roleLabel
                        Layout.preferredWidth: root.width >= 1100 ? 166 : 140
                        Layout.preferredHeight: 43
                        padding: 5; hoverEnabled: true; enabled: !api.working
                        ToolTip.visible: hovered && nameCaption.truncated
                        ToolTip.text: text
                        onClicked: profileDialog.open()
                        contentItem: RowLayout {
                            spacing: 6
                            Rectangle {
                                Layout.preferredWidth: 28; Layout.preferredHeight: 28; radius: 14; color: "#EFF2F7"
                                CareIcon { anchors.centerIn: parent; name: "profile"; width: 16; height: 16 }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 1
                                Label { id: nameCaption; Layout.fillWidth: true; textFormat: Text.PlainText; text: accountButton.text; elide: Text.ElideRight; font.bold: true; font.pixelSize: 12; color: root.ink }
                                Label { Layout.fillWidth: true; text: root.roleLabel; elide: Text.ElideRight; font.pixelSize: 10; color: root.muted }
                            }
                            CareIcon { name: "chevron"; rotation: 90; Layout.preferredWidth: 12; Layout.preferredHeight: 12 }
                        }
                        background: Rectangle {
                            radius: 7; color: accountButton.hovered ? "#F1F4F8" : "white"
                            border.color: accountButton.visualFocus ? root.accent : "transparent"
                        }
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true; Layout.fillHeight: true; spacing: 0
            AdminWorkspace {
                id: adminWorkspace
                visible: root.page === "Адміністрування" && api.adminEdition && api.authenticated
                Layout.fillWidth: true; Layout.fillHeight: true
                bridge: api
                onSectionChanged: {
                    if (!api.adminEdition) return
                    for (const group of Object.keys(root.adminGroups)) {
                        if (root.adminGroups[group].some(item => item.key === section)) { root.adminExpandedGroup = group; return }
                    }
                }
                onOpenShiftReports: root.showPage("Звіти змін")
                onOpenOperation: function(page) { root.showPage(page) }
            }
            OperationsWorkspace {
                id: operations
                bridge: api
                visible: !!root.operationPages[root.page] && api.authenticated
                Layout.fillWidth:true; Layout.fillHeight:true
                onBookPatient: function(patient) { root.beginBooking(patient) }
                onBookWaiting: function(entry) { root.beginWaiting(entry) }
            }
            ScrollView {
                visible: root.page !== "Адміністрування" && !root.operationPages[root.page]
                id: scrollArea
                Layout.fillHeight:true; Layout.fillWidth:true; clip:true
                padding: 22
                ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
                contentWidth: availableWidth
                ColumnLayout {
                    id: contentCol
                    width: scrollArea.availableWidth
                    spacing:18
                    RowLayout {
                        visible: !root.todayWorkspace
                        Layout.fillWidth:true
                        ColumnLayout {
                            Layout.fillWidth: true; spacing: 4
                            Label {
                                Layout.fillWidth: true; visible: !!text; wrapMode: Text.WordWrap
                                text: root.clinician && root.page === "Головна"
                                      ? api.localizedDay(root.today) : root.pageDescriptions[root.page] || ""
                                color: root.muted; font.pixelSize: 13
                            }
                        }
                        SolviaButton { text:"+ Новий пацієнт"; visible:api.role!=="director"&&root.page==="Пацієнти";
                            primary:true; onClicked:newPatientDialog.open() }
                    }
                    Rectangle {
                        visible: api.error.length>0 || api.notice.length>0
                        Layout.fillWidth:true; Layout.preferredHeight:noticeText.implicitHeight + 22
                        color: api.error ? "#fff2ef" : "#eaf5ef"; radius:10
                        Text { textFormat:Text.PlainText; id:noticeText; anchors.fill:parent; anchors.margins:11; color:api.error?"#a04439":"#287950";
                               font.pixelSize:12; text:api.error||api.notice; wrapMode:Text.WordWrap }
                    }

                    ClinicianWorkspace {
                        id: clinicianWorkspace
                        visible: root.page === "Головна" && root.clinician
                        Layout.fillWidth: true
                        bridge: api
                        onOpenPatient: function(id) { operations.openPatient(id) }
                    }
                    ColumnLayout {
                        visible: root.page === "Головна" && !root.clinician && api.role !== "reception"
                        Layout.fillWidth:true; spacing:18
                        Rectangle {
                            visible: api.blockedModules.length > 0
                            Layout.fillWidth: true
                            Layout.preferredHeight: 42
                            color: "#E7EEF0"; radius: 12
                            Text { textFormat:Text.PlainText;
                                anchors.centerIn: parent
                                text: "Деякі робочі розділи обмежені адміністратором"
                                color: root.muted; font.pixelSize: 12
                            }
                        }
                        Rectangle {
                            Layout.fillWidth: true; Layout.preferredHeight: 138
                            radius: 20; color: api.role === "reception" ? "#0D655F" : "#173968"
                            RowLayout {
                                anchors.fill: parent; anchors.margins: 22; spacing: 18
                                ColumnLayout {
                                    Layout.fillWidth: true; spacing: 7
                                    Label { textFormat:Text.PlainText;
                                        text: api.role === "director" ? "МЕДИЧНИЙ ДИРЕКТОР" : api.role === "admin" ? "АДМІНІСТРУВАННЯ" : "РЕЄСТРАТУРА"
                                        color: "#C8D4DC"; font.pixelSize: 10; font.letterSpacing: 1.5
                                    }
                                    Label { textFormat:Text.PlainText;
                                        text: api.role === "director" ? "Огляд роботи центру" : api.role === "admin" ? "Панель управління закладом" : "Робоча зміна реєстратури"
                                        color: "#FFFFFF"; font.bold: true; font.pixelSize: 23
                                    }
                                    Label { textFormat:Text.PlainText;
                                        text: api.role === "director" ? "Дані центру та навантаження команди" : api.role === "admin" ? "Працівники, доступи, профіль, документи та сервер" : "Пошук пацієнта, реєстрація прибуття та запис"
                                        color: "#E0E8EC"; font.pixelSize: 13; wrapMode: Text.WordWrap
                                        Layout.fillWidth: true
                                    }
                                }
                                SolviaButton {
                                    visible: api.role === "reception" && root.pageAllowed("Пацієнти") && root.pageAllowed("Прийоми")
                                    text: "+ Записати на прийом"
                                    Accessible.name: "Відкрити пошук пацієнта для запису"
                                    onClicked: root.openPatientDirectory("")
                                }
                                SolviaButton {
                                    visible: api.adminEdition && api.role === "admin"
                                    text: "Відкрити адміністрування"
                                    onClicked: root.showPage("Адміністрування")
                                }
                                SolviaButton {
                                    visible: api.role === "director"
                                    text: "Переглянути виписки"
                                    onClicked: root.showPage("Виписки")
                                }
                            }
                        }
                        RowLayout {
                            visible: api.role !== "director" && root.pageAllowed("Пацієнти"); Layout.fillWidth: true; spacing: 10
                            CareField {
                                id: quickPatientSearch
                                Layout.fillWidth: true; Layout.preferredHeight: 46
                                Accessible.name: "Швидкий пошук пацієнта"
                                placeholderText: "Знайти пацієнта за ПІБ, телефоном або номером картки"
                                selectByMouse: true
                                onAccepted: root.openPatientDirectory(text)
                            }
                            SolviaButton {
                                text: "Знайти й записати"; primary: true
                                onClicked: root.openPatientDirectory(quickPatientSearch.text)
                            }
                        }
                        GridLayout {
                            Layout.fillWidth:true; columns: root.width < 1130 ? 2 : 4
                            columnSpacing:12; rowSpacing:12
                            MetricTile { Layout.fillWidth:true; figure:String(api.role === "director" ? (api.overview.total_patients ?? "—") : (api.overview.counts ? api.overview.counts.waiting : "—")); heading:api.role === "director" ? "Пацієнти центру" : "Очікують прийому" }
                            MetricTile { Layout.fillWidth:true; figure:String(api.role === "director" ? (api.overview.consultations ?? "—") : (api.overview.counts ? api.overview.counts.arrived : "—")); heading:api.role === "director" ? "Консультації за місяць" : "Прибули" }
                            MetricTile { Layout.fillWidth:true; figure:String(api.role === "director" ? (api.overview.active_courses ?? "—") : (api.overview.counts ? api.overview.counts.completed : "—")); heading:api.role === "director" ? "Активні курси" : "Завершені прийоми" }
                            MetricTile { Layout.fillWidth:true; figure:String((api.overview.active_patients !== undefined ? api.overview.active_patients : "—")); heading:"Активні пацієнти" }
                        }
                        Flow {
                            Layout.fillWidth:true; Layout.preferredHeight: childrenRect.height
                            spacing:12
                            SolviaButton { text:"+ Новий запис"; visible: api.role !== "director" && root.pageAllowed("Пацієнти"); primary:true; onClicked:root.openPatientDirectory("") }
                            SolviaButton { text:"Прийоми сьогодні"; visible: api.role !== "director" && root.pageAllowed("Прийоми"); onClicked:root.showPage("Прийоми") }
                            SolviaButton { text:"Психологи на зміні"; visible: root.pageAllowed("Психологи"); onClicked:root.showPage("Психологи") }
                            SolviaButton { text:"+ Новий пацієнт"; visible:api.role!=="director" && root.pageAllowed("Пацієнти"); onClicked:newPatientDialog.open() }
                            SolviaButton { text:"Календар"; visible:api.role!=="director" && root.pageAllowed("Календар"); onClicked:root.showPage("Календар") }
                            SolviaButton { text:"Виписки"; visible:api.role==="director" && root.pageAllowed("Виписки"); onClicked:root.showPage("Виписки") }
                        }
                        ColumnLayout {
                            visible: api.role === "director"; Layout.fillWidth: true; spacing: 9
                            Panel {
                                Layout.fillWidth: true
                                visible: api.moduleEnabled("documents")
                                panelContent: [
                                    RowLayout {
                                        Layout.fillWidth: true
                                        Label { Layout.fillWidth: true; text: "Виписки на погодженні"; font.bold: true; font.pixelSize: 18 }
                                        SolviaButton { text: "Усі виписки"; onClicked: root.showPage("Виписки") }
                                    },
                                    Repeater {
                                        model: api.dischargeRows.filter(row => row.workflow_status === "review")
                                        delegate: RowLayout {
                                            required property var modelData
                                            Layout.fillWidth: true
                                            Label { Layout.fillWidth: true; textFormat: Text.PlainText; text: modelData.title || ("Виписка №" + modelData.id); elide: Text.ElideRight }
                                            SolviaButton {
                                                text: "Переглянути"
                                                onClicked: { dischargeReview.record = modelData; dischargeReview.open() }
                                            }
                                        }
                                    },
                                    Label { visible: !api.dischargeRows.some(row => row.workflow_status === "review"); text: "Виписок на погодженні немає."; color: root.muted }
                                ]
                            }
                            Panel {
                                Layout.fillWidth: true
                                visible: api.moduleEnabled("appointments")
                                panelContent: [
                                    Label { text: "Незавершені завдання попередніх змін"; font.bold: true; font.pixelSize: 18 },
                                    Label { visible: !api.overdueHandover.length; text: "Незавершених завдань немає."; color: root.muted },
                                    Repeater {
                                        model: api.overdueHandover
                                        delegate: ColumnLayout {
                                            required property var modelData
                                            Layout.fillWidth: true
                                            Label { Layout.fillWidth: true; textFormat: Text.PlainText; text: modelData.summary; wrapMode: Text.WordWrap; font.bold: true }
                                            Label {
                                                Layout.fillWidth: true; textFormat: Text.PlainText; wrapMode: Text.WordWrap
                                                text: [modelData.shift_date, modelData.accepted_by || "Очікує відповідального"].filter(Boolean).join(" · ")
                                                color: root.muted
                                            }
                                        }
                                    }
                                ]
                            }
                            Text { textFormat:Text.PlainText; text:"Навантаження за місяць"; color:root.ink; font.bold:true; font.pixelSize:18 }
                            Repeater {
                                model: api.overview.load || []
                                delegate: Rectangle {
                                    required property var modelData
                                    Layout.fillWidth: true; implicitHeight: 48; radius: 12; color:"#D5DEE9"
                                    RowLayout {
                                        anchors.fill: parent; anchors.margins: 10
                                        Text { textFormat:Text.PlainText; Layout.fillWidth:true; elide:Text.ElideRight; text:modelData.name || "Психолог"; color:root.ink; font.bold:true }
                                        Text { textFormat:Text.PlainText; text:String(modelData.appointments ?? 0) + " прийомів · " + String(modelData.hours ?? 0) + " год"; color:root.muted }
                                    }
                                }
                            }
                        }
                        Panel {
                            visible: api.role !== "director"
                            Layout.fillWidth:true
                            panelContent: [
                                Text { textFormat:Text.PlainText; text:"Найближчі прийоми"; font.pixelSize:18; font.bold:true; color:root.ink },
                                Repeater {
                                    model: api.overview.next || []
                                    delegate: Rectangle {
                                        required property var modelData
                                        Layout.fillWidth:true; implicitHeight:54; radius:8; color:"#E8EEF7"
                                        RowLayout { anchors.fill:parent; anchors.margins:12
                                            Text { textFormat:Text.PlainText; text:String(modelData.start||"").slice(11,16); font.bold:true; color:root.ink }
                                            Text { textFormat:Text.PlainText; text:modelData.patient||""; Layout.fillWidth:true; color:root.ink }
                                            Text { textFormat:Text.PlainText; text:modelData.psychologist||""; color:root.muted; font.pixelSize:12 }
                                        }
                                    }
                                },
                                Text { textFormat:Text.PlainText; visible:!(api.overview.next||[]).length; text:"Найближчих прийомів немає."; color:root.muted; font.pixelSize:13 },
                                SolviaButton { text: "Відкрити всі прийоми"; onClicked: root.showPage("Прийоми") }
                            ]
                        }
                    }

                    ColumnLayout {
                        visible: root.todayWorkspace
                        Layout.fillWidth: true; spacing: 13
                        GridLayout {
                            Layout.fillWidth: true
                            columns: width >= 615 ? 4 : 2
                            columnSpacing: 10; rowSpacing: 8
                            DashboardMetric {
                                heading: "Записи на день"; iconName: "calendar"
                                value: api.online || root.dayVisits.length ? String(root.dayCounts.booked) : "—"
                            }
                            DashboardMetric {
                                heading: "Прийняті пацієнти"; iconName: "patient"; iconBackground: "#EAF4EE"
                                value: api.online || root.dayVisits.length ? String(root.dayCounts.completed) : "—"
                            }
                            DashboardMetric {
                                heading: "Активні картки"; iconName: "people"
                                value: String(api.overview.active_patients ?? "—")
                            }
                            DashboardMetric {
                                heading: "Прибули й очікують"; iconName: "bell"; iconBackground: "#EDF3FC"
                                value: api.online || root.dayVisits.length ? String(root.dayCounts.arrived) : "—"
                            }
                        }
                        GridLayout {
                            id: receptionGrid
                            Layout.fillWidth: true
                            columns: width >= 860 ? 2 : 1
                            columnSpacing: 12; rowSpacing: 12
                            Panel {
                                Layout.fillWidth: true; Layout.minimumWidth: 0
                                Layout.alignment: Qt.AlignTop
                                panelContent: [
                                    RowLayout {
                                        Layout.fillWidth: true; spacing: 6
                                        Label {
                                            objectName: "dashboard-day"
                                            Layout.fillWidth: true; Layout.minimumWidth: 0
                                            text: root.calendarLabel; color: root.ink; font.pixelSize: 17; font.bold: true
                                            elide: Text.ElideRight
                                        }
                                        SolviaButton { text: "‹"; Accessible.name: "Попередній день"; implicitWidth: 31; leftPadding: 3; rightPadding: 3; subtle: true; onClicked: root.stepCalendar(-1) }
                                        SolviaButton { text: "›"; Accessible.name: "Наступний день"; implicitWidth: 31; leftPadding: 3; rightPadding: 3; subtle: true; onClicked: root.stepCalendar(1) }
                                        SolviaButton { text: "Сьогодні"; implicitWidth: 80; leftPadding: 8; rightPadding: 8; visible: root.calendarDay !== root.today; onClicked: root.changeCalendar(root.today) }
                                        Rectangle {
                                            Layout.preferredWidth: 58; Layout.preferredHeight: 34; radius: 7
                                            color: "#E9EDF4"
                                            Label { anchors.centerIn: parent; text: "Список"; color: root.ink; font.pixelSize: 12; font.bold: true }
                                        }
                                        SolviaButton { text: "Календар"; implicitWidth: 89; leftPadding: 8; rightPadding: 8; visible: root.pageAllowed("Календар"); onClicked: root.showPage("Календар") }
                                    },
                                    CareField {
                                        Layout.fillWidth: true; Layout.preferredHeight: 34
                                        text: root.visitQuery; placeholderText: "Пошук у записах дня"
                                        Accessible.name: "Пошук у записах дня"
                                        selectByMouse: true; onTextEdited: root.visitQuery = text
                                    },
                                    Flow {
                                        Layout.fillWidth: true; spacing: 4
                                        Repeater {
                                            model: [{key:"all",title:"Усі"}, {key:"waiting",title:"Заплановано"}, {key:"arrived",title:"Прибули"},
                                                    {key:"busy",title:"На прийомі"}, {key:"completed",title:"Завершені"}, {key:"other",title:"Закриті"}]
                                            delegate: SolviaButton {
                                                required property var modelData
                                                text: modelData.title
                                                implicitWidth: Math.max(44, contentItem.implicitWidth + 18)
                                                implicitHeight: 29; leftPadding: 8; rightPadding: 8
                                                onRail: true; iconName: ""; primary: root.visitFilter === modelData.key
                                                onClicked: root.visitFilter = modelData.key
                                            }
                                        }
                                    },
                                    Repeater {
                                        model: root.visibleVisits
                                        delegate: Rectangle {
                                            id: visitCard
                                            required property var modelData
                                            required property int index
                                            readonly property string progress: root.visitStatus(modelData)
                                            readonly property bool canArrive: root.calendarDay === root.today && progress === "waiting"
                                                && ["scheduled","confirmed"].includes(modelData.status)
                                            Layout.fillWidth: true
                                            implicitHeight: visitLine.implicitHeight + 15; radius: 8
                                            color: index % 2 === 0 ? "#F5F7FB" : "#FFFFFF"
                                            RowLayout {
                                                id: visitLine
                                                width: parent.width - 14; x: 7; anchors.verticalCenter: parent.verticalCenter
                                                spacing: 7
                                                Label {
                                                    Layout.preferredWidth: 44; text: String(modelData.start || "").slice(11,16)
                                                    color: root.ink; font.bold: true; font.pixelSize: 13
                                                }
                                                Rectangle {
                                                    Layout.preferredWidth: 28; Layout.preferredHeight: 28; radius: 14
                                                    color: "#EDF0F5"
                                                    CareIcon { anchors.centerIn: parent; name: "profile"; width: 15; height: 15 }
                                                }
                                                ColumnLayout {
                                                    Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 2
                                                    Label {
                                                        Layout.fillWidth: true; textFormat: Text.PlainText; elide: Text.ElideRight
                                                        text: modelData.patient || "Пацієнт"; font.bold: true; color: root.ink
                                                        ToolTip.visible: truncated && nameHover.hovered
                                                        ToolTip.text: text
                                                        HoverHandler { id: nameHover }
                                                    }
                                                    Label {
                                                        Layout.fillWidth: true; textFormat: Text.PlainText; elide: Text.ElideRight
                                                        text: [modelData.psychologist, modelData.room].filter(Boolean).join(" · ")
                                                        color: root.muted; font.pixelSize: 11
                                                        ToolTip.visible: truncated && detailHover.hovered
                                                        ToolTip.text: text
                                                        HoverHandler { id: detailHover }
                                                    }
                                                    Label { visible: modelData.consent_complete === false; text: "Бракує згоди"; color: "#9A302D"; font.pixelSize: 11 }
                                                }
                                                StatusChip {
                                                    state: ["arrived","completed"].includes(visitCard.progress) ? "available" : visitCard.progress === "busy" ? "busy" : "normal"
                                                    caption: visitCard.progress === "completed" ? "Прийнято" : visitCard.progress === "busy" ? "На прийомі" :
                                                             visitCard.progress === "arrived" ? "Прибув" : visitCard.progress === "other" ? "Закрито" : "Заплановано"
                                                }
                                                SolviaButton {
                                                    text: "Пацієнт прибув"; visible: visitCard.canArrive && visitCard.width > 555
                                                    implicitWidth: 118; leftPadding: 6; rightPadding: 6; implicitHeight: 29
                                                    enabled: !api.working
                                                    onClicked: api.markArrived(Number(modelData.appointment_id), Number(modelData.patient_id))
                                                }
                                                SolviaButton {
                                                    id: visitOptions
                                                    objectName: "visit-actions-" + modelData.appointment_id + "-" + modelData.patient_id
                                                    text: "⋯"; Accessible.name: "Дії з прийомом"
                                                    implicitWidth: 32; implicitHeight: 29; leftPadding: 3; rightPadding: 3
                                                    onClicked: {
                                                        root.visitMenuRow = modelData
                                                        visitMenu.popup(visitOptions, 0, visitOptions.height)
                                                    }
                                                }
                                            }
                                        }
                                    },
                                    Label {
                                        Layout.fillWidth: true; visible: !root.visibleVisits.length
                                        text: !root.dayVisits.length ? "На цю дату записів немає." : "За вибраними умовами записів немає."
                                        color: root.muted; wrapMode: Text.WordWrap; Layout.topMargin: 6; Layout.bottomMargin: 5
                                    }
                                ]
                            }
                            Panel {
                                Layout.fillWidth: receptionGrid.columns === 1
                                Layout.preferredWidth: 238; Layout.alignment: Qt.AlignTop
                                panelContent: [
                                    Label { text: "Швидкі дії"; font.bold: true; font.pixelSize: 17; color: root.ink },
                                    QuickAction {
                                        objectName: "quick-new-visit"; text: "Новий запис"; iconName: "calendar"
                                        visible: root.pageAllowed("Пацієнти"); onClicked: root.openPatientDirectory("")
                                    },
                                    QuickAction {
                                        objectName: "quick-add-patient"; text: "Додати пацієнта"; iconName: "patient"
                                        visible: root.pageAllowed("Пацієнти"); onClicked: newPatientDialog.open()
                                    },
                                    QuickAction {
                                        text: "Знайти пацієнта"; iconName: "profile"
                                        visible: root.pageAllowed("Пацієнти"); onClicked: shellSearch.forceActiveFocus()
                                    },
                                    QuickAction {
                                        text: "Команда на зміні"; iconName: "people"
                                        visible: root.pageAllowed("Психологи"); onClicked: root.showPage("Психологи")
                                    }
                                ]
                            }
                        }
                    }

                    // Server-backed patient directory with bounded pages and an explicit total.
                    ColumnLayout {
                        visible: root.page==="Пацієнти"; Layout.fillWidth:true; spacing:12
                        CareField {
                            id: patientSearch; Layout.fillWidth:true
                            placeholderText:"Пошук за ПІБ, номером картки або телефоном"
                            selectByMouse:true
                            onTextEdited: patientDebounce.restart()
                        }
                        Timer { id:patientDebounce; interval:350; onTriggered:api.searchPatients(patientSearch.text) }
                        RowLayout {
                            Layout.fillWidth: true
                            Label { textFormat:Text.PlainText;
                                text: api.patientsLoading ? "Завантажуємо картки…" : "Знайдено пацієнтів: " + api.patientTotal
                                color: root.muted; font.pixelSize: 12
                            }
                            Item { Layout.fillWidth: true }
                            SolviaButton { text: "+ Новий пацієнт"; primary: true; onClicked: newPatientDialog.open() }
                        }
                        Repeater {
                            model: api.patients
                            delegate: Panel {
                                required property var modelData
                                Layout.fillWidth:true
                                panelContent: [
                                    RowLayout {
                                        Layout.fillWidth:true; spacing:12
                                        ColumnLayout {
                                            Layout.fillWidth:true
                                            Text { textFormat:Text.PlainText; text:modelData.name||""; color:root.ink; font.pixelSize:16; font.bold:true }
                                            Text { textFormat:Text.PlainText; text:"№ "+(modelData.patient_no||"—")+" · "+(modelData.psychologist||"Психолог не призначений");
                                                   color:root.muted; font.pixelSize:12 }
                                            Text { textFormat:Text.PlainText; text:[modelData.phone,modelData.category].filter(Boolean).join(" · ");
                                                   color:root.muted; font.pixelSize:12 }
                                        }
                                        SolviaButton { text:"Картка"; visible:api.workspaceAllowed("patient"); onClicked:operations.openPatient(modelData.id) }
                                        SolviaButton { text:"Записати на прийом"; onClicked:root.beginBooking(modelData) }
                                    }
                                ]
                            }
                        }
                        RowLayout {
                            visible: !api.patientsLoading && api.patientTotal > 0
                            Layout.fillWidth: true; spacing: 12
                            SolviaButton {
                                text: "‹ Попередня"
                                enabled: !api.patientsLoading && api.patientPage > 1
                                onClicked: api.loadPatientPage(api.patientPage - 1)
                            }
                            Item { Layout.fillWidth: true }
                            Text { textFormat:Text.PlainText;
                                text: "Сторінка " + api.patientPage + " із " + Math.max(1, Math.ceil(api.patientTotal / 25))
                                color:root.muted; font.pixelSize: 13
                            }
                            Item { Layout.fillWidth: true }
                            SolviaButton {
                                text: "Наступна ›"
                                enabled: !api.patientsLoading && api.patientPage * 25 < api.patientTotal
                                onClicked: api.loadPatientPage(api.patientPage + 1)
                            }
                        }
                        Panel {
                            visible: !api.patientsLoading && api.patients.length===0
                            Layout.fillWidth: true
                            panelContent: [
                                Text { textFormat:Text.PlainText; text: "Нічого не знайдено"; color:root.ink; font.pixelSize:17; font.bold:true },
                                Text { textFormat:Text.PlainText; text: "Перевірте ПІБ, номер картки або телефон. Якщо людина звернулася вперше — створіть картку."; color:root.muted; wrapMode:Text.WordWrap },
                                SolviaButton { text: "+ Створити картку пацієнта"; primary:true; onClicked: newPatientDialog.open() }
                            ]
                        }
                    }

                    // Roster endpoint is optional until the server-side PR is merged.
                    ColumnLayout {
                        visible:root.page==="Психологи"; Layout.fillWidth:true; spacing:13
                        Text { textFormat:Text.PlainText; text:"Статуси обчислюються за прийомами; підключення телефона показано окремо.";
                               color:root.muted; font.pixelSize:12 }
                        Rectangle {
                            visible:!api.rosterSupported
                            Layout.fillWidth:true; implicitHeight:70; color:"#fff7e4"; radius:12
                            Text { textFormat:Text.PlainText; anchors.fill:parent; anchors.margins:16; wrapMode:Text.WordWrap
                                   color:"#77591a"; font.pixelSize:13
                                   text:"Сервер ще не підтримує табло психологів. Після встановлення серверного модуля склад зміни з'явиться тут автоматично." }
                        }
                        Repeater {
                            model: api.roster
                            delegate: Panel {
                                required property var modelData
                                Layout.fillWidth:true
                                panelContent: [
                                    RowLayout {
                                        Layout.fillWidth:true; spacing:14
                                        ColumnLayout {
                                            Layout.fillWidth:true
                                            Text { textFormat:Text.PlainText; text:modelData.name||""; color:root.ink; font.pixelSize:16; font.bold:true }
                                            Text { textFormat:Text.PlainText; text:modelData.on_shift
                                                ? (modelData.connected ? "● Телефон на зв'язку" : "○ Телефон не на зв'язку")
                                                : "Поза поточною зміною"; color:root.muted; font.pixelSize:12 }
                                        }
                                        StatusChip {
                                            state:modelData.status||"normal"
                                            caption:modelData.status==="busy"?"На консультації":modelData.status==="waiting"?"Очікує пацієнт":modelData.status==="available"?"Вільний":modelData.status==="leave"?"У відпустці":"Поза зміною"
                                        }
                                        Text { textFormat:Text.PlainText; text:"У роботі: "+(modelData.busy_count||0)+"   Очікують: "+(modelData.waiting_count||0);
                                               font.pixelSize:11; color:root.muted; visible:modelData.on_shift }
                                        SolviaButton { text:modelData.on_shift?"Зняти":"Додати"; visible:api.role==="admin"; enabled:!api.working && modelData.status!=="leave"
                                            onClicked: modelData.on_shift
                                                ? (root.pendingStaffId=Number(modelData.id),confirmUnassign.open())
                                                : api.assignPsychologist(Number(modelData.id),true) }
                                    }
                                ]
                            }
                        }
                    }

                    // Calendar uses live appointment data without extra web rendering.
                    ColumnLayout {
                        visible:root.page==="Календар"; Layout.fillWidth:true; spacing:12
                        Panel {
                            Layout.fillWidth: true
                            panelContent: [
                                Flow {
                                    objectName: "calendar-toolbar"
                                    Layout.fillWidth: true; spacing: 8
                                    SolviaButton { text: "‹"; Accessible.name: "Попередній день"; width: 40; leftPadding: 5; rightPadding: 5; onClicked: root.stepCalendar(-1) }
                                    CareField {
                                        id: calendarField; objectName: "calendar-date-field"; text: root.calendarDay; inputMask: "9999-99-99"
                                        Accessible.name: "Дата календаря"; width: 120; height: 36
                                        onEditingFinished: root.changeCalendar(text)
                                    }
                                    SolviaButton { text: "›"; Accessible.name: "Наступний день"; width: 40; leftPadding: 5; rightPadding: 5; onClicked: root.stepCalendar(1) }
                                    SolviaButton { text: "Сьогодні"; width: 96; onClicked: root.changeCalendar(root.today) }
                                    SolviaButton {
                                        objectName: "calendar-list-switch"
                                        text: "Список"; width: 94; visible: root.registeringStaff
                                        onClicked: root.showPage(api.role === "reception" ? "Головна" : "Прийоми")
                                    }
                                    Label { text: "Прийомів: " + api.appointments.length; topPadding: 9; color: root.muted }
                                }
                            ]
                        }
                        Repeater {
                            model:api.appointments
                            delegate: Panel {
                                required property var modelData
                                Layout.fillWidth:true
                                panelContent: [
                                    RowLayout {
                                        Layout.fillWidth:true
                                        Text { textFormat:Text.PlainText; text:String(modelData.start||"").slice(11,16)+" — "+String(modelData.end||"").slice(11,16);
                                               font.bold:true; color:root.accent }
                                        ColumnLayout {
                                            Layout.fillWidth:true
                                            Text { textFormat:Text.PlainText; Layout.fillWidth:true; elide:Text.ElideRight; text:(modelData.patients || []).map(person => person.name).join(", "); color:root.ink; font.bold:true }
                                            Text { textFormat:Text.PlainText; text:(modelData.psychologist||"") + " · " + (modelData.room||""); color:root.muted; font.pixelSize:12 }
                                        }
                                        StatusChip { caption:modelData.status==="confirmed"?"Підтверджено":modelData.status==="scheduled"?"Заплановано":modelData.status==="cancelled"?"Скасовано":modelData.status==="completed"?"Завершено":"Чернетка" }
                                        SolviaButton { text:"Перенести"; visible:root.canChange(modelData); onClicked:root.beginMove(modelData) }
                                        SolviaButton { text:"Скасувати"; visible:root.canChange(modelData); onClicked:root.askCancel(modelData) }
                                    }
                                ]
                            }
                        }
                        Text { textFormat:Text.PlainText; visible:api.appointments.length===0; text:"На обрану дату прийомів немає."; color:root.muted }
                    }
                    ColumnLayout {
                        visible: root.page === "Виписки"
                        Layout.fillWidth: true; spacing: 10
                        Text { textFormat:Text.PlainText; visible: !api.dischargeRows.length; text: "Виписок немає."; color: root.muted }
                        Repeater {
                            model: api.dischargeRows
                            delegate: Rectangle {
                                required property var modelData
                                Layout.fillWidth: true; implicitHeight: 75; radius: 15; color: "#D5DEE9"; border.color: root.line
                                RowLayout {
                                    anchors.fill: parent; anchors.margins: 12
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Text { textFormat:Text.PlainText; text: (modelData.patient_name || "") + " · № " + (modelData.document_no || "—"); font.bold: true; color: root.ink }
                                        Text { textFormat:Text.PlainText; text: (modelData.author || "") + " · " + (modelData.workflow_status === "review" ? "На погодженні" : modelData.workflow_status === "approved" ? "Погоджено" : modelData.workflow_status === "draft" ? "Чернетка" : "Архівна"); color: root.muted }
                                    }
                                    SolviaButton { text: "Відкрити"; onClicked: { dischargeReview.record = modelData; reviewReason.clear(); dischargeReview.open() } }
                                }
                            }
                        }
                    }
                    ColumnLayout {
                        visible:root.page==="Сервер"&&api.role==="admin"; Layout.fillWidth:true; spacing:12
                        Text { textFormat:Text.PlainText; text:"Захищений центр підключення · без команд Linux та доступу до shell";
                               font.pixelSize:12; color:root.muted }
                        Panel {
                            Layout.fillWidth:true
                            panelContent: [
                                Text { textFormat:Text.PlainText; text:"Сервер Lemvori Care"; font.pixelSize:18; color:root.ink; font.bold:true },
                                Text { textFormat:Text.PlainText; text:api.serverUrl; color:root.muted; font.pixelSize:13 },
                                Text { textFormat:Text.PlainText; text:"Стан HTTPS: "+(api.connected?"підключено":"немає з'єднання"); color:root.ink },
                                Text { textFormat:Text.PlainText; text: "PostgreSQL: " + (api.system.database ? (api.system.database.name || "—") : "—");
                                       color: root.ink; font.pixelSize:13 },
                                Text { textFormat:Text.PlainText; text: "Диск: " + (api.system.host_resources && api.system.host_resources.disk_available
                                             ? Math.round(api.system.host_resources.disk_used_percent) + "% зайнято" : "немає даних");
                                       color:root.muted; font.pixelSize:12 },
                                SolviaButton { text:"Перевірити HTTPS"; onClicked:api.checkServer() }
                            ]
                        }
                    }
                    Item { Layout.preferredHeight:24 }
                }
            }
        }
    }

    }

    Menu {
        id: visitMenu
        objectName: "visit-action-menu"
        readonly property var row: root.visitMenuRow
        readonly property var appointment: root.todayAppointment(row)
        MenuItem {
            text: "Відкрити картку"; visible: api.workspaceAllowed("patient"); height: visible ? implicitHeight : 0
            onTriggered: operations.openPatient(Number(visitMenu.row.patient_id))
        }
        MenuItem {
            text: "Пацієнт прибув"
            visible: root.calendarDay === root.today && root.visitStatus(visitMenu.row) === "waiting"
                     && ["scheduled","confirmed"].includes(visitMenu.row.status)
            height: visible ? implicitHeight : 0; enabled: !api.working
            onTriggered: api.markArrived(Number(visitMenu.row.appointment_id), Number(visitMenu.row.patient_id))
        }
        MenuItem {
            text: "Перенести"; visible: root.canChange(visitMenu.appointment); height: visible ? implicitHeight : 0
            onTriggered: root.beginMove(visitMenu.appointment)
        }
        MenuItem {
            text: "Скасувати"; visible: root.canChange(visitMenu.appointment); height: visible ? implicitHeight : 0
            onTriggered: root.askCancel(visitMenu.appointment)
        }
        MenuItem {
            text: "Записати повторно"; visible: root.visitStatus(visitMenu.row) === "completed"; height: visible ? implicitHeight : 0
            onTriggered: root.beginBooking({id:visitMenu.row.patient_id, psychologist_id:visitMenu.row.psychologist_id,
                                          name:visitMenu.row.patient, last_visit_kind:visitMenu.row.kind})
        }
    }

    function signOut() {
        profileDialog.close()
        if (clinicianWorkspace.editing) { exitDialog.signOut = true; exitDialog.open() }
        else api.logout()
    }

    Dialog {
        id: statusDialog
        title: "Сповіщення"
        modal: true
        width: Math.min(460, root.width - 30)
        anchors.centerIn: Overlay.overlay
        contentItem: ColumnLayout {
            spacing: 10
            Label {
                Layout.fillWidth: true; wrapMode: Text.WordWrap; color: root.ink
                text: api.online ? (api.lastRefresh ? "Сервер на зв’язку · оновлено о " + api.lastRefresh : "Сервер на зв’язку") : "Сервер недоступний"
            }
            Label {
                visible: root.shiftDateMismatch
                Layout.fillWidth: true; wrapMode: Text.WordWrap
                text: "Зміна відкрита з " + (api.shift.shift_date || "—")
                color: root.muted
            }
            SolviaButton {
                text: "Повідомлення команди"
                visible: api.role !== "reception" && !root.clinician && root.pageAllowed("Повідомлення")
                onClicked: { statusDialog.close(); root.showPage("Повідомлення") }
            }
        }
        footer: DialogButtonBox { SolviaButton { text: "Закрити"; onClicked: statusDialog.close() } }
        Connections { target: api; function onStateChanged() { if (!api.authenticated) statusDialog.close() } }
    }

    property int pendingStaffId: 0
    Dialog {
        id:confirmUnassign; title:"Зняти психолога зі зміни?"; modal:true; anchors.centerIn:Overlay.overlay
        standardButtons:Dialog.Yes|Dialog.Cancel
        onAccepted:api.assignPsychologist(root.pendingStaffId,false)
        Label { textFormat:Text.PlainText; text:"За наявності незавершених прийомів сервер заблокує цю дію."; wrapMode:Text.WordWrap }
    }
    ShiftCompletionDialog {
        id: closeShiftDialog
        bridge: api
        onEndPersonalShift: root.signOut()
    }
    Dialog {
        id: connectionDialog
        property bool attempted: false
        title: "Підключення до центру"
        modal: true
        anchors.centerIn: Overlay.overlay
        width: 510
        padding: 22
        onOpened: {
            attempted = false
            serverField.text = api.serverUrl
            serverField.forceActiveFocus()
        }
        background: Rectangle { color: "#FFFFFF"; radius: 20; border.color: root.line }
        header: Label { textFormat:Text.PlainText;
            text: connectionDialog.title
            leftPadding: 22; topPadding: 18
            color: root.ink; font.pixelSize: 21; font.bold: true
        }
        contentItem: ColumnLayout {
            spacing: 11
            Label { textFormat:Text.PlainText;
                Layout.fillWidth: true; wrapMode: Text.WordWrap
                text: "Введіть HTTPS-адресу або відкрийте файл підключення, який видав адміністратор центру."
                color: root.muted
            }
            Label { textFormat:Text.PlainText; text: "Адреса сервера"; color: root.ink; font.bold: true }
            CareField {
                id: serverField
                Layout.fillWidth: true; enabled: !api.working
                Accessible.name: "Адреса сервера"; placeholderText: "https://server.center:8443"
                selectByMouse: true
                onAccepted: { if (verifyConnection.enabled) verifyConnection.clicked() }
            }
            RowLayout {
                Layout.fillWidth: true
                SolviaButton {
                    id: verifyConnection
                    text: api.working ? "Перевіряємо…" : "Перевірити адресу"
                    primary: true; enabled: !api.working && !!serverField.text.trim()
                    onClicked: {
                        connectionDialog.attempted = true
                        api.configureServer(serverField.text)
                    }
                }
                SolviaButton { text: "Відкрити файл центру"; enabled: !api.working; onClicked: centerFile.open() }
            }
            Label { textFormat:Text.PlainText;
                Layout.fillWidth: true; wrapMode: Text.WordWrap; font.pixelSize: 12
                color: !api.working && api.error && (connectionDialog.attempted || !api.connected) ? "#8C3632"
                       : api.connected ? "#256540" : root.muted
                text: api.working ? "Перевіряємо HTTPS-з’єднання…"
                      : api.error && (connectionDialog.attempted || !api.connected) ? api.error
                      : api.connected ? "HTTPS-з’єднання підтверджено." : "Сервер ще не підключено."
            }
            SolviaButton {
                text: "Переприв’язати після перевстановлення БД"
                subtle: true
                enabled: !api.working && !api.connected
                onClicked: rebindConfirm.open()
            }
            SolviaButton {
                Layout.alignment: Qt.AlignRight
                text: "Готово"
                onClicked: connectionDialog.close()
            }
        }
    }
    Dialog {
        id: rebindConfirm
        title: "Підключення до нового сервера?"
        modal: true
        anchors.centerIn: Overlay.overlay
        standardButtons: Dialog.Yes | Dialog.No
        onAccepted: api.forgetServerBinding()
        Label {
            textFormat: Text.PlainText
            text: "Використовуйте лише після перевстановлення бази вашого центру. Спочатку звірте відбиток сертифіката сервера."
            wrapMode: Text.WordWrap
            width: 360
        }
    }
    Connections {
        target: api
        function onStateChanged() {
            if (connectionDialog.visible && connectionDialog.attempted && api.connected && !api.error) {
                serverField.text = api.serverUrl
            }
        }
    }
    FileDialog {
        id: centerFile
        title: "Виберіть файл підключення центру"
        nameFilters: ["Профіль центру (*.solvia *.json)"]
        onAccepted: {
            connectionDialog.attempted = true
            api.importProfile(selectedFile)
        }
    }
    FileDialog { id:dischargeFile; title:"Зберегти виписку"; fileMode:FileDialog.SaveFile; nameFilters:["PDF (*.pdf)"]; onAccepted:api.exportDischarge(selectedFile,Number(dischargeReview.record.id)) }
    Dialog {
        id: dischargeReview
        property var record: ({})
        title: "Виписка № " + (record.document_no || "—")
        modal: true; anchors.centerIn: Overlay.overlay
        width: Math.min(640, root.width - 40); height: Math.min(530, root.height - 30)
        contentItem: ScrollView {
            id: dischargeScroll
            contentWidth: availableWidth
            ColumnLayout {
                width: dischargeScroll.availableWidth
                Text { textFormat:Text.PlainText; text: dischargeReview.record.patient_name || ""; font.bold: true; color: root.ink }
                Repeater {
                    model: [["Підсумок","summary"],["Динаміка","dynamics"],["Рекомендації","recommendations"],["Подальший супровід","followup"]]
                    delegate: ColumnLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        Text { textFormat:Text.PlainText; text: modelData[0]; font.bold: true; color: root.ink }
                        Text { textFormat:Text.PlainText; Layout.fillWidth: true; wrapMode: Text.WordWrap; text: dischargeReview.record[modelData[1]] || "—"; color: root.muted }
                    }
                }
                SolviaButton { text:"Зберегти PDF"; onClicked:dischargeFile.open() }
                CareField { id: reviewReason; visible: dischargeReview.record.workflow_status === "review"; Layout.fillWidth: true; placeholderText: "Причина повернення на доопрацювання" }
                Text { textFormat:Text.PlainText; Layout.fillWidth: true; wrapMode: Text.WordWrap; text: api.error; visible: !!api.error; color: "#8C3632" }
                RowLayout {
                    visible: dischargeReview.record.workflow_status === "review"
                    SolviaButton { text: "Повернути"; enabled: !api.working && !!reviewReason.text.trim(); onClicked: api.reviewDischarge(Number(dischargeReview.record.id), Number(dischargeReview.record.revision), false, reviewReason.text) }
                    SolviaButton { text: "Погодити"; primary: true; enabled: !api.working; onClicked: api.reviewDischarge(Number(dischargeReview.record.id), Number(dischargeReview.record.revision), true, "") }
                }
            }
        }
        standardButtons: Dialog.Close
    }
    Dialog {
        id: cancelDialog
        property var appointment: ({})
        title: "Скасувати прийом?"
        modal: true; anchors.centerIn: Overlay.overlay; width: 450
        ColumnLayout {
            width: parent.width
            CareField { id: cancelReason; Layout.fillWidth: true; placeholderText: "Причина скасування" }
            Text { textFormat:Text.PlainText; Layout.fillWidth: true; wrapMode: Text.WordWrap; visible: !!api.error; text: api.error; color: "#8C3632" }
            RowLayout {
                SolviaButton { text:"Назад"; enabled:!api.working; onClicked:cancelDialog.close() }
                SolviaButton { text:"Підтвердити скасування"; primary:true; enabled:!api.working && !!cancelReason.text.trim(); onClicked:api.cancelBooking(Number(cancelDialog.appointment.id),cancelReason.text) }
            }
        }
    }
    Dialog {
        id: waitingSuggestionsDialog
        title: "Заповнити звільнене вікно"
        modal: true
        anchors.centerIn: Overlay.overlay
        width: Math.min(650, Overlay.overlay.width - 40)
        onClosed: api.loadWaitingSuggestions(0)
        footer: DialogButtonBox {
            SolviaButton { text: "Закрити"; onClicked: waitingSuggestionsDialog.close() }
        }
        contentItem: ColumnLayout {
            spacing: 9
            Label {
                Layout.fillWidth: true; wrapMode: Text.WordWrap; color: root.muted
                text: api.waitingSuggestionsLoading ? "Шукаємо відповідні запити…" :
                      api.waitingSuggestionsError || (api.waitingSuggestions.length ?
                        "Пацієнти, яким підходить цей час і спеціаліст" : "У листі очікування немає відповідних запитів.")
            }
            ScrollView {
                Layout.fillWidth: true; Layout.preferredHeight: Math.min(320, suggestionList.implicitHeight)
                visible: api.waitingSuggestions.length > 0
                contentWidth: availableWidth
                clip: true
                ColumnLayout {
                    id: suggestionList
                    width: parent.width
                    Repeater {
                        model: api.waitingSuggestions
                        delegate: RowLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            Label { Layout.fillWidth: true; textFormat: Text.PlainText; elide: Text.ElideRight; text: modelData.patient + " · " + (modelData.phone || "") }
                            SolviaButton {
                                text: "Записати"
                                onClicked: {
                                    const entry = modelData
                                    const freed = root.cancelledVisit
                                    waitingSuggestionsDialog.close()
                                    root.beginWaiting(entry, freed)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    Dialog {
        id: bookingDialog
        title: root.bookingOriginal.id ? "Перенести прийом" : "Новий запис"
        modal: true
        anchors.centerIn: Overlay.overlay
        width: Math.min(820, root.width - 48)
        height: Math.min(568, root.height - 40)
        padding: 18
        background: Rectangle { color: "#FFFFFF"; radius: 17; border.color: root.line }
        header: Label { textFormat:Text.PlainText;
            text: bookingDialog.title
            leftPadding: 18; topPadding: 16; bottomPadding: 3
            color: root.ink; font.pixelSize: 22; font.bold: true
        }
        onClosed: slotDebounce.stop()
        closePolicy: api.working ? Popup.NoAutoClose : Popup.CloseOnEscape | Popup.CloseOnPressOutside
        contentItem: ColumnLayout {
            spacing: 12
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 60
                radius: 12
                color: "#EFF3F8"
                RowLayout {
                    anchors.fill: parent; anchors.leftMargin: 14; anchors.rightMargin: 14; spacing: 14
                    Label { textFormat:Text.PlainText; text: "ПАЦІЄНТ"; color: root.muted; font.pixelSize: 10; font.letterSpacing: 1.1 }
                    Label { textFormat:Text.PlainText; id: bookingName; Layout.fillWidth: true; elide: Text.ElideRight; font.bold: true; color: root.ink; font.pixelSize: 16 }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: 16
                ScrollView {
                    Layout.fillHeight: true
                    Layout.preferredWidth: 320
                    Layout.minimumWidth: 294
                    contentWidth: availableWidth
                    clip: true
                    enabled: !api.working
                    ColumnLayout {
                        width: parent.width; spacing: 7
                        Label { textFormat:Text.PlainText; text: "1  Параметри прийому"; color: root.ink; font.pixelSize: 16; font.bold: true }
                        Label { textFormat:Text.PlainText; text: "Психолог"; color: root.muted; Layout.topMargin: 4 }
                        CareSelect {
                            id: bookingPsych; Layout.fillWidth: true
                            Accessible.name: "Психолог"
                            model: bookingDate.text === root.today ? api.bookingPsychologists : api.psychologists
                            textRole: "name"; valueRole: "id"; enabled: root.bookingAssignedPsychId === 0 && !api.working
                            onModelChanged: Qt.callLater(() => {
                                if (root.bookingAssignedPsychId) currentIndex = indexOfValue(root.bookingAssignedPsychId)
                            })
                            onCurrentValueChanged: root.updateBookingSlots()
                        }
                        Label { textFormat:Text.PlainText;
                            visible: root.bookingAssignedPsychId > 0 && bookingDate.text === root.today &&
                                     !api.psychologistBookable(root.bookingAssignedPsychId, bookingDate.text)
                            Layout.fillWidth: true; wrapMode: Text.WordWrap; color: "#8A501F"; font.pixelSize: 12
                            text: "Закріплений за пацієнтом психолог не на зміні. Попросіть адміністратора переглянути призначення."
                        }
                        Label { textFormat:Text.PlainText; text: "Кабінет"; color: root.muted }
                        CareSelect {
                            id: bookingRoom; Layout.fillWidth: true; Accessible.name: "Кабінет"
                            model: api.rooms; textRole: "name"; valueRole: "id"
                            onCurrentValueChanged: root.updateBookingSlots()
                        }
                        Label { textFormat:Text.PlainText; text: "Тип прийому"; visible: !root.bookingOriginal.id; color: root.muted }
                        Flow {
                            Layout.fillWidth:true; spacing:5
                            visible:!root.bookingOriginal.id && !root.waitingOriginal.id && bookingKind.currentIndex>=3
                            Repeater {
                                model:root.bookingParticipants
                                delegate:SolviaButton {
                                    required property var modelData
                                    text:modelData.name + (root.bookingParticipants.length>1 ? " ×" : "")
                                    onClicked: { if(root.bookingParticipants.length>1) root.bookingParticipants=root.bookingParticipants.filter(p=>p.id!==modelData.id) }
                                }
                            }
                            SolviaButton { text:"+ Учасник"; enabled:root.bookingParticipants.length<30; onClicked:{ participantSearch.text="";api.searchPatients("");participantsDialog.open() } }
                        }
                        CareSelect {
                            id: bookingKind; objectName:"booking-kind"; Layout.fillWidth: true; visible: !root.bookingOriginal.id && !root.waitingOriginal.id; Accessible.name: "Тип прийому"
                            model: ["Індивідуальна","Дитяча","Кризова","Сімейна","Групова"]; currentIndex: 0
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            ColumnLayout {
                                Layout.fillWidth: true
                                Label { textFormat:Text.PlainText; text: "Дата"; color: root.muted }
                                CareField {
                                    id: bookingDate; Layout.fillWidth: true; text: root.today
                                    Accessible.name: "Дата прийому"; inputMask: "9999-99-99"
                                    onTextChanged: root.updateBookingSlots()
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                Label { textFormat:Text.PlainText; text: "Тривалість, хв"; color: root.muted }
                                SpinBox {
                                    id: bookingDuration; Layout.fillWidth: true; Accessible.name: "Тривалість у хвилинах"
                                    from: 15; to: 240; value: 60; stepSize: 5; editable: true
                                    onValueChanged: root.updateBookingSlots()
                                }
                            }
                        }
                    }
                }
                Rectangle { Layout.fillHeight: true; Layout.preferredWidth: 1; color: root.line }
                ColumnLayout {
                    Layout.fillWidth: true; Layout.fillHeight: true; spacing: 8
                    Label { textFormat:Text.PlainText; text: "2  Вільний час"; color: root.ink; font.pixelSize: 16; font.bold: true }
                    Label { textFormat:Text.PlainText;
                        Layout.fillWidth: true; wrapMode: Text.WordWrap
                        text: api.slotError || (api.loadingSlots || slotDebounce.running ? "Перевіряємо розклад…"
                            : !bookingPsych.currentValue || !bookingRoom.currentValue ? "Оберіть психолога й кабінет."
                            : root.bookableSlots.length ? "Оберіть час початку прийому."
                            : "Вільних годин немає. Перевірте іншу дату або кабінет.")
                        color: api.slotError ? "#8C3632" : root.muted
                    }
                    ScrollView {
                        id: slotScroll
                        Layout.fillWidth: true; Layout.fillHeight: true
                        contentWidth: availableWidth
                        clip: true
                        Flow {
                            width: slotScroll.availableWidth; spacing: 8
                            Repeater {
                                model: root.bookableSlots
                                delegate: SolviaButton {
                                    required property string modelData
                                    text: modelData
                                    primary: root.selectedSlot === modelData
                                    Accessible.description: primary ? "Обраний час" : ""
                                    enabled: !api.working && !api.loadingSlots && !slotDebounce.running
                                    onClicked: root.selectedSlot = modelData
                                }
                            }
                        }
                    }
                }
            }
            Label { textFormat:Text.PlainText;
                visible: !!api.error; Layout.fillWidth: true; wrapMode: Text.WordWrap
                color: "#8C3632"; text: api.error
            }
        }
        footer: Rectangle {
            implicitHeight: 66
            color: "transparent"
            Rectangle { anchors.top: parent.top; width: parent.width; height: 1; color: root.line }
            RowLayout {
                anchors.fill: parent; anchors.leftMargin: 18; anchors.rightMargin: 18; spacing: 10
                Label { textFormat:Text.PlainText;
                    Layout.fillWidth: true; elide: Text.ElideRight
                    color: root.ink; font.bold: true
                    text: root.selectedSlot ? bookingDate.text + "  ·  " + root.selectedSlot + "–" +
                          api.endTime(root.selectedSlot, bookingDuration.value) : "Час ще не обрано"
                }
                SolviaButton { text: "Закрити"; enabled: !api.working; onClicked: bookingDialog.close() }
                SolviaButton {
                    primary: true
                    text: api.working ? "Зберігаємо…" : root.bookingOriginal.id ? "Перенести прийом" : "Підтвердити запис"
                    enabled: !api.working && !api.loadingSlots && !slotDebounce.running && root.bookableSlots.includes(root.selectedSlot)
                    onClicked: {
                        const end = api.endTime(root.selectedSlot, bookingDuration.value)
                        if (root.bookingOriginal.id) {
                            api.moveBooking(root.bookingOriginal, Number(bookingRoom.currentValue), bookingDate.text, root.selectedSlot, end)
                        } else if (root.waitingOriginal.id) {
                            api.workspaceAction("waiting", "book", root.waitingOriginal.id,
                                {version:root.waitingOriginal.version,room_id:Number(bookingRoom.currentValue),start:bookingDate.text+"T"+root.selectedSlot,end:bookingDate.text+"T"+end})
                        } else {
                            api.bookParticipants(root.bookingParticipants.map(p=>p.id), Number(bookingPsych.currentValue), Number(bookingRoom.currentValue),
                                bookingDate.text, root.selectedSlot, end, ["individual","child","crisis","family","group"][bookingKind.currentIndex])
                        }
                    }
                }
            }
        }
    }
    Dialog {
        id:profileDialog; title:"Профіль працівника"; modal:true; anchors.centerIn:Overlay.overlay
        width:Math.min(540,root.width-40); height:Math.min(640,root.height-32)
        onClosed:{currentPassword.clear();nextPassword.clear();repeatPassword.clear()}
        closePolicy:api.working?Popup.NoAutoClose:Popup.CloseOnEscape
        contentItem: ScrollView {
            id: profileScroll; clip:true; contentWidth:availableWidth
            ColumnLayout {
            width:profileScroll.availableWidth; spacing:10
            Label { text:"Версія " + (Qt.application.version || "Не визначено"); font.bold:true; color:root.muted }
            Flow {
                Layout.fillWidth: true; spacing: 6
                SolviaButton { text:"Оновлення програми"; enabled:!api.working; onClicked:clientUpdateDialog.open() }
                SolviaButton { text:"Довідка"; iconName: "help"; onClicked: { profileDialog.close(); helpDialog.open() } }
            }
            Label { textFormat:Text.PlainText; text:api.displayName; font.bold:true; color:root.ink }
            Label { textFormat:Text.PlainText; text:root.roleLabel; color:root.muted }
            Label { textFormat:Text.PlainText; text:api.serverUrl; color:root.muted; Layout.fillWidth:true; wrapMode:Text.WrapAnywhere }
            Label { textFormat:Text.PlainText; text:"Змінити пароль"; font.bold:true; Layout.topMargin:8 }
            CareField { id:currentPassword; Layout.fillWidth:true; placeholderText:"Поточний пароль"; echoMode:TextInput.Password }
            CareField { id:nextPassword; Layout.fillWidth:true; placeholderText:"Новий пароль"; echoMode:TextInput.Password }
            CareField { id:repeatPassword; Layout.fillWidth:true; placeholderText:"Повторіть новий пароль"; echoMode:TextInput.Password }
            Label { textFormat:Text.PlainText; text:api.error; visible:!!text; color:"#8C3632"; Layout.fillWidth:true; wrapMode:Text.WordWrap }
            Label { textFormat:Text.PlainText; text:"Після зміни пароля всі сеанси облікового запису завершаться."; color:root.muted; Layout.fillWidth:true; wrapMode:Text.WordWrap }
        }
        }
        footer:DialogButtonBox {
            SolviaButton { text:"Вийти"; enabled:!api.databaseWorking && !api.working; onClicked:root.signOut() }
            SolviaButton { text:"Закрити"; enabled:!api.working; onClicked:profileDialog.close() }
            SolviaButton { text:"Змінити пароль"; primary:true; enabled:!api.working&&!!currentPassword.text&&!!nextPassword.text&&nextPassword.text===repeatPassword.text; onClicked:api.changePassword(currentPassword.text,nextPassword.text) }
        }
        Connections { target:api; function onOperationCompleted(name){if(name==="password")profileDialog.close()} function onStateChanged(){if(!api.authenticated)profileDialog.close()} }
    }
    Dialog {
        id:participantsDialog
        title:"Додати учасника прийому"; modal:true; anchors.centerIn:Overlay.overlay
        width:Math.min(600,root.width-40); height:Math.min(540,root.height-40)
        contentItem:ColumnLayout {
            CareField { id:participantSearch; Layout.fillWidth:true; placeholderText:"ПІБ або телефон учасника"; onTextEdited:participantDebounce.restart() }
            Timer { id:participantDebounce; interval:350; onTriggered:api.searchPatients(participantSearch.text) }
            ScrollView {
                Layout.fillWidth:true; Layout.fillHeight:true; contentWidth:availableWidth; clip:true
                ColumnLayout {
                    width:parent.width
                    Repeater {
                        model:api.patients
                        delegate:SolviaButton {
                            required property var modelData
                            Layout.fillWidth:true
                            visible:modelData.status==="active"
                            text:modelData.name+" · "+(modelData.patient_no || "")
                            enabled:!root.bookingParticipants.some(p=>p.id===Number(modelData.id))
                            onClicked:{root.bookingParticipants=root.bookingParticipants.concat([{id:Number(modelData.id),name:modelData.name}]);participantsDialog.close()}
                        }
                    }
                }
            }
            SolviaButton { text:"Закрити"; onClicked:participantsDialog.close() }
        }
    }
    Dialog {
        id:helpDialog;title:"Довідка Lemvori Care";modal:true;anchors.centerIn:Overlay.overlay
        width:Math.min(580,root.width-40);height:Math.min(400,root.height-40)
        background:Rectangle{radius:20;color:"#F8FAFC";border.color:root.line}
        contentItem:ScrollView {
            id:helpScroll;clip:true;contentWidth:availableWidth
            Label {width:helpScroll.availableWidth;wrapMode:Text.WordWrap;color:root.ink
                text:"Робочі розділи розташовані в лівому меню. Доступні дії визначає роль працівника.\n\nПрофіль: зміна пароля та оновлення цього ПК.\nАдміністрування: дані центру, працівники, права, ліцензія, документи, резервні копії й пакети оновлень.\n\nПід час роботи дані синхронізуються із сервером центру автоматично."}
        }
        footer:DialogButtonBox{SolviaButton{text:"Закрити";onClicked:helpDialog.close()}}
    }
    Dialog {
        id:clientUpdateDialog; title:"Оновлення цього ПК"; modal:true; anchors.centerIn:Overlay.overlay
        width:Math.min(580,root.width-32); height:Math.min(480,root.height-32)
        onOpened:api.checkClientUpdate()
        closePolicy:api.working?Popup.NoAutoClose:Popup.CloseOnEscape
        contentItem:ScrollView {
            id:clientUpdateScroll;clip:true;contentWidth:availableWidth
            ColumnLayout {
                width:clientUpdateScroll.availableWidth;spacing:14
                Label { text:"Установлено: " + (Qt.application.version || "Не визначено");font.bold:true }
                Label { text:api.clientUpdate.version ? "Пакет сервера: "+api.clientUpdate.version : "Пакета ще немає або перевірка триває…";Layout.fillWidth:true;wrapMode:Text.WordWrap }
                Label { text:api.clientUpdate.release_notes || "";textFormat:Text.PlainText;Layout.fillWidth:true;wrapMode:Text.WordWrap }
                Label { text:"Пакет завантажується із сервера центру та перевіряється за SHA-256. Перед установкою збережіть роботу й закрийте програму.";Layout.fillWidth:true;wrapMode:Text.WordWrap }
                Label { text:api.error || api.notice;Layout.fillWidth:true;wrapMode:Text.WordWrap;color:api.error?"#8C3632":root.muted }
                SolviaButton { text:api.working?"Завантажуємо…":"Зберегти перевірений пакет"; enabled:!!api.clientUpdate.sha256&&!api.working;onClicked:clientPackage.open() }
            }
        }
        footer:DialogButtonBox { SolviaButton { text:"Закрити";enabled:!api.working;onClicked:clientUpdateDialog.close() } }
        Connections { target:api;function onStateChanged(){if(!api.authenticated){clientPackage.close();clientUpdateDialog.close()}} }
    }
    FileDialog {
        id:clientPackage;title:"Зберегти пакет оновлення";fileMode:FileDialog.SaveFile
        selectedFile:api.clientUpdate.filename || "Lemvori-Care-update"
        onAccepted:api.downloadClientUpdate(selectedFile)
    }
    RegistrationDialog { id:newPatientDialog; bridge:api; onOpenExisting: function(id) { operations.openPatient(id) } }
    LicenseOnboarding {
        id: licenseOnboarding
        bridge: api
        visible: api.adminEdition && api.authenticated &&
                 ["activation_required", "publisher_key_required"].includes(String(api.licenseStatus.status || ""))
    }
}
