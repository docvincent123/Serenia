import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Frame {
    id: metric
    required property string caption
    required property string value
    property string detail: ""
    property string iconName: ""
    Layout.fillWidth: true
    Layout.minimumWidth: 0
    Layout.preferredWidth: 160
    Layout.minimumHeight: 86
    Layout.alignment: Qt.AlignTop
    padding: 13
    background: Rectangle { color: "#F1F5FC"; border.color: "#DCE5F3"; radius: 10 }
    contentItem: ColumnLayout {
        spacing: 4
        RowLayout {
            spacing: 6
            CareIcon {
                visible: !!metric.iconName
                name: metric.iconName
                Layout.preferredWidth: 14
                Layout.preferredHeight: 14
            }
            Label {
                Layout.fillWidth: true; text: metric.caption; color: "#405776"; font.pixelSize: 11
                wrapMode: Text.WordWrap; textFormat: Text.PlainText
            }
        }
        Label {
            Layout.fillWidth:true; text:metric.value; color:"#142D50"; font.pixelSize:21; font.bold:true
            wrapMode:Text.Wrap; textFormat:Text.PlainText
        }
        Label {
            visible: !!metric.detail
            Layout.fillWidth: true; text: metric.detail; color: "#405776"; font.pixelSize: 11
            wrapMode: Text.WordWrap; textFormat: Text.PlainText
        }
    }
}
