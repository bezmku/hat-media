import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Services.Mpris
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
  readonly property var sourcePlayers: mediaService ? mediaService.sourcePlayers : []
  readonly property var playbackStream: mediaService && activePlayer
    ? mediaService.playbackStreamForPlayer(activePlayer) : null
  readonly property bool hasMedia: mediaService ? !!mediaService.hasMedia : false
  readonly property bool workspaceHasWindow: mediaService ? !!mediaService.workspaceHasWindow : true
  readonly property bool hiddenByUser: mediaService ? !!mediaService.hiddenByUser : false
  property bool localFloatingForced: false
  property bool localExternalLyricsLookupEnabled: false
  readonly property bool hasServiceFloating: !!(mediaService && typeof mediaService.toggleFloating === "function")
  readonly property bool hasServiceExternalLyricsPref: !!(mediaService
    && typeof mediaService.setExternalLyricsLookupEnabled === "function")
  readonly property bool floatingForcedByUser: hasServiceFloating ? !!mediaService.floatingForcedByUser : localFloatingForced
  readonly property bool externalLyricsLookupEnabled: hasServiceExternalLyricsPref
    ? !!mediaService.externalLyricsLookupEnabled : localExternalLyricsLookupEnabled
  readonly property bool floatingVisible: hasMedia && !hiddenByUser
    && (!workspaceHasWindow || floatingForcedByUser)

  function toggleFloatingCard() {
    if (hasServiceFloating) mediaService.toggleFloating()
    else localFloatingForced = !localFloatingForced
  }

  function setExternalLyricsLookupEnabled(enabled) {
    if (hasServiceExternalLyricsPref) mediaService.setExternalLyricsLookupEnabled(enabled)
    else localExternalLyricsLookupEnabled = !!enabled
  }

  function adjustPlayerVolume(delta) {
    if (mediaService && typeof mediaService.adjustStreamVolume === "function") {
      mediaService.adjustStreamVolume(delta)
      return
    }
    setPlayerVolume(streamVolume + Number(delta || 0))
  }

  function setPlayerVolume(value) {
    if (mediaService && typeof mediaService.setStreamVolume === "function") {
      mediaService.setStreamVolume(value)
      return
    }
    var clamped = MediaModel.clampVolume(value)
    if (playbackStream && playbackStream.audio) {
      playbackStream.audio.volume = clamped
      if (clamped > 0 && playbackStream.audio.muted) playbackStream.audio.muted = false
    } else if (activePlayer && activePlayer.volumeSupported) {
      activePlayer.volume = clamped
    }
  }

  function togglePlayerMute() {
    if (mediaService && typeof mediaService.toggleStreamMute === "function") {
      mediaService.toggleStreamMute()
      return
    }
    if (playbackStream && playbackStream.audio) {
      playbackStream.audio.muted = !playbackStream.audio.muted
    } else if (activePlayer && activePlayer.volumeSupported) {
      activePlayer.volume = activePlayer.volume > 0 ? 0 : 1
    }
  }

  function togglePlayerShuffle() {
    if (mediaService && typeof mediaService.toggleShuffle === "function") {
      mediaService.toggleShuffle()
      return
    }
    if (activePlayer && activePlayer.shuffleSupported)
      activePlayer.shuffle = !activePlayer.shuffle
  }

  function cyclePlayerLoop() {
    if (mediaService && typeof mediaService.cycleLoop === "function") {
      mediaService.cycleLoop()
      return
    }
    if (activePlayer && activePlayer.loopSupported) {
      if (activePlayer.loopState === MprisLoopState.None) activePlayer.loopState = MprisLoopState.Playlist
      else if (activePlayer.loopState === MprisLoopState.Playlist) activePlayer.loopState = MprisLoopState.Track
      else activePlayer.loopState = MprisLoopState.None
    }
  }
  readonly property bool playing: activePlayer ? !!activePlayer.isPlaying : false
  readonly property string title: activePlayer ? String(activePlayer.trackTitle || "").slice(0, 512) : ""
  readonly property string artist: activePlayer ? String(activePlayer.trackArtist || "").slice(0, 256) : ""
  readonly property var lyricsQuery: MediaModel.lyricsQueryForPlayer(activePlayer)
  readonly property string lyricsSignature: lyricsQuery
    ? [lyricsQuery.artist, lyricsQuery.title, lyricsQuery.album, String(lyricsQuery.duration || 0)].join("\u001f")
    : ""
  readonly property string playerLyrics: MediaModel.lyricsForPlayer(activePlayer)
  readonly property string lyrics: playerLyrics || floating.externalLyrics
  readonly property bool lyricsLoading: floating.lyricsLoading
  readonly property bool allowLocalArt: setting("allowLocalArt", true)
  readonly property string artUrl: MediaModel.safeArtSource(activePlayer ? activePlayer.trackArtUrl : "", allowLocalArt)
  readonly property string playIcon: playing ? "󰏤" : "󰐊"
  readonly property color foreground: root.bar ? root.bar.barForeground : Commons.Color.foreground
  readonly property color accent: Commons.Color.accent
  readonly property string fontFamily: root.bar ? root.bar.fontFamily : Style.font.family
  readonly property int controlSize: Math.min(Style.space(26), barSize - Style.space(4))
  readonly property int coverSize: Math.min(Style.space(22), barSize - Style.space(4))
  readonly property int labelWidth: Math.min(Style.space(150), trackLabel.implicitWidth)

  readonly property real trackDurationSeconds: {
    if (!activePlayer) return 0
    var rawLen = activePlayer.length !== undefined ? activePlayer.length : activePlayer.trackLength
    return MediaModel.mprisSeconds(rawLen, rawLen)
  }
  readonly property bool canSeek: !!(activePlayer && activePlayer.canSeek && trackDurationSeconds > 0)
  readonly property bool shuffleSupported: !!(activePlayer && activePlayer.shuffleSupported)
  readonly property bool shuffleEnabled: !!(activePlayer && activePlayer.shuffle)
  readonly property bool loopSupported: !!(activePlayer && activePlayer.loopSupported)
  readonly property int loopState: activePlayer && activePlayer.loopState !== undefined
    ? activePlayer.loopState : MprisLoopState.None
  readonly property bool volumeSupported: (!!playbackStream && !!playbackStream.audio)
    || (!!activePlayer && !!activePlayer.volumeSupported)
  readonly property real streamVolume: {
    if (playbackStream && playbackStream.audio)
      return MediaModel.clampVolume(playbackStream.audio.volume)
    if (activePlayer && activePlayer.volumeSupported)
      return MediaModel.clampVolume(activePlayer.volume)
    return 1
  }
  readonly property bool streamMuted: {
    if (playbackStream && playbackStream.audio) return !!playbackStream.audio.muted
    if (activePlayer && activePlayer.volumeSupported) return activePlayer.volume <= 0
    return false
  }
  readonly property string volumeGlyph: {
    if (streamMuted || streamVolume <= 0.01) return "󰖁"
    if (streamVolume < 0.5) return "󰖀"
    return "󰕾"
  }

  function playerGlyph(player) {
    var kind = MediaModel.playerKind(player)
    if (kind === "spotify") return "󰓇"
    if (kind === "chromium") return "󰗃"
    return "󰝚"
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
    return MediaModel.safeArtSource(track.artUrl, allowLocalArt)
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
    color: hover.hovered
      ? Util.alpha(root.accent, 0.22)
      : (root.playing ? Util.alpha(root.accent, 0.11) : Util.alpha(root.foreground, 0.07))
    border.width: 1
    border.color: hover.hovered || root.floatingForcedByUser
      ? Util.alpha(root.accent, 0.56)
      : Util.alpha(root.foreground, 0.14)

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
    spacing: Style.space(5)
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
        text: root.playerGlyph(root.activePlayer)
        color: Util.alpha(root.foreground, 0.72)
        font.family: root.fontFamily
        font.pixelSize: Style.font.body
        visible: root.artUrl === ""
      }

      Rectangle {
        visible: root.floatingForcedByUser
        width: Style.space(6)
        height: width
        radius: width / 2
        color: root.accent
        border.width: 1
        border.color: Commons.Color.background
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: Style.space(1)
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
      height: Style.space(16)
      anchors.verticalCenter: parent.verticalCenter
      color: Util.alpha(root.foreground, 0.16)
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

  WheelHandler {
    enabled: root.hasMedia && !root.hiddenByUser && root.volumeSupported
    onWheel: function(event) {
      var delta = event.angleDelta.y > 0 ? 0.05 : -0.05
      root.adjustPlayerVolume(delta)
      event.accepted = true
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
    acceptedButtons: Qt.RightButton | Qt.MiddleButton
    z: 2
    onClicked: function(mouse) {
      if (!root.hasMedia || !root.mediaService) return
      if (mouse.button === Qt.MiddleButton) {
        root.mediaService.switchSource(1, true, true)
        return
      }
      if (mouse.button === Qt.RightButton) {
        root.toggleFloatingCard()
      }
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
    screen: cardScreen
    shownKeyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "hat-media-floating"
    mask: Region { item: root.floatingVisible ? card : null }

    property bool windowOpen: false
    property var previousActiveToplevel: ToplevelManager.activeToplevel
    property var cardScreen: null
    property bool autoPositioned: false
    property var autoPositionedToplevel: null
    property real autoX: 0
    property real autoY: 0
    property bool entered: false
    property bool contentEntered: false
    property real audioLevel: 0
    property bool sourceSwitcherOpen: false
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

    property bool localLyricsShown: true
    readonly property bool hasServiceLyricsPref: !!(root.mediaService && typeof root.mediaService.setLyricsShown === "function")
    readonly property bool lyricsShown: hasServiceLyricsPref ? !!root.mediaService.lyricsShown : localLyricsShown
    readonly property bool externalLyricsLookupEnabled: root.externalLyricsLookupEnabled
    readonly property bool externalLyricsSettingVisible: externalLyricsLookupEnabled
      || (!root.playerLyrics && !!root.lyricsQuery)

    property string externalLyrics: ""
    property var externalSyncedLyrics: []
    property int lyricLineIndex: -1
    property real trackPositionSeconds: 0
    property real lyricsPositionSeconds: 0
    property bool lyricsLoading: false
    property string lyricsLoadedSignature: ""
    property string lyricsPendingSignature: ""
    property string lyricsErrorKey: ""
    property int lyricsRetryCount: 0
    property bool lyricsUserScrolling: false
    property real lyricsOffsetSeconds: 0
    property bool lyricsOffsetTouched: false
    property int lyricsMatchIndex: 0
    property int lyricsMatchCount: 0
    property string lyricsSourceLabel: ""
    property real lyricsObservedPosition: 0
    property double lyricsObservedAtMs: 0
    property bool scrubbing: false
    property real scrubRatio: 0

    readonly property bool queueHasContent: queueLoading || queueTracks.length > 0 || queueMessageKey !== ""
    readonly property bool queueExpanded: (queueHover.hovered || cardHover.hovered)
      && queueHasContent
    readonly property bool hasSyncedLyrics: externalSyncedLyrics.length > 0
    readonly property bool lyricsHasContent: root.playerLyrics !== "" || externalLyrics !== "" || hasSyncedLyrics
    readonly property int lyricsPanelUnits: lyricsShown
      ? (hasSyncedLyrics ? 216 : (lyricsHasContent || lyricsLoading || lyricsErrorKey !== ""
        || externalLyricsSettingVisible ? 168 : 96))
      : 0

    function updateAudioLevel(peak) {
      var level = peak > 0
        ? Math.max(0, Math.min(1, (60 * Math.log(peak) / Math.LN10 + 45) / 30))
        : 0
      audioLevel = level > audioLevel ? level : audioLevel + (level - audioLevel) * 0.18
    }

    function canLookupExternalLyrics() {
      return externalLyricsLookupEnabled && root.floatingVisible && windowOpen && lyricsShown
    }

    function stopExternalLyricsLookup(clearResults) {
      lyricsRequestTimer.stop()
      lyricsRefreshTimer.stop()
      lyricsRetryTimer.stop()
      if (lyricsProcess.running) lyricsProcess.running = false
      lyricsPendingSignature = ""
      lyricsLoading = false
      lyricsRetryCount = 0
      if (!clearResults) return
      externalLyrics = ""
      externalSyncedLyrics = []
      lyricLineIndex = -1
      lyricsLoadedSignature = ""
      lyricsErrorKey = ""
      lyricsSourceLabel = ""
      lyricsMatchIndex = 0
      lyricsMatchCount = 0
    }

    function moveToInactiveWindow(toplevel) {
      if (!toplevel) return false

      var hyprlandWindow = toplevel.HyprlandToplevel.handle
      if (!hyprlandWindow) return false
      var workspace = hyprlandWindow.workspace
      var activeWorkspace = Hyprland.focusedWorkspace
      if (workspace && activeWorkspace && workspace.id !== activeWorkspace.id) return false

      var geometry = hyprlandWindow.lastIpcObject
      var at = geometry ? geometry.at : null
      var size = geometry ? geometry.size : null
      if (!at || !size || at.length !== 2 || size.length !== 2) return false

      var screens = toplevel.screens || []
      var monitor = hyprlandWindow.monitor
      var targetScreen = null
      if (monitor) {
        for (var i = 0; i < screens.length; i++) {
          if (screens[i].name === monitor.name) {
            targetScreen = screens[i]
            break
          }
        }
      }
      if (!targetScreen && screens.length > 0) {
        targetScreen = screens[0]
        monitor = Hyprland.monitorFor(targetScreen)
      }
      if (!targetScreen || !monitor) return false

      var x = Number(at[0]) - monitor.x + (Number(size[0]) - card.width) / 2
      var y = Number(at[1]) - monitor.y + Style.space(16)
      if (!Number.isFinite(x) || !Number.isFinite(y)) return false

      cardScreen = targetScreen
      autoX = Math.max(0, Math.min(Math.max(0, targetScreen.width - card.width), x))
      autoY = Math.max(0, Math.min(Math.max(0, targetScreen.height - card.height), y))
      autoPositioned = true
      autoPositionedToplevel = toplevel
      return true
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
      resetLyricsForTrackChange()
      if (cardHover.hovered || root.floatingVisible) {
        if (spotifyActionProcess.running) {
          queueMessageKey = "queue.starting"
          return
        }
        queueLoading = true
        queueLoadingTimer.restart()
        requestQueue()
      }
    }

    function resetLyricsForTrackChange() {
      externalLyrics = ""
      externalSyncedLyrics = []
      lyricLineIndex = -1
      trackPositionSeconds = 0
      lyricsPositionSeconds = 0
      lyricsObservedPosition = 0
      lyricsObservedAtMs = 0
      lyricsLoadedSignature = ""
      lyricsErrorKey = ""
      lyricsRetryCount = 0
      lyricsUserScrolling = false
      lyricsOffsetSeconds = 0
      lyricsOffsetTouched = false
      lyricsMatchIndex = 0
      lyricsMatchCount = 0
      lyricsSourceLabel = ""
      lyricsRetryTimer.stop()

      // Avoid wiping an active lookup that already started for the new signature.
      if (canLookupExternalLyrics() && lyricsProcess.running
          && lyricsPendingSignature === root.lyricsSignature && root.lyricsSignature !== "") {
        lyricsLoading = true
        return
      }
      if (lyricsProcess.running) lyricsProcess.running = false
      lyricsPendingSignature = ""
      lyricsLoading = false
      lyricsRequestTimer.stop()
      if (canLookupExternalLyrics()) lyricsRefreshTimer.restart()
    }

    function syncPlaybackPosition(forceSeek) {
      var p = root.activePlayer
      var rawPos = p ? (p.position !== undefined ? p.position : p.trackPosition) : 0
      var rawLen = p ? (p.length !== undefined ? p.length : p.trackLength) : 0
      var pos = MediaModel.mprisSeconds(rawPos, rawLen)
      var now = Date.now()
      var effective = pos

      if (forceSeek || lyricsObservedAtMs <= 0 || !root.playing) {
        lyricsObservedPosition = pos
        lyricsObservedAtMs = now
        effective = pos
      } else {
        var elapsed = Math.max(0, (now - lyricsObservedAtMs) / 1000)
        var predicted = lyricsObservedPosition + elapsed
        if (Math.abs(pos - predicted) > 1.5) {
          lyricsObservedPosition = pos
          lyricsObservedAtMs = now
          effective = pos
        } else {
          effective = predicted
          if (Math.abs(pos - lyricsObservedPosition) > 0.01) {
            lyricsObservedPosition = pos
            lyricsObservedAtMs = now
          }
        }
      }

      if (root.trackDurationSeconds > 0)
        effective = Math.min(root.trackDurationSeconds, Math.max(0, effective))
      trackPositionSeconds = effective
      lyricsPositionSeconds = effective

      if (!hasSyncedLyrics) return
      // Positive offset delays lyrics (useful when lyrics are ahead of audio).
      var idx = MediaModel.currentSyncedLyricIndex(externalSyncedLyrics, effective - lyricsOffsetSeconds)
      if (idx !== lyricLineIndex) {
        lyricLineIndex = idx
        if (lyricsList.visible && !lyricsUserScrolling) lyricsList.positionViewAtIndex(Math.max(0, idx), ListView.Center)
      } else if (forceSeek && lyricsList.visible && idx >= 0 && !lyricsUserScrolling) {
        lyricsList.positionViewAtIndex(idx, ListView.Center)
      }
    }

    function seekToSeconds(seconds) {
      if (!root.activePlayer || !root.canSeek) return
      var clamped = Math.max(0, Math.min(root.trackDurationSeconds, Number(seconds) || 0))
      var didSeek = false
      if (root.mediaService && typeof root.mediaService.seekTo === "function") {
        didSeek = root.mediaService.seekTo(clamped)
      } else {
        var rawPos = root.activePlayer.position !== undefined ? root.activePlayer.position : root.activePlayer.trackPosition
        var rawLen = root.activePlayer.length !== undefined ? root.activePlayer.length : root.activePlayer.trackLength
        var current = MediaModel.mprisSeconds(rawPos, rawLen)
        root.activePlayer.seek(clamped - current)
        didSeek = true
      }
      if (didSeek) {
        lyricsObservedPosition = clamped
        lyricsObservedAtMs = Date.now()
        trackPositionSeconds = clamped
        lyricsPositionSeconds = clamped
        if (hasSyncedLyrics) {
          var idx = MediaModel.currentSyncedLyricIndex(externalSyncedLyrics, clamped - lyricsOffsetSeconds)
          lyricLineIndex = idx
          if (lyricsList.visible && idx >= 0) lyricsList.positionViewAtIndex(idx, ListView.Center)
        }
      }
    }

    function saveCurrentOffset() {
      var q = root.lyricsQuery
      if (!q || !q.title) return
      var provider = String(Qt.resolvedUrl("lyrics_provider.py")).replace(/^file:\/\//, "")
      lyricsOffsetProcess.command = [
        "python3",
        provider,
        "set-offset",
        q.title || "",
        q.artist || "",
        q.album || "",
        String(q.duration || 0),
        String(Math.round(lyricsOffsetSeconds * 100) / 100)
      ]
      lyricsOffsetProcess.running = true
    }

    function adjustOffset(delta) {
      lyricsOffsetTouched = true
      if (delta === 0) lyricsOffsetSeconds = 0
      else lyricsOffsetSeconds = Math.max(-30, Math.min(30, Math.round((lyricsOffsetSeconds + delta) * 10) / 10))
      syncPlaybackPosition(true)
      lyricsOffsetSaveTimer.restart()
    }

    function cycleLyricsMatch() {
      if (!canLookupExternalLyrics()) return
      if (lyricsMatchCount <= 1 && lyricsProcess.running) return
      lyricsMatchIndex = lyricsMatchCount > 0 ? (lyricsMatchIndex + 1) % lyricsMatchCount : lyricsMatchIndex + 1
      lyricsRetryCount = 0
      lyricsRetryTimer.stop()
      lyricsRequestTimer.stop()
      lyricsLoadedSignature = ""
      lyricsPendingSignature = ""
      lyricsErrorKey = ""
      if (lyricsProcess.running) lyricsProcess.running = false
      requestLyrics(true)
    }

    function retryLyricsNow() {
      if (!canLookupExternalLyrics()) return
      lyricsRetryCount = 0
      lyricsMatchIndex = 0
      lyricsRetryTimer.stop()
      lyricsRequestTimer.stop()
      lyricsLoadedSignature = ""
      lyricsPendingSignature = ""
      lyricsErrorKey = ""
      if (lyricsProcess.running) lyricsProcess.running = false
      requestLyrics(true)
    }

    function requestLyrics(force) {
      if (!root.floatingVisible || !windowOpen || !lyricsShown) {
        stopExternalLyricsLookup(false)
        return
      }
      if (root.playerLyrics) {
        externalLyrics = ""
        externalSyncedLyrics = []
        lyricLineIndex = -1
        lyricsErrorKey = ""
        lyricsLoading = false
        lyricsPendingSignature = ""
        lyricsSourceLabel = strings.t("lyrics.sourceMpris")
        lyricsMatchIndex = 0
        lyricsMatchCount = 0
        lyricsRetryCount = 0
        lyricsRetryTimer.stop()
        if (lyricsProcess.running) lyricsProcess.running = false
        return
      }
      if (!root.lyricsQuery || !root.lyricsSignature) {
        externalLyrics = ""
        externalSyncedLyrics = []
        lyricLineIndex = -1
        lyricsErrorKey = ""
        lyricsLoading = false
        lyricsPendingSignature = ""
        lyricsSourceLabel = ""
        lyricsMatchIndex = 0
        lyricsMatchCount = 0
        lyricsRetryCount = 0
        lyricsRetryTimer.stop()
        if (lyricsProcess.running) lyricsProcess.running = false
        return
      }
      if (!externalLyricsLookupEnabled) {
        stopExternalLyricsLookup(false)
        lyricsErrorKey = ""
        return
      }
      if (!force && root.lyricsSignature === lyricsLoadedSignature) {
        syncPlaybackPosition(true)
        return
      }
      if (lyricsProcess.running) return
      if (!force && root.lyricsSignature === lyricsPendingSignature) return

      var q = root.lyricsQuery
      lyricsRetryTimer.stop()
      lyricsPendingSignature = root.lyricsSignature
      lyricsErrorKey = ""
      lyricsLoading = true
      lyricsRequestTimer.restart()
      var provider = String(Qt.resolvedUrl("lyrics_provider.py")).replace(/^file:\/\//, "")
      lyricsProcess.command = [
        "python3",
        provider,
        "lookup",
        q.title || "",
        q.artist || "",
        q.album || "",
        String(q.duration || 0),
        String(lyricsMatchIndex)
      ]
      lyricsProcess.running = true
    }

    function finishQueueRequest(hasQueue) {
      queuePendingSignature = ""
      queueLoading = false
      queueLoadingTimer.stop()
      if (hasQueue) queueLoadedSignature = currentQueueSignature()
      else queueLoadedSignature = ""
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
        finishQueueRequest(false)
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
      if (cardHover.hovered || root.floatingVisible) requestQueue()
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
      if (!MediaModel.isChromiumPlayer(root.activePlayer)) {
        finishQueueRequest(false)
        return
      }
      if (!MediaModel.isYouTubeSnapshotForCurrentTrack(raw, root.title, Date.now())) {
        if (!root.floatingVisible) finishQueueRequest(false)
        return
      }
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
        var hostPath = String(Qt.resolvedUrl("youtube_queue_host.py")).replace(/^file:\/\//, "")
        youtubeOpenProcess.command = [
          "python3",
          hostPath,
          "request",
          String(track.videoId),
          String(track.playlistId),
          String(track.playlistIndex)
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
          previousActiveToplevel = ToplevelManager.activeToplevel
          cardScreen = null
          autoPositioned = false
          autoPositionedToplevel = null
        }
        if (contentRevealed && !entered) entranceTimer.restart()
        syncPlaybackPosition(true)
        requestLyrics(false)
        requestQueue()
        return
      }

      sourceSwitcherOpen = false
      stopExternalLyricsLookup(false)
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
    onLyricsShownChanged: {
      if (lyricsShown) requestLyrics(false)
      else stopExternalLyricsLookup(false)
    }

    Connections {
      target: root
      function onFloatingVisibleChanged() { floating.syncVisibility() }
      function onActivePlayerChanged() { floating.resetQueueForTrackChange() }
      function onLyricsSignatureChanged() { floating.requestLyrics(false) }
      function onExternalLyricsLookupEnabledChanged() {
        if (root.externalLyricsLookupEnabled) floating.requestLyrics(false)
        else floating.stopExternalLyricsLookup(true)
      }
    }

    Connections {
      target: ToplevelManager
      function onActiveToplevelChanged() {
        var next = ToplevelManager.activeToplevel
        // Keep the card reachable when pointer focus enters the window it overlays.
        var cardWindowActivated = floating.autoPositioned
          && next === floating.autoPositionedToplevel
        if (floating.windowOpen && floating.previousActiveToplevel !== next && !cardWindowActivated)
          floating.moveToInactiveWindow(floating.previousActiveToplevel)
        floating.previousActiveToplevel = next
      }
    }

    Connections {
      target: root.activePlayer
      ignoreUnknownSignals: true
      function onTrackChanged() { floating.resetQueueForTrackChange() }
      function onPositionChanged() { if (!floating.scrubbing) floating.syncPlaybackPosition(false) }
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

    Timer {
      id: lyricsRequestTimer
      interval: 12000
      onTriggered: {
        if (!lyricsProcess.running) return
        if (!floating.canLookupExternalLyrics()) {
          floating.stopExternalLyricsLookup(false)
          return
        }
        lyricsProcess.running = false
        if (floating.lyricsPendingSignature === root.lyricsSignature) {
          floating.lyricsPendingSignature = ""
          floating.lyricsLoading = false
          if (floating.lyricsRetryCount < 3) {
            floating.lyricsRetryCount += 1
            floating.lyricsErrorKey = "lyrics.retrying"
            lyricsRetryTimer.interval = 1200 * floating.lyricsRetryCount
            lyricsRetryTimer.restart()
          } else {
            floating.lyricsErrorKey = "lyrics.failed"
          }
        }
      }
    }

    Timer {
      id: lyricsRefreshTimer
      interval: 350
      onTriggered: floating.requestLyrics(false)
    }

    Timer {
      id: lyricsRetryTimer
      interval: 1800
      onTriggered: floating.requestLyrics(true)
    }

    Timer {
      id: lyricsOffsetSaveTimer
      interval: 350
      onTriggered: floating.saveCurrentOffset()
    }

    Timer {
      id: playbackSyncTimer
      interval: floating.hasSyncedLyrics && floating.lyricsShown ? 250 : 500
      repeat: true
      running: root.floatingVisible && root.playing && !floating.scrubbing
      onTriggered: floating.syncPlaybackPosition(false)
      onRunningChanged: if (running) floating.syncPlaybackPosition(true)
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
        if (!MediaModel.isSpotifyPlayer(root.activePlayer)) {
          floating.finishQueueRequest(false)
          return
        }
        if (floating.currentQueueSignature() !== floating.spotifyQueueRequestSignature) {
          floating.finishQueueRequest(false)
          if (root.floatingVisible) floating.requestQueue()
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
        if (!MediaModel.isSpotifyPlayer(root.activePlayer)) {
          floating.queueLoading = false
          return
        }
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
        if (!MediaModel.isChromiumPlayer(root.activePlayer)) return
        floating.queueMessageKey = exitCode === 0 ? "" : "queue.playFailed"
        if (exitCode !== 0)
          console.warn("Could not request the selected YouTube queue item:",
            String(youtubeOpenError.text || "").slice(0, 256))
      }
    }

    Process {
      id: lyricsOffsetProcess
      onExited: function(exitCode) {
        if (exitCode !== 0) console.warn("Could not save lyric timing offset")
      }
    }

    Process {
      id: lyricsProcess
      stdout: StdioCollector { id: lyricsOutput; waitForEnd: true }
      stderr: StdioCollector { id: lyricsError; waitForEnd: true }
      onExited: function(exitCode) {
        lyricsRequestTimer.stop()
        if (!floating.canLookupExternalLyrics()) {
          floating.stopExternalLyricsLookup(false)
          return
        }
        var signature = floating.lyricsPendingSignature
        if (!signature || signature !== root.lyricsSignature) {
          floating.lyricsPendingSignature = ""
          floating.lyricsLoading = false
          if (floating.lyricsShown && root.lyricsSignature
              && root.lyricsSignature !== floating.lyricsLoadedSignature
              && !root.playerLyrics) {
            floating.requestLyrics(false)
          }
          return
        }
        floating.lyricsPendingSignature = ""
        floating.lyricsLoading = false

        var raw = String(lyricsOutput.text || "")
        var err = String(lyricsError.text || "")
        var data = MediaModel.parseLyricsProviderOutput(raw)

        if (exitCode !== 0) {
          console.warn("Lyrics request failed:", err.slice(0, 256))
          if (floating.lyricsRetryCount < 3) {
            floating.lyricsRetryCount += 1
            floating.lyricsErrorKey = "lyrics.retrying"
            lyricsRetryTimer.interval = 1200 * floating.lyricsRetryCount
            lyricsRetryTimer.restart()
          } else {
            floating.lyricsErrorKey = "lyrics.failed"
          }
          return
        }

        if (!floating.lyricsOffsetTouched && Number.isFinite(data.offset))
          floating.lyricsOffsetSeconds = data.offset

        if (data && data.error === "not_found") {
          floating.externalLyrics = ""
          floating.externalSyncedLyrics = []
          floating.lyricLineIndex = -1
          floating.lyricsSourceLabel = ""
          floating.lyricsMatchIndex = 0
          floating.lyricsMatchCount = 0
          floating.lyricsErrorKey = "lyrics.notFound"
          floating.lyricsLoadedSignature = signature
          floating.lyricsRetryCount = 0
          return
        }

        if (data && (data.error === "failed" || data.error === "bad_args" || String(data.error || "").indexOf("http_5") === 0)) {
          if (floating.lyricsRetryCount < 3) {
            floating.lyricsRetryCount += 1
            floating.lyricsErrorKey = "lyrics.retrying"
            lyricsRetryTimer.interval = 1200 * floating.lyricsRetryCount
            lyricsRetryTimer.restart()
          } else {
            floating.lyricsErrorKey = "lyrics.failed"
          }
          return
        }

        if (data && data.instrumental) {
          floating.externalLyrics = ""
          floating.externalSyncedLyrics = []
          floating.lyricLineIndex = -1
          floating.lyricsSourceLabel = strings.t("lyrics.sourceLrclib")
          floating.lyricsMatchIndex = data.matchIndex || 0
          floating.lyricsMatchCount = data.matchCount || 0
          floating.lyricsErrorKey = "lyrics.instrumental"
          floating.lyricsLoadedSignature = signature
          floating.lyricsRetryCount = 0
          return
        }

        if (data && (data.plain || (data.synced && data.synced.length > 0))) {
          floating.externalLyrics = data.plain || ""
          floating.externalSyncedLyrics = data.synced || []
          floating.lyricLineIndex = -1
          floating.lyricsSourceLabel = strings.t("lyrics.sourceLrclib")
          floating.lyricsMatchIndex = data.matchIndex || 0
          floating.lyricsMatchCount = data.matchCount || 0
          floating.lyricsErrorKey = ""
          floating.lyricsLoadedSignature = signature
          floating.lyricsRetryCount = 0
          floating.syncPlaybackPosition(true)
          return
        }

        if (floating.lyricsRetryCount < 2) {
          floating.lyricsRetryCount += 1
          floating.lyricsErrorKey = "lyrics.retrying"
          lyricsRetryTimer.interval = 1200 * floating.lyricsRetryCount
          lyricsRetryTimer.restart()
          return
        }
        floating.externalLyrics = ""
        floating.externalSyncedLyrics = []
        floating.lyricLineIndex = -1
        floating.lyricsSourceLabel = ""
        floating.lyricsMatchIndex = 0
        floating.lyricsMatchCount = 0
        floating.lyricsErrorKey = "lyrics.notFound"
        floating.lyricsLoadedSignature = signature
        floating.lyricsRetryCount = 0
      }
    }

    Rectangle {
      id: card
      readonly property int pad: Style.space(14)
      readonly property bool hasServicePos: !!(root.mediaService && typeof root.mediaService.setCardPosition === "function")
      property bool localPositioned: false
      property real localCardX: 0
      property real localCardY: 0
      readonly property bool isPositioned: hasServicePos ? !!root.mediaService.cardPositioned : localPositioned
      readonly property real savedX: hasServicePos ? Number(root.mediaService.cardX || 0) : localCardX
      readonly property real savedY: hasServicePos ? Number(root.mediaService.cardY || 0) : localCardY
      readonly property real persistedX: isPositioned
        ? Math.max(0, Math.min(Math.max(0, floating.width - width), savedX))
        : Math.max(Style.space(16), floating.width - width - Style.space(48))
      readonly property real persistedY: isPositioned
        ? Math.max(0, Math.min(Math.max(0, floating.height - height), savedY))
        : Style.space(48)
      readonly property real displayedX: floating.autoPositioned ? floating.autoX : persistedX
      readonly property real displayedY: floating.autoPositioned ? floating.autoY : persistedY

      width: Style.space(376)
      height: contentColumn.implicitHeight + pad * 2
      x: drag.dragging ? drag.liveX : displayedX
      y: drag.dragging ? drag.liveY : displayedY
      radius: Style.space(20)
      color: Util.alpha(Commons.Color.background, cardHover.hovered ? 0.985 : 0.965)
      border.width: 1
      border.color: Util.alpha(root.accent, cardHover.hovered ? 0.60 : 0.34)
      opacity: floating.entered ? 1 : 0
      scale: floating.entered ? 1 : 0.96
      transformOrigin: Item.Center

      Behavior on opacity {
        NumberAnimation { duration: Style.duration(floating.entered ? 220 : 140); easing.type: Easing.OutCubic }
      }
      Behavior on scale {
        NumberAnimation { duration: Style.duration(floating.entered ? 220 : 140); easing.type: Easing.OutCubic }
      }
      Behavior on height {
        NumberAnimation { duration: Style.duration(190); easing.type: Easing.OutCubic }
      }
      Behavior on x {
        enabled: !drag.dragging
        NumberAnimation { duration: Style.duration(190); easing.type: Easing.OutCubic }
      }
      Behavior on y {
        enabled: !drag.dragging
        NumberAnimation { duration: Style.duration(190); easing.type: Easing.OutCubic }
      }
      Behavior on color {
        ColorAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic }
      }
      Behavior on border.color {
        ColorAnimation { duration: Style.duration(160); easing.type: Easing.OutCubic }
      }

      transform: Translate {
        y: floating.entered ? 0 : Style.space(22)
        Behavior on y {
          NumberAnimation {
            duration: Style.duration(floating.entered ? 220 : 140)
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
          GradientStop { position: 0; color: Util.alpha(root.accent, 0.08) }
          GradientStop { position: 0.45; color: "transparent" }
        }
      }

      Rectangle {
        x: Style.space(24)
        y: Style.space(1)
        width: parent.width - Style.space(48)
        height: Style.space(1)
        radius: height / 2
        opacity: floating.entered ? (cardHover.hovered ? 0.85 : 0.50) : 0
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
        id: contentColumn
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: card.pad
        spacing: Style.space(10)

        Item {
          id: dragHeader
          width: parent.width
          height: Style.space(26)

          Rectangle {
            id: sourcePill
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            height: Style.space(24)
            width: Math.min(Style.space(176), sourcePillRow.implicitWidth + Style.space(14))
            radius: height / 2
            color: sourcePillMouse.containsMouse || floating.sourceSwitcherOpen
              ? Util.alpha(root.accent, 0.18)
              : Util.alpha(Commons.Color.foreground, 0.06)
            Behavior on color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }

            Row {
              id: sourcePillRow
              anchors.centerIn: parent
              spacing: Style.space(6)

              Text {
                textFormat: Text.PlainText
                text: root.playerGlyph(root.activePlayer)
                color: root.accent
                font.family: root.fontFamily
                font.pixelSize: Style.font.bodySmall
                anchors.verticalCenter: parent.verticalCenter
              }

              Text {
                textFormat: Text.PlainText
                text: MediaModel.playerDisplayName(root.activePlayer) || strings.t("header.nowPlaying")
                color: Commons.Color.foreground
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
                elide: Text.ElideRight
                width: Math.min(implicitWidth, Style.space(104))
                anchors.verticalCenter: parent.verticalCenter
              }

              Rectangle {
                width: Style.space(5)
                height: width
                radius: width / 2
                color: root.playing ? root.accent : Util.alpha(Commons.Color.foreground, 0.35)
                anchors.verticalCenter: parent.verticalCenter

                SequentialAnimation on opacity {
                  running: root.playing && Style.duration(850) > 0
                  loops: Animation.Infinite
                  NumberAnimation { to: 0.35; duration: Style.duration(425); easing.type: Easing.InOutSine }
                  NumberAnimation { to: 1; duration: Style.duration(425); easing.type: Easing.InOutSine }
                }
              }

              Text {
                visible: root.sourcePlayers.length > 1
                textFormat: Text.PlainText
                text: Commons.I18n.formatNumber(root.sourcePlayers.length) + " 󰅀"
                color: Util.alpha(Commons.Color.foreground, 0.65)
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                anchors.verticalCenter: parent.verticalCenter
              }
            }

            MouseArea {
              id: sourcePillMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: root.sourcePlayers.length > 1 ? Qt.PointingHandCursor : Qt.ArrowCursor
              onClicked: if (root.sourcePlayers.length > 1) floating.sourceSwitcherOpen = !floating.sourceSwitcherOpen
            }
          }

          Text {
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: "󰇜"
            color: Util.alpha(Commons.Color.foreground, drag.containsMouse ? 0.55 : 0.22)
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            Behavior on color { ColorAnimation { duration: Style.duration(120) } }
          }

          Row {
            id: headerActions
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(2)

            MediaButton {
              width: Style.space(26)
              height: Style.space(26)
              glyphText: "󰎇"
              iconColor: Commons.Color.foreground
              dimColor: Util.alpha(Commons.Color.foreground, 0.68)
              fontFamily: root.fontFamily
              fontPixelSize: Style.font.body
              canAct: true
              prominent: floating.lyricsShown
              revealed: true
              onClicked: {
                if (floating.hasServiceLyricsPref) root.mediaService.setLyricsShown(!floating.lyricsShown)
                else floating.localLyricsShown = !floating.localLyricsShown
              }
            }

            MediaButton {
              width: Style.space(26)
              height: Style.space(26)
              glyphText: "󰈉"
              iconColor: Commons.Color.foreground
              dimColor: Util.alpha(Commons.Color.foreground, 0.68)
              fontFamily: root.fontFamily
              fontPixelSize: Style.font.body
              canAct: true
              revealed: true
              onClicked: {
                if (root.hasServiceFloating) root.mediaService.hideFloating()
                else root.localFloatingForced = false
                if (root.mediaService) root.mediaService.hideWidget()
              }
            }
          }
        }

        Column {
          id: sourceSwitcherPanel
          width: parent.width
          spacing: Style.space(4)
          visible: floating.sourceSwitcherOpen && root.sourcePlayers.length > 1

          Repeater {
            model: root.sourcePlayers

            delegate: Rectangle {
              required property var modelData
              readonly property string key: MediaModel.playerKey(modelData)
              readonly property bool selected: root.activePlayer && MediaModel.playerKey(root.activePlayer) === key
              width: sourceSwitcherPanel.width
              height: Style.space(32)
              radius: Style.space(10)
              color: selected
                ? Util.alpha(root.accent, 0.16)
                : (switchRowMouse.containsMouse ? Util.alpha(Commons.Color.foreground, 0.08) : Util.alpha(Commons.Color.foreground, 0.035))

              Row {
                anchors.fill: parent
                anchors.leftMargin: Style.space(10)
                anchors.rightMargin: Style.space(10)
                spacing: Style.space(8)

                Text {
                  textFormat: Text.PlainText
                  text: root.playerGlyph(modelData)
                  color: selected ? root.accent : Util.alpha(Commons.Color.foreground, 0.72)
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                  anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                  textFormat: Text.PlainText
                  text: MediaModel.playerDisplayName(modelData)
                  color: Commons.Color.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  font.bold: true
                  anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                  textFormat: Text.PlainText
                  text: modelData && modelData.trackTitle ? String(modelData.trackTitle).slice(0, 128) : ""
                  color: Util.alpha(Commons.Color.foreground, 0.62)
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  elide: Text.ElideRight
                  width: parent.width - Style.space(118)
                  anchors.verticalCenter: parent.verticalCenter
                }

                Rectangle {
                  visible: !!(modelData && modelData.isPlaying)
                  width: Style.space(6)
                  height: width
                  radius: width / 2
                  color: root.accent
                  anchors.verticalCenter: parent.verticalCenter
                }
              }

              MouseArea {
                id: switchRowMouse
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  if (root.mediaService) root.mediaService.selectPlayer(key)
                  floating.sourceSwitcherOpen = false
                }
              }
            }
          }
        }

        Item {
          id: mediaRow
          width: parent.width
          height: Style.space(72)

          Rectangle {
            visible: root.playing && root.artUrl !== ""
            width: Style.space(76)
            height: Style.space(76)
            radius: Style.space(18)
            anchors.centerIn: artCard
            color: Util.alpha(root.accent, 0.16)
            opacity: floating.contentEntered ? 0.85 : 0
            Behavior on opacity { NumberAnimation { duration: Style.duration(220); easing.type: Easing.OutCubic } }
          }

          Rectangle {
            id: artCard
            width: Style.space(72)
            height: Style.space(72)
            radius: Style.space(14)
            clip: true
            color: Util.alpha(Commons.Color.foreground, 0.08)
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter

            Image {
              anchors.fill: parent
              source: root.artUrl
              sourceSize: Qt.size(192, 192)
              fillMode: Image.PreserveAspectCrop
              asynchronous: true
              cache: false
              visible: root.artUrl !== ""
              opacity: status === Image.Ready && floating.contentEntered ? 1 : 0
              scale: floating.contentEntered ? 1 : 0.95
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
              text: root.playerGlyph(root.activePlayer)
              color: Util.alpha(Commons.Color.foreground, 0.62)
              font.family: root.fontFamily
              font.pixelSize: Style.font.displayLarge
              visible: root.artUrl === ""
            }
          }

          Column {
            anchors.left: artCard.right
            anchors.right: parent.right
            anchors.leftMargin: Style.space(14)
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(4)
            opacity: floating.contentEntered ? 1 : 0
            clip: true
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
              text: root.title || strings.t("player.nothingPlaying")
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
              height: Style.space(16)
              spacing: Style.space(3)

              Repeater {
                model: 12

                delegate: Rectangle {
                  id: waveBar
                  required property int index

                  property real motion: 0
                  readonly property real wave: root.playing
                    ? 0.14 + 0.86 * Math.abs(Math.sin(index * 0.72 + motion * Math.PI))
                    : 0

                  width: Style.space(4)
                  height: root.playing
                    ? Style.space(3 + 13 * wave * (0.72 + 0.28 * floating.audioLevel))
                    : Style.space(3)
                  radius: width / 2
                  color: root.playing
                    ? Util.alpha(root.accent, 0.62 + 0.38 * wave)
                    : Util.alpha(Commons.Color.foreground, 0.18)
                  anchors.bottom: parent.bottom

                  Behavior on height {
                    NumberAnimation { duration: Style.duration(90); easing.type: Easing.OutCubic }
                  }
                  Behavior on color {
                    ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic }
                  }

                  SequentialAnimation {
                    running: root.playing && floating.contentEntered && Style.duration(180) > 0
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
        }

        Item {
          id: progressSection
          width: parent.width
          height: Style.space(16)
          visible: root.trackDurationSeconds > 0

          readonly property real displayRatio: floating.scrubbing
            ? floating.scrubRatio
            : Math.max(0, Math.min(1, floating.trackPositionSeconds / Math.max(1, root.trackDurationSeconds)))

          Text {
            id: elapsedLabel
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: MediaModel.formatTime(progressSection.displayRatio * root.trackDurationSeconds)
            color: Util.alpha(Commons.Color.foreground, 0.54)
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }

          Item {
            id: progressTrack
            anchors.left: elapsedLabel.right
            anchors.right: totalLabel.left
            anchors.leftMargin: Style.space(8)
            anchors.rightMargin: Style.space(8)
            anchors.verticalCenter: parent.verticalCenter
            height: Style.space(14)

            Rectangle {
              anchors.left: parent.left
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              height: progressMouse.containsMouse || floating.scrubbing ? Style.space(5) : Style.space(3)
              radius: height / 2
              color: Util.alpha(Commons.Color.foreground, 0.12)
              Behavior on height { NumberAnimation { duration: Style.duration(100); easing.type: Easing.OutCubic } }

              Rectangle {
                anchors.left: parent.left
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: parent.width * progressSection.displayRatio
                radius: height / 2
                color: Util.alpha(root.accent, progressMouse.containsMouse || floating.scrubbing ? 0.95 : 0.78)
              }
            }

            Rectangle {
              visible: root.canSeek && (progressMouse.containsMouse || floating.scrubbing)
              width: Style.space(7)
              height: width
              radius: width / 2
              color: root.accent
              anchors.verticalCenter: parent.verticalCenter
              x: Math.max(0, Math.min(parent.width - width, parent.width * progressSection.displayRatio - width / 2))
            }

            MouseArea {
              id: progressMouse
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: root.canSeek ? Qt.PointingHandCursor : Qt.ArrowCursor
              onPressed: function(mouse) {
                if (!root.canSeek) return
                floating.scrubbing = true
                floating.scrubRatio = Math.max(0, Math.min(1, mouse.x / Math.max(1, width)))
              }
              onPositionChanged: function(mouse) {
                if (!floating.scrubbing) return
                floating.scrubRatio = Math.max(0, Math.min(1, mouse.x / Math.max(1, width)))
              }
              onReleased: {
                if (!floating.scrubbing) return
                var target = floating.scrubRatio * root.trackDurationSeconds
                floating.scrubbing = false
                floating.seekToSeconds(target)
              }
              onCanceled: floating.scrubbing = false
            }
          }

          Text {
            id: totalLabel
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: MediaModel.formatTime(root.trackDurationSeconds)
            color: Util.alpha(Commons.Color.foreground, 0.54)
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
          }
        }

        Item {
          id: controlsRow
          width: parent.width
          height: Style.space(36)

          Row {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(2)

            MediaButton {
              visible: root.shuffleSupported
              width: Style.space(26)
              height: Style.space(26)
              glyphText: "󰒝"
              iconColor: Commons.Color.foreground
              dimColor: Util.alpha(Commons.Color.foreground, 0.55)
              fontFamily: root.fontFamily
              fontPixelSize: Style.font.bodySmall
              canAct: root.shuffleSupported
              prominent: root.shuffleEnabled
              revealed: true
              onClicked: root.togglePlayerShuffle()
            }

            MediaButton {
              visible: root.loopSupported
              width: Style.space(26)
              height: Style.space(26)
              glyphText: root.loopState === MprisLoopState.Track ? "󰑘" : "󰑖"
              iconColor: Commons.Color.foreground
              dimColor: Util.alpha(Commons.Color.foreground, 0.55)
              fontFamily: root.fontFamily
              fontPixelSize: Style.font.bodySmall
              canAct: root.loopSupported
              prominent: root.loopState !== MprisLoopState.None
              revealed: true
              onClicked: root.cyclePlayerLoop()
            }
          }

          Row {
            id: actions
            anchors.centerIn: parent
            spacing: Style.space(6)

            MediaButton {
              width: Style.space(30)
              height: Style.space(30)
              anchors.verticalCenter: parent.verticalCenter
              glyphText: "󰒮"
              iconColor: Commons.Color.foreground
              dimColor: Util.alpha(Commons.Color.foreground, 0.64)
              fontFamily: root.fontFamily
              fontPixelSize: Style.font.body
              canAct: root.activePlayer && root.activePlayer.canGoPrevious
              revealed: true
              onClicked: if (root.mediaService) root.mediaService.runAction("previous", true)
            }

            MediaButton {
              width: Style.space(36)
              height: Style.space(36)
              anchors.verticalCenter: parent.verticalCenter
              glyphText: root.playIcon
              iconColor: Commons.Color.foreground
              dimColor: Util.alpha(Commons.Color.foreground, 0.64)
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
              anchors.verticalCenter: parent.verticalCenter
              glyphText: "󰒭"
              iconColor: Commons.Color.foreground
              dimColor: Util.alpha(Commons.Color.foreground, 0.64)
              fontFamily: root.fontFamily
              fontPixelSize: Style.font.body
              canAct: root.activePlayer && root.activePlayer.canGoNext
              revealed: true
              onClicked: if (root.mediaService) root.mediaService.runAction("next", true)
            }
          }

          Rectangle {
            id: volumePill
            visible: root.volumeSupported
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            height: Style.space(26)
            width: volumeRow.implicitWidth + Style.space(10)
            radius: height / 2
            color: volumeHover.hovered || volumeSliderMouse.pressed
              ? Util.alpha(Commons.Color.foreground, 0.08)
              : Util.alpha(Commons.Color.foreground, 0.04)
            Behavior on color { ColorAnimation { duration: Style.duration(120) } }

            HoverHandler { id: volumeHover }

            WheelHandler {
              onWheel: function(event) {
                root.adjustPlayerVolume(event.angleDelta.y > 0 ? 0.05 : -0.05)
                event.accepted = true
              }
            }

            Row {
              id: volumeRow
              anchors.centerIn: parent
              spacing: Style.space(5)

              MediaButton {
                width: Style.space(20)
                height: Style.space(20)
                anchors.verticalCenter: parent.verticalCenter
                glyphText: root.volumeGlyph
                iconColor: Commons.Color.foreground
                dimColor: Util.alpha(Commons.Color.foreground, 0.68)
                fontFamily: root.fontFamily
                fontPixelSize: Style.font.bodySmall
                canAct: true
                prominent: root.streamMuted
                revealed: true
                onClicked: root.togglePlayerMute()
              }

              Item {
                width: Style.space(48)
                height: Style.space(20)
                anchors.verticalCenter: parent.verticalCenter

                Rectangle {
                  anchors.left: parent.left
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  height: volumeSliderMouse.containsMouse || volumeSliderMouse.pressed ? Style.space(5) : Style.space(4)
                  radius: height / 2
                  color: Util.alpha(Commons.Color.foreground, 0.14)

                  Rectangle {
                    anchors.left: parent.left
                    anchors.top: parent.top
                    anchors.bottom: parent.bottom
                    width: parent.width * (root.streamMuted ? 0 : root.streamVolume)
                    radius: height / 2
                    color: root.streamMuted ? Util.alpha(Commons.Color.foreground, 0.30) : root.accent
                  }
                }

                MouseArea {
                  id: volumeSliderMouse
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  function applyX(xPos) {
                    root.setPlayerVolume(Math.max(0, Math.min(1, xPos / Math.max(1, width))))
                  }
                  onPressed: function(mouse) { applyX(mouse.x) }
                  onPositionChanged: function(mouse) { if (pressed) applyX(mouse.x) }
                }
              }
            }
          }
        }

        Rectangle {
          id: lyricsPanel
          width: parent.width
          height: floating.lyricsShown ? Style.space(floating.lyricsPanelUnits) : 0
          radius: Style.space(16)
          visible: floating.lyricsShown
          opacity: visible ? 1 : 0
          clip: true
          color: Util.alpha(Commons.Color.foreground, 0.04)
          Behavior on opacity { NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
          Behavior on height { NumberAnimation { duration: Style.duration(220); easing.type: Easing.OutCubic } }

          HoverHandler { id: lyricsHover }

          Image {
            anchors.fill: parent
            source: root.artUrl
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            visible: root.artUrl !== ""
            opacity: 0.09
            scale: 1.08
          }

          Rectangle {
            anchors.fill: parent
            gradient: Gradient {
              GradientStop { position: 0.0; color: Util.alpha(root.accent, 0.12) }
              GradientStop { position: 0.4; color: Util.alpha(Commons.Color.background, 0.10) }
              GradientStop { position: 1.0; color: Util.alpha(Commons.Color.background, 0.28) }
            }
          }

          Column {
            anchors.fill: parent
            anchors.margins: Style.space(12)
            spacing: Style.space(8)

            Item {
              width: parent.width
              height: Style.space(20)

              Row {
                anchors.left: parent.left
                anchors.right: lyricsStatus.left
                anchors.rightMargin: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(8)

                Rectangle {
                  width: Style.space(6)
                  height: Style.space(6)
                  radius: width / 2
                  color: root.playing ? root.accent : Util.alpha(Commons.Color.foreground, 0.35)
                  anchors.verticalCenter: parent.verticalCenter
                  SequentialAnimation on opacity {
                    running: root.playing && floating.hasSyncedLyrics && Style.duration(450) > 0
                    loops: Animation.Infinite
                    NumberAnimation { to: 0.25; duration: Style.duration(450); easing.type: Easing.InOutSine }
                    NumberAnimation { to: 1.0; duration: Style.duration(450); easing.type: Easing.InOutSine }
                  }
                }

                Text {
                  textFormat: Text.PlainText
                  text: strings.t("lyrics.title")
                  color: Commons.Color.foreground
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.bodySmall
                  font.bold: true
                  anchors.verticalCenter: parent.verticalCenter
                }

                Rectangle {
                  visible: floating.hasSyncedLyrics || root.lyricsLoading
                  height: Style.space(18)
                  width: statusText.implicitWidth + Style.space(12)
                  radius: height / 2
                  color: Util.alpha(root.accent, 0.16)
                  anchors.verticalCenter: parent.verticalCenter

                  Text {
                    id: statusText
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: root.lyricsLoading
                      ? (floating.lyricsErrorKey === "lyrics.retrying"
                        ? strings.t("lyrics.retryingBadge")
                        : strings.t("lyrics.fetching"))
                      : (root.playing ? strings.t("lyrics.live") : strings.t("lyrics.synced"))
                    color: root.accent
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    font.bold: true
                  }
                }
              }

              Row {
                id: lyricsStatus
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: Style.space(4)

                readonly property bool showTools: lyricsHover.hovered || Math.abs(floating.lyricsOffsetSeconds) > 0.01

                Row {
                  visible: floating.hasSyncedLyrics && lyricsStatus.showTools
                  spacing: Style.space(3)
                  anchors.verticalCenter: parent.verticalCenter

                  Rectangle {
                    visible: Math.abs(floating.lyricsOffsetSeconds) > 0.01
                    width: Style.space(22); height: Style.space(18); radius: Style.space(6)
                    color: offsetResetArea.containsMouse ? Util.alpha(Commons.Color.foreground, 0.10) : "transparent"
                    Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: "0"; color: Util.alpha(Commons.Color.foreground, 0.72); font.family: root.fontFamily; font.pixelSize: Style.font.caption; font.bold: true }
                    MouseArea { id: offsetResetArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: floating.adjustOffset(0) }
                  }

                  Rectangle {
                    width: Style.space(18); height: Style.space(18); radius: Style.space(6)
                    color: offsetMinusArea.containsMouse ? Util.alpha(Commons.Color.foreground, 0.10) : "transparent"
                    Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: "−"; color: Util.alpha(Commons.Color.foreground, 0.72); font.family: root.fontFamily; font.pixelSize: Style.font.caption; font.bold: true }
                    MouseArea { id: offsetMinusArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: floating.adjustOffset(-0.5) }
                  }

                  Text {
                    visible: Math.abs(floating.lyricsOffsetSeconds) > 0.01
                    textFormat: Text.PlainText
                    text: (floating.lyricsOffsetSeconds > 0 ? "+" : "") + floating.lyricsOffsetSeconds.toFixed(1) + "s"
                    color: Util.alpha(root.accent, 0.92)
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    anchors.verticalCenter: parent.verticalCenter
                  }

                  Rectangle {
                    width: Style.space(18); height: Style.space(18); radius: Style.space(6)
                    color: offsetPlusArea.containsMouse ? Util.alpha(Commons.Color.foreground, 0.10) : "transparent"
                    Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: "+"; color: Util.alpha(Commons.Color.foreground, 0.72); font.family: root.fontFamily; font.pixelSize: Style.font.caption; font.bold: true }
                    MouseArea { id: offsetPlusArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: floating.adjustOffset(0.5) }
                  }
                }

                Rectangle {
                  visible: !root.playerLyrics && floating.externalLyricsLookupEnabled
                    && root.lyricsQuery !== null && lyricsHover.hovered && !root.lyricsLoading
                  width: matchText.implicitWidth + Style.space(10)
                  height: Style.space(18)
                  radius: Style.space(6)
                  color: matchArea.containsMouse ? Util.alpha(Commons.Color.foreground, 0.12) : Util.alpha(Commons.Color.foreground, 0.06)
                  anchors.verticalCenter: parent.verticalCenter
                  Text {
                    id: matchText
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: floating.lyricsMatchCount > 1
                      ? Commons.I18n.formatNumber(floating.lyricsMatchIndex + 1) + "/" + Commons.I18n.formatNumber(floating.lyricsMatchCount)
                      : "󰒭"
                    color: Util.alpha(Commons.Color.foreground, 0.78)
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }
                  MouseArea {
                    id: matchArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: floating.cycleLyricsMatch()
                  }
                }

                Rectangle {
                  visible: !root.playerLyrics && floating.externalLyricsLookupEnabled && lyricsHover.hovered
                  width: Style.space(20); height: Style.space(18); radius: Style.space(6)
                  color: retryArea.containsMouse ? Util.alpha(Commons.Color.foreground, 0.10) : "transparent"
                  Text { anchors.centerIn: parent; textFormat: Text.PlainText; text: "󰑓"; color: Util.alpha(Commons.Color.foreground, 0.72); font.family: root.fontFamily; font.pixelSize: Style.font.caption }
                  MouseArea { id: retryArea; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: floating.retryLyricsNow() }
                }

                Text {
                  textFormat: Text.PlainText
                  text: root.playerLyrics ? strings.t("lyrics.sourceMpris") : floating.lyricsSourceLabel
                  color: Util.alpha(Commons.Color.foreground, 0.44)
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  visible: text !== ""
                  anchors.verticalCenter: parent.verticalCenter
                }
              }
            }

            Item {
              id: lyricsViewport
              width: parent.width
              height: Math.max(0, parent.height - Style.space(28)
                - (externalLyricsConsent.visible ? externalLyricsConsent.height + parent.spacing : 0))
              clip: true

              ListView {
                id: lyricsList
                anchors.fill: parent
                anchors.leftMargin: Style.space(2)
                anchors.rightMargin: Style.space(2)
                visible: floating.hasSyncedLyrics
                model: floating.externalSyncedLyrics
                spacing: Style.space(4)
                boundsBehavior: Flickable.StopAtBounds
                clip: true
                currentIndex: floating.lyricLineIndex
                highlightFollowsCurrentItem: true
                preferredHighlightBegin: height * 0.30
                preferredHighlightEnd: height * 0.56
                highlightRangeMode: ListView.ApplyRange
                highlightMoveDuration: Style.duration(320)
                cacheBuffer: 240
                onMovingChanged: floating.lyricsUserScrolling = moving
                onFlickingChanged: if (!flicking && !moving) floating.lyricsUserScrolling = false

                delegate: Item {
                  id: lyricLine
                  required property var modelData
                  required property int index
                  width: lyricsList.width
                  height: Math.max(Style.space(32), lyricText.implicitHeight + Style.space(12))
                  readonly property bool active: index === floating.lyricLineIndex
                  readonly property bool passed: floating.lyricLineIndex >= 0 && index < floating.lyricLineIndex
                  readonly property bool near: floating.lyricLineIndex >= 0 && Math.abs(index - floating.lyricLineIndex) === 1
                  readonly property real lineFocus: active ? 1 : (near ? 0.58 : 0.30)

                  Rectangle {
                    anchors.fill: parent
                    radius: Style.space(10)
                    color: lyricLine.active
                      ? Util.alpha(root.accent, 0.14)
                      : (lyricLineMouse.containsMouse && root.canSeek ? Util.alpha(Commons.Color.foreground, 0.06) : "transparent")
                    Behavior on color { ColorAnimation { duration: Style.duration(200); easing.type: Easing.OutCubic } }
                  }

                  Rectangle {
                    visible: lyricLine.active
                    anchors.left: parent.left
                    anchors.leftMargin: Style.space(4)
                    anchors.verticalCenter: parent.verticalCenter
                    width: Style.space(3)
                    height: Math.max(Style.space(12), lyricText.implicitHeight * 0.72)
                    radius: width / 2
                    color: root.accent
                    opacity: root.playing ? 1 : 0.55

                    SequentialAnimation on height {
                      running: lyricLine.active && root.playing && Style.duration(420) > 0
                      loops: Animation.Infinite
                      NumberAnimation { to: Math.max(Style.space(10), lyricText.implicitHeight * 0.45); duration: Style.duration(420); easing.type: Easing.InOutSine }
                      NumberAnimation { to: Math.max(Style.space(12), lyricText.implicitHeight * 0.78); duration: Style.duration(420); easing.type: Easing.InOutSine }
                    }
                  }

                  Text {
                    id: lyricText
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: Style.space(14)
                    anchors.rightMargin: Style.space(10)
                    textFormat: Text.PlainText
                    text: String(modelData.text || "♪")
                    wrapMode: Text.Wrap
                    horizontalAlignment: Text.AlignLeft
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body + 4
                    font.bold: lyricLine.active
                    color: lyricLine.active ? Commons.Color.foreground
                      : (lyricLine.passed ? Util.alpha(Commons.Color.foreground, 0.34)
                        : Util.alpha(Commons.Color.foreground, 0.44 + 0.28 * lyricLine.lineFocus))
                    opacity: lyricLine.active ? 1.0 : (lyricLine.passed ? 0.68 : 0.90)
                    Behavior on color { ColorAnimation { duration: Style.duration(220); easing.type: Easing.OutCubic } }
                    Behavior on opacity { NumberAnimation { duration: Style.duration(220); easing.type: Easing.OutCubic } }
                  }

                  MouseArea {
                    id: lyricLineMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: root.canSeek ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: {
                      if (!root.canSeek) return
                      var target = Math.max(0, Number(modelData.time || 0) + floating.lyricsOffsetSeconds)
                      floating.seekToSeconds(target)
                    }
                  }
                }
              }

              Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                height: Style.space(22)
                visible: floating.hasSyncedLyrics || root.lyrics !== ""
                gradient: Gradient {
                  GradientStop { position: 0.0; color: Util.alpha(Commons.Color.background, 0.72) }
                  GradientStop { position: 1.0; color: "transparent" }
                }
              }
              Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: Style.space(26)
                visible: floating.hasSyncedLyrics || root.lyrics !== ""
                gradient: Gradient {
                  GradientStop { position: 0.0; color: "transparent" }
                  GradientStop { position: 1.0; color: Util.alpha(Commons.Color.background, 0.80) }
                }
              }

              Item {
                anchors.fill: parent
                visible: !floating.hasSyncedLyrics

                Column {
                  anchors.centerIn: parent
                  width: parent.width - Style.space(12)
                  spacing: Style.space(10)
                  visible: root.lyricsLoading && !root.lyrics

                  Repeater {
                    model: [0.92, 0.72, 0.84]
                    delegate: Rectangle {
                      required property real modelData
                      required property int index
                      width: lyricsViewport.width * modelData
                      height: Style.space(10)
                      radius: height / 2
                      anchors.horizontalCenter: parent.horizontalCenter
                      color: Util.alpha(Commons.Color.foreground, 0.10)
                      opacity: 0.45

                      SequentialAnimation on opacity {
                        running: root.lyricsLoading && floating.lyricsShown && Style.duration(500) > 0
                        loops: Animation.Infinite
                        PauseAnimation { duration: Style.duration(index * 120) }
                        NumberAnimation { to: 1.0; duration: Style.duration(500); easing.type: Easing.InOutSine }
                        NumberAnimation { to: 0.35; duration: Style.duration(500); easing.type: Easing.InOutSine }
                      }
                    }
                  }

                  Text {
                    width: parent.width
                    textFormat: Text.PlainText
                    text: strings.t("lyrics.loading")
                    color: Util.alpha(Commons.Color.foreground, 0.60)
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                    horizontalAlignment: Text.AlignHCenter
                  }
                }

                Flickable {
                  anchors.fill: parent
                  visible: !(root.lyricsLoading && !root.lyrics)
                  clip: true
                  contentWidth: width
                  contentHeight: lyricsFallback.implicitHeight + Style.space(12)
                  boundsBehavior: Flickable.StopAtBounds

                  Column {
                    id: lyricsFallback
                    width: parent.width
                    spacing: Style.space(8)
                    topPadding: Style.space(6)
                    bottomPadding: Style.space(14)

                    Text {
                      width: parent.width
                      textFormat: Text.PlainText
                      text: root.lyrics
                        || (floating.lyricsErrorKey ? strings.t(floating.lyricsErrorKey)
                          : strings.t("lyrics.unavailable"))
                      color: Util.alpha(Commons.Color.foreground, root.lyrics ? 0.88 : 0.58)
                      font.family: root.fontFamily
                      font.pixelSize: root.lyrics ? (Style.font.body + 3) : Style.font.body
                      wrapMode: Text.Wrap
                      horizontalAlignment: root.lyrics ? Text.AlignLeft : Text.AlignHCenter
                      lineHeight: 1.38
                    }
                  }
                }
              }
            }

            Row {
              id: externalLyricsConsent
              width: parent.width
              visible: floating.externalLyricsSettingVisible
              spacing: Style.space(8)
              height: visible ? Math.max(Style.space(38), externalLyricsNotice.implicitHeight) : 0

              Text {
                id: externalLyricsNotice
                width: parent.width - externalLyricsToggle.width - parent.spacing
                textFormat: Text.PlainText
                text: strings.t("lyrics.externalNotice")
                color: Util.alpha(Commons.Color.foreground, 0.68)
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                wrapMode: Text.Wrap
                verticalAlignment: Text.AlignVCenter
              }

              Rectangle {
                id: externalLyricsToggle
                width: Math.max(Style.space(94), externalLyricsToggleText.implicitWidth + Style.space(18))
                height: Style.space(28)
                radius: Style.space(8)
                anchors.verticalCenter: parent.verticalCenter
                color: externalLyricsToggleArea.containsMouse
                  ? Util.alpha(root.accent, 0.24) : Util.alpha(root.accent, 0.12)
                border.width: 1
                border.color: Util.alpha(root.accent, 0.36)

                Text {
                  id: externalLyricsToggleText
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: floating.externalLyricsLookupEnabled
                    ? strings.t("lyrics.externalDisable") : strings.t("lyrics.externalEnable")
                  color: Util.alpha(Commons.Color.foreground, 0.88)
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.caption
                  font.bold: true
                }

                MouseArea {
                  id: externalLyricsToggleArea
                  anchors.fill: parent
                  hoverEnabled: true
                  cursorShape: Qt.PointingHandCursor
                  onClicked: root.setExternalLyricsLookupEnabled(!floating.externalLyricsLookupEnabled)
                }
              }
            }
          }
        }

        Column {
          id: queueSection
          width: parent.width
          spacing: Style.space(7)
          visible: floating.queueHasContent

          HoverHandler { id: queueHover }

          Rectangle {
            id: queuePeekBar
            width: parent.width
            height: Style.space(28)
            radius: Style.space(10)
            visible: !floating.queueExpanded && floating.queueTracks.length > 0
            color: Util.alpha(Commons.Color.foreground, 0.04)

            Row {
              anchors.fill: parent
              anchors.leftMargin: Style.space(10)
              anchors.rightMargin: Style.space(10)
              spacing: Style.space(6)

              Text {
                textFormat: Text.PlainText
                text: floating.queueTracks.length > 0 && floating.queueTracks[0]
                  ? strings.t("queue.peek").arg(String(floating.queueTracks[0].title || ""))
                  : ""
                color: Util.alpha(Commons.Color.foreground, 0.78)
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                elide: Text.ElideRight
                width: parent.width - peekCountText.implicitWidth - peekChevron.implicitWidth - Style.space(14)
                anchors.verticalCenter: parent.verticalCenter
              }

              Text {
                id: peekCountText
                textFormat: Text.PlainText
                text: Commons.I18n.formatNumber(floating.queueTracks.length)
                color: Util.alpha(root.accent, 0.9)
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
                anchors.verticalCenter: parent.verticalCenter
              }

              Text {
                id: peekChevron
                textFormat: Text.PlainText
                text: "󰅀"
                color: Util.alpha(Commons.Color.foreground, 0.56)
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                anchors.verticalCenter: parent.verticalCenter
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
                color: Util.alpha(Commons.Color.foreground, 0.10)
                anchors.verticalCenter: parent.verticalCenter
              }

              Text {
                id: queueHint
                textFormat: Text.PlainText
                text: floating.queueTracks.length > 0
                  ? strings.tn("queue.trackCount", floating.queueTracks.length)
                      .arg(Commons.I18n.formatNumber(floating.queueTracks.length))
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
                    : Util.alpha(Commons.Color.foreground, 0.04)

                  Behavior on color {
                    ColorAnimation { duration: Style.duration(130); easing.type: Easing.OutCubic }
                  }

                  MouseArea {
                    id: queueTrackMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: root.queueTrackCanPlay(modelData)
                      ? Qt.PointingHandCursor : Qt.ArrowCursor
                    onClicked: if (root.queueTrackCanPlay(modelData))
                      floating.playQueueTrack(
                        modelData,
                        MediaModel.isSpotifyPlayer(root.activePlayer)
                          ? modelData.queueIndex : index
                      )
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
                          text: Commons.I18n.formatNumber(index + 1)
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
      }

      MouseArea {
        id: drag
        x: sourcePill.width + card.pad + Style.space(6)
        y: card.pad
        width: Math.max(Style.space(32), card.width - card.pad * 2 - sourcePill.width - headerActions.width - Style.space(12))
        height: dragHeader.height
        hoverEnabled: true
        cursorShape: Qt.SizeAllCursor
        property bool dragging: false
        property real liveX: 0
        property real liveY: 0
        property real startCardX: 0
        property real startCardY: 0
        property point startPointer

        onPressed: function(mouse) {
          startCardX = card.x
          startCardY = card.y
          liveX = card.x
          liveY = card.y
          startPointer = mapToItem(floating.contentItem, mouse.x, mouse.y)
          dragging = true
        }
        onPositionChanged: function(mouse) {
          if (!pressed) return
          var pointer = mapToItem(floating.contentItem, mouse.x, mouse.y)
          liveX = Math.max(0, Math.min(floating.width - card.width, startCardX + pointer.x - startPointer.x))
          liveY = Math.max(0, Math.min(floating.height - card.height, startCardY + pointer.y - startPointer.y))
        }
        onReleased: {
          if (!dragging) return
          dragging = false
          if (card.hasServicePos) {
            root.mediaService.setCardPosition(liveX, liveY)
          } else {
            card.localCardX = liveX
            card.localCardY = liveY
            card.localPositioned = true
          }
          floating.autoPositioned = false
          floating.autoPositionedToplevel = null
        }
        onCanceled: dragging = false
        onDoubleClicked: {
          if (card.hasServicePos) root.mediaService.resetCardPosition()
          else card.localPositioned = false
          floating.autoPositioned = false
          floating.autoPositionedToplevel = null
          floating.cardScreen = null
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
