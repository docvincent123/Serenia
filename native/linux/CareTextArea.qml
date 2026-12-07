import QtQuick
import QtQuick.Controls
import "CareTheme.js" as Theme

TextArea {
    id: control
    color: enabled ? Theme.ink : Theme.muted
    placeholderTextColor: Theme.placeholder
    selectionColor: Theme.accent
    selectedTextColor: "#FFFFFF"
    selectByMouse: true
    wrapMode: TextEdit.Wrap
    textFormat: TextEdit.PlainText
    leftPadding: 14; rightPadding: 14; topPadding: 12; bottomPadding: 12
    background: Rectangle {
        radius: 7; color: control.enabled ? "#FFFFFF" : Theme.quiet
        border.color: control.activeFocus ? Theme.accent : Theme.line
        border.width: control.activeFocus ? 2 : 1
    }
}
