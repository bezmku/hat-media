import QtQuick
import qs.Ui
import qs.Commons as Commons

Item {
  id: btn

  property string glyphText: ""
  property color iconColor: "#ffffff"
  property color dimColor: "#8a8a8a"
  property bool canAct: true
  property bool prominent: false
  property bool revealed: false
  property string fontFamily: Style.font.family
  property int fontPixelSize: Style.font.body
  signal clicked()

  width: 24
  height: 24
  implicitWidth: width
  implicitHeight: height

  Rectangle {
    id: bg
    anchors.fill: parent
    radius: height / 2
    color: mouse.containsMouse
      ? Util.alpha(Commons.Color.accent, 0.40)
      : (btn.prominent ? Util.alpha(Commons.Color.accent, 0.30) : "transparent")
    opacity: btn.revealed ? (mouse.containsMouse || btn.prominent ? 1 : 0.75) : 0
    Behavior on opacity { NumberAnimation { duration: Style.duration(120) } }
    Behavior on color { ColorAnimation { duration: Style.duration(120) } }
  }

  Text {
    anchors.centerIn: parent
    text: btn.glyphText
    color: mouse.containsMouse || btn.prominent ? btn.iconColor : btn.dimColor
    font.family: btn.fontFamily
    font.pixelSize: btn.fontPixelSize
    opacity: btn.revealed ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: Style.duration(120) } }
    Behavior on color { ColorAnimation { duration: Style.duration(120) } }
  }

  MouseArea {
    id: mouse
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: btn.canAct ? Qt.PointingHandCursor : Qt.ArrowCursor
    onClicked: if (btn.canAct) btn.clicked()
  }
}