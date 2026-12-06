import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts
Dialog {
    id:root
    required property var bridge
    property string mode:"license"
    property var selectedModules:[]
    property var policy:({})
    property bool dirty:false
    property bool showFileActivation:false
    readonly property bool publisherMissing:["unmanaged","publisher_key_required"].includes(String(bridge.licenseStatus.status || ""))
    readonly property string licenseStateText:({unmanaged:"Перевірку ще не налаштовано",publisher_key_required:"Очікує налаштування",activation_required:"Очікує активації",active:"Активна",subscription_grace:"Тимчасово офлайн",subscription_limited:"Базовий доступ",expired:"Строк дії завершився",invalid:"Ліцензія не пройшла перевірку"})[bridge.licenseStatus.status] || "Перевіряємо…"
    function resetForm(){selectedModules=bridge.centerModules.filter(m=>m.enabled).map(m=>m.id);policy=JSON.parse(JSON.stringify(bridge.consentPolicy));dirty=false}
    function enableModule(id, selected) {
        if (selected.includes(id)) return true
        const module = bridge.centerModules.find(entry => entry.id === id)
        if (!module || !module.licensed) return false
        if (!(module.depends || []).every(dependency => enableModule(dependency, selected))) return false
        selected.push(id)
        return true
    }

    function toggleModule(id, enabled) {
        let next = selectedModules.slice()
        if (enabled) {
            if (!enableModule(id, next)) return
        } else {
            next = next.filter(entry => entry !== id)
            for (let i = 0; i < bridge.centerModules.length; i++) {
                next = next.filter(entry => {
                    const module = bridge.centerModules.find(candidate => candidate.id === entry)
                    return (module.depends || []).every(dependency => next.includes(dependency))
                })
            }
        }
        selectedModules = next
        dirty = true
    }

    function applyPreset(ids) {
        let next = []
        for (const module of bridge.centerModules) {
            if (module.core || ids.includes(module.id)) {
                const proposed = next.slice()
                if (enableModule(module.id, proposed)) next = proposed
            }
        }
        selectedModules = next
        dirty = true
    }

    function show(next){showFileActivation=false;bridge.clearLicenseFeedback();mode=next;resetForm();bridge.loadCenterConfiguration();if(next==="license")bridge.loadSubscription();open()}
    title:mode==="license"?"Підписка центру":mode==="modules"?"Модулі центру":"Обов’язкові згоди"
    modal:true;anchors.centerIn:Overlay.overlay;width:Math.min(780,Overlay.overlay.width-40);height:Math.min(Overlay.overlay.height-40,root.mode==="license"?Math.max(390,settingsContent.implicitHeight+155):730)
    onClosed: bridge.clearLicenseFeedback()
    closePolicy:bridge.working?Popup.NoAutoClose:Popup.CloseOnEscape
    background:Rectangle{radius:22;color:"#F4F6F9";border.color:"#D5DEE9"}
    header:Rectangle{
        color:"transparent";implicitHeight:78
        ColumnLayout{anchors.fill:parent;anchors.leftMargin:24;anchors.rightMargin:24;spacing:4
            Label{text:"LEMVORI CARE · АДМІНІСТРУВАННЯ";font.pixelSize:11;font.bold:true;color:"#43536A"}
            Label{text:root.title;font.pixelSize:22;font.bold:true;color:"#172437"}
        }
    }
    component Action:Button { id:b;implicitHeight:42;leftPadding:16;rightPadding:16;contentItem:Text{textFormat:Text.PlainText;text:b.text;color:b.enabled?"#172437":"#6D85A4";font.bold:true;verticalAlignment:Text.AlignVCenter;horizontalAlignment:Text.AlignHCenter} background:Rectangle{radius:21;color:b.hovered?"#D5DEE9":"white";border.color:"#D5DEE9"} }
    contentItem:ScrollView {
        id:scroll;contentWidth:availableWidth;clip:true;leftPadding:24;rightPadding:24;topPadding:8;bottomPadding:12
        ColumnLayout {
            id:settingsContent
            width:scroll.availableWidth;spacing:12
            ColumnLayout {
                visible:root.mode==="license";Layout.fillWidth:true
                OnlineSubscriptionPanel { bridge:root.bridge;Layout.fillWidth:true }
                Label { objectName:"license-feedback";textFormat:Text.PlainText;text:root.bridge.licenseError || root.bridge.licenseNotice;visible:!!text;Layout.fillWidth:true;wrapMode:Text.WordWrap;color:root.bridge.licenseError?"#8D342C":"#155B49" }
                CareButton {
                    objectName:"license-file-toggle"
                    visible:!root.bridge.subscription.configured && root.bridge.licenseStatus.mode!=="online"
                    text:root.showFileActivation?"Згорнути файлову активацію":"У мене є файл ліцензії"
                    onClicked:root.showFileActivation=!root.showFileActivation
                }
                ColumnLayout {
                Layout.fillWidth:true
                visible:root.showFileActivation && !root.bridge.subscription.configured && root.bridge.licenseStatus.mode!=="online"
                Label { textFormat:Text.PlainText;Layout.fillWidth:true;wrapMode:Text.WrapAnywhere;text:"ID сервера: "+(root.bridge.licenseStatus.server_id || "—");font.bold:true }
                Action { text:"Скопіювати ID сервера"; enabled:!!root.bridge.licenseStatus.server_id; onClicked:root.bridge.copyLicenseServerId() }
                Label { textFormat:Text.PlainText;text:"Центр: "+(root.bridge.licenseStatus.center || root.bridge.centerConfiguration.center_name || "—");Layout.fillWidth:true;wrapMode:Text.WordWrap }
                Label { textFormat:Text.PlainText;text:"Стан: "+root.licenseStateText }
                Label { textFormat:Text.PlainText;text:"Ліцензія: "+(root.bridge.licenseStatus.perpetual?"Безстрокова":root.bridge.licenseStatus.expires_at?new Date((root.bridge.licenseStatus.expires_at-1)*1000).toLocaleDateString():"Ще не активована") }
                Label { textFormat:Text.PlainText;text:"Працівники: "+(root.bridge.licenseStatus.max_users || "—")+" · Телефони: "+(root.bridge.licenseStatus.max_devices || "—") }
                Label { textFormat:Text.PlainText;Layout.fillWidth:true;wrapMode:Text.WordWrap;text:"Файл ліцензії має бути підписаний Lemvori Control для цього сервера. Ключ видавця перевіряється сервером. Завершення ліцензії не видаляє картки й не закриває читання або експорт.";color:"#43536A" }
                PublisherKeySetup { bridge:root.bridge;Layout.fillWidth:true;visible:root.publisherMissing }
                Label { text:"Файлова активація";font.bold:true;font.pixelSize:16;color:"#172437";Layout.topMargin:8 }
                Label { text:"Файл .lemvori-license можна вибрати одразу. Для активації потрібен відкритий ключ видавця. Сервер перевіряє підпис, ID сервера, строк дії та дозволені модулі.";Layout.fillWidth:true;wrapMode:Text.WordWrap;color:"#43536A" }
                Action { text:"Файл запиту для видавця";onClicked:requestPicker.open() }
                Action { text:"Відкрити файл ліцензії";objectName:"license-import";enabled:!root.bridge.working;onClicked:licensePicker.open() }
                }
            }
            ColumnLayout {
                visible:root.mode==="modules";Layout.fillWidth:true
                Label { textFormat:Text.PlainText;Layout.fillWidth:true;wrapMode:Text.WordWrap;text:"Модулі можна ввімкнути в межах ліцензії. Залежності мають бути ввімкнені. Вимкнення зберігає дані; сервер перевіряє право виконання кожної операції.";color:"#43536A" }
                Flow {
                    Layout.fillWidth:true
                    spacing:8
                    Action { text:"Реєстратура"; onClicked:root.applyPreset(["appointments","roster"]) }
                    Action { text:"Консультації"; onClicked:root.applyPreset(["appointments","roster","clinical","reports","messages"]) }
                    Action { text:"Реабілітація"; onClicked:root.applyPreset(["appointments","roster","clinical","reports","messages","rehabilitation"]) }
                }
                Label { text:"Вибрано модулів: " + root.selectedModules.length; color:"#43536A" }
                Repeater {
                    model:root.bridge.centerModules
                    delegate:CheckBox {
                        required property var modelData
                        text:modelData.name+" · "+modelData.version+(modelData.core?" · базовий":!modelData.licensed?" · поза ліцензією":"")
                        checked:root.selectedModules.includes(modelData.id);enabled:!modelData.core&&modelData.licensed&&!root.bridge.working
                        onClicked:root.toggleModule(modelData.id,checked)
                    }
                }
            }
            ColumnLayout {
                visible:root.mode==="consent-policy";Layout.fillWidth:true;spacing:10
                CheckBox { text:"Без підписаних сканів не завершувати реєстрацію";enabled:root.bridge.licenseStatus.version!==2;checked:root.policy.required!==false;onClicked:{root.policy=Object.assign({},root.policy,{required:checked});root.dirty=true} }
                Label { textFormat:Text.PlainText;text:"Внесіть затверджені центром тексти. Зміна тексту створює нову версію; старі підписані документи зберігаються в історії.";Layout.fillWidth:true;wrapMode:Text.WordWrap;color:"#43536A" }
                Repeater {
                    id:templates;model:root.policy.templates || []
                    delegate:ColumnLayout {
                        required property var modelData
                        readonly property var edited:({document_type:modelData.document_type,title:heading.text,content:body.text,required:consentRequired.checked})
                        Layout.fillWidth:true
                        CheckBox { id:consentRequired;text:"Обов’язкова · версія "+modelData.version;checked:modelData.required;onClicked:root.dirty=true }
                        CareTextField { id:heading;Layout.fillWidth:true;text:modelData.title;onTextEdited:root.dirty=true
    implicitHeight:46;leftPadding:14;selectByMouse:true
    background:Rectangle{radius:12;color:"white";border.color:heading.activeFocus?"#2454A6":"#D5DEE9"}
}
                        CareTextArea { id:body;Layout.fillWidth:true;implicitHeight:190;text:modelData.content;wrapMode:TextEdit.Wrap;selectByMouse:true;placeholderText:"Затверджений текст згоди";onTextChanged:{if(activeFocus)root.dirty=true}
    leftPadding:14;topPadding:12
    background:Rectangle{radius:12;color:"white";border.color:body.activeFocus?"#2454A6":"#D5DEE9"}
}
                    }
                }
            }
            Label { textFormat:Text.PlainText;text:root.bridge.error || root.bridge.notice;visible:root.mode!=="license"&&!!text;Layout.fillWidth:true;wrapMode:Text.WordWrap;color:root.bridge.error?"#8C3632":"#256540" }
        }
    }
    footer:DialogButtonBox {
        alignment:Qt.AlignRight
        Action { objectName:"settings-close";text:"Закрити";enabled:!root.bridge.working;onClicked:root.close() }
        Action { text:"Зберегти";visible:root.mode!=="license";enabled:!root.bridge.working&&(root.mode==="modules"?root.bridge.centerModules.length>0:Number(root.policy.revision)>0);onClicked:{
            if(root.mode==="modules")root.bridge.saveCenterModules(root.selectedModules)
            else{const values=[];for(let i=0;i<templates.count;i++)values.push(templates.itemAt(i).edited);root.bridge.saveConsentPolicy({required:root.policy.required!==false,revision:Number(root.policy.revision),templates:values})}
        } }
    }
    FileDialog { id:requestPicker;title:"Зберегти запит центру";fileMode:FileDialog.SaveFile;defaultSuffix:"json";nameFilters:["JSON (*.json)"];onAccepted:root.bridge.exportCenterRequest(selectedFile) }
    FileDialog { id:licensePicker;objectName:"license-file-picker";title:"Ліцензія цього центру";nameFilters:["Ліцензія (*.lemvori-license *.json)"];onAccepted:root.bridge.importLicense(selectedFile) }
    Connections { target:root.bridge;function onConfigurationChanged(){if(root.opened&&!root.dirty)root.resetForm()}function onStateChanged(){if(!root.bridge.authenticated)root.close()}function onOperationCompleted(name){if(["modules","consent-policy"].includes(name))root.close()} }
}
