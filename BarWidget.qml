import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Pipewire
import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "MediaModel.js" as MediaModel

BarWidget {
  id: root
  moduleName: "hat.media"

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  readonly property var mediaService: bar && bar.shell ? bar.shell.serviceFor("hat.media") : null
  readonly property var activePlayer: mediaService ? mediaService.activePlayer : null
  readonly property var playbackStream: mediaService && activePlayer
    ? mediaService.playbackStreamForPlayer(activePlayer) : null
  readonly property bool hasMedia: mediaService ? !!mediaService.hasMedia : false
  readonly property bool workspaceHasWindow: mediaService ? !!mediaService.workspaceHasWindow : true
  readonly property bool hiddenByUser: mediaService ? !!mediaService.hiddenByUser : false
  property bool floatingForcedByUser: false
  readonly property bool floatingVisible: hasMedia && !hiddenByUser
    && (!workspaceHasWindow || floatingForcedByUser)
  readonly property bool playing: activePlayer ? !!activePlayer.isPlaying : false
  readonly property string title: activePlayer ? String(activePlayer.trackTitle || "").slice(0, 512) : ""
  readonly property string artist: activePlayer ? String(activePlayer.trackArtist || "").slice(0, 256) : ""
  readonly property string artUrl: safeArtSource(activePlayer ? activePlayer.trackArtUrl : "")
  readonly property string playIcon: playing ? "󰏤" : "󰐊"
  readonly property color foreground: root.bar ? root.bar.barForeground : Commons.Color.foreground
  readonly property color accent: Commons.Color.accent
  readonly property string fontFamily: root.bar ? root.bar.fontFamily : Style.font.family
  readonly property int controlSize: Math.min(Style.space(26), barSize - Style.space(4))
  readonly property int coverSize: Math.min(Style.space(22), barSize - Style.space(4))
  readonly property int labelWidth: Math.min(Style.space(150), trackLabel.implicitWidth)

  function safeArtSource(value) {
    var url = String(value || "")
    if (url.length > 2048) return ""
    var match = /^https:\/\/([a-z0-9.-]+)\//i.exec(url)
    if (!match) return ""
    var host = match[1].toLowerCase()
    return host === "i.scdn.co"
      || host === "is1-ssl.mzstatic.com"
      || host === "cdn-images.dzcdn.net"
      || host === "i.ytimg.com" ? url : ""
  }

  function queueTrackCanPlay(track) {
    if (!track) return false
    if (MediaModel.isSpotifyPlayer(activePlayer))
      return /^spotify:(?:track|episode):[A-Za-z0-9]{22}$/.test(String(track.uri || ""))
    if (MediaModel.isChromiumPlayer(activePlayer))
      return MediaModel.youtubePlaylistUrl(track) !== ""
    return false
  }

  function queueArtworkSource(track) {
    if (!track) return ""
    if (MediaModel.isChromiumPlayer(activePlayer)) {
      var videoId = String(track.videoId || "")
      return /^[A-Za-z0-9_-]{11}$/.test(videoId)
        ? "https://i.ytimg.com/vi/" + videoId + "/mqdefault.jpg" : ""
    }
    return safeArtSource(track.artUrl)
  }

  visible: (hasMedia && workspaceHasWindow) || hiddenByUser
  implicitWidth: visible ? (hiddenByUser ? Style.space(30) : content.implicitWidth + Style.space(20)) : 0
  implicitHeight: barSize

  Behavior on implicitWidth {
    NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic }
  }

  Rectangle {
    anchors.fill: parent
    anchors.margins: Style.space(1)
    radius: Style.cornerRadius
    color: hover.hovered ? Util.alpha(root.accent, 0.26) : Util.alpha(root.accent, 0.14)
    border.width: 1
    border.color: hover.hovered ? Util.alpha(root.accent, 0.7) : Util.alpha(root.accent, 0.38)

    Behavior on color {
      ColorAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic }
    }

    Behavior on border.color {
      ColorAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic }
    }
  }

  Row {
    id: content
    anchors.centerIn: parent
    spacing: Style.space(4)
    visible: !root.hiddenByUser

    Rectangle {
      width: root.coverSize
      height: root.coverSize
      radius: Style.space(5)
      clip: true
      anchors.verticalCenter: parent.verticalCenter
      color: Util.alpha(root.foreground, 0.12)

      Image {
        anchors.fill: parent
        source: root.artUrl
        sourceSize: Qt.size(88, 88)
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: false
        visible: root.artUrl !== ""
        opacity: status === Image.Ready ? 1 : 0
        Behavior on opacity {
          NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic }
        }
      }

      Text {
        textFormat: Text.PlainText
        anchors.centerIn: parent
        text: "󰝚"
        color: Util.alpha(root.foreground, 0.7)
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
        visible: root.artUrl === ""
      }
    }

    Text {
      id: trackLabel
      textFormat: Text.PlainText
      width: root.vertical ? 0 : root.labelWidth
      anchors.verticalCenter: parent.verticalCenter
      text: root.title
      color: root.foreground
      font.family: root.fontFamily
      font.pixelSize: Style.font.bodySmall
      font.bold: true
      elide: Text.ElideRight
      visible: !root.vertical
    }

    Rectangle {
      width: root.vertical ? 0 : Style.space(1)
      height: Style.space(18)
      anchors.verticalCenter: parent.verticalCenter
      color: Util.alpha(root.foreground, 0.18)
      visible: !root.vertical
    }

    Row {
      id: transportControls
      spacing: Style.space(1)
      anchors.verticalCenter: parent.verticalCenter

      MediaButton {
        width: root.controlSize
        height: root.controlSize
        glyphText: "󰒮"
        iconColor: root.foreground
        dimColor: Util.alpha(root.foreground, 0.64)
        fontFamily: root.fontFamily
        fontPixelSize: Style.font.body
        canAct: root.activePlayer && root.activePlayer.canGoPrevious
        revealed: true
        onClicked: if (root.mediaService) root.mediaService.runAction("previous", true)
      }

      MediaButton {
        width: root.controlSize
        height: root.controlSize
        glyphText: root.playIcon
        iconColor: root.foreground
        dimColor: Util.alpha(root.foreground, 0.64)
        fontFamily: root.fontFamily
        fontPixelSize: Style.font.body
        canAct: root.activePlayer && (root.activePlayer.canTogglePlaying || root.activePlayer.canPlay || root.activePlayer.canPause)
        prominent: root.playing
        revealed: true
        onClicked: if (root.mediaService) root.mediaService.runAction("playPause", true)
      }

      MediaButton {
        width: root.controlSize
        height: root.controlSize
        glyphText: "󰒭"
        iconColor: root.foreground
        dimColor: Util.alpha(root.foreground, 0.64)
        fontFamily: root.fontFamily
        fontPixelSize: Style.font.body
        canAct: root.activePlayer && root.activePlayer.canGoNext
        revealed: true
        onClicked: if (root.mediaService) root.mediaService.runAction("next", true)
      }
    }
  }

  Text {
    anchors.centerIn: parent
    textFormat: Text.PlainText
    text: "󰈈"
    color: root.foreground
    font.family: root.fontFamily
    font.pixelSize: Style.font.body
    visible: root.hiddenByUser
  }

  HoverHandler {
    id: hover
    onHoveredChanged: {
      if (!root.bar) return
      if (hovered) root.bar.showTooltip(root, root.hiddenByUser
        ? strings.t("tooltip.showMedia")
        : strings.t("tooltip.mediaControls"))
      else root.bar.hideTooltip(root)
    }
  }

  MouseArea {
    anchors.fill: parent
    visible: root.hiddenByUser
    z: 1
    cursorShape: Qt.PointingHandCursor
    onClicked: if (root.mediaService) root.mediaService.showWidget()
  }

  MouseArea {
    anchors.fill: parent
    acceptedButtons: Qt.RightButton
    z: 2
    cursorShape: Qt.PointingHandCursor
    onClicked: function(mouse) {
      if (mouse.button !== Qt.RightButton || !root.hasMedia) return
      if (root.hiddenByUser && root.mediaService) root.mediaService.showWidget()
      root.floatingForcedByUser = !root.floatingForcedByUser
    }
  }

  PwNodePeakMonitor {
    id: playbackPeak
    node: root.playbackStream
    enabled: root.floatingVisible && root.playing && !!root.playbackStream
    onPeakChanged: floating.updateAudioLevel(peak)
    onEnabledChanged: if (!enabled) floating.audioLevel = 0
    onNodeChanged: floating.audioLevel = 0
  }

  OverlayWindow {
    id: floating
    shown: windowOpen
    shownKeyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "hat-media-floating"
    mask: Region { item: root.floatingVisible ? card : null }

    property bool windowOpen: false
    property bool entered: false
    property bool contentEntered: false
    property real audioLevel: 0
    property var queueTracks: []
    property bool queueLoading: false
    property string queueMessageKey: ""
    property string queueLoadedSignature: ""
    property string queuePendingSignature: ""
    property string queueRequestSignature: ""
    property string queueRequestBusName: ""
    property string queueRequestTrackId: ""
    property string spotifyQueueRequestSignature: ""
    property bool spotifyAuthNoticeLogged: false
    readonly property bool queueExpanded: cardHover.hovered
      && (queueLoading || queueTracks.length > 0 || queueMessageKey !== "")

    function updateAudioLevel(peak) {
      var level = peak > 0
        ? Math.max(0, Math.min(1, (60 * Math.log(peak) / Math.LN10 + 45) / 30))
        : 0
      audioLevel = level > audioLevel ? level : audioLevel + (level - audioLevel) * 0.18
    }

    function currentQueueSignature() {
      if (!root.activePlayer) return ""
      var metadata = root.activePlayer.metadata || ({})
      return MediaModel.playerKey(root.activePlayer) + "\n"
        + MediaModel.trackSignature(root.activePlayer) + "\n"
        + String(metadata["mpris:trackid"] || "")
    }

    function resetQueueForTrackChange() {
      queueTracks = []
      queueLoadedSignature = ""
      queuePendingSignature = ""
      queueMessageKey = ""
      queueLoading = false
      queueLoadingTimer.stop()
      if (cardHover.hovered) {
        if (spotifyActionProcess.running) {
          queueMessageKey = "queue.starting"
          return
        }
        queueLoading = true
        queueLoadingTimer.restart()
        requestQueue()
      }
    }

    function finishQueueRequest(hasQueue) {
      queuePendingSignature = ""
      queueLoading = false
      queueLoadingTimer.stop()
      if (hasQueue) queueLoadedSignature = currentQueueSignature()
    }

    function requestQueue() {
      if (!root.activePlayer) return
      var signature = currentQueueSignature()
      if (!signature || signature === queueLoadedSignature || signature === queuePendingSignature) return
      if (hasTrackListProcess.running || tracksProcess.running || metadataProcess.running
          || spotifyQueueProcess.running) return

      queueTracks = []
      queueMessageKey = ""
      queueLoading = true
      queuePendingSignature = signature
      queueLoadingTimer.restart()

      if (MediaModel.isChromiumPlayer(root.activePlayer)) {
        youtubeQueueFile.reload()
        return
      }
      if (MediaModel.isSpotifyPlayer(root.activePlayer)) {
        spotifyQueueRequestSignature = signature
        var helperPath = String(Qt.resolvedUrl("spotify_queue.py")).replace(/^file:\/\//, "")
        spotifyQueueProcess.command = [
          "python3", helperPath, "queue",
          root.title.slice(0, 256), root.artist.slice(0, 256)
        ]
        spotifyQueueProcess.running = true
        spotifyQueueDeadlineTimer.restart()
        return
      }
      var busName = String(root.activePlayer.dbusName || "")
      if (!/^org\.mpris\.MediaPlayer2\.[A-Za-z0-9_][A-Za-z0-9_.-]{0,127}$/.test(busName)) {
        queueLoading = false
        queueMessageKey = ""
        return
      }

      var metadata = root.activePlayer.metadata || ({})
      var trackId = String(metadata["mpris:trackid"] || "")

      queueRequestSignature = signature
      queueRequestBusName = busName
      queueRequestTrackId = trackId
      hasTrackListProcess.command = [
        "busctl", "--user", "--json=short", "--timeout=1s", "get-property",
        busName, "/org/mpris/MediaPlayer2", "org.mpris.MediaPlayer2", "HasTrackList"
      ]
      hasTrackListProcess.running = true
    }

    function queueRequestIsCurrent() {
      return !!root.activePlayer
        && String(root.activePlayer.dbusName || "") === queueRequestBusName
        && currentQueueSignature() === queueRequestSignature
    }

    function retryAfterStaleMprisResponse() {
      if (queueRequestIsCurrent()) return false
      queuePendingSignature = ""
      if (cardHover.hovered) requestQueue()
      return true
    }

    function handleQueueCapability(exitCode, output) {
      if (retryAfterStaleMprisResponse()) return
      if (exitCode !== 0 || output.length > 4096) {
        finishQueueRequest(false)
        queueMessageKey = "queue.failed"
        return
      }
      try {
        var response = JSON.parse(output)
        if (!response || response.type !== "b" || response.data !== true) {
          finishQueueRequest(true)
          queueMessageKey = "queue.empty"
          return
        }
      } catch (e) {
        console.warn("Media queue capability response was invalid")
        finishQueueRequest(false)
        queueMessageKey = "queue.failed"
        return
      }

      tracksProcess.command = [
        "busctl", "--user", "--json=short", "--timeout=1s", "get-property",
        queueRequestBusName, "/org/mpris/MediaPlayer2",
        "org.mpris.MediaPlayer2.TrackList", "Tracks"
      ]
      tracksProcess.running = true
    }

    function handleQueueTrackIds(exitCode, output) {
      if (retryAfterStaleMprisResponse()) return
      if (exitCode !== 0) {
        finishQueueRequest(false)
        queueMessageKey = "queue.failed"
        return
      }

      var trackIds = MediaModel.parseMprisTrackIds(output, queueRequestTrackId, 3)
      if (trackIds.length === 0) {
        finishQueueRequest(true)
        queueMessageKey = "queue.empty"
        return
      }

      var command = [
        "busctl", "--user", "--json=short", "--timeout=1s", "call",
        queueRequestBusName, "/org/mpris/MediaPlayer2",
        "org.mpris.MediaPlayer2.TrackList", "GetTracksMetadata",
        "ao", String(trackIds.length)
      ]
      for (var i = 0; i < trackIds.length; i++) command.push(trackIds[i])
      metadataProcess.command = command
      metadataProcess.running = true
    }

    function handleQueueMetadata(exitCode, output) {
      if (retryAfterStaleMprisResponse()) return
      if (exitCode !== 0) {
        finishQueueRequest(false)
        queueMessageKey = "queue.failed"
        return
      }
      queueTracks = MediaModel.parseMprisQueueMetadata(output)
      finishQueueRequest(true)
      queueMessageKey = queueTracks.length > 0 ? "" : "queue.empty"
    }

    function handleYouTubeQueue(raw) {
      if (!cardHover.hovered || !MediaModel.isChromiumPlayer(root.activePlayer)) return
      if (!MediaModel.isYouTubeSnapshotForCurrentTrack(raw, root.title, Date.now())) return
      queueTracks = MediaModel.parseYouTubeQueueSnapshot(raw, root.title, Date.now())
      finishQueueRequest(true)
      queueMessageKey = queueTracks.length > 0 ? "" : "queue.empty"
    }

    function playQueueTrack(track, index) {
      if (!track) return
      if (MediaModel.isSpotifyPlayer(root.activePlayer)) {
        var uri = String(track.uri || "")
        if (!/^spotify:(?:track|episode):[A-Za-z0-9]{22}$/.test(uri)
            || !Number.isInteger(index) || index < 0 || index > 2
            || spotifyActionProcess.running) return
        spotifyActionProcess.command = [
          "python3",
          String(Qt.resolvedUrl("spotify_queue.py")).replace(/^file:\/\//, ""),
          "play",
          uri,
          String(index)
        ]
        queueMessageKey = "queue.starting"
        spotifyActionProcess.running = true
        spotifyActionDeadlineTimer.restart()
        return
      }

      var playlistUrl = MediaModel.youtubePlaylistUrl(track)
      if (MediaModel.isChromiumPlayer(root.activePlayer)
          && playlistUrl !== ""
          && !youtubeOpenProcess.running) {
        youtubeOpenProcess.command = [
          "xdg-open",
          playlistUrl
        ]
        queueMessageKey = "queue.starting"
        youtubeOpenProcess.running = true
      }
    }

    function syncVisibility() {
      if (root.floatingVisible) {
        exitTimer.stop()
        if (!windowOpen) {
          windowOpen = true
          entered = false
        }
        if (contentRevealed && !entered) entranceTimer.restart()
        return
      }

      entranceTimer.stop()
      entered = false
      if (windowOpen && !exitTimer.running) exitTimer.start()
    }

    onContentRevealedChanged: syncVisibility()
    onEnteredChanged: {
      if (entered) contentTimer.start()
      else {
        contentTimer.stop()
        contentEntered = false
      }
    }

    Connections {
      target: root
      function onFloatingVisibleChanged() { floating.syncVisibility() }
    }

    Connections {
      target: root.activePlayer
      ignoreUnknownSignals: true
      function onTrackChanged() {
        floating.resetQueueForTrackChange()
      }
    }

    Connections {
      target: root
      function onActivePlayerChanged() {
        floating.resetQueueForTrackChange()
      }
    }

    Component.onCompleted: syncVisibility()

    FileView {
      id: youtubeQueueFile
      readonly property string cacheHome: Quickshell.env("XDG_CACHE_HOME")
        || (Quickshell.env("HOME") + "/.cache")
      path: cacheHome + "/omarchy/hat.media/youtube-queue.json"
      watchChanges: true
      printErrors: false
      onLoaded: floating.handleYouTubeQueue(text())
      onFileChanged: reload()
      onLoadFailed: {
        if (MediaModel.isChromiumPlayer(root.activePlayer)) {
          floating.finishQueueRequest(false)
          floating.queueMessageKey = "queue.failed"
        }
      }
    }

    Timer {
      id: queueLoadingTimer
      interval: 4000
      onTriggered: {
        if (!floating.queueLoading) return
        if (spotifyQueueProcess.running) return
        floating.queueLoading = false
        floating.queuePendingSignature = ""
        floating.queueMessageKey = MediaModel.isChromiumPlayer(root.activePlayer)
          ? "queue.waitingForYouTube" : "queue.failed"
      }
    }

    Timer {
      id: spotifyQueueDeadlineTimer
      interval: 22000
      onTriggered: {
        if (!spotifyQueueProcess.running) return
        spotifyQueueProcess.running = false
        if (floating.queuePendingSignature === floating.spotifyQueueRequestSignature) {
          floating.finishQueueRequest(false)
          floating.queueMessageKey = "queue.failed"
        }
      }
    }

    Timer {
      id: spotifyActionDeadlineTimer
      interval: 47000
      onTriggered: {
        if (!spotifyActionProcess.running) return
        spotifyActionProcess.running = false
        floating.queueLoading = false
        floating.queuePendingSignature = ""
        floating.queueMessageKey = "queue.playFailed"
      }
    }

    Timer {
      id: entranceTimer
      interval: Style.duration(16)
      onTriggered: if (root.floatingVisible && floating.contentRevealed) floating.entered = true
    }

    Timer {
      id: contentTimer
      interval: Style.duration(75)
      onTriggered: if (floating.entered) floating.contentEntered = true
    }

    Timer {
      id: exitTimer
      interval: Style.duration(150)
      onTriggered: if (!root.floatingVisible) floating.windowOpen = false
    }

    Process {
      id: hasTrackListProcess
      stdout: StdioCollector { id: hasTrackListOutput; waitForEnd: true }
      stderr: StdioCollector { id: hasTrackListError; waitForEnd: true }
      onExited: function(exitCode) {
        if (exitCode !== 0 && floating.queueRequestIsCurrent())
          console.warn("Media queue capability check failed:", String(hasTrackListError.text || "").slice(0, 256))
        floating.handleQueueCapability(exitCode, String(hasTrackListOutput.text || ""))
      }
    }

    Process {
      id: tracksProcess
      stdout: StdioCollector { id: tracksOutput; waitForEnd: true }
      stderr: StdioCollector { id: tracksError; waitForEnd: true }
      onExited: function(exitCode) {
        if (exitCode !== 0 && floating.queueRequestIsCurrent())
          console.warn("Media track-list request failed:", String(tracksError.text || "").slice(0, 256))
        floating.handleQueueTrackIds(exitCode, String(tracksOutput.text || ""))
      }
    }

    Process {
      id: metadataProcess
      stdout: StdioCollector { id: metadataOutput; waitForEnd: true }
      stderr: StdioCollector { id: metadataError; waitForEnd: true }
      onExited: function(exitCode) {
        if (exitCode !== 0 && floating.queueRequestIsCurrent())
          console.warn("Media queue metadata request failed:", String(metadataError.text || "").slice(0, 256))
        floating.handleQueueMetadata(exitCode, String(metadataOutput.text || ""))
      }
    }

    Process {
      id: spotifyQueueProcess
      stdout: StdioCollector { id: spotifyQueueOutput; waitForEnd: true }
      stderr: StdioCollector { id: spotifyQueueError; waitForEnd: true }
      onExited: function(exitCode) {
        spotifyQueueDeadlineTimer.stop()
        if (!cardHover.hovered || !MediaModel.isSpotifyPlayer(root.activePlayer)) return
        if (floating.currentQueueSignature() !== floating.spotifyQueueRequestSignature) {
          floating.queuePendingSignature = ""
          floating.requestQueue()
          return
        }
        if (exitCode === 3) {
          floating.finishQueueRequest(true)
          if (!floating.spotifyAuthNoticeLogged) {
            console.info("Spotify queue is not authorized; see the plugin README for setup.")
            floating.spotifyAuthNoticeLogged = true
          }
          floating.queueMessageKey = "queue.spotifyUnauthorized"
          return
        }
        if (exitCode !== 0) {
          floating.finishQueueRequest(false)
          console.warn("Spotify queue request failed:", String(spotifyQueueError.text || "").slice(0, 256))
          floating.queueMessageKey = "queue.failed"
          return
        }
        floating.spotifyAuthNoticeLogged = false
        floating.queueTracks = MediaModel.parseSpotifyQueue(String(spotifyQueueOutput.text || ""))
        floating.finishQueueRequest(true)
        floating.queueMessageKey = floating.queueTracks.length > 0 ? "" : "queue.empty"
      }
    }

    Process {
      id: spotifyActionProcess
      stderr: StdioCollector { id: spotifyActionError; waitForEnd: true }
      onExited: function(exitCode) {
        spotifyActionDeadlineTimer.stop()
        if (!cardHover.hovered || !MediaModel.isSpotifyPlayer(root.activePlayer)) return
        if (exitCode === 4) {
          floating.queueLoading = false
          floating.queueMessageKey = "queue.spotifyPlayPermission"
          return
        }
        if (exitCode !== 0) {
          floating.queueLoading = false
          floating.queueMessageKey = "queue.playFailed"
          console.warn("Spotify could not start the selected queue item:",
            String(spotifyActionError.text || "").slice(0, 256))
          return
        }
        floating.queueMessageKey = "queue.starting"
        floating.queueLoadedSignature = ""
        floating.queuePendingSignature = ""
        floating.queueTracks = []
        floating.queueLoading = false
        floating.requestQueue()
      }
    }

    Process {
      id: youtubeOpenProcess
      stderr: StdioCollector { id: youtubeOpenError; waitForEnd: true }
      onExited: function(exitCode) {
        if (!cardHover.hovered || !MediaModel.isChromiumPlayer(root.activePlayer)) return
        floating.queueMessageKey = exitCode === 0 ? "" : "queue.playFailed"
        if (exitCode !== 0)
          console.warn("Could not open the selected YouTube queue item:",
            String(youtubeOpenError.text || "").slice(0, 256))
      }
    }
    Rectangle {
      id: card
      readonly property int pad: Style.space(12)
      width: Style.space(372)
      height: floating.queueExpanded
        ? Style.space(floating.queueLoading ? 214
          : floating.queueTracks.length > 0 ? 180 + floating.queueTracks.length * 46 : 196)
        : Style.space(132)
      x: drag.positioned ? drag.cardX : Math.max(Style.space(16), floating.width - width - Style.space(48))
      y: drag.positioned ? drag.cardY : Style.space(48)
      radius: Style.space(20)
      color: Util.alpha(Commons.Color.background, cardHover.hovered ? 0.99 : 0.97)
      border.width: 1
      border.color: Util.alpha(root.accent, cardHover.hovered ? 0.74 : 0.42)
      opacity: floating.entered ? 1 : 0
      scale: floating.entered ? (cardHover.hovered ? 1.008 : 1) : 0.95
      transformOrigin: Item.Center

      Behavior on opacity {
        NumberAnimation { duration: Style.duration(floating.entered ? 250 : 150); easing.type: Easing.OutCubic }
      }
      Behavior on scale {
        NumberAnimation { duration: Style.duration(floating.entered ? 230 : 150); easing.type: Easing.OutCubic }
      }
      Behavior on height {
        NumberAnimation { duration: Style.duration(190); easing.type: Easing.OutCubic }
      }
      Behavior on y {
        enabled: !drag.pressed
        NumberAnimation { duration: Style.duration(190); easing.type: Easing.OutCubic }
      }
      Behavior on color {
        ColorAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic }
      }
      Behavior on border.color {
        ColorAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic }
      }

      transform: Translate {
        y: floating.entered ? 0 : Style.space(28)
        Behavior on y {
          NumberAnimation {
            duration: Style.duration(floating.entered ? 250 : 150)
            easing.type: Easing.OutCubic
          }
        }
      }

      Rectangle {
        anchors.fill: parent
        anchors.margins: 1
        radius: parent.radius - 1
        color: "transparent"
        gradient: Gradient {
          GradientStop { position: 0; color: Util.alpha(root.accent, 0.10) }
          GradientStop { position: 1; color: "transparent" }
        }
      }

      Rectangle {
        x: Style.space(22)
        y: Style.space(1)
        width: parent.width - Style.space(44)
        height: Style.space(1)
        radius: height / 2
        opacity: floating.entered ? (cardHover.hovered ? 0.9 : 0.58) : 0
        gradient: Gradient {
          GradientStop { position: 0; color: "transparent" }
          GradientStop { position: 0.5; color: Util.alpha(root.accent, 0.9) }
          GradientStop { position: 1; color: "transparent" }
        }
        Behavior on opacity {
          NumberAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic }
        }
      }

      Column {
        anchors.fill: parent
        anchors.margins: card.pad
        spacing: Style.space(10)

        Item {
          id: dragHeader
          width: parent.width
          height: Style.space(26)

          Row {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(7)

            Rectangle {
              width: Style.space(24)
              height: Style.space(24)
              radius: Style.space(8)
              color: Util.alpha(root.accent, 0.16)
              anchors.verticalCenter: parent.verticalCenter

              Text {
                textFormat: Text.PlainText
                anchors.centerIn: parent
                text: "󰝚"
                color: root.accent
                font.family: root.fontFamily
                font.pixelSize: Style.font.body
              }
            }

            Text {
              textFormat: Text.PlainText
              text: "NOW PLAYING"
              color: Commons.Color.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
              anchors.verticalCenter: parent.verticalCenter
            }

            Rectangle {
              width: Style.space(5)
              height: width
              radius: width / 2
              color: root.playing ? root.accent : Util.alpha(Commons.Color.foreground, 0.40)
              anchors.verticalCenter: parent.verticalCenter
              visible: root.playing

              SequentialAnimation on opacity {
                running: root.playing && Style.duration(850) > 0
                loops: Animation.Infinite
                NumberAnimation { to: 0.38; duration: Style.duration(425); easing.type: Easing.InOutSine }
                NumberAnimation { to: 1; duration: Style.duration(425); easing.type: Easing.InOutSine }
              }
            }
          }

          MediaButton {
            id: hideButton
            width: Style.space(26)
            height: Style.space(26)
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            glyphText: "󰈉"
            iconColor: Commons.Color.foreground
            dimColor: Util.alpha(Commons.Color.foreground, 0.68)
            fontFamily: root.fontFamily
            fontPixelSize: Style.font.body
            canAct: true
            revealed: true
            onClicked: {
              root.floatingForcedByUser = false
              if (root.mediaService) root.mediaService.hideWidget()
            }
          }
        }

        Row {
          width: parent.width
          height: Style.space(72)
          spacing: Style.space(12)

          Rectangle {
            width: Style.space(72)
            height: Style.space(72)
            radius: Style.space(14)
            clip: true
            color: Util.alpha(Commons.Color.foreground, 0.10)
            border.width: 1
            border.color: Util.alpha(Commons.Color.foreground, 0.12)

            Image {
              anchors.fill: parent
              anchors.margins: 1
              source: root.artUrl
              sourceSize: Qt.size(192, 192)
              fillMode: Image.PreserveAspectCrop
              asynchronous: true
              cache: false
              visible: root.artUrl !== ""
              opacity: status === Image.Ready && floating.contentEntered ? 1 : 0
              scale: floating.contentEntered ? 1 : 0.94
              Behavior on opacity {
                NumberAnimation { duration: Style.duration(200); easing.type: Easing.OutCubic }
              }
              Behavior on scale {
                NumberAnimation { duration: Style.duration(220); easing.type: Easing.OutCubic }
              }
            }

            Text {
              textFormat: Text.PlainText
              anchors.centerIn: parent
              text: "󰝚"
              color: Util.alpha(Commons.Color.foreground, 0.62)
              font.family: root.fontFamily
              font.pixelSize: Style.font.displayLarge
              visible: root.artUrl === ""
            }
          }

          Column {
            width: parent.width - Style.space(72) - Style.space(12) - actions.width - Style.space(10)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(4)
            opacity: floating.contentEntered ? 1 : 0
            transform: Translate {
              y: floating.contentEntered ? 0 : Style.space(5)
              Behavior on y {
                NumberAnimation { duration: Style.duration(190); easing.type: Easing.OutCubic }
              }
            }
            Behavior on opacity {
              NumberAnimation { duration: Style.duration(190); easing.type: Easing.OutCubic }
            }

            Text {
              textFormat: Text.PlainText
              text: root.title || "Nothing playing"
              color: Commons.Color.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.subtitle
              font.bold: true
              elide: Text.ElideRight
              width: parent.width
            }

            Text {
              textFormat: Text.PlainText
              text: root.artist
              color: Util.alpha(Commons.Color.foreground, 0.72)
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
              elide: Text.ElideRight
              width: parent.width
              visible: text !== ""
            }

            Row {
              id: audioVisualizer
              width: parent.width
              height: Style.space(18)
              spacing: Style.space(3)
              visible: root.playing

              Repeater {
                model: 12

                delegate: Rectangle {
                  id: waveBar
                  required property int index

                  property real motion: 0
                  readonly property real wave: 0.12 + 0.88 * Math.abs(Math.sin(index * 0.72 + motion * Math.PI))

                  width: Style.space(4)
                  height: Style.space(3 + 15 * wave * (0.72 + 0.28 * floating.audioLevel))
                  radius: width / 2
                  color: Util.alpha(root.accent, 0.62 + 0.38 * wave)
                  anchors.bottom: parent.bottom

                  Behavior on height {
                    NumberAnimation { duration: Style.duration(70); easing.type: Easing.OutCubic }
                  }
                  Behavior on color {
                    ColorAnimation { duration: Style.duration(90); easing.type: Easing.OutCubic }
                  }

                  SequentialAnimation {
                    running: root.playing && floating.contentEntered
                    loops: Animation.Infinite

                    PauseAnimation { duration: Style.duration(index * 18) }
                    NumberAnimation {
                      target: waveBar
                      property: "motion"
                      to: 1
                      duration: Style.duration(180)
                      easing.type: Easing.InOutSine
                    }
                    NumberAnimation {
                      target: waveBar
                      property: "motion"
                      to: 0
                      duration: Style.duration(180)
                      easing.type: Easing.InOutSine
                    }
                  }

                }
              }
            }
          }

          Row {
            id: actions
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(2)

            MediaButton {
              width: Style.space(30)
              height: Style.space(30)
              glyphText: "󰒮"
              iconColor: Commons.Color.foreground
              dimColor: Util.alpha(Commons.Color.foreground, 0.62)
              fontFamily: root.fontFamily
              fontPixelSize: Style.font.body
              canAct: root.activePlayer && root.activePlayer.canGoPrevious
              revealed: true
              onClicked: if (root.mediaService) root.mediaService.runAction("previous", true)
            }

            MediaButton {
              width: Style.space(34)
              height: Style.space(34)
              glyphText: root.playIcon
              iconColor: Commons.Color.foreground
              dimColor: Util.alpha(Commons.Color.foreground, 0.62)
              fontFamily: root.fontFamily
              fontPixelSize: Style.font.iconLarge
              canAct: root.activePlayer && (root.activePlayer.canTogglePlaying || root.activePlayer.canPlay || root.activePlayer.canPause)
              prominent: root.playing
              revealed: true
              onClicked: if (root.mediaService) root.mediaService.runAction("playPause", true)
            }

            MediaButton {
              width: Style.space(30)
              height: Style.space(30)
              glyphText: "󰒭"
              iconColor: Commons.Color.foreground
              dimColor: Util.alpha(Commons.Color.foreground, 0.62)
              fontFamily: root.fontFamily
              fontPixelSize: Style.font.body
              canAct: root.activePlayer && root.activePlayer.canGoNext
              revealed: true
              onClicked: if (root.mediaService) root.mediaService.runAction("next", true)
            }
          }
        }

        Column {
          id: queuePanel
          width: parent.width
          spacing: Style.space(7)
          visible: floating.queueExpanded
          opacity: visible ? 1 : 0

          Behavior on opacity {
            NumberAnimation { duration: Style.duration(150); easing.type: Easing.OutCubic }
          }

          Row {
            width: parent.width
            spacing: Style.space(6)

            Text {
              id: upNextLabel
              textFormat: Text.PlainText
              text: strings.t("queue.upNext")
              color: Commons.Color.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
              font.bold: true
              anchors.verticalCenter: parent.verticalCenter
            }

            Rectangle {
              width: parent.width - upNextLabel.implicitWidth - queueHint.implicitWidth - Style.space(12)
              height: 1
              color: Util.alpha(Commons.Color.foreground, 0.12)
              anchors.verticalCenter: parent.verticalCenter
            }

            Text {
              id: queueHint
              textFormat: Text.PlainText
              text: floating.queueTracks.length > 0
                ? strings.tn("queue.trackCount", floating.queueTracks.length)
                    .arg(floating.queueTracks.length)
                : ""
              color: Util.alpha(root.accent, 0.9)
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.bold: true
              anchors.verticalCenter: parent.verticalCenter
            }
          }

          Row {
            width: parent.width
            height: Style.space(22)
            spacing: Style.space(6)
            visible: floating.queueLoading

            Rectangle {
              width: Style.space(13)
              height: width
              radius: width / 2
              color: "transparent"
              border.width: 2
              border.color: Util.alpha(root.accent, 0.35)
              anchors.verticalCenter: parent.verticalCenter
              visible: floating.queueLoading

              Rectangle {
                width: Style.space(5)
                height: Style.space(2)
                anchors.horizontalCenter: parent.horizontalCenter
                y: -1
                color: root.accent
              }

              RotationAnimation on rotation {
                from: 0
                to: 360
                duration: Style.duration(850)
                loops: Animation.Infinite
                running: floating.queueLoading && Style.duration(850) > 0
              }
            }

            Text {
              textFormat: Text.PlainText
              text: strings.t(floating.queueMessageKey || "queue.loading")
              color: Util.alpha(Commons.Color.foreground, 0.68)
              font.family: root.fontFamily
              font.pixelSize: Style.font.bodySmall
              anchors.verticalCenter: parent.verticalCenter
              visible: floating.queueLoading
            }
          }

          Repeater {
            model: floating.queueTracks

            delegate: Item {
              required property var modelData
              required property int index
              width: queuePanel.width
              height: Style.space(48)

              Rectangle {
                anchors.fill: parent
                radius: Style.space(11)
                color: queueTrackMouse.containsMouse
                  ? Util.alpha(root.accent, 0.14)
                  : Util.alpha(Commons.Color.foreground, 0.035)
                border.width: 1
                border.color: queueTrackMouse.containsMouse
                  ? Util.alpha(root.accent, 0.30)
                  : Util.alpha(Commons.Color.foreground, 0.07)

                Behavior on color {
                  ColorAnimation { duration: Style.duration(130); easing.type: Easing.OutCubic }
                }
                Behavior on border.color {
                  ColorAnimation { duration: Style.duration(130); easing.type: Easing.OutCubic }
                }
                scale: queueTrackMouse.containsMouse ? 1.012 : 1
                Behavior on scale {
                  NumberAnimation { duration: Style.duration(130); easing.type: Easing.OutCubic }
                }

                MouseArea {
                  id: queueTrackMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: root.queueTrackCanPlay(modelData)
                    ? Qt.PointingHandCursor : Qt.ArrowCursor
                  onClicked: if (root.queueTrackCanPlay(modelData))
                    floating.playQueueTrack(modelData, index)
                }

                Row {
                  anchors.fill: parent
                  anchors.leftMargin: Style.space(6)
                  anchors.rightMargin: Style.space(7)
                  spacing: Style.space(9)

                  Rectangle {
                    width: Style.space(36)
                    height: Style.space(36)
                    radius: Style.space(8)
                    clip: true
                    color: Util.alpha(root.accent, 0.14)
                    border.width: 1
                    border.color: Util.alpha(root.accent, 0.16)
                    anchors.verticalCenter: parent.verticalCenter

                    Image {
                      id: queueArt
                      anchors.fill: parent
                      source: root.queueArtworkSource(modelData)
                      sourceSize: Qt.size(96, 96)
                      fillMode: Image.PreserveAspectCrop
                      asynchronous: true
                      cache: true
                      visible: status === Image.Ready
                    }

                    Text {
                      textFormat: Text.PlainText
                      anchors.centerIn: parent
                      text: "󰝚"
                      color: root.accent
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.body
                      visible: queueArt.status !== Image.Ready
                    }

                    Rectangle {
                      anchors.right: parent.right
                      anchors.bottom: parent.bottom
                      anchors.rightMargin: Style.space(2)
                      anchors.bottomMargin: Style.space(2)
                      width: Style.space(14)
                      height: width
                      radius: width / 2
                      color: Util.alpha(Commons.Color.background, 0.92)

                      Text {
                        textFormat: Text.PlainText
                        anchors.centerIn: parent
                        text: String(index + 1)
                        color: Commons.Color.foreground
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.caption
                        font.bold: true
                      }
                    }
                  }

                  Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - Style.space(36) - Style.space(9) - Style.space(30)
                    spacing: Style.space(2)

                    Text {
                      textFormat: Text.PlainText
                      text: String(modelData.title || "").slice(0, 256)
                      color: Commons.Color.foreground
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.bodySmall
                      font.bold: true
                      elide: Text.ElideRight
                      width: parent.width
                    }

                    Text {
                      textFormat: Text.PlainText
                      text: String(modelData.artist || "").slice(0, 256)
                      color: Util.alpha(Commons.Color.foreground, 0.62)
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                      elide: Text.ElideRight
                      width: parent.width
                      visible: text !== ""
                    }
                  }

                  Rectangle {
                    width: Style.space(27)
                    height: width
                    radius: width / 2
                    visible: root.queueTrackCanPlay(modelData)
                    color: root.queueTrackCanPlay(modelData)
                      ? (queueTrackMouse.containsMouse
                        ? Util.alpha(root.accent, 0.28) : Util.alpha(root.accent, 0.12))
                      : "transparent"
                    anchors.verticalCenter: parent.verticalCenter

                    Text {
                      textFormat: Text.PlainText
                      anchors.centerIn: parent
                      text: "󰐊"
                      color: Util.alpha(root.accent, 0.96)
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.body
                    }
                  }
                }
              }
            }
          }

          Text {
            textFormat: Text.PlainText
            text: strings.t(floating.queueMessageKey)
            color: Util.alpha(Commons.Color.foreground, 0.68)
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            visible: floating.queueMessageKey !== "" && !floating.queueLoading
          }
        }
      }

      MouseArea {
        id: drag
        x: 0
        y: 0
        width: card.width - Style.space(44)
        height: dragHeader.height
        hoverEnabled: true
        cursorShape: Qt.SizeAllCursor
        property bool positioned: false
        property real cardX: 0
        property real cardY: 0
        property real startCardX: 0
        property real startCardY: 0
        property point startPointer

        onPressed: function(mouse) {
          startCardX = card.x
          startCardY = card.y
          startPointer = mapToItem(floating.contentItem, mouse.x, mouse.y)
        }
        onPositionChanged: function(mouse) {
          if (!pressed) return
          var pointer = mapToItem(floating.contentItem, mouse.x, mouse.y)
          cardX = Math.max(0, Math.min(floating.width - card.width, startCardX + pointer.x - startPointer.x))
          cardY = Math.max(0, Math.min(floating.height - card.height, startCardY + pointer.y - startPointer.y))
          positioned = true
        }
      }

      HoverHandler {
        id: cardHover
        onHoveredChanged: {
          if (hovered) floating.requestQueue()
          else {
            if (floating.queuePendingSignature === floating.currentQueueSignature()) {
              floating.queueLoading = false
              queueLoadingTimer.stop()
              floating.queuePendingSignature = ""
            }
          }
        }
      }
    }
  }
}
