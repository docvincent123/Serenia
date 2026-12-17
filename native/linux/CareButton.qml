import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "CareTheme.js" as Theme

Button {
    id: control
    property bool primary: false
    property bool onRail: false
    property bool subtle: false
    property bool iconOnly: false
    property string iconName: ""
    implicitHeight: onRail ? 38 : 42
    implicitWidth: iconOnly ? 38 : Math.max(38, contentItem.implicitWidth + leftPadding + rightPadding)
    leftPadding: iconOnly ? 10 : 13
    rightPadding: leftPadding
    font.pixelSize: 14
    font.weight: Font.DemiBold
    hoverEnabled: true
    Accessible.name: text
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
            visible: !control.iconOnly
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: control.text
            font: control.font
            color: !control.enabled ? Theme.muted : control.primary ? (control.onRail ? Theme.accent : "white") : Theme.ink
            horizontalAlignment: control.onRail ? Text.AlignLeft : Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
        }
    }
    background: Rectangle {
        radius: 6
        color: !control.enabled ? (control.onRail || control.subtle ? "transparent" : Theme.quiet) :
            control.onRail && control.primary ? Theme.selected :
            control.primary ? (control.down ? Theme.accentPressed : control.hovered ? Theme.accentHover : Theme.accent) :
            control.down ? Theme.selected : control.hovered ? Theme.quiet : control.onRail || control.subtle ? "transparent" : Theme.surface
        border.width: control.visualFocus ? 2 : 1
        border.color: control.visualFocus ? Theme.accent : control.primary || control.onRail || control.subtle ? "transparent" : Theme.line
    }
}
