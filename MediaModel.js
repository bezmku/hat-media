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
  return /^(?:chromium|chromium-browser|google-chrome(?:-stable|-beta)?|brave(?:-browser)?)$/.test(desktopEntry)
    || /(?:^|\.)(?:chromium|chrome|brave)(?:\.instance\d+)?$/i.test(dbusName)
}

function isSpotifyPlayer(player) {
  var desktopEntry = String(player && player.desktopEntry || "").toLowerCase()
  var dbusName = String(player && player.dbusName || "")
  return desktopEntry === "spotify"
    || /(?:^|\.)spotify(?:\.instance\d+)?$/i.test(dbusName)
}

function normalizedQueueTitle(value) {
  return String(value || "")
    .replace(/\u00a0/g, " ")
    .replace(/\s+-\s+YouTube(?:\s+Music)?\s*$/i, "")
    .replace(/\s+/g, " ")
    .trim()
    .toLowerCase()
}

function queueTitleCore(value) {
  return normalizedQueueTitle(value)
    .replace(/[\(\[][^\)\]]*[\)\]]/g, " ")
    .replace(/\b(?:official|video|lyrics?|audio|visualizer)\b/g, " ")
    .replace(/[^a-z0-9]+/g, " ")
    .replace(/\s+/g, " ")
    .trim()
}

function youTubeTitlesMatch(left, right) {
  var a = normalizedQueueTitle(left)
  var b = normalizedQueueTitle(right)
  if (!a || !b) return false
  if (a === b) return true
  var aCore = queueTitleCore(left)
  var bCore = queueTitleCore(right)
  return !!aCore && aCore === bCore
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
    if (!Number.isFinite(updatedAt) || updatedAt > now + 30000 || now - updatedAt > 86400000)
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
    // The snapshot describes the playlist of one video. It stays valid while
    // that video is current, even when it is paused or long.
    if (!Number.isFinite(updatedAt) || updatedAt > now + 30000 || now - updatedAt > 86400000)
      return false

    return youTubeTitlesMatch(response.currentTitle, currentTitle)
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
        var queueIndex = Number(item.queueIndex)
        if (!Number.isInteger(queueIndex) || queueIndex < 0 || queueIndex > 2)
          queueIndex = tracks.length
        var artUrl = String(item.artUrl || "").slice(0, 2048)
        tracks.push({
          title: title,
          artist: boundedPlainText(item.artist, 256),
          uri: uri,
          queueIndex: queueIndex,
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

function preferredPlayer(players, key) {
  if (!key) return null
  for (var i = 0; i < players.length; i++) {
    var player = players[i]
    if (playerKey(player) === key && hasMetadata(player)) return player
  }
  return null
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

function lyricsForPlayer(player) {
  var value = player && player.metadata ? player.metadata["xesam:asText"] : ""
  for (var i = 0; i < 4 && value && typeof value === "object"; i++) {
    if (Array.isArray(value)) {
      value = value.join("\n")
      break
    }
    if (!Object.prototype.hasOwnProperty.call(value, "data")) return ""
    value = value.data
  }
  if (typeof value !== "string") return ""
  return value
    .replace(/\r\n?/g, "\n")
    .replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f]/g, "")
    .slice(0, 6000)
    .trim()
}

function lyricsQueryForPlayer(player) {
  if (!player) return null
  var title = boundedPlainText(player.trackTitle, 256)
  var artist = boundedPlainText(player.trackArtist, 256)
  var album = boundedPlainText(player.trackAlbum, 256)
  if (!title) return null

  // Browser MPRIS often exposes the channel name as artist, or a placeholder
  // such as "YouTube" for album. The lyrics provider handles title-only lookups.
  if (isChromiumPlayer(player)) {
    if (/^(?:youtube|youtube music|youtube\.com|music\.youtube\.com)$/i.test(artist)) artist = ""
    if (/^(?:youtube|youtube music|youtube\.com|music\.youtube\.com)$/i.test(album)) album = ""
  }

  var duration = 0
  var rawLength = player.length
  if (rawLength === undefined || rawLength === null || rawLength === "")
    rawLength = player.trackLength
  var lengthValue = Number(rawLength)
  if (Number.isFinite(lengthValue) && lengthValue > 0) {
    // Quickshell Mpris length is usually seconds; some sources expose microseconds.
    duration = lengthValue > 100000 ? Math.round(lengthValue / 1000000) : Math.round(lengthValue)
  }
  if (duration < 0 || duration > 86400) duration = 0

  return { title: title, artist: artist, album: album, duration: duration }
}

function mprisSeconds(value, lengthValue) {
  var n = Number(value)
  if (!Number.isFinite(n) || n < 0) return 0
  var len = Number(lengthValue)
  // If length looks like microseconds, treat position the same way.
  if (Number.isFinite(len) && len > 100000) return n / 1000000
  if (n > 100000) return n / 1000000
  return n
}

function currentSyncedLyricIndex(lines, positionSeconds) {
  if (!Array.isArray(lines) || lines.length === 0) return -1
  var pos = Number(positionSeconds)
  if (!Number.isFinite(pos)) pos = 0
  var index = -1
  for (var i = 0; i < lines.length; i++) {
    var t = Number(lines[i] && lines[i].time)
    if (!Number.isFinite(t)) continue
    if (t <= pos + 0.25) index = i
    else break
  }
  if (index < 0 && pos >= 0) return 0
  return index
}

function stripSyncedLyrics(text) {
  var value = String(text || "").replace(/\r\n?/g, "\n")
  if (value.indexOf("[") === -1) return value.trim()
  var lines = value.split("\n")
  var stripped = []
  var changed = false
  for (var i = 0; i < lines.length; i++) {
    var line = lines[i].replace(/^\s*\[[0-9]{1,2}:[0-9]{2}(?:[.:][0-9]{1,3})?\]\s*/g, "")
    if (line !== lines[i]) changed = true
    stripped.push(line)
  }
  var result = (changed ? stripped.join("\n") : value)
    .replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f]/g, "")
    .trim()
  return result.slice(0, 6000)
}

function parseSyncedLyrics(text) {
  var value = String(text || "").replace(/\r\n?/g, "\n")
  if (!value) return []
  var lines = value.split("\n")
  var entries = []
  var stamp = /^\s*\[([0-9]{1,2}):([0-9]{2})(?:[.:]([0-9]{1,3}))?\]\s*(.*)$/
  for (var i = 0; i < lines.length && entries.length < 400; i++) {
    var match = stamp.exec(lines[i])
    if (!match) continue
    var minutes = Number(match[1])
    var seconds = Number(match[2])
    var fraction = String(match[3] || "0")
    if (fraction.length === 1) fraction = fraction + "00"
    else if (fraction.length === 2) fraction = fraction + "0"
    else fraction = fraction.slice(0, 3)
    var ms = Number(fraction)
    if (!Number.isFinite(minutes) || !Number.isFinite(seconds) || !Number.isFinite(ms)) continue
    var time = minutes * 60 + seconds + ms / 1000
    var lyric = String(match[4] || "")
      .replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f]/g, "")
      .trim()
    entries.push({ time: time, text: lyric.slice(0, 300) })
  }
  entries.sort(function(a, b) { return a.time - b.time })
  return entries
}

function lyricsTextFromLrclibItem(item) {
  if (!item || typeof item !== "object" || Array.isArray(item)) return ""
  if (item.instrumental === true) return "__INSTRUMENTAL__"

  var plain = typeof item.plainLyrics === "string" ? item.plainLyrics : ""
  plain = plain.replace(/\r\n?/g, "\n")
    .replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f]/g, "")
    .trim()
  if (plain) return plain.slice(0, 6000)

  var synced = typeof item.syncedLyrics === "string" ? item.syncedLyrics : ""
  return stripSyncedLyrics(synced)
}

function lyricsDataFromLrclibItem(item) {
  if (!item || typeof item !== "object" || Array.isArray(item))
    return { plain: "", synced: [], instrumental: false }
  if (item.instrumental === true)
    return { plain: "", synced: [], instrumental: true }

  var syncedRaw = typeof item.syncedLyrics === "string" ? item.syncedLyrics : ""
  var synced = parseSyncedLyrics(syncedRaw)
  var plain = typeof item.plainLyrics === "string" ? item.plainLyrics : ""
  plain = plain.replace(/\r\n?/g, "\n")
    .replace(/[\u0000-\u0008\u000b\u000c\u000e-\u001f\u007f]/g, "")
    .trim()
  if (!plain) plain = stripSyncedLyrics(syncedRaw)
  return { plain: plain.slice(0, 6000), synced: synced, instrumental: false }
}

function parseLrclibLyrics(raw) {
  var data = parseLrclibLyricsData(raw)
  if (data.instrumental) return "__INSTRUMENTAL__"
  return data.plain
}

function parseLrclibLyricsData(raw) {
  var output = String(raw || "")
  if (output.length > 262144) return { plain: "", synced: [], instrumental: false }
  try {
    var response = JSON.parse(output)
    if (Array.isArray(response)) {
      for (var i = 0; i < response.length && i < 10; i++) {
        var data = lyricsDataFromLrclibItem(response[i])
        if (data.instrumental || data.plain || data.synced.length > 0) return data
      }
      return { plain: "", synced: [], instrumental: false }
    }
    return lyricsDataFromLrclibItem(response)
  } catch (e) {
    return { plain: "", synced: [], instrumental: false }
  }
}

function parseLyricsProviderOutput(raw) {
  var output = String(raw || "")
  if (output.length > 262144) return { plain: "", synced: [], instrumental: false, error: "failed", source: "" }
  try {
    var item = JSON.parse(output)
    if (!item || typeof item !== "object" || Array.isArray(item))
      return { plain: "", synced: [], instrumental: false, error: "failed", source: "" }

    var syncedRaw = ""
    if (typeof item.syncedLyrics === "string") syncedRaw = item.syncedLyrics
    else if (typeof item.synced === "string") syncedRaw = item.synced

    var data = lyricsDataFromLrclibItem({
      plainLyrics: item.plain || item.plainLyrics || "",
      syncedLyrics: syncedRaw,
      instrumental: item.instrumental === true
    })

    // Future-proof: accept pre-parsed synced arrays.
    if (data.synced.length === 0 && Array.isArray(item.synced) && item.synced.length > 0) {
      data.synced = item.synced
    }
    if (!data.plain && typeof item.plain === "string") {
      data.plain = String(item.plain).replace(/\r\n?/g, "\n").trim().slice(0, 6000)
    }

    return {
      plain: data.plain || "",
      synced: data.synced || [],
      instrumental: !!data.instrumental || item.instrumental === true,
      error: typeof item.error === "string" ? item.error : "",
      source: typeof item.source === "string" ? item.source : "",
      offset: clampOffset(item.offset),
      matchIndex: clampNonNegativeInt(item.matchIndex, 0, 20),
      matchCount: clampNonNegativeInt(item.matchCount, 0, 20)
    }
  } catch (e) {
    return { plain: "", synced: [], instrumental: false, error: "failed", source: "", offset: 0, matchIndex: 0, matchCount: 0 }
  }
}

function clampNonNegativeInt(value, fallback, maxVal) {
  var n = Number(value)
  if (!Number.isInteger(n) || n < 0) return fallback
  return Math.min(maxVal, n)
}

function clampOffset(value) {
  var n = Number(value)
  if (!Number.isFinite(n)) return 0
  return Math.max(-30, Math.min(30, Math.round(n * 100) / 100))
}

function clampVolume(value) {
  var n = Number(value)
  if (!Number.isFinite(n)) return 0
  return Math.max(0, Math.min(1, n))
}

function formatTime(seconds) {
  var total = Math.floor(Number(seconds))
  if (!Number.isFinite(total) || total < 0) total = 0
  if (total > 359999) total = 359999
  var hours = Math.floor(total / 3600)
  var minutes = Math.floor((total % 3600) / 60)
  var secs = total % 60
  var secText = secs < 10 ? "0" + String(secs) : String(secs)
  if (hours > 0) {
    var minText = minutes < 10 ? "0" + String(minutes) : String(minutes)
    return String(hours) + ":" + minText + ":" + secText
  }
  return String(minutes) + ":" + secText
}

function safeArtSource(value, allowLocal) {
  var url = String(value || "")
  if (url.length > 2048) return ""
  var match = /^https:\/\/([a-z0-9.-]+)\//i.exec(url)
  if (match) {
    var host = match[1].toLowerCase()
    return host === "i.scdn.co"
      || host === "is1-ssl.mzstatic.com"
      || host === "cdn-images.dzcdn.net"
      || host === "i.ytimg.com" ? url : ""
  }
  if (allowLocal !== false && /^file:\/\/\/(?:[A-Za-z0-9_.,@%+~-]|\/)+$/.test(url) && url.indexOf("..") === -1) {
    return url
  }
  return ""
}

function playerKind(player) {
  if (!player) return "generic"
  if (isSpotifyPlayer(player)) return "spotify"
  if (isChromiumPlayer(player)) return "chromium"
  return "generic"
}

function playerDisplayName(player) {
  if (!player) return ""
  if (isSpotifyPlayer(player)) return "Spotify"
  var identity = boundedPlainText(player.identity, 64)
  if (identity) return identity
  var raw = boundedPlainText(playerAppLabel(player), 64)
  if (!raw) return ""
  return raw.charAt(0).toUpperCase() + raw.slice(1)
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
    preferredPlayer: preferredPlayer,
    parseMprisTrackIds: parseMprisTrackIds,
    parseMprisQueueMetadata: parseMprisQueueMetadata,
    isChromiumPlayer: isChromiumPlayer,
    isSpotifyPlayer: isSpotifyPlayer,
    playerKind: playerKind,
    playerDisplayName: playerDisplayName,
    parseYouTubeQueueSnapshot: parseYouTubeQueueSnapshot,
    isYouTubeSnapshotForCurrentTrack: isYouTubeSnapshotForCurrentTrack,
    youTubeTitlesMatch: youTubeTitlesMatch,
    youtubePlaylistUrl: youtubePlaylistUrl,
    parseSpotifyQueue: parseSpotifyQueue,
    trackSignature: trackSignature,
    trackChanged: trackChanged,
    labelFor: labelFor,
    osdMessage: osdMessage,
    lyricsForPlayer: lyricsForPlayer,
    lyricsQueryForPlayer: lyricsQueryForPlayer,
    parseLrclibLyrics: parseLrclibLyrics,
    parseLrclibLyricsData: parseLrclibLyricsData,
    parseLyricsProviderOutput: parseLyricsProviderOutput,
    mprisSeconds: mprisSeconds,
    currentSyncedLyricIndex: currentSyncedLyricIndex,
    formatTime: formatTime,
    safeArtSource: safeArtSource,
    clampVolume: clampVolume
  }
}
