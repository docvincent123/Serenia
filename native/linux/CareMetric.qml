import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ColumnLayout {
    id: metric
    required property string caption
    required property string value
    property string detail: ""
    Layout.fillWidth: true
    Layout.minimumWidth: 0
    Layout.preferredWidth: 160
    Layout.alignment: Qt.AlignTop
    spacing: 3

    Label {
        Layout.fillWidth: true; text: metric.caption; color: "#536174"; font.pixelSize: 12
        wrapMode: Text.WordWrap; textFormat: Text.PlainText
    }
    Label {
        Layout.fillWidth: true; text: metric.value; color: "#172437"; font.pixelSize: 19; font.bold: true
        wrapMode: Text.Wrap; textFormat: Text.PlainText
    }
    Label {
        visible: !!metric.detail
        Layout.fillWidth: true; text: metric.detail; color: "#536174"; font.pixelSize: 12
        wrapMode: Text.WordWrap; textFormat: Text.PlainText
    }
}
