import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Dialogs

Item {
    id: root
    required property var bridge
    property string section: "handover"
    property int archivePage: 1
    readonly property bool canRegister: bridge.role === "admin" || bridge.role === "reception"
    onSectionChanged: archivePage = 1
    signal bookPatient(var patient)
    signal bookWaiting(var entry)
    readonly property color ink: "#172437"
    readonly property color muted: "#43536A"
    readonly property string today: Qt.formatDate(new Date(), "yyyy-MM-dd")
    readonly property var titles: ({kioskQueue:"Електронна черга",handover:"Передача зміни",waiting:"Лист очікування",families:"Сім’ї",archive:"Архів карток",shiftArchive:"Архів зміни",supervisions:"Супервізії",messages:"Повідомлення",workload:"Навантаження",reports:"Звіти психологів",shiftReports:"Звіти змін",tv:"Виклик на табло",devices:"Телефони психологів",recovery:"Проблеми синхронізації"})
    readonly property var descriptions: ({kioskQueue:"Талони Lemvori Kiosk за сьогодні",handover:"Завдання для наступної зміни без приватних консультаційних записів",waiting:"Побажання пацієнтів і запис у вільний час",families:"Об’єднуйте картки членів родини через поле «Сім’я» в картці пацієнта",archive:"Пошук архівних карток і повторне відкриття курсу",shiftArchive:"Пацієнти із завершеними консультаціями за вибрану зміну",supervisions:"Планування зустрічей, підсумки та рекомендації",messages:"Службові повідомлення на Android психолога. Статуси доставки та прочитання",workload:"Показники центру за вибраний період",reports:"Звіти, подані психологами за зміни",shiftReports:"Подані звіти працівників за обраний період",tv:"Виклик доступний після відмітки прибуття пацієнта",devices:"Зв’язок, версія програми та черга синхронізації з телефона",recovery:"Непроведені записи з Android. Обробка потребує звірки з оригіналом"})
    readonly property var priority: [{key:"normal",label:"Звичайний"},{key:"important",label:"Важливий"},{key:"urgent",label:"Терміновий"}]
    readonly property var people: bridge.psychologists.map(p => ({key:p.id,label:p.name}))
    readonly property var families: [{key:0,label:"Без сім’ї"}].concat(bridge.familyOptions.map(p => ({key:p.id,label:p.name})))
    readonly property var schemas: ({
        handover:[{key:"summary",label:"Що потрібно передати",type:"area",required:true},{key:"priority",label:"Пріоритет",options:priority,initial:"normal"}],
        families:[{key:"name",label:"Назва сім’ї",required:true}],
        waiting:[{key:"date_from",label:"Дата від (РРРР-ММ-ДД)",initial:today,required:true},{key:"date_to",label:"Дата до (РРРР-ММ-ДД)",initial:today,required:true},{key:"time_from",label:"Час від",initial:"09:00",required:true},{key:"time_to",label:"Час до",initial:"18:00",required:true},{key:"priority",label:"Пріоритет",options:[{key:"normal",label:"Звичайний"},{key:"high",label:"Високий"}],initial:"normal"},{key:"contact_note",label:"Побажання щодо зв’язку",type:"area"}],
        supervisions:[{key:"psychologist_id",label:"Психолог",options:people,required:true},{key:"scheduled_at",label:"Дата і час (РРРР-ММ-ДДTГГ:ХХ)",initial:today+"T10:00",required:true},{key:"duration_minutes",label:"Тривалість, хв",type:"number",from:30,to:240,initial:60},{key:"topic",label:"Тема",type:"area"},{key:"status",label:"Стан",editOnly:true,options:[{key:"scheduled",label:"Заплановано"},{key:"completed",label:"Проведено"},{key:"cancelled",label:"Скасовано"}]},{key:"case_summary",label:"Підсумок випадку",type:"area",editOnly:true},{key:"recommendations",label:"Рекомендації",type:"area",editOnly:true}],
        messages:[{key:"recipient_id",label:"Одержувач",options:people,required:true},{key:"body",label:"Повідомлення",type:"area",required:true}],
        patient:[{key:"name",label:"ПІБ",required:true},{key:"phone",label:"Телефон",required:true},{key:"dob",label:"Дата народження",required:true},{key:"category",label:"Категорія",required:true},{key:"psychologist_id",label:"Відповідальний психолог",options:people,required:true},{key:"family_id",label:"Сім’я",options:families},{key:"family_role",label:"Роль у сім’ї"},{key:"sex",label:"Стать"},{key:"address",label:"Адреса"},{key:"referral_source",label:"Джерело звернення"},{key:"referral_source_details",label:"Деталі звернення",type:"area"}],
        referral:[{key:"destination_type",label:"Напрямок допомоги",required:true},{key:"destination_name",label:"Установа / спеціаліст"},{key:"reason",label:"Причина",type:"area"},{key:"status",label:"Стан",options:[{key:"recommended",label:"Рекомендовано"},{key:"sent",label:"Направлено"},{key:"completed",label:"Виконано"},{key:"cancelled",label:"Скасовано"}],initial:"recommended"}],
        courseOpen:[{key:"started_at",label:"Дата початку",initial:today,required:true},{key:"reason",label:"Причина нового курсу",type:"area",required:true}],
        courseClose:[{key:"ended_at",label:"Дата завершення",initial:today,required:true},{key:"status",label:"Результат",options:[{key:"completed",label:"Курс завершено"},{key:"archived",label:"Перенести в архів"}],initial:"completed"},{key:"outcome",label:"Підсумок / причина",type:"area",required:true}],
        discharge:[{key:"date_from",label:"Період від",initial:Qt.formatDate(new Date(),"yyyy-MM-01"),required:true},{key:"date_to",label:"Період до",initial:today,required:true}],
        note:[{key:"note",label:"Нотатка адміністратора",type:"area",required:true},{key:"priority",label:"Пріоритет",options:priority,initial:"normal"}]
    })
    function load() {
        // Archive uses the third bridge argument for its server-side page number.
        bridge.loadWorkspace(section, search.text, section === "archive" ? String(archivePage) : section === "shiftArchive" ? shiftDay.text : from.text, to.text)
    }
    function edit(kind, action, entry, title) {
        form.kind = kind; form.action = action; form.entry = entry || {}; form.heading = title || titles[section]
        form.targetSection = ["patient","referral","courseOpen","courseClose","note","discharge"].includes(kind) ? "patient" : kind
        form.open()
    }
    function openPatient(id) { bridge.openPatient(id); patientDialog.open() }
    function label(value) {
        const names = {waiting:"Очікує",offered:"Час запропоновано",booked:"Записано",cancelled:"Скасовано",scheduled:"Заплановано",confirmed:"Підтверджено",completed:"Завершено",no_show:"Неявка",active:"Активний",archived:"Архів",open:"Відкрите",resolved:"Виконано",signed:"Підписано",refused:"Відмова",recommended:"Рекомендовано",sent:"Направлено",planned:"Заплановано",in_progress:"У процесі",achieved:"Досягнуто",paused:"Призупинено",informed_consent:"Інформована згода",data_processing:"Обробка персональних даних",center_rules:"Правила центру",family_consent:"Згода представника",normal:"Звичайний",high:"Високий",important:"Важливий",urgent:"Терміновий"}
        return names[value] || value || "—"
    }
    function summary(row) {
        switch(section) {
        case "kioskQueue": return [row.patient || "Звернення без запису", String(row.created || "").slice(11,16),
            row.status === "called" ? "Викликано · " + row.destination : "Очікує"].filter(Boolean).join(" · ")
        case "handover": return [label(row.priority), row.shift_date,
            row.state === "resolved" ? "Виконав(-ла) " + row.resolved_by :
            row.state === "accepted" ? "Відповідальний: " + row.accepted_by : "Очікує прийняття"].filter(Boolean).join(" · ")
        case "waiting": return [row.psychologist,row.date_from+" — "+row.date_to,row.time_from+"–"+row.time_to,label(row.status),row.contact_note].filter(Boolean).join(" · ")
        case "families": return String(row.member_count || 0)+" членів сім’ї"
        case "shiftArchive": return [row.patient_no, String(row.start || "").slice(11,16),row.psychologist].filter(Boolean).join(" · ")
        case "archive": return [row.patient_no,row.phone,row.psychologist].filter(Boolean).join(" · ")
        case "supervisions": return [row.scheduled_at,String(row.duration_minutes)+" хв",row.supervisor,label(row.status),row.topic,row.recommendations].filter(Boolean).join(" · ")
        case "messages": return [row.recipient,row.created,row.read_at ? "Прочитано "+row.read_at : row.delivered_at ? "Доставлено "+row.delivered_at : "Очікує доставки"].filter(Boolean).join(" · ")
        case "workload": return String(row.appointments || 0)+" прийомів · "+String(row.hours || 0)+" год"
        case "shiftReports": return [row.shift_date, row.role === "reception" ? "Реєстратура" : row.role === "admin" ? "Адміністратор"
            : row.role === "director" ? "Медичний директор" : "Спеціаліст", row.summary,
            row.incidents ? "Події: " + row.incidents : "", row.handover ? "Передача: " + row.handover : ""].filter(Boolean).join("\n")
        case "reports": return [row.shift_date,String(row.consultations_count || 0)+" консультацій",row.summary,row.incidents,row.handover].filter(Boolean).join("\n")
        case "tv": return [String(row.start || "").slice(11,16),row.psychologist,row.room,row.called_at ? "Викликано" : row.arrived_at ? "Прибув" : "Ще не прибув"].filter(Boolean).join(" · ")
        case "devices": return [row.device_name,row.fresh ? "На зв’язку" : "Немає свіжого зв’язку",row.version_name,"Черга: "+(row.pending_count || 0),"Заблоковано: "+(row.blocked_count || 0),row.last_seen,row.error_code].filter(Boolean).join(" · ")
        case "recovery": return [row.psychologist,label(row.state),row.kind,row.error,row.updated].filter(Boolean).join(" · ")
        }
        return ""
    }
    component Action: CareButton {}
    component Field: CareTextField {
        implicitHeight:42; leftPadding:12; rightPadding:12; selectByMouse:true; color:root.ink
        background: Rectangle { radius:10; color:"white"; border.color:parent.activeFocus?root.muted:"#D5DEE9" }
    }
    Timer { interval:root.section==="kioskQueue"?5000:15000; repeat:true; running:root.visible && root.bridge.authenticated && root.section!=="shiftArchive"; onTriggered: { if (!form.opened && !patientDialog.opened && !root.bridge.workspaceLoading) root.load() } }
    ScrollView {
        id: scroll
        anchors.fill:parent; padding:24; clip:true
        contentWidth:availableWidth; ScrollBar.horizontal.policy:ScrollBar.AlwaysOff
        ColumnLayout {
            width:scroll.availableWidth; spacing:16
            Label { textFormat:Text.PlainText; text:root.titles[root.section] || ""; font.pixelSize:27; font.bold:true; color:root.ink; Layout.fillWidth:true }
            Label { textFormat:Text.PlainText; text:root.descriptions[root.section] || ""; color:root.muted; wrapMode:Text.WordWrap; Layout.fillWidth:true }
            Label { textFormat:Text.PlainText; visible:!!root.bridge.error || !!root.bridge.notice; text:root.bridge.error || root.bridge.notice; color:root.bridge.error?"#8C3632":"#256540"; Layout.fillWidth:true; wrapMode:Text.WordWrap }
            RowLayout {
                Layout.fillWidth:true
                Field { id:search; visible:root.section==="archive"; Layout.fillWidth:true; placeholderText:"Пошук в архіві"; onTextEdited:{root.archivePage=1; debounce.restart()} }
                Label { visible: root.section === "shiftArchive"; text: "Дата зміни" }
                Field {
                    id: shiftDay
                    visible: root.section === "shiftArchive"
                    Layout.preferredWidth: 160
                    placeholderText: root.bridge.workspaceDetails.shift_date || "РРРР-ММ-ДД"
                    onEditingFinished: root.load()
                }
                Action { visible: root.section === "shiftArchive"; text:"Показати"; onClicked: root.load() }
                Timer { id:debounce; interval:350; onTriggered:root.load() }
                Label { textFormat:Text.PlainText; text:"Від"; visible:["workload","reports","shiftReports"].includes(root.section) }
                Field { id:from; visible:["workload","reports","shiftReports"].includes(root.section); Layout.preferredWidth:135; text:Qt.formatDate(new Date(),"yyyy-MM-01"); onEditingFinished:root.load() }
                Label { textFormat:Text.PlainText; text:"До"; visible:["workload","reports","shiftReports"].includes(root.section) }
                Field { id:to; visible:["workload","reports","shiftReports"].includes(root.section); Layout.preferredWidth:135; text:root.today; onEditingFinished:root.load() }
                Item { Layout.fillWidth:true }
                Action { text:"+ Додати"; primary:true; visible:["handover","families","supervisions","messages"].includes(root.section); enabled:!root.bridge.working; onClicked:root.edit(root.section,"create",{},root.titles[root.section]) }
            }
            Label { textFormat:Text.PlainText;
                visible:root.section==="workload"; Layout.fillWidth:true; wrapMode:Text.WordWrap; color:root.ink; font.pixelSize:16
                text:"Пацієнти: "+(root.bridge.workspaceDetails.total_patients ?? "—")+"   ·   Консультації: "+(root.bridge.workspaceDetails.consultations ?? "—")+"   ·   Нові звернення: "+(root.bridge.workspaceDetails.new_patients ?? "—")+"   ·   Активні курси: "+(root.bridge.workspaceDetails.active_courses ?? "—")
            }
            Label { textFormat:Text.PlainText; visible:root.bridge.workspaceLoading && !root.bridge.workspaceRows.length; text:"Завантаження…"; color:root.muted }
            Label { textFormat:Text.PlainText; visible:!!root.bridge.workspaceError; text:root.bridge.workspaceError; Layout.fillWidth:true; wrapMode:Text.WordWrap; color:"#8C3632" }
            Repeater {
                model:root.bridge.workspaceRows
                delegate: Rectangle {
                    required property var modelData
                    Layout.fillWidth:true; implicitHeight:row.implicitHeight+34; radius:18; color:"white"; border.color:"#D3DCDF"
                    ColumnLayout {
                        id:row; anchors.left:parent.left; anchors.right:parent.right; anchors.top:parent.top; anchors.margins:15; spacing:10
                        Label { textFormat:Text.PlainText; Layout.fillWidth:true; wrapMode:Text.WordWrap; color:root.ink; font.bold:true; font.pixelSize:15; text:modelData.ticket || (root.section === "shiftReports" ? modelData.name : modelData.summary) || modelData.body || modelData.patient || modelData.psychologist || modelData.name || "Запис № "+modelData.id }
                        Label { textFormat:Text.PlainText; Layout.fillWidth:true; wrapMode:Text.WordWrap; color:root.muted; text:root.summary(modelData) }
                        Flow {
                            Layout.fillWidth:true; spacing:8
                            Action { text: "Прийняти"; primary: true; visible: root.section==="handover" && modelData.state==="open";
                                enabled: !root.bridge.working; onClicked: root.bridge.workspaceAction("handover","accept",modelData.id,{}) }
                            Action { text:"Виконано"; visible: root.section==="handover" && modelData.state==="accepted" &&
                                    (Number(modelData.accepted_by_id) === root.bridge.accountId || root.bridge.role === "admin");
                                enabled:!root.bridge.working; onClicked:root.bridge.workspaceAction("handover","resolve",modelData.id,{}) }
                            Action { text:"Запропоновано"; visible:root.section==="waiting"&&modelData.status==="waiting"; enabled:!root.bridge.working; onClicked:root.bridge.workspaceAction("waiting","offered",modelData.id,{version:modelData.version}) }
                            Action { text:"Записати"; primary:true; visible:root.section==="waiting"&&["waiting","offered"].includes(modelData.status); onClicked:root.bookWaiting(modelData) }
                            Action { text:"Скасувати очікування"; visible:root.section==="waiting"&&["waiting","offered"].includes(modelData.status); enabled:!root.bridge.working; onClicked:{ confirm.entry=modelData; confirm.open() } }
                            Action { text:"Звірити запис"; visible:root.section==="recovery"; onClicked:recovery.show(modelData.id) }
                            Action { text:"Члени сім’ї"; visible:root.section==="families"; onClicked:{root.bridge.openDetail("family",modelData.id);familyDialog.open()} }
                            Action {
                                text:"Відкрити картку"
                                visible:root.section==="archive" ||
                                        (root.section==="shiftArchive" && root.bridge.workspaceAllowed("patient"))
                                onClicked:root.openPatient(root.section==="archive"?modelData.id:modelData.patient_id)
                            }
                            Action { text:"Редагувати"; visible:root.section==="supervisions"; enabled:!root.bridge.working; onClicked:root.edit("supervisions","edit",modelData,"Супервізія") }
                            Action {
                                text:"Викликати"; primary:true
                                visible:root.section==="kioskQueue" && modelData.status==="waiting"
                                enabled:!root.bridge.working
                                onClicked:root.bridge.workspaceAction("kioskQueue","called",modelData.id,{})
                            }
                            Action {
                                text:"Закрити талон"; visible:root.section==="kioskQueue"
                                enabled:!root.bridge.working
                                onClicked:root.bridge.workspaceAction("kioskQueue","done",modelData.id,{})
                            }
                            Action {
                                text:"Відкрити картку"
                                visible:root.section==="kioskQueue" && !!modelData.patient_id && root.bridge.workspaceAllowed("patient")
                                onClicked:root.openPatient(modelData.patient_id)
                            }
                            Action { text:"Викликати на табло"; visible:root.section==="tv"&&!!modelData.arrived_at&&!modelData.started_at; enabled:!root.bridge.working; onClicked:root.bridge.workspaceAction("tv","call",0,{appointment_id:modelData.appointment_id,patient_id:modelData.patient_id}) }
                        }
                    }
                }
            }
            Rectangle {
                visible:!root.bridge.workspaceLoading&&!root.bridge.workspaceError&&!root.bridge.workspaceRows.length
                Layout.fillWidth:true; implicitHeight:116; radius:17;color:"#F7F9F9";border.color:"#DCE1E1"
                ColumnLayout {anchors.centerIn:parent;spacing:8
                    Label {text:"Записів поки немає";color:root.ink;font.bold:true;font.pixelSize:16;horizontalAlignment:Text.AlignHCenter}
                    Label {text:root.section==="archive"?"Спробуйте інше ім’я або номер картки":"Нові записи з’являться тут";color:root.muted;font.pixelSize:12;horizontalAlignment:Text.AlignHCenter}
                }
            }
            RowLayout {
                Layout.fillWidth:true; spacing:12
                visible:root.section==="archive" && Number(root.bridge.workspaceDetails.total || 0)>100
                Action { text:"← Назад"; enabled:root.archivePage>1 && !root.bridge.workspaceLoading
                    onClicked:{root.archivePage--;root.load()} }
                Label { textFormat:Text.PlainText; Layout.fillWidth:true; horizontalAlignment:Text.AlignHCenter
                    text:"Сторінка "+root.archivePage+" із "+Math.max(1,Math.ceil(Number(root.bridge.workspaceDetails.total || 0)/100))
                    color:root.muted }
                Action { text:"Далі →"; enabled:root.archivePage*100<Number(root.bridge.workspaceDetails.total || 0) && !root.bridge.workspaceLoading
                    onClicked:{root.archivePage++;root.load()} }
            }
        }
    }
    Connections {
        target:root.bridge
        function onDataChanged() { if (!root.bridge.workspaceAllowed("patient")) patientDialog.close(); if (form.visible && !root.bridge.workspaceAllowed(form.targetSection)) form.close() }
        function onStateChanged() { if (!root.bridge.authenticated) { form.close(); patientDialog.close(); confirm.close() } }
        function onOperationCompleted(operation) { if (operation==="workspace") { form.close(); confirm.close() } }
    }
    Dialog {
        id:familyDialog; title:"Члени сім’ї"; modal:true; anchors.centerIn:Overlay.overlay
        width:Math.min(620,Overlay.overlay.width-40); height:Math.min(500,Overlay.overlay.height-40)
        contentItem:ScrollView {
            id:membersScroll; contentWidth:availableWidth; clip:true
            ColumnLayout {
                width:membersScroll.availableWidth; spacing:10
                Repeater {
                    model:root.bridge.detailRecord.items || []
                    delegate:Action {
                        required property var modelData
                        Layout.fillWidth:true
                        text:modelData.name+" · "+(modelData.family_role || "")+" · "+root.label(modelData.status)
                        onClicked:{familyDialog.close();root.openPatient(modelData.id)}
                    }
                }
                Label { textFormat:Text.PlainText; text:root.bridge.error; visible:!!text; Layout.fillWidth:true; wrapMode:Text.WordWrap; color:"#8C3632" }
            }
        }
        footer:DialogButtonBox { Action { text:"Закрити"; onClicked:familyDialog.close() } }
        Connections { target:root.bridge; function onStateChanged(){if(!root.bridge.authenticated)familyDialog.close()} }
    }
    FileDialog { id:cardPicker; property bool clinical:false; title:"Зберегти картку PDF";fileMode:FileDialog.SaveFile;defaultSuffix:"pdf";nameFilters:["PDF (*.pdf)"];onAccepted:root.bridge.exportPatientCard(selectedFile,clinical) }
    FileDialog {
        id:kioskTicketPicker
        property int appointmentId:0
        title:"Зберегти талон із кодом кіоску"
        fileMode:FileDialog.SaveFile; defaultSuffix:"pdf"; nameFilters:["PDF (*.pdf)"]
        onAccepted:root.bridge.exportKioskTicket(selectedFile,appointmentId)
    }
    FileDialog {
        id:orderUpload
        property int orderId:0
        title:"Додати вкладення до призначення"
        nameFilters:["PDF та зображення (*.pdf *.png *.jpeg *.jpg)"]
        onAccepted:root.bridge.addOrderAttachment(orderId,selectedFile)
    }
    FileDialog {
        id:orderDownload
        property int orderId:0
        property int attachmentId:0
        title:"Зберегти вкладення"
        fileMode:FileDialog.SaveFile
        onAccepted:root.bridge.saveOrderAttachment(orderId,attachmentId,selectedFile)
    }
    Dialog {
        id:orderForm
        anchors.centerIn:Overlay.overlay
        width:Math.min(580,Overlay.overlay.width-32)
        modal:true; title:"Додати призначення"
        padding:16
        background:Rectangle {radius:14;color:"#F2F6FC";border.color:"#D7E2F2"}
        closePolicy:root.bridge.working ? Popup.NoAutoClose : Popup.CloseOnEscape
        onOpened:{orderTitle.clear(); orderText.clear(); orderDate.clear(); orderTitle.forceActiveFocus()}
        onClosed:{orderTitle.clear(); orderText.clear(); orderDate.clear()}
        contentItem:ColumnLayout {
            spacing:9
            RowLayout {
                Layout.fillWidth:true
                Label {
                    textFormat:Text.PlainText;Layout.fillWidth:true;wrapMode:Text.Wrap;color:root.ink;font.bold:true
                    text:patientDialog.patient.name || "Картка пацієнта"
                }
                CareStatus {
                    text:patientDialog.activeCourse.id ? "Курс № "+patientDialog.activeCourse.course_no : "Поза курсом"
                    tone:patientDialog.activeCourse.id ? "info" : "neutral"
                }
            }
            Label {text:"Назва призначення";color:root.ink;font.bold:true}
            Field {id:orderTitle;Layout.fillWidth:true;maximumLength:110;placeholderText:"Що потрібно зробити"}
            Label {text:"Інструкція до виконання";color:root.ink;font.bold:true}
            CareTextArea {
                id:orderText;Layout.fillWidth:true;Layout.preferredHeight:116;wrapMode:TextEdit.Wrap
                placeholderText:"Деталі, за якими можна виконати або перевірити призначення"
            }
            Label {text:"Строк виконання";color:root.ink;font.bold:true}
            Field {id:orderDate;Layout.preferredWidth:180;maximumLength:10;placeholderText:"РРРР-ММ-ДД"}
            Label {textFormat:Text.PlainText; text:root.bridge.error; visible:!!text; Layout.fillWidth:true; wrapMode:Text.WordWrap; color:"#8C3632"}
        }
        footer:DialogButtonBox {
            Action {text:"Зберегти"; primary:true; enabled:!root.bridge.working && !!orderTitle.text.trim() && !!orderText.text.trim()
                onClicked:root.bridge.savePatientOrder({title:orderTitle.text.trim(),instructions:orderText.text.trim(),due_date:orderDate.text.trim()})}
            Action {text:"Скасувати"; enabled:!root.bridge.working; onClicked:orderForm.close()}
        }
        Connections {
            target:root.bridge
            function onOperationCompleted(operation) { if (operation==="patientOrder") orderForm.close() }
            function onStateChanged() { if (!root.bridge.authenticated) orderForm.close() }
        }
    }
    Dialog {
        id:orderStatus
        property int orderId:0
        property string nextStatus:""
        property string orderTitle:""
        function edit(order, status) {
            orderStatus.orderId=Number(order.id)
            orderStatus.orderTitle=order.title
            orderStatus.nextStatus=status
            orderStatusNote.clear()
            orderStatus.open()
        }
        anchors.centerIn:Overlay.overlay
        width:Math.min(550,Overlay.overlay.width-32)
        modal:true; padding:16
        background:Rectangle {radius:14;color:"#F2F6FC";border.color:"#D7E2F2"}
        title: ({in_progress:"Почати виконання", completed:"Завершити призначення", cancelled:"Скасувати призначення"})[nextStatus] || ""
        closePolicy:root.bridge.working ? Popup.NoAutoClose : Popup.CloseOnEscape
        contentItem:ColumnLayout {
            Label {textFormat:Text.PlainText;text:orderStatus.orderTitle;Layout.fillWidth:true;wrapMode:Text.Wrap;font.bold:true;color:root.ink}
            Label {text:orderStatus.nextStatus==="cancelled"?"Причина скасування":"Примітка до виконання";font.bold:true;color:root.ink}
            CareTextArea {id:orderStatusNote;objectName:"order-status-note";Layout.fillWidth:true;Layout.preferredHeight:100;wrapMode:TextEdit.Wrap
                placeholderText:"За потреби";onTextChanged:if(length>1000)remove(1000,length)}
            Label {textFormat:Text.PlainText;text:root.bridge.error;visible:!!text;Layout.fillWidth:true;wrapMode:Text.WordWrap;color:"#8C3632"}
        }
        footer:DialogButtonBox {
            Action {text:"Повернутися";enabled:!root.bridge.working;onClicked:orderStatus.close()}
            Action {text:"Зберегти статус";primary:true;enabled:!root.bridge.working
                onClicked:root.bridge.updatePatientOrder(orderStatus.orderId,orderStatus.nextStatus,orderStatusNote.text.trim())}
        }
        Connections {
            target:root.bridge
            function onOperationCompleted(operation) { if (operation==="patientOrder") orderStatus.close() }
            function onStateChanged() { if (!root.bridge.authenticated) orderStatus.close() }
        }
    }
    FileDialog { id:ticketPicker; title:"Зберегти талон на найближчий прийом";fileMode:FileDialog.SaveFile;defaultSuffix:"pdf";nameFilters:["PDF (*.pdf)"];onAccepted:root.bridge.exportAppointmentTicket(selectedFile) }
    DocumentsDialog { id:documents; bridge:root.bridge }
    PatientRequestsDialog { id:intake; bridge:root.bridge }
    RecoveryDialog { id:recovery; bridge:root.bridge }
    Dialog {
        id:confirm
        property var entry:({})
        title:"Скасувати очікування пацієнта?"; modal:true; anchors.centerIn:Overlay.overlay
        closePolicy:root.bridge.working?Popup.NoAutoClose:Popup.CloseOnEscape
        footer:DialogButtonBox {
            Action { text:"Залишити"; enabled:!root.bridge.working; onClicked:confirm.close() }
            Action { text:"Скасувати очікування"; enabled:!root.bridge.working; onClicked:root.bridge.workspaceAction("waiting","cancelled",confirm.entry.id,{version:confirm.entry.version}) }
        }
    }
    Dialog {
        id:form
        property string kind
        property string action
        property string targetSection
        property string heading
        property var entry:({})
        property string validation:""
        title:heading; modal:true; anchors.centerIn:Overlay.overlay
        width:Math.min(760,Overlay.overlay.width-40); height:Math.min(700,Overlay.overlay.height-40)
        closePolicy:root.bridge.working?Popup.NoAutoClose:Popup.CloseOnEscape
        onOpened:validation=""
        background:Rectangle{radius:21;color:"#F4F6F9";border.color:"#D5DEE9"}
        header:Rectangle {
            color:"transparent";implicitHeight:83
            ColumnLayout{anchors.fill:parent;anchors.leftMargin:22;anchors.rightMargin:22;spacing:4
                Label{text:root.bridge.centerConfiguration.center_name||"LEMVORI CARE";font.pixelSize:11;color:root.muted}
                Label{text:form.heading;color:root.ink;font.pixelSize:22;font.bold:true;elide:Text.ElideRight;Layout.fillWidth:true}
            }
        }
        contentItem:ScrollView {
            id:formScroll;contentWidth:availableWidth;clip:true
            leftPadding:22;rightPadding:22;topPadding:8;bottomPadding:12
            ColumnLayout {
                width:formScroll.availableWidth; spacing:13
                Label {text:"Поля з позначкою * обов’язкові.";color:root.muted;font.pixelSize:12}
                GridLayout {
                    id:formGrid
                    Layout.fillWidth:true;columns:formScroll.availableWidth>620?2:1
                    columnSpacing:15;rowSpacing:14
                    Repeater {
                    id:fields
                    model:form.visible ? (root.schemas[form.kind] || []).filter(f => (!f.editOnly || form.action==="edit") && (f.key!=="referral_source_details" || root.bridge.role!=="reception")) : []
                    delegate:ColumnLayout {
                        required property var modelData
                        readonly property var original:form.entry[modelData.key] ?? modelData.initial ?? ""
                        readonly property var fieldValue:editor.item?editor.item.fieldValue:original
                        Layout.fillWidth:true
                        Layout.columnSpan:modelData.type==="area"&&formGrid.columns>1?2:1
                        spacing:6
                        Label { textFormat:Text.PlainText; text:modelData.label+(modelData.required?" *":"");color:root.ink; font.bold:true;Layout.fillWidth:true;wrapMode:Text.WordWrap }
                        Loader {
                            id:editor;Layout.fillWidth:true
                            sourceComponent:modelData.options?comboEditor:modelData.type==="number"?numberEditor:modelData.type==="area"?areaEditor:textEditor
                            Component {id:comboEditor;CareComboBox{
                                objectName:modelData.key;implicitHeight:46;readonly property var fieldValue:currentValue
                                model:modelData.options;textRole:"label";valueRole:"key"
                                background:Rectangle{radius:12;color:"white";border.color:"#D5DEE9"}
                                Component.onCompleted:{const index=indexOfValue(original);currentIndex=index>=0?index:0}
                            }}
                            Component {id:numberEditor;SpinBox{
                                implicitHeight:46;readonly property int fieldValue:value
                                from:modelData.from;to:modelData.to;value:Number(original);editable:true
                                background:Rectangle{radius:12;color:"white";border.color:"#D5DEE9"}
                            }}
                            Component {id:textEditor;Field{
                                objectName:modelData.key;implicitHeight:46
                                readonly property string fieldValue:text;text:String(original)
                                maximumLength:modelData.key==="summary"?300:3000
                            }}
                            Component {id:areaEditor;CareTextArea{
                                id:area;objectName:modelData.key;readonly property string fieldValue:text
                                text:String(original);selectByMouse:true;wrapMode:TextEdit.Wrap
                                implicitHeight:120;color:root.ink;leftPadding:14;topPadding:12
                                background:Rectangle{radius:12;color:"white";border.color:area.activeFocus?"#2454A6":"#D5DEE9"}
                            }}
                        }
                    }
                }
                }
                Label { textFormat:Text.PlainText; text:form.validation || root.bridge.error; visible:!!text; color:"#8C3632"; Layout.fillWidth:true; wrapMode:Text.WordWrap }
            }
        }
        footer:DialogButtonBox {
            Action { text:"Скасувати"; enabled:!root.bridge.working; onClicked:form.close() }
            Action { text:root.bridge.working?"Зберігаємо…":"Зберегти"; primary:true; enabled:!root.bridge.working; onClicked:{
                const body={}
                for(let i=0;i<fields.count;i++) {
                    const f=fields.itemAt(i)
                    if(f.modelData.required && (f.fieldValue===undefined || f.fieldValue===null || !String(f.fieldValue).trim())) {form.validation="Заповніть поле «"+f.modelData.label+"»."; return}
                    body[f.modelData.key]=f.fieldValue
                }
                if(form.kind==="patient") body.family_id=Number(body.family_id)>0?Number(body.family_id):null
                if(form.kind==="waiting") {body.patient_id=form.entry.patient_id;body.psychologist_id=form.entry.psychologist_id}
                root.bridge.workspaceAction(form.targetSection,form.action,Number(form.entry.id || 0),body)
            } }
        }
    }
    Dialog {
        id: referralStatusDialog
        property var referral: ({})
        title: "Змінити статус направлення"
        modal: true; anchors.centerIn: Overlay.overlay
        width: Math.min(490, Overlay.overlay.width-36)
        closePolicy:root.bridge.working?Popup.NoAutoClose:Popup.CloseOnEscape
        background:Rectangle{radius:19;color:"#F4F6F9";border.color:"#D5DEE9"}
        onOpened:{
            const index=referralChoice.indexOfValue(referral.status || "recommended")
            referralChoice.currentIndex=index>=0?index:0
        }
        ColumnLayout {
            width:parent.width;spacing:12
            Label {textFormat:Text.PlainText;Layout.fillWidth:true;wrapMode:Text.WordWrap
                text:[referralStatusDialog.referral.destination_type,referralStatusDialog.referral.destination_name].filter(Boolean).join(" · ")
                color:root.ink;font.bold:true}
            Label {text:"Новий статус";font.bold:true;color:root.ink}
            CareComboBox {
                id:referralChoice;objectName:"referral-status-select";Layout.fillWidth:true;implicitHeight:48
                model:[
                    {value:"recommended",label:"Рекомендовано"},
                    {value:"sent",label:"Направлено"},
                    {value:"completed",label:"Виконано"},
                    {value:"cancelled",label:"Скасовано"}
                ]
                textRole:"label";valueRole:"value"
                background:Rectangle{radius:12;color:"white";border.color:"#D5DEE9"}
            }
            Label {Layout.fillWidth:true;wrapMode:Text.WordWrap;color:root.muted;font.pixelSize:12
                text:"Оновлення збережеться в історії змін сервера. Не позначайте направлення виконаним без підтвердження."}
            Label {visible:!!root.bridge.error;text:root.bridge.error;color:"#8C3632";Layout.fillWidth:true;wrapMode:Text.WordWrap}
        }
        footer:DialogButtonBox {
            Action {text:"Скасувати";enabled:!root.bridge.working;onClicked:referralStatusDialog.close()}
            Action {text:"Зберегти статус";primary:true
                enabled:!root.bridge.working&&referralChoice.currentValue!==referralStatusDialog.referral.status
                onClicked:root.bridge.updatePatientReferral(Number(referralStatusDialog.referral.id),String(referralChoice.currentValue))}
        }
        Connections {
            target:root.bridge
            function onOperationCompleted(operation) {if(operation==="referral")referralStatusDialog.close()}
            function onStateChanged() {if(!root.bridge.authenticated)referralStatusDialog.close()}
        }
    }
    PatientRehabDialog { id: rehabEditor; bridge: root.bridge }
    Dialog {
        id: patientDialog
        property string activeTab: "overview"
        property int expandedCourse:0
        property var orderCourse:({})
        property var goalCourse:({})
        readonly property var displayedGoals: goalCourse.id
            ? root.bridge.rehabilitationGoals.filter(goal => goal.course_id === goalCourse.id)
            : root.bridge.rehabilitationGoals
        readonly property bool canSeeCoursePlan: ["admin","psychologist"].includes(root.bridge.role) &&
            root.bridge.moduleEnabled("rehabilitation") && root.bridge.moduleEnabled("clinical")
        readonly property var patient: root.bridge.patientRecord
        readonly property var lastConsultation: (patient.consultations || [])[0] || ({})
        readonly property var nextVisit: root.bridge.patientNextVisit
        readonly property var activeCourse: (patient.courses || []).find(course => course.status === "active") || ({})
        readonly property string initials: String(patient.name || "").trim().split(/\s+/).slice(0, 2)
            .map(part => part.slice(0, 1).toUpperCase()).join("")
        readonly property var tabs: {
            const items = [{key:"overview",label:"Огляд"}, {key:"timeline",label:"Історія"}, {key:"courses",label:"Курси"}]
            if (root.bridge.moduleEnabled("appointments")) items.push({key:"visits",label:"Прийоми"})
            if (root.bridge.moduleEnabled("documents")) items.push({key:"documents",label:"Документи"})
            if (root.bridge.moduleEnabled("rehabilitation")) items.push({key:"referrals",label:"Направлення"})
            if (["admin","psychologist"].includes(root.bridge.role) && root.bridge.moduleEnabled("rehabilitation"))
                items.push({key:"rehab",label:"Реабілітація"})
            if (["admin","psychologist"].includes(root.bridge.role) && root.bridge.moduleEnabled("clinical"))
                items.push({key:"clinical",label:"Консультації"}, {key:"orders",label:"Призначення"})
            return items
        }

        function selectTab(key, course) {
            if (!tabs.some(tab => tab.key === key)) return
            if (key === "orders") orderCourse = course || ({})
            if (key === "rehab") goalCourse = course || ({})
            activeTab = key
            if (recordScroll.contentItem) recordScroll.contentItem.contentY = 0
            if (key === "orders") root.bridge.filterPatientOrders(Number(orderCourse.id || 0))
            if (key === "courses" && expandedCourse && canSeeCoursePlan) root.bridge.loadPatientCoursePlan(expandedCourse)
            if (key === "visits") root.bridge.loadPatientVisits("upcoming", 1)
            if (key === "rehab") root.bridge.loadPatientRehabilitation()
            if (key === "timeline") root.bridge.loadPatientTimeline("all", 1)
        }

        function chartDate(value) {
            const stamp = String(value || "")
            const day = stamp.slice(0, 10)
            if (day.length !== 10) return stamp
            return root.bridge.localizedDay(day) + " " + day.slice(0, 4) + (stamp.length >= 16 ? " · " + stamp.slice(11, 16) : "")
        }

        function bookVisit() {
            const selected = Object.assign({}, patient)
            close()
            root.bookPatient(selected)
        }

        onTabsChanged: {
            if (!tabs.some(tab => tab.key === activeTab)) activeTab = "overview"
        }
        title: patient.name || "Картка пацієнта"
        modal: true
        anchors.centerIn: Overlay.overlay
        width: Math.min(1080, Overlay.overlay.width-28)
        height: Math.min(820, Overlay.overlay.height-28)
        padding: 0
        background: Rectangle { radius: 15; color:"#EDF2F9"; border.color:"#D5DFED" }
        onOpened: {expandedCourse=0;orderCourse=({});goalCourse=({});selectTab("overview")}
        onClosed: root.bridge.closePatient()

        header: ColumnLayout {
            spacing: 0
            Frame {
                Layout.fillWidth: true
                padding: 17
                background: Rectangle { color:"#162C4A"; radius: 14 }
                contentItem: RowLayout {
                    spacing: 13
                    Rectangle {
                        visible: !!patientDialog.initials
                        Layout.preferredWidth: 46; Layout.preferredHeight: 46; radius: 12; color: "#294568"
                        Label {
                            anchors.centerIn: parent; text: patientDialog.initials; textFormat: Text.PlainText
                            color: "#DCEBFF"; font.pixelSize: 18; font.bold: true
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4
                        Label {
                            Layout.fillWidth: true; textFormat: Text.PlainText; font.pixelSize: 25; font.bold: true
                            color: "white"; text: patientDialog.patient.name || "Картка пацієнта"; elide: Text.ElideRight
                        }
                        Label {
                            visible: !!patientDialog.patient.id
                            Layout.fillWidth: true; textFormat: Text.PlainText; color: "#C7D8F0"; elide: Text.ElideRight
                            text: [patientDialog.patient.patient_no ? "Картка № " + patientDialog.patient.patient_no : "",
                                   patientDialog.patient.psychologist].filter(Boolean).join(" · ")
                        }
                    }
                    CareStatus {
                        visible: !!patientDialog.patient.status
                        text: root.label(patientDialog.patient.status)
                        tone: patientDialog.patient.status === "active" ? "success" : "neutral"
                    }
                }
            }
            Frame {
                Layout.fillWidth: true
                visible: !!patientDialog.patient.id
                padding: 8; leftPadding: 14; rightPadding: 14
                background: Rectangle {
                    color: "white"
                    Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 1; color: "#DAE3F1" }
                }
                contentItem: Flow {
                    spacing: 5
                    Repeater {
                        model: patientDialog.tabs
                        delegate: CareButton {
                            required property var modelData
                            objectName: "patient-tab-" + modelData.key
                            text: modelData.label
                            implicitHeight: 33
                            primary: patientDialog.activeTab === modelData.key
                            onRail: true
                            onClicked: patientDialog.selectTab(modelData.key)
                        }
                    }
                }
            }
        }
        contentItem: ScrollView {
            id: recordScroll
            clip: true; contentWidth:availableWidth
            leftPadding:22;rightPadding:22;topPadding:16;bottomPadding:18
            ScrollBar.horizontal.policy: ScrollBar.AlwaysOff
            ColumnLayout {
                width:recordScroll.availableWidth;spacing:15
                Label {
                    textFormat:Text.PlainText; visible:!patientDialog.patient.id
                    text:root.bridge.error || "Завантаження картки…"
                    Layout.fillWidth:true;wrapMode:Text.WordWrap;color:root.muted
                }
                Label {
                    visible:patientDialog.activeTab==="orders" && !!root.bridge.error
                    textFormat:Text.PlainText; text:root.bridge.error; color:"#8C3632"
                    Layout.fillWidth:true; wrapMode:Text.WordWrap
                }
                ColumnLayout {
                    visible: patientDialog.activeTab === "overview" && !!patientDialog.patient.id
                    Layout.fillWidth: true
                    spacing: 12
                    GridLayout {
                        Layout.fillWidth: true
                        columns: width >= 640 ? 2 : 1
                        columnSpacing: 12
                        rowSpacing: 12
                        Frame {
                            visible: root.bridge.moduleEnabled("appointments")
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            Layout.alignment: Qt.AlignTop
                            padding: 16
                            background: Rectangle { radius: 13; color: "#EAF1F9"; border.color: "#CDDAE9" }
                            ColumnLayout {
                                width: parent.width
                                spacing: 8
                                Label { text: "Наступний прийом"; color: root.ink; font.bold: true; font.pixelSize: 17 }
                                Label {
                                    objectName: "patient-next-visit"
                                    Layout.fillWidth: true
                                    wrapMode: Text.Wrap
                                    textFormat: Text.PlainText
                                    font.bold: true
                                    color: root.ink
                                    text: {
                                        if (patientDialog.nextVisit.id) return patientDialog.chartDate(patientDialog.nextVisit.start)
                                        if (root.bridge.patientNextVisitKnown) return "Прийом не заплановано"
                                        return root.bridge.patientVisitsLoading ? "Перевіряємо записи…" : "Дані про прийоми недоступні"
                                    }
                                }
                                Label {
                                    visible: !!patientDialog.nextVisit.id
                                    text: [patientDialog.nextVisit.psychologist, patientDialog.nextVisit.room,
                                           patientDialog.nextVisit.arrived_at ? "Пацієнт прибув" : root.label(patientDialog.nextVisit.status)].filter(Boolean).join(" · ")
                                    Layout.fillWidth: true; textFormat: Text.PlainText; wrapMode: Text.Wrap; color: root.muted
                                }
                                Action {
                                    readonly property bool schedule: root.canRegister && patientDialog.patient.status === "active" &&
                                                                     root.bridge.patientNextVisitKnown && !patientDialog.nextVisit.id
                                    text: schedule ? "Записати на прийом" : "Переглянути прийоми"
                                    primary: schedule
                                    onClicked: schedule ? patientDialog.bookVisit() : patientDialog.selectTab("visits")
                                }
                            }
                        }
                        Frame {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            Layout.alignment: Qt.AlignTop
                            padding: 16
                            background: Rectangle { radius: 13; color: "white"; border.color: "#D5DEE9" }
                            ColumnLayout {
                                width: parent.width
                                spacing: 8
                                Label { text: "Супровід і згоди"; color: root.ink; font.bold: true; font.pixelSize: 17 }
                                Label {
                                    Layout.fillWidth: true
                                    wrapMode: Text.Wrap
                                    textFormat: Text.PlainText
                                    color: root.ink
                                    font.weight: Font.DemiBold
                                    text: patientDialog.activeCourse.id ?
                                        "Курс № " + patientDialog.activeCourse.course_no + " · з " + patientDialog.chartDate(patientDialog.activeCourse.started_at) :
                                        "Активного курсу немає"
                                }
                                Action {
                                    objectName:"patient-open-active-course-plan"
                                    visible:!!patientDialog.activeCourse.id && patientDialog.canSeeCoursePlan
                                    text:"Робочий план курсу"; primary:true; iconName:"layers"
                                    onClicked:{
                                        patientDialog.expandedCourse=Number(patientDialog.activeCourse.id)
                                        patientDialog.selectTab("courses")
                                    }
                                }
                                Label {
                                    readonly property var consent: patientDialog.patient.consent_status
                                    visible: !!consent
                                    Layout.fillWidth: true
                                    wrapMode: Text.Wrap
                                    textFormat: Text.PlainText
                                    color: consent && consent.enforced !== false && !consent.complete ? "#795126" : root.muted
                                    text: {
                                        if (!consent) return ""
                                        if (consent.enforced === false) return "Підписи за політикою центру необов’язкові"
                                        if (consent.complete) return "Підписані згоди оформлено"
                                        const missing = (consent.missing || []).map(root.label)
                                        return missing.length ? "Потрібні підписи · " + missing.join(", ") : "Потрібно оформити підписані згоди"
                                    }
                                }
                                Action {
                                    text: "Відкрити документи"
                                    visible: root.bridge.moduleEnabled("documents")
                                    onClicked: patientDialog.selectTab("documents")
                                }
                            }
                        }
                    }
                    Frame {
                        Layout.fillWidth: true
                        padding: 16
                        background: Rectangle { radius: 13; color: "white"; border.color: "#D5DEE9" }
                        ColumnLayout {
                            width: parent.width
                            spacing: 9
                            Label { text: "Реєстраційні дані"; color: root.ink; font.bold: true; font.pixelSize: 17 }
                            GridLayout {
                                Layout.fillWidth: true
                                columns: width >= 580 ? 2 : 1
                                columnSpacing: 14
                                rowSpacing: 10
                                Repeater {
                                    model: [
                                        {label:"Телефон", value:patientDialog.patient.phone},
                                        {label:"Дата народження", value:patientDialog.chartDate(patientDialog.patient.dob)},
                                        {label:"Відповідальний психолог", value:patientDialog.patient.psychologist},
                                        {label:"Категорія", value:patientDialog.patient.category},
                                        {label:"Адреса", value:patientDialog.patient.address},
                                        {label:"Стать", value:patientDialog.patient.sex},
                                        {label:"Сім’я", value:[patientDialog.patient.family, patientDialog.patient.family_role].filter(Boolean).join(" · ")},
                                        {label:"Джерело звернення", value:patientDialog.patient.referral_source}
                                    ]
                                    delegate: ColumnLayout {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        Layout.preferredWidth: 1
                                        spacing: 2
                                        Label { text: modelData.label; color: root.muted; font.pixelSize: 12 }
                                        Label {
                                            text: modelData.value || "—"
                                            Layout.fillWidth: true
                                            color: root.ink
                                            textFormat: Text.PlainText
                                            wrapMode: Text.Wrap
                                        }
                                    }
                                }
                            }
                            Flow {
                                Layout.fillWidth: true
                                spacing: 7
                                Action {
                                    text: "Редагувати дані"
                                    visible: root.canRegister
                                    onClicked: root.edit("patient", "edit", patientDialog.patient, "Реєстраційні дані")
                                }
                                Action { text: "Картка PDF"; onClicked: { cardPicker.clinical = false; cardPicker.open() } }
                            }
                        }
                    }
                    Flow {
                        Layout.fillWidth: true
                        spacing: 7
                        visible: !!patientDialog.lastConsultation.id || root.bridge.role === "admin"
                        Action {
                            text: "Консультації"
                            visible: !!patientDialog.lastConsultation.id && root.bridge.moduleEnabled("clinical")
                            onClicked: patientDialog.selectTab("clinical")
                        }
                        Action {
                            text: "Нотатка адміністратора"
                            visible: root.bridge.role === "admin"
                            onClicked: root.edit("note", "note", patientDialog.patient, "Нотатка адміністратора")
                        }
                    }
                    Repeater {
                        model: root.bridge.role === "admin" && patientDialog.activeTab === "overview" ? patientDialog.patient.admin_notes || [] : []
                        delegate: Frame {
                            required property var modelData
                            Layout.fillWidth: true
                            padding: 14
                            background: Rectangle { radius: 12; color: "white"; border.color: "#D5DEE9" }
                            Label {
                                width: parent.width
                                text: [modelData.author, patientDialog.chartDate(modelData.created), modelData.note].filter(Boolean).join("\n")
                                textFormat: Text.PlainText
                                wrapMode: Text.Wrap
                                color: root.ink
                            }
                        }
                    }
                }
                PatientTimeline {
                    visible: patientDialog.activeTab === "timeline"
                    Layout.fillWidth: true
                    bridge: root.bridge
                    statusLabel: root.label
                    onOpenSection: function(section) { patientDialog.selectTab(section) }
                }
                ColumnLayout {
                    visible:patientDialog.activeTab==="courses"
                    Layout.fillWidth:true;spacing:10
                    Label {text:"Курси супроводу";color:root.ink;font.bold:true;font.pixelSize:18}
                    Action {
                        text:"Новий курс"; visible:root.canRegister && root.bridge.moduleEnabled("rehabilitation") && !patientDialog.activeCourse.id
                        onClicked:root.edit("courseOpen","course-open",patientDialog.patient,"Новий курс супроводу")
                    }
                    Repeater {
                        model:patientDialog.activeTab==="courses"?(patientDialog.patient.courses||[]):[]
                        delegate: Frame {
                            required property var modelData
                            Layout.fillWidth:true
                            padding:16
                            background:Rectangle {
                                radius:12; color:"white"; border.color:modelData.status==="active"?"#B9CDEF":"#D7E1EF"
                            }
                            contentItem: ColumnLayout {
                                spacing:10
                                RowLayout {
                                    Layout.fillWidth:true
                                    Label {text:"Курс № "+modelData.course_no;font.pixelSize:19;font.bold:true;color:root.ink;Layout.fillWidth:true}
                                    CareStatus {text:root.label(modelData.status);tone:modelData.status==="active"?"success":"neutral"}
                                }
                                Label {textFormat:Text.PlainText;Layout.fillWidth:true;wrapMode:Text.WordWrap;color:root.muted
                                    text:[patientDialog.chartDate(modelData.started_at), modelData.ended_at ? "до " + patientDialog.chartDate(modelData.ended_at) : "",
                                          modelData.psychologist].filter(Boolean).join(" · ")}
                                Label {textFormat:Text.PlainText; Layout.fillWidth:true; wrapMode:Text.Wrap; color:root.ink
                                    visible:!!modelData.reason; text:modelData.reason || ""}
                                Label {textFormat:Text.PlainText; Layout.fillWidth:true; wrapMode:Text.Wrap; color:root.muted
                                    visible:!!modelData.outcome; text:modelData.outcome ? "Підсумок · "+modelData.outcome : ""}
                                Flow {
                                    Layout.fillWidth:true;spacing:8
                                    visible:patientDialog.canSeeCoursePlan
                                    Action {
                                        objectName:"patient-course-plan-"+modelData.id
                                        text:patientDialog.expandedCourse===modelData.id ? "Згорнути план" : "Відкрити план курсу"
                                        onClicked:{
                                            patientDialog.expandedCourse=patientDialog.expandedCourse===modelData.id ? 0 : Number(modelData.id)
                                            if (patientDialog.expandedCourse) root.bridge.loadPatientCoursePlan(patientDialog.expandedCourse)
                                        }
                                    }
                                    Action {text:"Призначення курсу";onClicked:patientDialog.selectTab("orders",modelData)}
                                }
                                ColumnLayout {
                                    id:coursePlan
                                    property var plan:root.bridge.patientCoursePlan
                                    property var goals:plan.goals||({})
                                    property var orders:plan.orders||({})
                                    property var nextVisit:plan.next_visit||({})
                                    Layout.fillWidth:true
                                    visible:patientDialog.canSeeCoursePlan && patientDialog.expandedCourse===modelData.id
                                    Label { Layout.fillWidth:true;wrapMode:Text.WordWrap;color:root.muted;textFormat:Text.PlainText
                                        visible:coursePlan.plan.loading || !!coursePlan.plan.error
                                        text:coursePlan.plan.error || "Завантажуємо план курсу…" }
                                    ColumnLayout {
                                        Layout.fillWidth:true;spacing:7
                                        visible:!!coursePlan.plan.orders
                                        GridLayout {
                                            Layout.fillWidth:true; columns:width>=620?3:width>=390?2:1
                                            columnSpacing:8; rowSpacing:8
                                            CareMetric {
                                                caption:"Досягнуто цілей";iconName:"chart"
                                                value:(coursePlan.goals.achieved||0)+" із "+(coursePlan.goals.total||0)
                                                detail:(coursePlan.goals.in_progress||0)+" у роботі · "+(coursePlan.goals.paused||0)+" на паузі"
                                            }
                                            CareMetric {
                                                caption:"Виконано призначень";iconName:"file"
                                                value:String(coursePlan.orders.completed||0)
                                                detail:(coursePlan.orders.planned||0)+" заплановано · "+(coursePlan.orders.in_progress||0)
                                                       +" у роботі"+(coursePlan.orders.cancelled?" · "+coursePlan.orders.cancelled+" скасовано":"")
                                            }
                                            CareMetric {
                                                caption:"Проведено консультацій";iconName:"people"
                                                value:String((coursePlan.plan.consultations||{}).total||0)
                                                detail:(coursePlan.plan.consultations||{}).last_at ?
                                                    "Остання · "+patientDialog.chartDate(coursePlan.plan.consultations.last_at) : ""
                                            }
                                        }
                                        Frame {
                                            Layout.fillWidth:true
                                            visible:Number(coursePlan.orders.overdue||0)+Number(coursePlan.goals.overdue||0)>0
                                            padding:10
                                            background:Rectangle {color:"#FFF0DF";border.color:"#EED3AC";radius:8}
                                            contentItem:Label {
                                                wrapMode:Text.WordWrap;color:"#784614";font.weight:Font.DemiBold
                                                text:"Прострочено · цілей "+(coursePlan.goals.overdue||0)+" · призначень "+(coursePlan.orders.overdue||0)
                                            }
                                        }
                                        Label {visible:modelData.status==="active";Layout.fillWidth:true;wrapMode:Text.WordWrap;textFormat:Text.PlainText;color:root.ink
                                            text:coursePlan.nextVisit.start ? "Наступний прийом · "+patientDialog.chartDate(coursePlan.nextVisit.start)+" · "+coursePlan.nextVisit.psychologist : "Наступний прийом ще не заплановано"}
                                        Label {visible:!!coursePlan.orders.next_due;Layout.fillWidth:true;wrapMode:Text.WordWrap;color:root.muted
                                            text:"Найближчий строк виконання · "+patientDialog.chartDate(coursePlan.orders.next_due)}
                                        Flow {
                                            Layout.fillWidth:true;spacing:8
                                            Action {text:"Переглянути цілі";onClicked:patientDialog.selectTab("rehab",modelData)}
                                            Action {text:"Додати ціль";visible:modelData.status==="active" && root.bridge.role==="psychologist";onClicked:rehabEditor.edit({})}
                                            Action {text:"Додати призначення";visible:modelData.status==="active";enabled:!root.bridge.working
                                                onClicked:{patientDialog.selectTab("orders",modelData);orderForm.open()}}
                                            Action {text:"Записати на прийом";visible:modelData.status==="active" && root.canRegister && root.bridge.moduleEnabled("appointments")
                                                onClicked:patientDialog.bookVisit()}
                                        }
                                    }
                                }
                                Action {text:"Завершити курс";visible:root.canRegister && root.bridge.moduleEnabled("rehabilitation") && modelData.status==="active";onClicked:root.edit("courseClose","course-close",modelData,"Завершення курсу")}
                            }
                        }
                    }
                    Label {visible:!(patientDialog.patient.courses||[]).length;text:"Курсів поки немає.";color:root.muted}
                }
                ColumnLayout {
                    visible:patientDialog.activeTab==="visits"
                    Layout.fillWidth:true;spacing:10
                    Label {text:"Історія та майбутні прийоми";color:root.ink;font.bold:true;font.pixelSize:18}
                    Flow {
                        Layout.fillWidth:true; spacing:7
                        visible:root.canRegister && patientDialog.patient.status==="active"
                        Action {text:"Записати повторно"; onClicked:patientDialog.bookVisit()}
                        Action {
                            text:"У лист очікування"
                            onClicked:root.edit("waiting","create",{patient_id:patientDialog.patient.id,
                                psychologist_id:patientDialog.patient.psychologist_id},"Побажання пацієнта")
                        }
                    }
                    RowLayout {
                        Layout.fillWidth:true
                        Action {objectName:"patient-visits-upcoming";text:"Майбутні";primary:root.bridge.patientVisitsPeriod==="upcoming";onClicked:root.bridge.loadPatientVisits("upcoming",1)}
                        Action {objectName:"patient-visits-history";text:"Історія";primary:root.bridge.patientVisitsPeriod==="history";onClicked:root.bridge.loadPatientVisits("history",1)}
                        Item {Layout.fillWidth:true}
                        Label {color:root.muted;text:"Усього: "+root.bridge.patientVisitsTotal}
                        Action {text:"Талон PDF";visible:root.bridge.patientVisitsPeriod==="upcoming"&&root.bridge.patientVisits.length>0
                            enabled:!root.bridge.patientVisitsLoading;onClicked:ticketPicker.open()}
                    }
                    Label {visible:root.bridge.patientVisitsLoading;text:"Завантажуємо прийоми…";color:root.muted}
                    Label {visible:!!root.bridge.patientVisitsError;textFormat:Text.PlainText;Layout.fillWidth:true
                        text:root.bridge.patientVisitsError;color:"#8C3632";wrapMode:Text.WordWrap}
                    Repeater {
                        model:patientDialog.activeTab==="visits"?root.bridge.patientVisits:[]
                        delegate: Rectangle {
                            required property var modelData;Layout.fillWidth:true;radius:14
                            implicitHeight:visitInfo.implicitHeight+28;color:"white";border.color:"#D7DEDF"
                            ColumnLayout {id:visitInfo;anchors.left:parent.left;anchors.right:parent.right;anchors.top:parent.top;anchors.margins:14;spacing:5
                                Label {textFormat:Text.PlainText;Layout.fillWidth:true;font.bold:true;color:root.ink;wrapMode:Text.WordWrap
                                    text:[modelData.start||"Дата не вказана",modelData.psychologist||"Фахівець"].join(" · ")}
                                Label {textFormat:Text.PlainText;Layout.fillWidth:true;color:root.muted;wrapMode:Text.WordWrap
                                    text:[modelData.room,root.label(modelData.visit_status||modelData.status),modelData.completed_at?"Проведено":"",modelData.arrived_at?"Прибув":""].filter(Boolean).join(" · ")}
                                Action {
                                    text:"Талон із кодом кіоску"
                                    visible:root.canRegister && root.bridge.moduleEnabled("appointments") &&
                                        root.bridge.patientVisitsPeriod==="upcoming" && !modelData.arrived_at
                                    enabled:!root.bridge.working
                                    onClicked:{kioskTicketPicker.appointmentId=Number(modelData.id);kioskTicketPicker.open()}
                                }
                            }
                        }
                    }
                    Label {visible:!root.bridge.patientVisitsLoading&&!root.bridge.patientVisitsError&&!root.bridge.patientVisits.length
                        text:"Прийомів за цей період немає.";color:root.muted}
                    RowLayout {
                        Layout.fillWidth:true
                        visible:root.bridge.patientVisitsTotal>10
                        Action {text:"← Назад";enabled:root.bridge.patientVisitsPage>1&&!root.bridge.patientVisitsLoading
                            onClicked:root.bridge.loadPatientVisits(root.bridge.patientVisitsPeriod,root.bridge.patientVisitsPage-1)}
                        Label {Layout.fillWidth:true;text:"Сторінка "+root.bridge.patientVisitsPage+" із "+Math.max(1,Math.ceil(root.bridge.patientVisitsTotal/10));color:root.muted;horizontalAlignment:Text.AlignHCenter}
                        Action {text:"Далі →";enabled:root.bridge.patientVisitsPage*10<root.bridge.patientVisitsTotal&&!root.bridge.patientVisitsLoading
                            onClicked:root.bridge.loadPatientVisits(root.bridge.patientVisitsPeriod,root.bridge.patientVisitsPage+1)}
                    }
                }
                ColumnLayout {
                    visible:patientDialog.activeTab==="documents"
                    Layout.fillWidth:true;spacing:10
                    Label {text:"Документи та підписи";font.bold:true;font.pixelSize:18;color:root.ink}
                    Flow {
                        Layout.fillWidth:true; spacing:7
                        Action {text:"Додати документ"; visible:root.canRegister; onClicked:documents.create()}
                        Action {text:"Заяви"; onClicked:intake.open()}
                        Action {text:"Переглянути документи"; onClicked:documents.showDocuments()}
                        Action {
                            text:"Створити виписку"; visible:root.bridge.role==="admin"
                            onClicked:root.edit("discharge","discharge",patientDialog.patient,"Період виписки")
                        }
                    }
                    Repeater {
                        model:patientDialog.activeTab==="documents"?(patientDialog.patient.documents||[]):[]
                        delegate: Rectangle {
                            required property var modelData;Layout.fillWidth:true;radius:15
                            implicitHeight:docLine.implicitHeight+28;color:"white";border.color:"#D4DDDF"
                            ColumnLayout {id:docLine;anchors.left:parent.left;anchors.right:parent.right;anchors.top:parent.top;anchors.margins:14;spacing:5
                                Label {textFormat:Text.PlainText;Layout.fillWidth:true;wrapMode:Text.WordWrap
                                    text:modelData.title||"Документ";color:root.ink;font.bold:true}
                                Label {textFormat:Text.PlainText;Layout.fillWidth:true;wrapMode:Text.WordWrap
                                    text:[root.label(modelData.status),modelData.signed_by_name,modelData.signed_at||modelData.created].filter(Boolean).join(" · ");color:root.muted}
                            }
                        }
                    }
                    Label {visible:!(patientDialog.patient.documents||[]).length;text:"Документів немає.";color:root.muted}
                }
                ColumnLayout {
                    visible:patientDialog.activeTab==="referrals"
                    Layout.fillWidth:true;spacing:10
                    Label {text:"Направлення";font.bold:true;font.pixelSize:18;color:root.ink}
                    Action {
                        text:"Нове направлення"; visible:root.canRegister
                        onClicked:root.edit("referral","referral",patientDialog.patient,"Нове направлення")
                    }
                    Repeater {
                        model:patientDialog.activeTab==="referrals"?(patientDialog.patient.referrals||[]):[]
                        delegate: Rectangle {
                            required property var modelData;Layout.fillWidth:true;radius:15
                            implicitHeight:refLine.implicitHeight+28;color:"white";border.color:"#D4DDDF"
                            ColumnLayout {id:refLine;anchors.left:parent.left;anchors.right:parent.right;anchors.top:parent.top;anchors.margins:14;spacing:5
                                Label {textFormat:Text.PlainText;Layout.fillWidth:true;wrapMode:Text.WordWrap
                                    text:[modelData.destination_type,modelData.destination_name].filter(Boolean).join(" · ");color:root.ink;font.bold:true}
                                Label {textFormat:Text.PlainText;Layout.fillWidth:true;wrapMode:Text.WordWrap
                                    text:[root.label(modelData.status),modelData.reason].filter(Boolean).join(" · ");color:root.muted}
                                Action {objectName:"referral-edit-"+modelData.id;text:"Оновити статус";visible:root.canRegister
                                    enabled:!root.bridge.working
                                    onClicked:{referralStatusDialog.referral=Object.assign({},modelData);referralStatusDialog.open()}}
                            }
                        }
                    }
                    Label {visible:!(patientDialog.patient.referrals||[]).length;text:"Направлень поки немає.";color:root.muted}
                }
                ColumnLayout {
                    visible:patientDialog.activeTab==="rehab"
                    Layout.fillWidth:true;spacing:10
                    Label {
                        text:patientDialog.goalCourse.id ? "Цілі курсу № " + patientDialog.goalCourse.course_no : "План реабілітації"
                        font.bold:true;font.pixelSize:18;color:root.ink
                    }
                    Flow {
                        Layout.fillWidth:true; spacing:7
                        Action {
                            text:"Додати ціль"; primary:true; enabled:!root.bridge.working
                            visible:root.bridge.role==="psychologist" && !!patientDialog.activeCourse.id &&
                                    (!patientDialog.goalCourse.id || patientDialog.goalCourse.status==="active")
                            onClicked:rehabEditor.edit({})
                        }
                        Action {text:"Усі цілі";visible:!!patientDialog.goalCourse.id;onClicked:patientDialog.selectTab("rehab")}
                        Action {text:"Оновити план"; enabled:!root.bridge.working; onClicked:root.bridge.loadPatientRehabilitation()}
                    }
                    Repeater {
                        model:patientDialog.activeTab==="rehab"?patientDialog.displayedGoals:[]
                        delegate: Rectangle {
                            required property var modelData;Layout.fillWidth:true;radius:15
                            implicitHeight:rehabLine.implicitHeight+30;color:"white";border.color:"#D4DDDF"
                            ColumnLayout {id:rehabLine;anchors.left:parent.left;anchors.right:parent.right;anchors.top:parent.top;anchors.margins:15;spacing:7
                                Label {textFormat:Text.PlainText;Layout.fillWidth:true;font.bold:true;wrapMode:Text.WordWrap;text:modelData.title;color:root.ink}
                                Label {textFormat:Text.PlainText;Layout.fillWidth:true;wrapMode:Text.WordWrap;color:root.muted
                                    text:[modelData.measurement,"Було: "+(modelData.baseline||"—"),"Мета: "+(modelData.target_value||"—"),"Прогрес: "+(modelData.progress_value||"—"),modelData.target_date].filter(Boolean).join(" · ")}
                                Label {
                                    textFormat:Text.PlainText; color:root.ink
                                    text:[root.label(modelData.state), "Курс № " + modelData.course_no].join(" · ")
                                }
                                Action {
                                    text:"Оновити прогрес"; enabled:!root.bridge.working
                                    visible:root.bridge.role==="psychologist" && modelData.course_status==="active"
                                    onClicked:rehabEditor.edit(modelData)
                                }
                                Repeater {
                                    model:modelData.updates || []
                                    delegate:Label {required property var modelData;Layout.fillWidth:true;textFormat:Text.PlainText;wrapMode:Text.WordWrap;color:root.muted
                                        text:[modelData.created,root.label(modelData.state),modelData.progress_value,modelData.author_name,modelData.note].filter(Boolean).join(" · ")}
                                }
                            }
                        }
                    }
                    Label {visible:!patientDialog.displayedGoals.length;text:"Клінічних цілей поки немає.";color:root.muted}
                }
                ColumnLayout {
                    visible:patientDialog.activeTab==="orders"
                    Layout.fillWidth:true; spacing:10
                    Label {
                        Layout.fillWidth:true; font.pixelSize:21; font.bold:true; color:root.ink; wrapMode:Text.WordWrap
                        text:"Призначення"+(patientDialog.orderCourse.id?" · курс № "+patientDialog.orderCourse.course_no:"")
                    }
                    Flow {
                        Layout.fillWidth:true;spacing:8
                        Action {visible:!!patientDialog.orderCourse.id;text:"Усі призначення";onClicked:patientDialog.selectTab("orders")}
                        Action {text:"Додати призначення";primary:true
                            visible:!patientDialog.orderCourse.id || patientDialog.orderCourse.status==="active"
                            enabled:!root.bridge.working;onClicked:orderForm.open()}
                    }
                    Label {visible:!root.bridge.patientOrders.length; text:"Призначень поки немає."; color:root.muted}
                    Repeater {
                        model:patientDialog.activeTab==="orders"?root.bridge.patientOrders:[]
                        delegate:Frame {
                            id:orderCard
                            required property var modelData
                            Layout.fillWidth:true
                            padding: 15
                            background:Rectangle {
                                radius:12; color:"white"; border.color:orderCard.modelData.overdue?"#E9BC88":"#D8E2F0"
                            }
                            contentItem:ColumnLayout {
                                spacing:8
                                RowLayout {
                                    Layout.fillWidth:true
                                    Label {textFormat:Text.PlainText; text:orderCard.modelData.title; Layout.fillWidth:true; wrapMode:Text.Wrap; font.bold:true; font.pixelSize:17; color:root.ink}
                                    CareStatus {
                                        text:root.label(orderCard.modelData.status)
                                        tone:({planned:"info",in_progress:"info",completed:"success",cancelled:"neutral"})[orderCard.modelData.status]||"neutral"
                                    }
                                }
                                Flow {
                                    Layout.fillWidth:true; spacing:8
                                    Label {
                                        textFormat:Text.PlainText; color:root.muted
                                        text:[orderCard.modelData.course_no ? "Курс № "+orderCard.modelData.course_no : "Поза курсом",
                                              orderCard.modelData.author].filter(Boolean).join(" · ")
                                    }
                                    CareStatus {
                                        visible:!!orderCard.modelData.due_date || !!orderCard.modelData.overdue
                                        text:(orderCard.modelData.overdue?"Прострочено":"Строк")+
                                             (orderCard.modelData.due_date?" · "+patientDialog.chartDate(orderCard.modelData.due_date):"")
                                        tone:orderCard.modelData.overdue?"attention":"neutral"
                                    }
                                }
                                Label {textFormat:Text.PlainText; text:orderCard.modelData.instructions; Layout.fillWidth:true; wrapMode:Text.Wrap; color:root.ink}
                                Flow {
                                    Layout.fillWidth:true; spacing:7
                                    Action {text:"Почати виконання";primary:true;visible:orderCard.modelData.status==="planned";enabled:!root.bridge.working
                                        onClicked:orderStatus.edit(orderCard.modelData,"in_progress")}
                                    Action {text:"Виконано";primary:orderCard.modelData.status==="in_progress";visible:["planned","in_progress"].includes(orderCard.modelData.status);enabled:!root.bridge.working
                                        onClicked:orderStatus.edit(orderCard.modelData,"completed")}
                                    Action {text:"Скасувати";visible:["planned","in_progress"].includes(orderCard.modelData.status);enabled:!root.bridge.working
                                        onClicked:orderStatus.edit(orderCard.modelData,"cancelled")}
                                    Action {text:"Додати вкладення"; visible:root.bridge.orderAttachmentsAllowed; enabled:!root.bridge.working
                                        onClicked:{orderUpload.orderId=orderCard.modelData.id; orderUpload.open()}}
                                }
                                Frame {
                                    Layout.fillWidth:true
                                    visible:(orderCard.modelData.history || []).length>0
                                    padding:10
                                    background:Rectangle {color:"#F1F5FC";border.color:"#E1E8F3";radius:8}
                                    contentItem:ColumnLayout {
                                        spacing:7
                                        Label {text:"Історія виконання";font.bold:true;color:root.ink}
                                        Repeater {
                                            model:orderCard.modelData.history || []
                                            delegate:ColumnLayout {
                                                required property var modelData
                                                Layout.fillWidth:true;spacing:3
                                                Label {
                                                    Layout.fillWidth:true;wrapMode:Text.Wrap;textFormat:Text.PlainText;color:root.muted
                                                    text:[patientDialog.chartDate(modelData.created),root.label(modelData.status),modelData.author].filter(Boolean).join(" · ")
                                                }
                                                Label {
                                                    Layout.fillWidth:true;wrapMode:Text.Wrap;textFormat:Text.PlainText;color:root.ink
                                                    visible:!!modelData.note;text:modelData.note || ""
                                                }
                                            }
                                        }
                                    }
                                }
                                Repeater {
                                    model:orderCard.modelData.attachments || []
                                    delegate:Action {
                                        required property var modelData
                                        text:"Зберегти "+modelData.name
                                        onClicked:{
                                            orderDownload.orderId=orderCard.modelData.id
                                            orderDownload.attachmentId=modelData.id
                                            orderDownload.open()
                                        }
                                    }
                                }
                            }
                        }
                    }
                    Action {text:"Показати попередні"; visible:root.bridge.patientOrdersMore; onClicked:root.bridge.loadPatientOrders(true)}
                }
                ColumnLayout {
                    visible:patientDialog.activeTab==="clinical"&&["admin","psychologist"].includes(root.bridge.role)
                    Layout.fillWidth:true;spacing:10
                    Label {text:"Консультації";font.bold:true;font.pixelSize:18;color:root.ink}
                    Action {
                        text:"Історія PDF"; visible:root.bridge.role==="admin"
                        onClicked:{ cardPicker.clinical = true; cardPicker.open() }
                    }
                    Repeater {
                        model:patientDialog.activeTab==="clinical" ? patientDialog.patient.consultations || [] : []
                        delegate: Frame {
                            id: consultation
                            required property var modelData
                            property bool expanded: false
                            Layout.fillWidth:true
                            padding:14
                            background:Rectangle {radius:12;color:"white";border.color:"#D5DEE9"}
                            ColumnLayout {
                                width:parent.width; spacing:8
                                Label {
                                    text:patientDialog.chartDate(consultation.modelData.created)
                                    textFormat:Text.PlainText; font.bold:true; color:root.ink; Layout.fillWidth:true
                                }
                                Label {
                                    text:[consultation.modelData.psychologist,
                                          consultation.modelData.duration_minutes ? consultation.modelData.duration_minutes + " хв" : ""].filter(Boolean).join(" · ")
                                    textFormat:Text.PlainText; color:root.muted; Layout.fillWidth:true; wrapMode:Text.Wrap
                                }
                                Action {
                                    text:consultation.expanded ? "Згорнути деталі" : "Деталі консультації"
                                    onClicked:consultation.expanded = !consultation.expanded
                                }
                                Repeater {
                                    model: consultation.expanded ? [
                                        {name:"Запит", value:consultation.modelData.request_text},
                                        {name:"Стан", value:consultation.modelData.state_text},
                                        {name:"Цілі", value:consultation.modelData.goals},
                                        {name:"Виконана робота", value:consultation.modelData.work_done},
                                        {name:"Запис фахівця", value:consultation.modelData.note},
                                        {name:"Результат", value:consultation.modelData.result_text},
                                        {name:"Рекомендації", value:consultation.modelData.recommendations},
                                        {name:"Домашнє завдання", value:consultation.modelData.homework},
                                        {name:"Подальший план", value:consultation.modelData.next_plan}
                                    ].filter(field => !!field.value) : []
                                    delegate:ColumnLayout {
                                        required property var modelData
                                        Layout.fillWidth:true; spacing:3
                                        Label {text:modelData.name; font.bold:true; color:root.ink}
                                        Label {text:modelData.value; textFormat:Text.PlainText; Layout.fillWidth:true; wrapMode:Text.Wrap; color:root.ink}
                                    }
                                }
                                Repeater {
                                    model:consultation.expanded ? consultation.modelData.addenda || [] : []
                                    delegate:ColumnLayout {
                                        required property var modelData
                                        Layout.fillWidth:true; spacing:3
                                        Label {
                                            text:["Доповнення", patientDialog.chartDate(modelData.created), modelData.author].filter(Boolean).join(" · ")
                                            textFormat:Text.PlainText; font.bold:true; color:root.ink; Layout.fillWidth:true; wrapMode:Text.Wrap
                                        }
                                        Label {
                                            text:[modelData.reason, modelData.content].filter(Boolean).join("\n")
                                            textFormat:Text.PlainText; Layout.fillWidth:true; wrapMode:Text.Wrap; color:root.ink
                                        }
                                    }
                                }
                            }
                        }
                    }
                    Label {visible:!(patientDialog.patient.consultations||[]).length;text:"Консультацій поки немає.";color:root.muted}
                }
            }
        }
        footer: DialogButtonBox {
            Action {objectName:"patient-close";text:"Закрити";enabled:!root.bridge.working;onClicked:patientDialog.close()}
        }
    }
}
