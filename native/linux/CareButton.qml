import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Button {
    id: control
    property bool primary: false
    property bool onRail: false
    property string iconName: ""
    implicitHeight: 36
    leftPadding: 13
    rightPadding: 13
    font.pixelSize: 13
    font.weight: Font.DemiBold
    hoverEnabled: true
    contentItem: RowLayout {
        spacing: 9
        CareIcon {
            visible: !!control.iconName
            name: control.iconName
            tone: control.primary && !control.onRail ? "white" : "ink"
            Layout.preferredWidth: 18
            Layout.preferredHeight: 18
        }
        Text {
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: control.text
            font: control.font
            color: !control.enabled ? "#526175" : control.primary && !control.onRail ? "white" : "#172437"
            horizontalAlignment: control.onRail ? Text.AlignLeft : Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
        }
    }
    background: Rectangle {
        radius: 6
        color: !control.enabled ? "#EEF1F5" :
            control.onRail && control.primary ? "#E9EDF4" :
            control.primary ? (control.down ? "#193C7F" : control.hovered ? "#204992" : "#2454A6") :
            control.down ? "#E5EAF0" : control.hovered ? "#F4F6F8" : control.onRail ? "transparent" : "white"
        border.width: control.visualFocus ? 2 : 1
        border.color: control.visualFocus ? "#2454A6" : control.primary || control.onRail ? "transparent" : "#D5DEE9"
    }
}
