import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "CareTheme.js" as Theme

ColumnLayout {
    id: metric
    required property string caption
    required property string value
    property string detail: ""
    Layout.fillWidth: true
    Layout.minimumWidth: 0
    Layout.preferredWidth: 160
    Layout.alignment: Qt.AlignTop
    spacing: 4

    Label {
        Layout.fillWidth: true; text: metric.value; color: Theme.ink; font.pixelSize: 23; font.weight: Font.DemiBold
        wrapMode: Text.Wrap; textFormat: Text.PlainText
    }
    Label {
        Layout.fillWidth: true; text: metric.caption; color: Theme.muted; font.pixelSize: 12
        wrapMode: Text.WordWrap; textFormat: Text.PlainText
    }
    Label {
        visible: !!metric.detail
        Layout.fillWidth: true; text: metric.detail; color: Theme.muted; font.pixelSize: 12
        wrapMode: Text.WordWrap; textFormat: Text.PlainText
    }
}
