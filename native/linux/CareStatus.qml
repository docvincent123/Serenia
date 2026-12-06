import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Control {
    id: badge
    required property string text
    property string tone: "neutral"
    readonly property var colors: ({
        neutral: ["#E8EDF5", "#344861"], info: ["#E4EDFF", "#254C93"],
        success: ["#DFF4EA", "#155B49"], attention: ["#FFF0D8", "#774516"],
        danger: ["#FCE7E6", "#8D342C"]
    })
    readonly property var paint: colors[tone] || colors.neutral
    leftPadding: 10
    rightPadding: 10
    topPadding: 5
    bottomPadding: 5
    implicitWidth: implicitContentWidth + leftPadding + rightPadding
    implicitHeight: implicitContentHeight + topPadding + bottomPadding
    Accessible.name: text
    contentItem: RowLayout {
        spacing: 6
        Rectangle { Layout.preferredWidth: 6; Layout.preferredHeight: 6; radius: 3; color: badge.paint[1] }
        Label {
            text: badge.text
            textFormat: Text.PlainText
            font.pixelSize: 11
            font.weight: Font.DemiBold
            color: badge.paint[1]
        }
    }
    background: Rectangle { radius: 5; color: badge.paint[0] }
}
