import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts
Dialog {
    id:root
    required property var bridge
    signal openExisting(int patient)
    property var scans:({})
    readonly property string formSnapshot: JSON.stringify(fields())
    onFormSnapshotChanged: if (visible) matchesDebounce.restart()
    Timer {
        id: matchesDebounce
        interval: 350
        onTriggered: root.bridge.findPatientMatches(name.text, root.dateValid ? root.birthDate : "", phone.text)
    }
    property string printedSnapshot:""
    property url printedFile:""
    readonly property var rules:(bridge.consentPolicy.templates || []).filter(r=>r.required)
    readonly property bool requiresConsent:bridge.consentPolicy.required !== false
    readonly property bool phoneValid: {
        const count=phone.text.replace(/[^0-9]/g,"").length
        return count>=7 && count<=15
    }
    readonly property string birthDate: {
        const local = /^(\d{2})\.(\d{2})\.(\d{4})$/.exec(dob.text)
        return local ? local[3] + "-" + local[2] + "-" + local[1] : dob.text
    }
    readonly property bool dateValid: {
        if (!/^\d{4}-\d{2}-\d{2}$/.test(birthDate)) return false
        const parts=birthDate.split("-").map(Number)
        const d=new Date(parts[0],parts[1]-1,parts[2])
        return parts[0]>=1900 && d.getFullYear()===parts[0] &&
               d.getMonth()+1===parts[1] && d.getDate()===parts[2] && d<=new Date()
    }
    readonly property bool complaintsValid: {
        let bytes = 0
        for (const ch of complaints.text.trim()) { const n = ch.codePointAt(0); bytes += n < 128 ? 1 : n < 2048 ? 2 : n < 65536 ? 3 : 4 }
        return bytes <= 1000
    }
    readonly property bool dataReady: !!name.text.trim()&&phoneValid&&dateValid&&complaintsValid&&Number(psychologist.currentValue)>0
    readonly property bool ready:{
        if(!dataReady||!Object.keys(bridge.consentPolicy).length)return false
        if(!requiresConsent)return true
        if(!bridge.registrationReference||printedSnapshot!==JSON.stringify(fields())||!rules.length)return false
        for(let i=0;i<consents.count;i++){const row=consents.itemAt(i);if(!row||!row.signed||!row.signerName||!scans[row.documentType])return false}
        return true
    }
    function fields() {
        return {
            name: name.text.trim(), phone: phone.text.trim(), dob: birthDate,
            category: category.currentText, psychologist_id: Number(psychologist.currentValue),
            sex: sex.currentIndex > 0 ? sex.currentText : "",
            referral_source_details: complaints.text.trim(),
            address: address.text.trim(), referral_source: referralSource.text.trim()
        }
    }
    function submit(bookAfter){const entries=[];for(let i=0;i<consents.count;i++){const row=consents.itemAt(i);if(scans[row.documentType])entries.push({document_type:row.documentType,file:String(scans[row.documentType]),signed_by_name:row.signerName,paper_signed:row.signed})}bridge.registerWithConsents(fields(),entries,bookAfter)}
    title:"Реєстрація пацієнта та згоди"; modal:true; anchors.centerIn:Overlay.overlay
    width:Math.min(780,Overlay.overlay.width-40);height:Math.min(740,Overlay.overlay.height-40)
    closePolicy:bridge.working?Popup.NoAutoClose:Popup.CloseOnEscape
    background:Rectangle{radius:22;color:"#F4F6F9";border.color:"#D5DEE9"}
    header:Rectangle{
        color:"transparent";implicitHeight:82
        ColumnLayout{anchors.fill:parent;anchors.leftMargin:22;anchors.rightMargin:22;spacing:3
            Label{text:bridge.centerConfiguration.center_name || "LEMVORI CARE";font.pixelSize:12;color:"#43536A"}
            Label{text:root.title;font.pixelSize:22;font.bold:true;color:"#172437"}
        }
    }
    onOpened:{scans=({});printedSnapshot="";bridge.loadCenterConfiguration()}
    onClosed:{matchesDebounce.stop();bridge.findPatientMatches("","","");name.clear();phone.clear();dob.clear();sex.currentIndex=0;address.clear();referralSource.clear();complaints.clear();scans=({});printedSnapshot="";printedFile=""}
    component Action: CareButton {}
    component Field:CareTextField { implicitHeight:48;leftPadding:14;rightPadding:14;selectByMouse:true;background:Rectangle{radius:12;color:"white";border.color:parent.activeFocus?"#2454A6":"#D5DEE9"} }
    contentItem:ScrollView {
        id:scroll;contentWidth:availableWidth;clip:true;leftPadding:22;rightPadding:22;topPadding:8;bottomPadding:12
        ColumnLayout {
            width:scroll.availableWidth;spacing:12
            Label { textFormat:Text.PlainText;text:"1. Реєстраційні дані";font.bold:true;font.pixelSize:18 }
            Label { text:"ПІБ пацієнта *";font.bold:true;color:"#172437" }
            Field { id:name;Layout.fillWidth:true;placeholderText:"Прізвище, ім’я та по батькові";Accessible.name:"ПІБ пацієнта" }
            GridLayout {
                Layout.fillWidth:true;columns:scroll.availableWidth>580?2:1
                columnSpacing:14;rowSpacing:10
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1; Layout.minimumWidth: 0; Layout.alignment: Qt.AlignTop
                    Label { text: "Стать"; font.bold: true; color: "#172437" }
                    CareComboBox {
                        id: sex
                        objectName: "registration-sex"
                        Accessible.name: "Стать пацієнта"
                        Layout.fillWidth: true
                        model: ["Не вказано", "Чоловіча", "Жіноча", "Інша"]
                        currentIndex: 0
                    }
                }
                ColumnLayout{Layout.fillWidth:true;Layout.preferredWidth:1;Layout.minimumWidth:0;Layout.alignment:Qt.AlignTop;spacing:5
                    Label{text:"Телефон *";font.bold:true;color:"#172437"}
                    Field { id:phone;Layout.fillWidth:true;placeholderText:"+380…";Accessible.name:"Телефон"
                        inputMethodHints:Qt.ImhDialableCharactersOnly }
                    Label {visible:phone.text.length>0&&!root.phoneValid
                        text:"Перевірте номер: 7–15 цифр";font.pixelSize:11;color:"#8C3632"}
                }
                ColumnLayout{Layout.fillWidth:true;Layout.preferredWidth:1;Layout.minimumWidth:0;Layout.alignment:Qt.AlignTop;spacing:5
                    Label{text:"Дата народження *";font.bold:true;color:"#172437"}
                    Field { id:dob;objectName:"registration-birth-date";Layout.fillWidth:true;placeholderText:"ДД.ММ.РРРР або РРРР-ММ-ДД";maximumLength:10;inputMethodHints:Qt.ImhDate;Accessible.name:"Дата народження" }
                    Label {visible:dob.text.length>0&&!root.dateValid
                        text:"Введіть дійсну дату, не пізніше сьогодні";font.pixelSize:11;color:"#8C3632"}
                }
            }
            GridLayout {
                Layout.fillWidth:true;columns:scroll.availableWidth>580?2:1
                columnSpacing:14;rowSpacing:10
                ColumnLayout{Layout.fillWidth:true;Layout.preferredWidth:1;Layout.minimumWidth:0;Layout.alignment:Qt.AlignTop;spacing:5
                    Label{text:"Категорія *";font.bold:true;color:"#172437"}
                    CareComboBox { id:category;objectName:"registration-category";Layout.fillWidth:true;implicitHeight:46;model:["Військовий/військова","Ветеран/ветеранка","Партнер/партнерка","Дитина","Інше"]
                        background:Rectangle{radius:12;color:"white";border.color:"#D5DEE9"} }
                }
                ColumnLayout{Layout.fillWidth:true;Layout.preferredWidth:1;Layout.minimumWidth:0;Layout.alignment:Qt.AlignTop;spacing:5
                    Label{text:"Відповідальний психолог *";font.bold:true;color:"#172437"}
                    CareComboBox { id:psychologist;Layout.fillWidth:true;implicitHeight:46;model:root.bridge.bookingPsychologists;textRole:"name";valueRole:"id"
                        background:Rectangle{radius:12;color:"white";border.color:"#D5DEE9"} }
                }
            }
            GridLayout {
                Layout.fillWidth: true
                columns: scroll.availableWidth > 580 ? 2 : 1
                columnSpacing: 14
                rowSpacing: 10
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    Label { text: "Джерело звернення"; font.bold: true }
                    Field { id: referralSource; Layout.fillWidth: true; maximumLength: 120 }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.columnSpan: scroll.availableWidth > 580 ? 2 : 1
                    Label { text: "Адреса"; font.bold: true }
                    Field { id: address; Layout.fillWidth: true; maximumLength: 300 }
                }
            }
            ColumnLayout {
                Layout.fillWidth: true; spacing: 5
                Label { text: "Скарги / причина звернення"; font.bold: true; color: "#172437" }
                CareTextArea {
                    id: complaints; objectName: "registration-complaints"
                    Layout.fillWidth: true; implicitHeight: 92; wrapMode: TextEdit.Wrap
                    placeholderText: "Коротко зі слів пацієнта, без встановлення діагнозу"
                    Accessible.name: "Скарги пацієнта"
                    readOnly: root.bridge.working
                }
                Label { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: "#43536A"; font.pixelSize: 11
                    text: "Необов’язково. Зберігається в деталях звернення для уповноважених працівників, не в загальному реєстрі." }
                Label { visible: !root.complaintsValid; text: "Скоротіть текст скарг — перевищено допустимий обсяг."; color: "#8C3632"; wrapMode: Text.WordWrap; Layout.fillWidth: true }
            }
            Label {visible:!root.bridge.bookingPsychologists.length
                text:"Немає психологів, доступних для призначення. Перевірте графік зміни.";Layout.fillWidth:true
                wrapMode:Text.WordWrap;color:"#8C3632" }
            ColumnLayout {
                Layout.fillWidth: true
                visible: root.bridge.patientMatches.length > 0
                Label { text: "Можливі збіги в реєстрі"; font.bold: true; color: "#8A5618" }
                Repeater {
                    model: root.bridge.patientMatches
                    delegate: RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        Label { Layout.fillWidth: true; textFormat: Text.PlainText; text: modelData.name + " · № " + modelData.patient_no; elide: Text.ElideRight }
                        Action { text: "Відкрити картку"; onClicked: { const id = modelData.id; root.close(); root.openExisting(id) } }
                    }
                }
            }
            Label { textFormat:Text.PlainText;text:"2. Друк і власноручний підпис";font.bold:true;font.pixelSize:18;Layout.topMargin:8 }
            Label { textFormat:Text.PlainText;Layout.fillWidth:true;wrapMode:Text.WordWrap;text:"Роздрукуйте картку та затверджені центром бланки. Пацієнт або законний представник підписує їх на папері. Якщо реєстраційні дані зміняться, бланки потрібно надрукувати повторно.";color:"#43536A" }
            Action {
                text: "Переглянути й роздрукувати"
                primary: true
                enabled: root.dataReady && !root.bridge.working
                onClicked: {
                    const data = root.fields()
                    if (root.bridge.printRegistration("", data)) {
                        root.printedSnapshot = JSON.stringify(data)
                        root.printedFile = ""
                    }
                }
            }
            Action { text:"Зберегти бланки PDF для друку";enabled:root.dataReady&&!root.bridge.working;onClicked:printPicker.open() }
            Action { text:"Відкрити PDF для друку";visible:!!root.printedFile&&root.printedSnapshot===JSON.stringify(root.fields());onClicked:root.bridge.openPdf(root.printedFile) }
            Label { textFormat:Text.PlainText;visible:!!root.bridge.registrationReference;text:"Реєстрація: "+root.bridge.registrationReference;wrapMode:Text.WrapAnywhere;Layout.fillWidth:true;color:"#43536A" }
            Label { textFormat:Text.PlainText;text:"3. Скан підписаних згод";font.bold:true;font.pixelSize:18;Layout.topMargin:8 }
            Label { Layout.fillWidth:true;wrapMode:Text.WordWrap;font.pixelSize:12;color:"#43536A"
                text:root.requiresConsent ? "Потрібно оформити " + root.rules.length + " обов’язкових згод за актуальними редакціями." : "Обов’язкові згоди наразі не встановлені адміністратором." }
            Repeater {
                id:consents
                model:root.rules
                delegate:ColumnLayout {
                    required property var modelData
                    readonly property string documentType:modelData.document_type
                    readonly property string signerName:signer.text.trim()
                    readonly property bool signed:verified.checked
                    Layout.fillWidth:true;spacing:7
                    Label { textFormat:Text.PlainText;text:modelData.title+" · версія "+modelData.version;Layout.fillWidth:true;wrapMode:Text.WordWrap;font.bold:true }
                    Label {
                        text: !signed ? "Очікує підпису" : !signerName ? "Вкажіть підписанта" :
                              !root.scans[documentType] ? "Бракує скана" : "Готово до реєстрації"
                        color: signed && signerName && root.scans[documentType] ? "#256540" : "#8A5618"
                    }
                    Action { text:root.scans[documentType]?"Змінити скан":"Вибрати підписаний скан";onClicked:{scanPicker.documentType=documentType;scanPicker.open()} }
                    Image { visible:!!root.scans[documentType];source:root.scans[documentType] || "";Layout.fillWidth:true;Layout.preferredHeight:150;fillMode:Image.PreserveAspectFit;sourceSize.width:900;cache:false }
                    Field { id:signer;Layout.fillWidth:true;placeholderText:"ПІБ того, хто підписав документ" }
                    CheckBox { id:verified;text:"Підпис на паперовому оригіналі перевірено" }
                    Rectangle { Layout.fillWidth:true;Layout.preferredHeight:1;color:"#D5DEE9" }
                }
            }
            Label { textFormat:Text.PlainText;visible:!root.rules.length;text:"Адміністратор має налаштувати та затвердити тексти згод центру.";Layout.fillWidth:true;wrapMode:Text.WordWrap;color:"#8C3632" }
            Label { textFormat:Text.PlainText;text:root.bridge.error || root.bridge.notice;visible:!!text;Layout.fillWidth:true;wrapMode:Text.WordWrap;color:root.bridge.error?"#8C3632":"#256540" }
        }
    }
    footer:DialogButtonBox {
        Action { text:"Скасувати";enabled:!root.bridge.working;onClicked:root.close() }
        Action { text:"Зареєструвати";enabled:root.ready&&!root.bridge.working;onClicked:root.submit(false) }
        Action { text:"Зареєструвати й записати";primary:true;enabled:root.ready&&!root.bridge.working;onClicked:root.submit(true) }
    }
    FileDialog { id:printPicker;title:"Бланки реєстрації та згод";fileMode:FileDialog.SaveFile;defaultSuffix:"pdf";nameFilters:["PDF (*.pdf)"];onAccepted:{if(root.bridge.printRegistration(selectedFile,root.fields())){root.printedSnapshot=JSON.stringify(root.fields());root.printedFile=selectedFile}} }
    FileDialog { id:scanPicker;property string documentType;title:"Підписана згода";nameFilters:["Зображення (*.png *.jpg *.jpeg)"];onAccepted:{const next=Object.assign({},root.scans);next[documentType]=selectedFile;root.scans=next} }
    Connections { target:root.bridge;function onStateChanged(){if(!root.bridge.authenticated)root.close()}function onOperationCompleted(operation){if(operation==="patient")root.close()} }
}
