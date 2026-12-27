import QtQuick
import qs.Ui
import qs.Commons
import qs.Commons as Commons

Item {
  id: btn

  property string glyphText: ""
  property color iconColor: "#ffffff"
  property color dimColor: "#8a8a8a"
  property bool canAct: true
  property bool prominent: false
  property bool revealed: false
  property bool rightClickEnabled: false
  property string tooltipText: ""
  property string fontFamily: Style.font.family
  property int fontPixelSize: Style.font.body
  signal clicked()
  signal rightClicked()

  width: 24
  height: 24
  implicitWidth: width
  implicitHeight: height

  Rectangle {
    id: bg
    anchors.fill: parent
    radius: height / 2
    color: mouse.containsMouse
      ? Util.alpha(Commons.Color.accent, 0.36)
      : (btn.prominent ? Util.alpha(Commons.Color.accent, 0.24) : "transparent")
    opacity: btn.revealed ? (mouse.containsMouse || btn.prominent ? 1 : 0.78) : 0
    Behavior on opacity { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
    Behavior on color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
  }

  Text {
    anchors.centerIn: parent
    textFormat: Text.PlainText
    text: btn.glyphText
    color: mouse.containsMouse || btn.prominent ? btn.iconColor : btn.dimColor
    font.family: btn.fontFamily
    font.pixelSize: btn.fontPixelSize
    opacity: btn.revealed ? (btn.canAct ? 1 : 0.42) : 0
    Behavior on opacity { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
    Behavior on color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
  }

  MouseArea {
    id: mouse
    anchors.fill: parent
    acceptedButtons: Qt.LeftButton | (btn.rightClickEnabled ? Qt.RightButton : Qt.NoButton)
    hoverEnabled: true
    cursorShape: btn.canAct ? Qt.PointingHandCursor : Qt.ArrowCursor
    onClicked: function(mouse) {
      if (!btn.canAct) return
      if (mouse.button === Qt.RightButton) btn.rightClicked()
      else btn.clicked()
    }

    PanelToolTip {
      width: Style.space(320)
      visible: mouse.containsMouse && btn.tooltipText !== ""
      text: btn.tooltipText
      fontFamily: btn.fontFamily
    }
  }
}
