import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts

Item {
    id: root
    objectName: "admin-workspace"
    required property var bridge
    signal openShiftReports()
    signal openOperation(string page)
    property string section: "overview"
    property string searchText: ""
    readonly property var filteredRows: {
        const rows = bridge.adminRows || []
        const needle = searchText.trim().toLowerCase()
        if (!needle) return rows
        const fields = ["name", "login", "role", "job_title", "primary_service_name", "code", "type", "category", "device_name", "platform", "event", "entity", "actor", "ip_address", "title", "message"]
        return rows.filter(function(record) {
            return fields.some(function(key) {
                return String(record[key] ?? "").toLowerCase().includes(needle)
            })
        })
    }
    readonly property color ink: "#172437"
    readonly property color muted: "#43536A"
    readonly property string today: Qt.formatDate(new Date(), "yyyy-MM-dd")
    readonly property var sections: [
        {label:"ОГЛЯД"},
        {key:"overview",label:"Lemvori Control Center",detail:"Стан сервера, ліцензія, модулі та пристрої"},
        {label:"ЦЕНТР"},
        {key:"center",label:"Профіль закладу",detail:"Тип закладу, підрозділ, основний напрямок і реквізити"},
        {key:"license",label:"Ліцензія",detail:"Активація, сервер та ліміти"},
        {key:"modules",label:"Модулі",detail:"Функції в межах ліцензії"},
        {label:"ПЕРСОНАЛ"},
        {key:"team",label:"Працівники",detail:"Облікові записи, ролі та статус"},
        {key:"personal-shifts",label:"Персональні зміни",detail:"Дата й час початку та завершення чергування, у тому числі нічного"},
        {key:"staff-availability",label:"Графіки й відпустки",detail:"Робочі години та періоди відсутності"},
        {key:"shift-reports",label:"Звіти змін",detail:"Подані звіти працівників"},
        {key:"permissions",label:"Права доступу",detail:"Обмеження модулів у межах ролей"},
        {key:"services",label:"Напрямки роботи",detail:"Спеціалізації та послуги"},
        {key:"rooms",label:"Кабінети",detail:"Типи та місткість кабінетів"},
        {label:"РОБОЧІ ПРОЦЕСИ"},
        {key:"workflow",label:"Графік і записи",detail:"Робочі дні й правила запису"},
        {key:"access",label:"Доступ реєстратури",detail:"Дозвіл на робочу зміну"},
        {key:"kiosks",label:"Lemvori Kiosk",detail:"Реєстрація й відкликання терміналів"},
        {key:"tv-displays",label:"Електронне табло",detail:"Телевізори та виклики"},
        {label:"ДОКУМЕНТИ"},
        {key:"forms",label:"Бланки й підписи",detail:"PDF-форми з полями для підписів"},
        {key:"consent-policy",label:"Згоди пацієнтів",detail:"Затверджені тексти та версії"},
        {key:"templates",label:"Шаблони документів",detail:"Редаговані тексти для співробітників"},
        {label:"БЕЗПЕКА І СИСТЕМА"},
        {key:"updates",label:"Оновлення пристроїв",detail:"Пакети Android, Windows і Linux та стан телефонів"},
        {key:"sessions",label:"Підключені пристрої",detail:"Сеанси робочих ПК і телефонів"},
        {key:"service-state",label:"Режим сервера",detail:"Робочий режим і технічне обслуговування"},
        {key:"audit",label:"Журнал дій",detail:"Події та контроль змін"},
        {key:"database",label:"База й копії",detail:"PostgreSQL і резервні копії"}
    ]
    readonly property var serviceOptions: {
        const items = [{key: "", label: "Без прив’язки до напрямку"}]
        const services = bridge.serviceChoices || []
        for (let i = 0; i < services.length; i++) {
            const item = services[i]
            items.push({key: item.code, label: item.name + (item.active ? "" : " (неактивний)")})
        }
        return items
    }
    readonly property var moduleChoices: [
        {key:"patients", label:"Пацієнти та реєстр"},
        {key:"appointments", label:"Прийоми та календар"},
        {key:"clinical", label:"Клінічні консультації"},
        {key:"rehabilitation", label:"Реабілітаційні записи"},
        {key:"documents", label:"Виписки та документи"},
        {key:"reports", label:"Звіти й аналітика"},
        {key:"messages", label:"Повідомлення"},
        {key:"roster", label:"Працівники на зміні"}
    ]
    readonly property var positions: [
        {key:"", label:"Не вказано"},
        {key:"registrar", label:"Реєстратор"},
        {key:"psychologist", label:"Психолог"},
        {key:"psychiatrist", label:"Психіатр"},
        {key:"physician", label:"Лікар"},
        {key:"nurse", label:"Медична сестра / брат"},
        {key:"physical_therapist", label:"Фізичний терапевт"},
        {key:"occupational_therapist", label:"Ерготерапевт"},
        {key:"speech_therapist", label:"Логопед"},
        {key:"art_therapist", label:"Арттерапевт"},
        {key:"social_worker", label:"Соціальний працівник"},
        {key:"head", label:"Керівник"},
        {key:"other", label:"Інша посада"}
    ]
    readonly property var roles: [
        {key:"reception", label:"Реєстратура"}, {key:"psychologist", label:"Психолог"},
        {key:"director", label:"Керівник"}, {key:"admin", label:"Адміністратор"}
    ]
    readonly property var facilityTypes: [
        {key:"", label:"Не вказано"}, {key:"hospital", label:"Лікарня"},
        {key:"psychology_center", label:"Психологічний центр"},
        {key:"rehabilitation_center", label:"Реабілітаційний центр"},
        {key:"other", label:"Інший заклад"}
    ]
    readonly property var roomTypes: [
        {key:"individual", label:"Індивідуальний"}, {key:"group", label:"Груповий"},
        {key:"family", label:"Сімейний"}
    ]
    readonly property var categories: [
        {key:"psychology", label:"Психологія"}, {key:"medical", label:"Медичні консультації"},
        {key:"rehabilitation", label:"Реабілітація"}, {key:"creative", label:"Терапевтичні заняття"},
        {key:"other", label:"Інший напрямок"}
    ]
    readonly property bool listEditable: ["team","rooms","services","tv-displays","templates"].includes(section)
    readonly property bool addOnly: ["personal-shifts","staff-availability","kiosks"].includes(section)
    readonly property bool hasRows: listEditable || addOnly || ["permissions","sessions","audit"].includes(section)
    readonly property bool detailsEditable: ["access","workflow","center","service-state"].includes(section)
    readonly property var currentSection: sections.find(item => item.key === section)
    readonly property var schema: ({
        team:[
            {key:"name", label:"ПІБ"}, {key:"login", label:"Логін", createOnly:true},
            {key:"role", label:"Роль доступу", options:roles, initial:"reception"},
            {key:"job_title", label:"Посада (не змінює права)", options:positions, initial:""},
            {key:"primary_service_code", label:"Професійний напрямок", options:root.serviceOptions, initial:""},
            {key:"phone", label:"Телефон"},
            {key:"allow_desktop", label:"Робота з призначеного ПК", type:"check", role:"psychologist", initial:false},
            {key:"desktop_code", label:"Код робочого ПК (у програмі перед входом)", role:"psychologist"},
            {key:"shift_archive_access", label:"Доступ до архіву консультацій за зміну", type:"check", role:"director", initial:false},
            {key:"password", label:"Пароль", type:"password"},
            {key:"active", label:"Обліковий запис активний", type:"check", initial:true, editOnly:true}
        ],
        "personal-shifts":[
            {key:"user_id",label:"Працівник",options:[{key:0,label:"Оберіть працівника"}].concat(bridge.staffChoices.filter(person=>person.active).map(person=>({key:person.id,label:person.name}))),initial:0},
            {key:"starts_at",label:"Початок (РРРР-ММ-ДДTГГ:ХХ)",initial:today+"T08:00"},
            {key:"ends_at",label:"Кінець (РРРР-ММ-ДДTГГ:ХХ)",initial:today+"T20:00"}
        ],
        "staff-availability":[
            {key:"user_id", label:"Працівник", options:[{key:0,label:"Оберіть працівника"}].concat(
                bridge.staffChoices.filter(person => person.active).map(person => ({key:person.id,label:person.name}))), initial:0},
            {key:"kind", label:"Тип", options:[{key:"work",label:"Робочі години"},{key:"leave",label:"Відпустка"}], initial:"work"},
            {key:"date_from", label:"Початкова дата (РРРР-ММ-ДД)", initial:today},
            {key:"date_to", label:"Кінцева дата включно (РРРР-ММ-ДД)", initial:today},
            {key:"time_from", label:"Робота з (ГГ:ХХ)", initial:"08:00", role:"work"},
            {key:"time_to", label:"Робота до (ГГ:ХХ)", initial:"17:00", role:"work"}
        ],
        kiosks:[{key:"name",label:"Назва термінала"}],
        "service-state":[
            {key:"mode",label:"Режим",options:[{key:"ready",label:"Робочий"},{key:"maintenance",label:"Обслуговування"}]},
            {key:"message",label:"Повідомлення працівникам"}
        ],
        rooms:[
            {key:"name", label:"Назва кабінету"}, {key:"code", label:"Номер"},
            {key:"type", label:"Тип", options:roomTypes, initial:"individual"},
            {key:"capacity", label:"Місткість", type:"number", from:1, to:100, initial:1},
            {key:"description", label:"Опис"},
            {key:"active", label:"Кабінет доступний", type:"check", initial:true, editOnly:true}
        ],
        services:[
            {key:"name", label:"Назва напрямку"},
            {key:"category", label:"Категорія", options:categories, initial:"psychology"},
            {key:"active", label:"Напрямок активний", type:"check", initial:true, editOnly:true}
        ],
        templates:[{key:"title",label:"Назва шаблону"},{key:"content",label:"Текст документа",type:"area"},{key:"active",label:"Шаблон доступний",type:"check",initial:true,editOnly:true}],
        "tv-displays":[
            {key:"name",label:"Назва телевізора"},
            {key:"code",label:"Код з екрана телевізора (6 цифр)",createOnly:true},
            {key:"room_id",label:"Кабінет",options:[{key:0,label:"Усі кабінети"}].concat(bridge.rooms.map(r=>({key:r.id,label:r.name}))),initial:0},
            {key:"page_seconds",label:"Час сторінки, секунд",type:"number",from:6,to:60,initial:12},
            {key:"message",label:"Оголошення на табло"},
            {key:"enabled",label:"Табло увімкнено",type:"check",initial:true},
            {key:"show_full_names",label:"Показувати повні ПІБ",type:"check",initial:false}
        ],
        access:[
            {key:"access_date", label:"Дата (РРРР-ММ-ДД)", initial:today},
            {key:"start_time", label:"Доступ з (ГГ:ХХ)", initial:"08:00"},
            {key:"enabled", label:"Дозволити роботу реєстратури", type:"check", initial:true}
        ],
        workflow:[
            {key:"opening_time", label:"Початок роботи"}, {key:"closing_time", label:"Кінець роботи"},
            {key:"working_days", label:"Робочі дні (1–7, понеділок–неділя)"},
            {key:"slot_step_minutes", label:"Крок розкладу", options:[
                {key:15,label:"15 хв"}, {key:30,label:"30 хв"}, {key:60,label:"60 хв"}]},
            {key:"default_duration_minutes", label:"Тривалість за замовчуванням, хв", type:"number", from:15, to:240},
            {key:"session_hours", label:"Тривалість сеансу, год", type:"number", from:1, to:24}
        ],
        center:[
            {key:"center_name", label:"Повна назва закладу"}, {key:"short_name", label:"Коротка назва"},
            {key:"facility_type", label:"Тип закладу", options:facilityTypes},
            {key:"department_name", label:"Відділення або підрозділ"},
            {key:"primary_service_code", label:"Основний напрямок роботи", options:root.serviceOptions},
            {key:"city", label:"Місто"}, {key:"address", label:"Адреса"},
            {key:"phone", label:"Телефон"}, {key:"email", label:"Електронна пошта"},
            {key:"website", label:"Сайт"}, {key:"work_hours", label:"Години роботи"},
            {key:"director_name", label:"Керівник"}, {key:"head_name", label:"Завідувач"},
            {key:"discharge_signatory", label:"Підписант виписок"},
            {key:"head_title", label:"Посада завідувача"}, {key:"document_footer", label:"Підвал документів"},
            {key:"connection_mode", label:"Підключення", options:[{key:"local",label:"Мережа центру"},{key:"vps",label:"VPS"}], initial:"local"},
            {key:"local_api_url", label:"HTTPS-адреса в мережі центру"}, {key:"vps_api_url", label:"HTTPS-адреса VPS"}
        ]
    })

    UpdatesDialog { id:updates; bridge:root.bridge }
    CenterSettingsDialog { id:centerSettings; bridge:root.bridge }
    PrintableFormsDialog { id:printableForms; bridge:root.bridge }
    function select(key) {
        if (key === "shift-reports") {root.openShiftReports();return}
        if (key === "load") {root.openOperation("Навантаження");return}
        if (key === "updates") {bridge.leaveAdminSection(); section="overview"; updates.open();return}
        if (["license","modules","consent-policy"].includes(key)) {bridge.leaveAdminSection(); section="overview"; centerSettings.show(key);return}
        if (key === "forms") {bridge.leaveAdminSection(); section="overview"; printableForms.open();return}
        searchText = ""
        section = key
        if (key === "database" || key === "overview") bridge.leaveAdminSection()
        else bridge.loadAdminSection(key)
        if (key === "overview") bridge.loadCenterConfiguration()
    }

    function edit(record) {
        form.recordId = Number(record.id || 0)
        form.values = Object.assign({}, record)
        form.selectedRole = section === "staff-availability" ? "work" : record.role || "reception"
        if (section === "access") {
            form.values.start_time = (record.starts_at || "").slice(11,16) || "08:00"
            form.values.enabled = record.enabled === undefined ? true : record.enabled
        }
        form.open()
    }

    function openPermissions(record) {
        permissionsDialog.person = Object.assign({}, record)
        permissionsDialog.blocked = (record.blocked_modules || []).slice()
        permissionsDialog.open()
    }

    function readable(options, key) {
        const item = options.find(value => value.key === key)
        return item ? item.label : String(key || "")
    }

    function sectionIcon(key) {
        const icons={overview:"grid",kiosks:"grid","staff-availability":"calendar","personal-shifts":"calendar","service-state":"server",load:"chart",center:"card",license:"shield",modules:"layers",team:"people",permissions:"shield",services:"network",rooms:"door",workflow:"chart",access:"key","tv-displays":"grid",forms:"file","shift-reports":"chart","consent-policy":"file",templates:"file",sessions:"shield",audit:"chart",database:"database",updates:"update"}
        return icons[key] || "grid"
    }
    component Action: CareButton {}
    Timer {
        interval: 15000; repeat: true
        running: root.visible && root.section === "kiosks" && root.bridge.authenticated
        onTriggered: {
            if (!root.bridge.working && !form.opened && !removeEntry.opened) root.bridge.loadAdminSection("kiosks")
        }
    }

    RowLayout {
        anchors.fill: parent; anchors.margins: 22; spacing: 0
        ScrollView {
            id: adminContent
            Layout.fillWidth: true; Layout.fillHeight: true; clip: true
            contentWidth: availableWidth
            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
            ColumnLayout {
                width: adminContent.availableWidth; spacing: 14
                RowLayout {
                    Layout.fillWidth: true
                    ColumnLayout {
                        Layout.fillWidth: true; spacing: 4
                        Label { textFormat:Text.PlainText; visible: root.section !== "overview"; text: root.currentSection.label; color: root.ink; font.pixelSize:18; font.bold:true; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                        Label { textFormat:Text.PlainText; text: root.currentSection.detail; color: root.muted; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                    }
                    Action {
                        text: root.section === "kiosks" ? "Підключити кіоск" : "+ Додати"
                        primary: true; visible: root.listEditable || root.addOnly
                        enabled: !root.bridge.working && (root.section !== "team" || root.bridge.serviceChoices.length > 0) &&
                            (!["staff-availability","personal-shifts"].includes(root.section) || root.bridge.staffChoices.length > 0)
                        onClicked: root.edit({})
                    }
                    Action {
                        text: "Редагувати"; primary: true; visible: root.detailsEditable
                        enabled: !root.bridge.working && !root.bridge.adminSectionLoading && !root.bridge.adminSectionError && Object.keys(root.bridge.adminDetails).length > 0
                                 && (root.section !== "center" || root.bridge.serviceChoices.length > 0)
                        onClicked: root.edit(root.bridge.adminDetails)
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true; spacing: 14
                    visible: root.section === "overview"
                    GridLayout {
                        Layout.fillWidth: true
                        columns: width >= 800 ? 4 : 2
                        columnSpacing: 10; rowSpacing: 10
                        Repeater {
                            model: [
                                {label:"Сервер",value:root.bridge.online ? "На зв’язку" : "Недоступний",icon:"server",tone:root.bridge.online ? "#EAF4EF" : "#F9EDED"},
                                {label:"Робоча зміна",value:root.bridge.shift.open ? "Відкрита" : "Закрита",icon:"calendar",tone:"#F1F3F7"},
                                {label:"Ліцензія",value:centerSettings.licenseStateText,icon:"shield",tone:"#F1F3F7"},
                                {label:"Кабінети",value:String(root.bridge.rooms.length),icon:"door",tone:"#F1F3F7"}
                            ]
                            delegate: Rectangle {
                                required property var modelData
                                Layout.fillWidth: true; Layout.minimumWidth: 0; Layout.preferredHeight: 78
                                radius: 10; color: "white"; border.color: "#E2E6ED"
                                RowLayout {
                                    anchors.fill: parent; anchors.margins: 12; spacing: 9
                                    Rectangle {
                                        Layout.preferredWidth: 34; Layout.preferredHeight: 34; radius: 9; color: modelData.tone
                                        CareIcon { anchors.centerIn: parent; name: modelData.icon; width: 19; height: 19 }
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true; Layout.minimumWidth: 0; spacing: 4
                                        Label { Layout.fillWidth: true; text: modelData.label; color: root.muted; font.pixelSize: 11; elide: Text.ElideRight }
                                        Label { Layout.fillWidth: true; text: modelData.value; color: root.ink; font.pixelSize: 15; font.bold: true; elide: Text.ElideRight; ToolTip.visible: statusHover.hovered && truncated; ToolTip.text: text; HoverHandler { id: statusHover } }
                                    }
                                }
                            }
                        }
                    }
                    GridLayout {
                        Layout.fillWidth: true; columns: width >= 640 ? 2 : 1
                        columnSpacing: 12; rowSpacing: 12
                        Rectangle {
                            objectName: "admin-hero"
                            Layout.fillWidth: true; Layout.minimumWidth: 0
                            Layout.preferredWidth: 620; Layout.alignment: Qt.AlignTop
                            implicitHeight: centerSummary.implicitHeight + 32
                            radius: 11; color: "white"; border.color: "#D5DEE9"
                            ColumnLayout {
                                id: centerSummary
                                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                anchors.margins: 16; spacing: 12
                                Label { text: "Стан закладу"; font.pixelSize: 17; font.bold: true; color: root.ink }
                                Label { Layout.fillWidth: true; textFormat: Text.PlainText; text: root.bridge.centerConfiguration.center_name || "Lemvori Care"; color: root.ink; font.pixelSize: 15; font.bold: true; wrapMode: Text.WordWrap }
                                Label { Layout.fillWidth: true; textFormat: Text.PlainText; text: (root.bridge.online ? "Сервер на зв’язку" : "Сервер недоступний") + " · " + (root.bridge.shift.open ? "Зміна відкрита" : "Зміна закрита"); color: root.muted; wrapMode: Text.WordWrap }
                                Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: "#E3E7EE" }
                                Label { Layout.fillWidth: true; textFormat: Text.PlainText; text: "Ліцензія: " + centerSettings.licenseStateText; color: root.muted; wrapMode: Text.WordWrap }
                                Action { text: "Переглянути профіль"; iconName: "building"; onClicked: root.select("center"); enabled: !root.bridge.working }
                            }
                        }
                        Rectangle {
                            Layout.fillWidth: true; Layout.minimumWidth: 0; Layout.preferredWidth: 260
                            Layout.alignment: Qt.AlignTop
                            implicitHeight: quickActions.implicitHeight + 28
                            radius: 11; color: "white"; border.color: "#D5DEE9"
                            ColumnLayout {
                                id: quickActions
                                anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top
                                anchors.margins: 14; spacing: 8
                                Label { text: "Швидкі дії"; color: root.ink; font.bold: true; font.pixelSize: 17 }
                                Repeater {
                                    model: [{key:"team",label:"Працівники"},{key:"staff-availability",label:"Графіки й відпустки"},{key:"shift-reports",label:"Звіти змін"},{key:"database",label:"Резервні копії"}]
                                    delegate: Action {
                                        id: compactAction
                                        required property var modelData
                                        Layout.fillWidth: true; Layout.minimumWidth: 0
                                        text: modelData.label; iconName: root.sectionIcon(modelData.key); onRail: true
                                        enabled: !root.bridge.working
                                        onClicked: root.select(modelData.key)
                                        background: Rectangle { radius: 7; color: compactAction.hovered ? "#E9EDF4" : "#F4F6F9"; border.color: compactAction.visualFocus ? "#2454A6" : "#E8EBF1" }
                                    }
                                }
                            }
                        }
                    }
                }
                Label { textFormat:Text.PlainText;
                    Layout.fillWidth: true; wrapMode: Text.WordWrap; visible: !!root.bridge.error || !!root.bridge.notice
                    text: root.bridge.error || root.bridge.notice
                    color: root.bridge.error ? "#8C3632" : root.muted
                }
                Rectangle {
                    Layout.fillWidth: true; visible: !!root.bridge.adminSectionError
                    implicitHeight: sectionErrorBox.implicitHeight + 24; radius: 10; color: "#FFF4F2"; border.color: "#EACDC7"
                    ColumnLayout {
                        id: sectionErrorBox; anchors.left: parent.left; anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 12; spacing: 6
                        Label { text: "Не вдалося завантажити цей розділ"; font.bold: true; color: "#8C3632"; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                        Label { textFormat: Text.PlainText; text: root.bridge.adminSectionError; color: "#8C3632"; Layout.fillWidth: true; wrapMode: Text.WrapAnywhere }
                        Label { text: "Якщо розділ недоступний, перевірте сумісність версій сервера та клієнта."; color: root.muted; Layout.fillWidth: true; wrapMode: Text.WordWrap }
                        Action { text: "Повторити"; enabled: !root.bridge.working && !root.bridge.adminSectionLoading; onClicked: root.bridge.loadAdminSection(root.section) }
                    }
                }
                Label { textFormat:Text.PlainText;
                    Layout.fillWidth: true; visible: root.bridge.adminSectionLoading && !root.bridge.adminSectionError
                    text: "Очікуємо дані сервера…"; color: root.muted
                }
                Repeater {
                    model: root.detailsEditable && Object.keys(root.bridge.adminDetails).length ? root.schema[root.section] : []
                    delegate: RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        Label { textFormat:Text.PlainText; text: modelData.label; color: root.muted; Layout.preferredWidth: 224; wrapMode: Text.WordWrap }
                        Label { textFormat:Text.PlainText;
                            Layout.fillWidth: true; wrapMode: Text.WordWrap; color: root.ink
                            text: {
                                const value = root.bridge.adminDetails[modelData.key]
                                if (modelData.key === "start_time") return (root.bridge.adminDetails.starts_at || "").slice(11,16) || "—"
                                if (modelData.type === "check") return value ? "Так" : "Ні"
                                return modelData.options ? root.readable(modelData.options, value) : String(value ?? "—")
                            }
                        }
                    }
                }
                ColumnLayout {
                    visible: root.hasRows
                    Layout.fillWidth: true; spacing: 8
                    RowLayout {
                        Layout.fillWidth: true; spacing: 10
                        CareTextField {
                            id: adminSearch
                            Layout.fillWidth: true; Layout.preferredHeight: 42
                            text: root.searchText
                            Accessible.name: "Пошук у поточному розділі"
                            placeholderText: root.section === "team" ? "Пошук за ПІБ, логіном або роллю" :
                                             root.section === "sessions" ? "Пошук пристрою або користувача" :
                                             "Пошук у списку"
                            selectByMouse: true
                            onTextEdited: root.searchText = text
                            color: root.ink
                            background: Rectangle {
                                radius: 12; color: "#FFFFFF"
                                border.color: adminSearch.activeFocus ? "#2454A6" : "#D5DEE9"
                                border.width: adminSearch.activeFocus ? 2 : 1
                            }
                        }
                        Action { text: "Очистити"; enabled: root.searchText.length > 0; onClicked: root.searchText = "" }
                    }
                    Label { textFormat:Text.PlainText;
                        text: "Показано " + root.filteredRows.length + " із " + root.bridge.adminRows.length
                        color: root.muted; font.pixelSize: 12
                    }
                }
                Label { textFormat:Text.PlainText;
                    visible: (root.hasRows) &&
                             root.filteredRows.length === 0 && !root.bridge.working && !root.bridge.adminSectionLoading && !root.bridge.adminSectionError
                    Layout.fillWidth: true; wrapMode: Text.WordWrap; color: root.muted
                    text: root.searchText ? "За цим запитом нічого не знайдено." : "У цьому розділі поки немає записів."
                }
                Label { textFormat:Text.PlainText;
                    visible: root.section === "team" && root.bridge.serviceChoices.length === 0
                    Layout.fillWidth: true; wrapMode: Text.WordWrap; color: root.muted
                    text: "Завантажуємо перелік напрямків для працівників…"
                }
                Label { textFormat:Text.PlainText;
                    visible: root.section === "permissions"
                    Layout.fillWidth: true; wrapMode: Text.WordWrap; color: root.muted
                    text: "Базова роль визначає максимальні права. Нижче можна лише обмежити окремі модулі працівника. Заборонений базовою роллю доступ увімкнути тут неможливо; зміни перевіряє сервер і записує в журнал."
                }
                Label { textFormat:Text.PlainText;
                    visible: root.section === "team"
                    Layout.fillWidth: true; wrapMode: Text.WordWrap; color: root.muted
                    text: "Роль доступу контролює дозволені дії. Посада й професійний напрямок відображають спеціалізацію, але не відкривають чужі картки пацієнтів."
                }
                Label { textFormat:Text.PlainText;
                    visible: root.section === "services"
                    Layout.fillWidth: true; wrapMode: Text.WordWrap; color: root.muted
                    text: "Напрямки — це послуги центру. Права доступу працівника задаються окремою роллю; спеціалізація не надає доступ до чужих медичних записів."
                }
                Repeater {
                    model: root.hasRows ? root.filteredRows : []
                    delegate: Rectangle {
                        required property var modelData
                        Layout.fillWidth: true; implicitHeight: row.implicitHeight + 22
                        color: "#FFFFFF"; radius: 13; border.color: "#D5DEE9"
                        GridLayout {
                            columns: width > 730 ? 5 : 1
                            id: row
                            anchors.fill: parent; anchors.margins: 11
                            ColumnLayout {
                                Layout.fillWidth: true; spacing: 5
                                Label { textFormat:Text.PlainText;
                                    Layout.fillWidth: true; elide: Text.ElideRight; color: root.ink; font.bold: true
                                    text: root.section === "audit" ? String(modelData.event || "") + " · " + String(modelData.entity || "") : String(modelData.name || modelData.title || modelData.device_name || "—")
                                }
                                Label { textFormat:Text.PlainText;
                                    Layout.fillWidth: true; wrapMode: Text.WordWrap; color: root.muted
                                    text: {
                                        if (root.section === "personal-shifts") return [String(modelData.starts_at || "").replace("T"," "),String(modelData.ends_at || "").replace("T"," "),({planned:"Запланована",active:"На зміні",due:"Очікує звіту",completed:"Завершена"})[modelData.status] || ""].join(" · ")
                                        if (root.section === "staff-availability") return [modelData.kind === "leave" ? "Відпустка" : "Робочі години",
                                            modelData.date_from + " — " + modelData.date_to,
                                            modelData.time_from ? modelData.time_from + "–" + modelData.time_to : ""].filter(Boolean).join(" · ")
                                        if (root.section === "kiosks") return [modelData.revoked_at ? "Доступ відкликано" :
                                            modelData.online ? "Онлайн" : "Офлайн", modelData.last_seen].filter(Boolean).join(" · ")
                                        if (root.section === "team") return [modelData.login, root.readable(root.roles,modelData.role), root.readable(root.positions,modelData.job_title), modelData.primary_service_name, modelData.active ? "Активний" : "Вимкнений"].filter(Boolean).join(" · ")
                                        if (root.section === "permissions") return [modelData.login, root.readable(root.roles,modelData.role), "Обмежено модулів: " + (modelData.blocked_modules || []).length].filter(Boolean).join(" · ")
                                        if (root.section === "rooms") return [modelData.code, root.readable(root.roomTypes,modelData.type), modelData.capacity + " місць", modelData.active ? "Доступний" : "Вимкнений"].filter(Boolean).join(" · ")
                                        if (root.section === "services") return root.readable(root.categories,modelData.category) + (modelData.active ? "" : " · Вимкнено")
                                        if (root.section === "tv-displays") return [modelData.enabled?"Увімкнено":"Вимкнено",modelData.last_seen,modelData.message].filter(Boolean).join(" · ")
                                        if (root.section === "sessions") return [modelData.login || modelData.user_name || modelData.user, modelData.device_name || modelData.platform, modelData.last_seen, modelData.online ? "Онлайн" : "Офлайн"].filter(Boolean).join(" · ")
                                        return [modelData.actor, modelData.created].filter(Boolean).join(" · ")
                                    }
                                }
                            }
                            Action {
                                text: modelData.role === "admin" ? "Системні права" : "Налаштувати права"
                                visible: root.section === "permissions"
                                enabled: !root.bridge.working && modelData.role !== "admin"
                                onClicked: root.openPermissions(modelData)
                            }
                            Action {
                                visible: root.addOnly && !modelData.revoked_at && (root.section !== "personal-shifts" || modelData.status === "planned")
                                text: root.section === "kiosks" ? "Відкликати" : "Скасувати"
                                enabled: !root.bridge.working
                                onClicked: {
                                    removeEntry.targetId = Number(modelData.id)
                                    removeEntry.targetSection = root.section
                                    removeEntry.open()
                                }
                            }
                            Action { text: "Редагувати"; visible: root.listEditable; enabled: !root.bridge.working && (root.section !== "team" || root.bridge.serviceChoices.length > 0); onClicked: root.edit(modelData) }
                            Action {
                                text: "Сеанси (" + Number(modelData.active_sessions || 0) + ")"
                                visible: root.section === "team" && Number(modelData.active_sessions || 0) > 0
                                enabled: !root.bridge.working
                                onClicked: {
                                    endUserSessions.targetId = Number(modelData.id)
                                    endUserSessions.targetName = String(modelData.name || modelData.login || "працівник")
                                    endUserSessions.open()
                                }
                            }
                            Action { text: "Завершити сеанс"; visible: root.section === "sessions"; enabled: !root.bridge.working; onClicked: { endSession.sessionId = modelData.session_id; endSession.open() } }
                        }
                    }
                }
                RowLayout {
                    visible: root.section === "center"
                    Action { text:"Файл для Android / ПК"; onClicked:{ exportPicker.localOnly = false; exportPicker.open() } }
                    Action { text:"Файл для Wi-Fi центру"; visible:root.bridge.adminDetails.connection_mode === "local"; onClicked:{ exportPicker.localOnly = true; exportPicker.open() } }
                }
                Label { textFormat:Text.PlainText;
                    visible: root.section === "database"
                    Layout.fillWidth: true; wrapMode: Text.WordWrap; color: root.muted
                    text: root.bridge.localDatabaseTools()
                        ? "Резервні копії — /var/backups/lemvori-care. Перед відновленням архів перевіряється в тимчасовій БД; оригінал зберігається для відкату."
                        : "Відкрийте Lemvori Care Admin на серверному ПК і підключіться до локальної HTTPS-адреси для роботи з файлами бази."
                }
                RowLayout {
                    visible: root.section === "database"
                    Action { text: "Створити копію БД"; primary: true; enabled: root.bridge.localDatabaseTools() && !root.bridge.working; onClicked: root.bridge.databaseBackup() }
                    Action { text: "Відновити з резервної копії"; enabled: root.bridge.localDatabaseTools() && !root.bridge.working; onClicked: {restoreConfirmation.clear();restore.open()} }
                }
                Item { Layout.fillHeight: true; implicitHeight: 16 }
            }
        }
    }

    Connections {
        target: root.bridge
        function onStateChanged() {
            if (!root.bridge.authenticated) {
                form.close()
                terminalCredential.close()
                removeEntry.close()
            }
        }
        function onOperationCompleted(operation) {
            if (operation === "admin") {
                form.close()
                if (root.bridge.kioskCredential) terminalCredential.open()
            }
            if (operation === "permissions") permissionsDialog.close()
        }
    }

    Dialog {
        id: terminalCredential
        anchors.centerIn: Overlay.overlay
        width: Math.min(620, Overlay.overlay.width - 32)
        title: "Підключити термінал"
        modal: true
        standardButtons: Dialog.Close
        onClosed: root.bridge.clearKioskCredential()
        contentItem: ColumnLayout {
            Label { Layout.fillWidth:true; wrapMode:Text.WordWrap; text:"Відкрийте адресу на терміналі й введіть ключ." }
            CareTextField { Layout.fillWidth:true; readOnly:true; selectByMouse:true; text:root.bridge.serverUrl + "/kiosk" }
            CareTextField { Layout.fillWidth:true; readOnly:true; selectByMouse:true; text:root.bridge.kioskCredential }
        }
    }
    Dialog {
        id: removeEntry
        property int targetId: 0
        property string targetSection: ""
        anchors.centerIn: Overlay.overlay
        modal: true
        title: targetSection === "kiosks" ? "Відкликати доступ термінала?" : "Скасувати запис графіка?"
        standardButtons: Dialog.Ok | Dialog.Cancel
        onAccepted: root.bridge.removeAdminEntry(targetSection, targetId)
    }
    Dialog {
        id: form
        property int recordId: 0
        property string selectedRole: "reception"
        property var values: ({})
        title: root.currentSection.label
        modal: true; anchors.centerIn: Overlay.overlay
        width: Math.min(790, Overlay.overlay.width - 32)
        height: Math.min(730, Overlay.overlay.height - 32)
        padding: 0
        closePolicy: root.bridge.working ? Popup.NoAutoClose : Popup.CloseOnEscape
        background: Rectangle {
            radius: 24; color: "#F8FAFC"
            border.color: "#D5DEE9"; border.width: 1
        }
        header: Rectangle {
            implicitHeight: 76
            color: "transparent"
            ColumnLayout {
                anchors.fill: parent
                anchors.leftMargin: 24; anchors.rightMargin: 24
                anchors.topMargin: 14; anchors.bottomMargin: 8
                spacing: 2
                Label { textFormat:Text.PlainText; text: form.recordId > 0 ? "Редагування" : "Новий запис"; color: root.muted; font.pixelSize: 12 }
                Label { textFormat:Text.PlainText; text: form.title; color: root.ink; font.pixelSize: 23; font.bold: true }
            }
        }
        contentItem: ScrollView {
            id: editorScroll
            objectName: "admin-editor-scroll"
            clip: true
            leftPadding: 24; rightPadding: 24
            topPadding: 12; bottomPadding: 12
            contentWidth: availableWidth
            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
            GridLayout {
                id: editorGrid
                width: editorScroll.availableWidth; columns: width > 640 ? 2 : 1
                columnSpacing: 16; rowSpacing: 18
                Repeater {
                    id: editorFields
                    model: form.visible ? (root.schema[root.section] || []).filter(field =>
                        (!field.createOnly || !form.recordId) && (!field.editOnly || !!form.recordId)) : []
                    delegate: ColumnLayout {
                        required property var modelData
                        visible: !modelData.role || modelData.role === form.selectedRole
                        readonly property var original: form.values[modelData.key] ?? modelData.initial ?? ""
                        readonly property var fieldValue: editor.item ? editor.item.fieldValue : original
                        Layout.preferredWidth: 1; Layout.minimumWidth: 0
                        Layout.fillWidth: true
                        Layout.columnSpan: editorGrid.columns === 2 && ["content","document_footer","center_name","address"].includes(modelData.key) ? 2 : 1
                        spacing: 7
                        Label { textFormat:Text.PlainText; text: modelData.label; Layout.fillWidth:true; wrapMode:Text.WordWrap; color: root.ink; font.pixelSize: 13; font.bold: true }
                        Loader {
                            id: editor
                            Layout.fillWidth: true
                            sourceComponent: modelData.options ? comboEditor : modelData.type === "check" ? checkEditor : modelData.type === "number" ? numericEditor : modelData.type === "area" ? areaEditor : textEditor
                            Component {
                                id: comboEditor
                                CareComboBox {
                                    id: selection
                                    objectName: "admin-field-" + modelData.key
                                    readonly property var fieldValue: currentValue
                                    model: modelData.options; textRole: "label"; valueRole: "key"
                                    onActivated: function(index) {
                                        if (modelData.key === "role" || modelData.key === "kind") form.selectedRole = currentValue
                                    }
                                    implicitHeight: 50
                                    leftPadding: 16; rightPadding: 38
                                    font.pixelSize: 14
                                    Component.onCompleted: {
                                        const index = indexOfValue(original)
                                        currentIndex = index >= 0 ? index : 0
                                    }
                                    contentItem: Text { textFormat:Text.PlainText;
                                        text: selection.displayText
                                        color: root.ink
                                        font.pixelSize: 14
                                        leftPadding: 16; rightPadding: 36
                                        verticalAlignment: Text.AlignVCenter
                                        elide: Text.ElideRight
                                    }
                                    indicator: Label { textFormat:Text.PlainText;
                                        text: "⌄"; font.pixelSize: 22
                                        color: root.muted
                                        anchors.right: parent.right; anchors.rightMargin: 17
                                        anchors.verticalCenter: parent.verticalCenter
                                    }
                                    background: Rectangle {
                                        radius: 15; color: "#FFFFFF"
                                        border.color: selection.activeFocus ? "#2454A6" : "#C8D8ED"
                                        border.width: selection.activeFocus ? 2 : 1
                                    }

                                }
                            }
                            Component {
                                id: checkEditor
                                Switch {
                                    readonly property bool fieldValue: checked
                                    checked: Boolean(original)
                                    text: checked ? "Увімкнено" : "Вимкнено"
                                    implicitHeight: 48; font.pixelSize: 14
                                }
                            }
                            Component {
                                id: numericEditor
                                SpinBox {
                                    id: numeric
                                    readonly property int fieldValue: value
                                    from: modelData.from; to: modelData.to
                                    value: Number(original); editable: true
                                    implicitHeight: 50
                                    background: Rectangle {
                                        radius: 15; color: "#FFFFFF"
                                        border.color: numeric.activeFocus ? "#2454A6" : "#C8D8ED"
                                    }
                                }
                            }
                            Component {
                                id: textEditor
                                CareTextField {
                                    id: input
                                    objectName: "admin-field-" + modelData.key
                                    readonly property string fieldValue: text
                                    text: String(original)
                                    echoMode: modelData.type === "password" ? TextInput.Password : TextInput.Normal
                                    selectByMouse: true
                                    implicitHeight: 50; font.pixelSize: 14
                                    leftPadding: 16; rightPadding: 16
                                    background: Rectangle {
                                        radius: 15; color: "#FFFFFF"
                                        border.color: input.activeFocus ? "#2454A6" : "#C8D8ED"
                                        border.width: input.activeFocus ? 2 : 1
                                    }
                                }
                            }
                            Component { id: areaEditor; CareTextArea { id:area; readonly property string fieldValue:text; text:String(original); selectByMouse:true; wrapMode:TextEdit.Wrap; implicitHeight:200; leftPadding:15; rightPadding:15; topPadding:12; background:Rectangle{radius:15;color:"white";border.color:area.activeFocus?"#2454A6":"#C8D8ED"} } }
                        }
                    }
                }
                Label { textFormat:Text.PlainText; Layout.fillWidth: true; Layout.columnSpan:editorGrid.columns; visible: !!root.bridge.error; text: root.bridge.error; color: "#8C3632"; wrapMode: Text.WordWrap }
            }
        }
        footer: Rectangle {
            implicitHeight: 82
            color: "transparent"
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 24; anchors.rightMargin: 24
                anchors.topMargin: 12; anchors.bottomMargin: 18
                spacing: 12
                Action {
                    Layout.fillWidth: true
                    text: "Зберегти"; primary: true; enabled: !root.bridge.working
                    onClicked: {
                        const body = {}
                        for (let i=0; i<editorFields.count; i++) {
                            const field = editorFields.itemAt(i)
                            if (field.visible && (root.section !== "center" || field.fieldValue !== field.original))
                                body[field.modelData.key] = field.fieldValue
                        }
                        root.bridge.saveAdminEntry(root.section, form.recordId, body)
                    }
                }
                Action {
                    Layout.fillWidth: true
                    text: "Скасувати"
                    enabled: !root.bridge.working
                    onClicked: form.close()
                }
            }
        }
    }
    Dialog {
        id: permissionsDialog
        property var person: ({})
        property var blocked: ([])
        title: "Доступ працівника"
        modal: true; anchors.centerIn: Overlay.overlay
        width: Math.min(550, Overlay.overlay.width - 32)
        height: Math.min(630, Overlay.overlay.height - 32)
        padding: 0
        closePolicy: root.bridge.working ? Popup.NoAutoClose : Popup.CloseOnEscape
        background: Rectangle { radius: 24; color: "#F8FAFC"; border.color: "#D5DEE9" }
        header: Rectangle {
            implicitHeight: 100; color: "transparent"
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 22; spacing: 5
                Label { textFormat:Text.PlainText; text: permissionsDialog.person.name || "Працівник"; font.pixelSize: 21; font.bold: true; color: root.ink }
                Label { textFormat:Text.PlainText; text: "Базова роль: " + root.readable(root.roles, permissionsDialog.person.role); font.pixelSize: 13; color: root.muted }
                Label { textFormat:Text.PlainText; text: "Перемикачі можуть лише обмежувати доступ"; font.pixelSize: 12; color: root.muted }
            }
        }
        contentItem: ScrollView {
            id: permissionsScroll
            clip: true; contentWidth: availableWidth
            leftPadding: 22; rightPadding: 22
            ColumnLayout {
                width: permissionsScroll.availableWidth; spacing: 8
                Repeater {
                    model: root.moduleChoices
                    delegate: Rectangle {
                        required property var modelData
                        Layout.fillWidth: true; implicitHeight: 58
                        radius: 16; color: "#FFFFFF"; border.color: "#D4E0F1"
                        RowLayout {
                            anchors.fill: parent; anchors.leftMargin: 16; anchors.rightMargin: 14
                            Label { textFormat:Text.PlainText; text: modelData.label; Layout.fillWidth: true; color: root.ink; font.pixelSize: 14 }
                            Switch {
                                checked: !permissionsDialog.blocked.includes(modelData.key)
                                Accessible.name: "Дозволити " + modelData.label
                                onToggled: {
                                    const copy = permissionsDialog.blocked.slice()
                                    const i = copy.indexOf(modelData.key)
                                    if (checked && i >= 0) copy.splice(i, 1)
                                    if (!checked && i < 0) copy.push(modelData.key)
                                    permissionsDialog.blocked = copy
                                }
                            }
                        }
                    }
                }
            }
        }
        footer: Rectangle {
            implicitHeight: 78; color: "transparent"
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 22; anchors.rightMargin: 22
                anchors.topMargin: 10; anchors.bottomMargin: 16
                spacing: 12
                Action {
                    Layout.fillWidth: true; text: "Зберегти права"; primary: true
                    enabled: !root.bridge.working
                    onClicked: root.bridge.saveModulePermissions(Number(permissionsDialog.person.id), permissionsDialog.blocked)
                }
                Action { Layout.fillWidth: true; text: "Скасувати"; enabled: !root.bridge.working; onClicked: permissionsDialog.close() }
            }
        }
    }
    Dialog {
        id: endSession
        property string sessionId
        title: "Завершити сеанс пристрою?"
        modal: true; anchors.centerIn: Overlay.overlay
        standardButtons: Dialog.Yes | Dialog.No
        onAccepted: root.bridge.endSession(sessionId)
    }
    Dialog {
        id: endUserSessions
        property int targetId: 0
        property string targetName: ""
        title: "Завершити всі сеанси працівника?"
        modal: true; anchors.centerIn: Overlay.overlay
        width: Math.min(450, root.width - 32)
        standardButtons: Dialog.Yes | Dialog.No
        contentItem: Item {
            implicitHeight: 105
            Label { textFormat:Text.PlainText;
                anchors.fill:parent; anchors.margins:14
                text: "Користувач: " + endUserSessions.targetName + "\nУсі його пристрої будуть розлогінені. Інших працівників це не зачепить."
                wrapMode:Text.WordWrap; color:root.ink
            }
        }
        onAccepted: root.bridge.endUserSessions(targetId)
    }
    FileDialog {
        id: exportPicker
        property bool localOnly: false
        title: "Зберегти файл підключення центру"
        fileMode: FileDialog.SaveFile
        defaultSuffix: "solvia"
        nameFilters: ["Файл центру (*.solvia)"]
        onAccepted: root.bridge.exportProfile(selectedFile, localOnly)
    }
    Dialog {
        id: restore
        title: "Безпечне відновлення lemvori_core"
        modal: true; anchors.centerIn: Overlay.overlay
        width: Math.min(540, root.width - 32)
        padding: 20
        background: Rectangle { radius: 22; color:"#F8FAFC"; border.color:"#D5DEE9" }
        ColumnLayout {
            width: parent.width; spacing: 13
            Label {
                textFormat: Text.PlainText; Layout.fillWidth:true
                wrapMode: Text.WordWrap; color: root.ink; font.bold:true
                text: "База не перезаписується поверх живих даних."
            }
            Label {
                textFormat: Text.PlainText; Layout.fillWidth:true
                wrapMode: Text.WordWrap; color: root.muted
                text: "Архів перевіряється в тимчасовій PostgreSQL-базі. Перед переключенням створюється страхувальна копія. Якщо HTTPS не запуститься, відновлюється стара база. Усі сеанси після успішного відновлення завершаться."
            }
            Label { text:"Шлях до архіву (лише з /var/backups/lemvori-care)"; font.bold:true; color:root.ink }
            CareTextField {
                id: restorePath; Layout.fillWidth:true; implicitHeight:46
                placeholderText:"/var/backups/lemvori-care/lemvori-core-....dump.age"
                selectByMouse:true; leftPadding:13
                background:Rectangle{radius:12;color:"white";border.color:restorePath.activeFocus?"#2454A6":"#D5DEE9"}
            }
            Label {
                textFormat: Text.PlainText; Layout.fillWidth:true; wrapMode:Text.WordWrap
                color: root.muted; font.pixelSize:12
                text: "Дізнатися назви копій: sudo lemvori-carectl list-backups. Якщо залишити поле порожнім, обереться найновіша копія."
            }
            Label { text:"Для підтвердження введіть ВІДНОВИТИ"; font.bold:true; color:root.ink }
            CareTextField {
                id: restoreConfirmation; Layout.fillWidth:true; implicitHeight:46
                placeholderText:"ВІДНОВИТИ"; selectByMouse:true; leftPadding:13
                background:Rectangle{radius:12;color:"white";border.color:restoreConfirmation.activeFocus?"#2454A6":"#D5DEE9"}
            }
            RowLayout {
                Layout.fillWidth:true;spacing:12
                Action { text:"Скасувати"; onClicked:restore.close(); Layout.fillWidth:true }
                Action {
                    text:"Перевірити й відновити";primary:true;Layout.fillWidth:true
                    enabled:restoreConfirmation.text.trim()==="ВІДНОВИТИ"&&!root.bridge.databaseWorking
                    onClicked:{
                        const path=restorePath.text.trim()
                        if(path)
                            root.bridge.databaseRestore("file://" + path,restoreConfirmation.text)
                        else
                            root.bridge.restoreLatestBackup(restoreConfirmation.text)
                        restore.close()
                    }
                }
            }
        }
    }
}
