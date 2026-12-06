import QtQuick
import QtQuick.Controls

Label {
    property string tone: "neutral"
    textFormat: Text.PlainText
    font.pixelSize: 12
    font.weight: Font.DemiBold
    color: ({
        neutral: "#536174", info: "#315385", success: "#24614C",
        attention: "#805022", danger: "#8D342C"
    })[tone] || "#536174"
}
