function isProxyPlayer(player) {
  var dbusName = String(player && player.dbusName || "").toLowerCase()
  var desktopEntry = String(player && player.desktopEntry || "").toLowerCase()
  return dbusName.indexOf("playerctld") !== -1 || desktopEntry === "playerctld"
}

function hasMetadata(player) {
  return !!(player && (player.trackTitle || player.trackArtist || player.identity || player.desktopEntry))
}

function hasTrackMetadata(player) {
  return !!(player && (player.trackTitle || player.trackArtist || player.trackAlbum || player.trackArtUrl))
}

function playerCanControl(player) {
  return !!(player && (player.canTogglePlaying || player.canPlay || player.canPause || player.canGoNext || player.canGoPrevious))
}

function canHandleAction(player, action) {
  if (!player) return false
  if (action === "next") return !!player.canGoNext
  if (action === "previous") return !!player.canGoPrevious
  if (action === "play") return !!(player.canPlay || player.canTogglePlaying)
  if (action === "pause") return !!(player.canPause || player.canTogglePlaying)
  if (action === "playPause") return !!(player.canTogglePlaying || player.canPlay || player.canPause)
  return false
}

function canCycleSource(player) {
  return !!(player && hasMetadata(player) && (player.isPlaying || player.canPlay))
}

function nodeProps(node) {
  return node && node.ready && node.properties ? node.properties : {}
}

function isPlaybackStream(node) {
  if (!node || !node.isStream) return false
  if (node.isSink === true) return true

  var mediaClass = String(node.type || "")
  return mediaClass.indexOf("Stream/Output/Audio") !== -1
    || mediaClass.indexOf("AudioOutStream") !== -1
    || mediaClass.indexOf("Output") !== -1
}

function streamLabelKey(label) {
  var key = String(label || "").toLowerCase()
  key = key.replace(/^pipewire alsa \[/, "")
  key = key.replace(/\]$/, "")
  key = key.replace(/^alsa playback \[/, "")
  key = key.replace(/[^a-z0-9]+/g, "")
  return key
}

function rawStreamLabel(node) {
  if (!node) return ""
  var p = nodeProps(node)
  return p["application.name"]
    || node.description
    || p["media.name"]
    || p["node.name"]
    || node.name
}

function playerAppLabel(player) {
  if (!player) return ""
  var dbus = String(player.dbusName || "")
  dbus = dbus.replace(/^org\.mpris\.MediaPlayer2\./, "")
  dbus = dbus.replace(/\.instance[0-9]+$/, "")
  return player.desktopEntry || player.identity || dbus
}

function playbackStreamForPlayer(player, playbackStreams) {
  var playerKey = streamLabelKey(playerAppLabel(player))
  if (!playerKey) return null

  var streams = Array.isArray(playbackStreams) ? playbackStreams : []
  for (var i = 0; i < streams.length; i++) {
    var streamKey = streamLabelKey(rawStreamLabel(streams[i]))
    if (!streamKey) continue
    if (streamKey === playerKey
        || streamKey.indexOf(playerKey) !== -1
        || playerKey.indexOf(streamKey) !== -1)
      return streams[i]
  }

  return null
}

function playerHasPlaybackStream(player, playbackStreams) {
  return playbackStreamForPlayer(player, playbackStreams) !== null
}

function parseMprisTrackIds(raw, currentTrackId, limit) {
  var output = String(raw || "")
  if (output.length > 65536) return []

  try {
    var response = JSON.parse(output)
    if (!response || response.type !== "ao" || !Array.isArray(response.data)) return []

    var tracks = []
    for (var i = 0; i < response.data.length && tracks.length < 512; i++) {
      var id = String(response.data[i] || "")
      if (/^\/[A-Za-z0-9_\/]{1,511}$/.test(id)) tracks.push(id)
    }

    var currentIndex = tracks.indexOf(String(currentTrackId || ""))
    var upcoming = currentIndex >= 0 ? tracks.slice(currentIndex + 1) : tracks
    var count = Math.max(0, Math.min(5, Number(limit) || 0))
    return upcoming.slice(0, count)
  } catch (e) {
    return []
  }
}

function unwrapBusValue(value) {
  while (value && typeof value === "object" && Object.prototype.hasOwnProperty.call(value, "data"))
    value = value.data
  return value
}

function parseMprisQueueMetadata(raw) {
  var output = String(raw || "")
  if (output.length > 32768) return []

  try {
    var response = JSON.parse(output)
    if (!response || response.type !== "aa{sv}" || !Array.isArray(response.data)) return []

    var tracks = []
    for (var i = 0; i < response.data.length && tracks.length < 5; i++) {
      var metadata = unwrapBusValue(response.data[i])
      if (!metadata || typeof metadata !== "object" || Array.isArray(metadata)) continue

      var title = unwrapBusValue(metadata["xesam:title"])
      var artist = unwrapBusValue(metadata["xesam:artist"])
      var artUrl = unwrapBusValue(metadata["mpris:artUrl"])
      if (Array.isArray(artist)) artist = artist.join(", ")

      title = String(title || "").slice(0, 256)
      artist = String(artist || "").slice(0, 256)
      artUrl = String(artUrl || "").slice(0, 2048)
      if (title) tracks.push({ title: title, artist: artist, artUrl: artUrl })
    }

    return tracks
  } catch (e) {
    return []
  }
}

function isChromiumPlayer(player) {
  var desktopEntry = String(player && player.desktopEntry || "").toLowerCase()
  var dbusName = String(player && player.dbusName || "")
  return desktopEntry === "chromium"
    || /(?:^|\.)chromium(?:\.instance\d+)?$/i.test(dbusName)
}

function isSpotifyPlayer(player) {
  var desktopEntry = String(player && player.desktopEntry || "").toLowerCase()
  var dbusName = String(player && player.dbusName || "")
  return desktopEntry === "spotify"
    || /(?:^|\.)spotify(?:\.instance\d+)?$/i.test(dbusName)
}

function normalizedQueueTitle(value) {
  return String(value || "")
    .replace(/\s+-\s+YouTube\s*$/i, "")
    .replace(/\s+/g, " ")
    .trim()
    .toLowerCase()
}

function boundedPlainText(value, limit) {
  return String(value || "")
    .replace(/[\u0000-\u001f\u007f]/g, " ")
    .replace(/\s+/g, " ")
    .trim()
    .slice(0, limit)
}

function parseYouTubeQueueSnapshot(raw, currentTitle, nowMs) {
  var output = String(raw || "")
  if (output.length > 16384) return []

  try {
    var response = JSON.parse(output)
    if (!response || response.version !== 2 || response.source !== "youtube"
        || !Array.isArray(response.tracks)) return []

    var updatedAt = Number(response.updatedAt)
    var now = Number(nowMs) || Date.now()
    if (!Number.isFinite(updatedAt) || updatedAt > now + 30000 || now - updatedAt > 600000)
      return []

    if (!isYouTubeSnapshotForCurrentTrack(response, currentTitle))
      return []
    var playlistId = String(response.playlistId || "")
    if (!/^[A-Za-z0-9_-]{3,100}$/.test(playlistId)) playlistId = ""

    var tracks = []
    for (var i = 0; i < response.tracks.length && tracks.length < 3; i++) {
      var item = response.tracks[i]
      if (!item || typeof item !== "object" || Array.isArray(item)) continue
      var title = boundedPlainText(item.title, 256)
      if (!title) continue
      var videoId = String(item.videoId || "")
      if (!/^[A-Za-z0-9_-]{11}$/.test(videoId)) videoId = ""
      var playlistIndex = Number(item.playlistIndex)
      if (!Number.isInteger(playlistIndex) || playlistIndex < 1 || playlistIndex > 10000)
        playlistIndex = 0
      tracks.push({
        title: title,
        artist: boundedPlainText(item.artist, 256),
        videoId: videoId,
        artUrl: "",
        playlistId: playlistId,
        playlistIndex: playlistIndex
      })
    }

    return tracks
  } catch (e) {
    return []
  }
}

function isYouTubeSnapshotForCurrentTrack(raw, currentTitle, nowMs) {
  try {
    var response = typeof raw === "string" ? JSON.parse(raw) : raw
    if (!response || response.version !== 2 || response.source !== "youtube"
        || !Array.isArray(response.tracks)) return false
    if (!/^[A-Za-z0-9_-]{11}$/.test(String(response.currentVideoId || ""))) return false
    if (!/^[A-Za-z0-9_-]{3,100}$/.test(String(response.playlistId || ""))) return false

    var updatedAt = Number(response.updatedAt)
    var now = Number(nowMs) || Date.now()
    if (!Number.isFinite(updatedAt) || updatedAt > now + 30000 || now - updatedAt > 600000)
      return false

    var expectedTitle = normalizedQueueTitle(currentTitle)
    return !!expectedTitle && expectedTitle === normalizedQueueTitle(response.currentTitle)
  } catch (e) {
    return false
  }
}

function youtubePlaylistUrl(track) {
  if (!track || typeof track !== "object") return ""
  var videoId = String(track.videoId || "")
  var playlistId = String(track.playlistId || "")
  var playlistIndex = Number(track.playlistIndex)
  if (!/^[A-Za-z0-9_-]{11}$/.test(videoId)
      || !/^[A-Za-z0-9_-]{3,100}$/.test(playlistId)
      || !Number.isInteger(playlistIndex)
      || playlistIndex < 1 || playlistIndex > 10000) return ""
  return "https://www.youtube.com/watch?v=" + videoId
    + "&list=" + encodeURIComponent(playlistId)
    + "&index=" + String(playlistIndex)
}

function parseSpotifyQueue(raw) {
  var output = String(raw || "")
  if (output.length > 16384) return []

  try {
    var response = JSON.parse(output)
    if (!response || !Array.isArray(response.tracks)) return []

    var tracks = []
    for (var i = 0; i < response.tracks.length && tracks.length < 3; i++) {
      var item = response.tracks[i]
      if (!item || typeof item !== "object" || Array.isArray(item)) continue
      var title = boundedPlainText(item.title, 256)
      if (title) {
        var uri = String(item.uri || "")
        if (!/^spotify:(?:track|episode):[A-Za-z0-9]{22}$/.test(uri)) uri = ""
        var artUrl = String(item.artUrl || "").slice(0, 2048)
        tracks.push({
          title: title,
          artist: boundedPlainText(item.artist, 256),
          uri: uri,
          artUrl: artUrl
        })
      }
    }

    return tracks
  } catch (e) {
    return []
  }
}

function playerKey(player) {
  if (!player) return ""
  return String(player.dbusName || player.desktopEntry || player.identity || "")
}

function trackSignature(player) {
  if (!player) return ""
  return [
    player.trackTitle || "",
    player.trackArtist || "",
    player.trackAlbum || "",
    player.trackArtUrl || ""
  ].join("\u001f")
}

function trackChanged(previousSignature, player) {
  return trackSignature(player) !== String(previousSignature || "")
}

function labelFor(player) {
  if (!player) return ""
  return player.trackTitle || player.identity || player.desktopEntry || ""
}

function osdMessage(player, fallback) {
  if (!player) return fallback
  var label = labelFor(player)
  if (label && player.trackArtist) return label + " - " + player.trackArtist
  return label || fallback
}

if (typeof module !== "undefined") {
  module.exports = {
    isProxyPlayer: isProxyPlayer,
    hasMetadata: hasMetadata,
    hasTrackMetadata: hasTrackMetadata,
    playerCanControl: playerCanControl,
    canHandleAction: canHandleAction,
    canCycleSource: canCycleSource,
    nodeProps: nodeProps,
    isPlaybackStream: isPlaybackStream,
    streamLabelKey: streamLabelKey,
    rawStreamLabel: rawStreamLabel,
    playerAppLabel: playerAppLabel,
    playbackStreamForPlayer: playbackStreamForPlayer,
    playerHasPlaybackStream: playerHasPlaybackStream,
    playerKey: playerKey,
    parseMprisTrackIds: parseMprisTrackIds,
    parseMprisQueueMetadata: parseMprisQueueMetadata,
    isChromiumPlayer: isChromiumPlayer,
    isSpotifyPlayer: isSpotifyPlayer,
    parseYouTubeQueueSnapshot: parseYouTubeQueueSnapshot,
    isYouTubeSnapshotForCurrentTrack: isYouTubeSnapshotForCurrentTrack,
    youtubePlaylistUrl: youtubePlaylistUrl,
    parseSpotifyQueue: parseSpotifyQueue,
    trackSignature: trackSignature,
    trackChanged: trackChanged,
    labelFor: labelFor,
    osdMessage: osdMessage
  }
}
