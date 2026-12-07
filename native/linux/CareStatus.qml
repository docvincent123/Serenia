import QtQuick
import QtQuick.Controls
import "CareTheme.js" as Theme

Label {
    property string tone: "neutral"
    textFormat: Text.PlainText
    font.pixelSize: 12
    font.weight: Font.DemiBold
    color: ({
        neutral: Theme.muted, info: Theme.accent, success: "#24614C",
        attention: "#805022", danger: "#8D342C"
    })[tone] || Theme.muted
}
