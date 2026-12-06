import QtQuick
import QtQuick.Controls

TextField {
    id: control
    color: enabled ? "#172437" : "#52637D"
    placeholderTextColor: "#526A89"
    selectionColor: "#2454A6"
    selectedTextColor: "#FFFFFF"
    selectByMouse: true
    implicitHeight: 46
    leftPadding: 14; rightPadding: 14
    background: Rectangle {
        radius: 7; color: control.enabled ? "#FFFFFF" : "#F4F6F8"
        border.color: control.activeFocus ? "#2454A6" : "#DEE3EA"
        border.width: control.activeFocus ? 2 : 1
    }
}
