import QtQuick
import QtQuick.Controls
import "CareTheme.js" as Theme

TextField {
    id: control
    color: enabled ? Theme.ink : Theme.muted
    placeholderTextColor: Theme.placeholder
    selectionColor: Theme.accent
    selectedTextColor: "#FFFFFF"
    selectByMouse: true
    implicitHeight: 46
    leftPadding: 14; rightPadding: 14
    background: Rectangle {
        radius: 7; color: control.enabled ? "#FFFFFF" : Theme.quiet
        border.color: control.activeFocus ? Theme.accent : Theme.line
        border.width: control.activeFocus ? 2 : 1
    }
}
