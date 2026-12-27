const assert = require("node:assert/strict")
const MediaModel = require("../MediaModel.js")

const tracks = MediaModel.parseSpotifyQueue(JSON.stringify({
  tracks: [
    { title: "Second", uri: "spotify:track:0000000000000000000002", queueIndex: 1 },
    { title: "Third", uri: "spotify:track:0000000000000000000003", queueIndex: 2 }
  ]
}))

assert.deepEqual(tracks.map(track => track.queueIndex), [1, 2])

assert.equal(MediaModel.lyricsForPlayer({
  metadata: { "xesam:asText": { data: "First line\r\nSecond line\u0000" } }
}), "First line\nSecond line")
assert.equal(MediaModel.lyricsForPlayer({
  metadata: { "xesam:asText": "<img src='https://example.invalid/track'>" }
}), "<img src='https://example.invalid/track'>")
assert.equal(MediaModel.lyricsForPlayer({
  metadata: { "xesam:asText": "x".repeat(7000) }
}).length, 6000)

// Chromium browsers are detected for queue and lyrics handling.
assert.equal(MediaModel.isChromiumPlayer({ desktopEntry: "chromium" }), true)
assert.equal(MediaModel.isChromiumPlayer({ desktopEntry: "google-chrome" }), true)
assert.equal(MediaModel.isChromiumPlayer({ desktopEntry: "brave-browser" }), true)
assert.equal(MediaModel.isChromiumPlayer({
  dbusName: "org.mpris.MediaPlayer2.chromium.instance2013"
}), true)
assert.equal(MediaModel.isChromiumPlayer({ desktopEntry: "spotify" }), false)

// Browser MPRIS can omit the artist or use "YouTube" placeholders.
const youtubeQuery = MediaModel.lyricsQueryForPlayer({
  desktopEntry: "chromium",
  dbusName: "org.mpris.MediaPlayer2.chromium.instance2013",
  trackTitle: "Alex Warren - Ordinary (Lyrics)",
  trackArtist: "YouTube",
  trackAlbum: "YouTube",
  length: 0
})
assert.equal(youtubeQuery.title, "Alex Warren - Ordinary (Lyrics)")
assert.equal(youtubeQuery.artist, "")
assert.equal(youtubeQuery.album, "")
assert.equal(youtubeQuery.duration, 0)

const titleOnlyQuery = MediaModel.lyricsQueryForPlayer({
  desktopEntry: "chromium",
  dbusName: "org.mpris.MediaPlayer2.chromium.instance2013",
  trackTitle: "Some Song",
  trackArtist: ""
})
assert.equal(titleOnlyQuery.artist, "")
assert.equal(MediaModel.lyricsQueryForPlayer({
  desktopEntry: "chromium",
  dbusName: "org.mpris.MediaPlayer2.chromium.instance2013",
  trackTitle: ""
}), null)

const spotifyQuery = MediaModel.lyricsQueryForPlayer({
  desktopEntry: "spotify",
  dbusName: "org.mpris.MediaPlayer2.spotify",
  trackTitle: "Ordinary",
  trackArtist: "Alex Warren",
  trackAlbum: "Ordinary",
  length: 200
})
assert.equal(spotifyQuery.artist, "Alex Warren")
assert.equal(spotifyQuery.duration, 200)

// YouTube snapshot titles match with the browser's " - YouTube" suffix and
// decoration differences.
assert.equal(MediaModel.youTubeTitlesMatch(
  "Alex Warren - Ordinary (Lyrics)",
  "Alex Warren - Ordinary (Lyrics) - YouTube"
), true)
assert.equal(MediaModel.youTubeTitlesMatch(
  "Harry Styles - As It Was (Official Video)",
  "Harry Styles - As It Was"
), true)
assert.equal(MediaModel.youTubeTitlesMatch("Song A", "Song B"), false)
assert.equal(MediaModel.youTubeTitlesMatch("", "Song B"), false)

const now = Date.now()
function snapshotAt(updatedAt, currentTitle) {
  return JSON.stringify({
    version: 2,
    source: "youtube",
    updatedAt,
    currentTitle: currentTitle || "Alex Warren - Ordinary (Lyrics)",
    currentVideoId: "H5v3kku4y6Q",
    playlistId: "PL1234567890",
    tracks: [
      { title: "Next Song", artist: "Artist", videoId: "abcdefghijk", playlistIndex: 7 }
    ]
  })
}

// A paused or long video keeps a valid snapshot well past 10 minutes.
assert.equal(MediaModel.isYouTubeSnapshotForCurrentTrack(
  snapshotAt(now - 20 * 60 * 1000),
  "Alex Warren - Ordinary (Lyrics) - YouTube",
  now
), true)
assert.equal(MediaModel.parseYouTubeQueueSnapshot(
  snapshotAt(now - 20 * 60 * 1000),
  "Alex Warren - Ordinary (Lyrics) - YouTube",
  now
).length, 1)
assert.equal(MediaModel.isYouTubeSnapshotForCurrentTrack(
  snapshotAt(now - 25 * 60 * 60 * 1000),
  "Alex Warren - Ordinary (Lyrics)",
  now
), false)
assert.equal(MediaModel.isYouTubeSnapshotForCurrentTrack(
  snapshotAt(now + 60 * 1000),
  "Alex Warren - Ordinary (Lyrics)",
  now
), false)
assert.equal(MediaModel.isYouTubeSnapshotForCurrentTrack(
  snapshotAt(now, "Some Other Video - YouTube"),
  "Alex Warren - Ordinary (Lyrics)",
  now
), false)

assert.equal(MediaModel.formatTime(0), "0:00")
assert.equal(MediaModel.formatTime(65), "1:05")
assert.equal(MediaModel.formatTime(3661), "1:01:01")
assert.equal(MediaModel.formatTime(-5), "0:00")

assert.equal(MediaModel.safeArtSource("https://i.scdn.co/image/abc"), "https://i.scdn.co/image/abc")
assert.equal(MediaModel.safeArtSource("https://evil.example/tracker.png"), "")
assert.equal(MediaModel.safeArtSource("file:///home/user/.cache/art.jpg", true), "file:///home/user/.cache/art.jpg")
assert.equal(MediaModel.safeArtSource("file:///home/user/../secret.png", true), "")
assert.equal(MediaModel.safeArtSource("file:///home/user/.cache/art.jpg", false), "")

const parsedLyrics = MediaModel.parseLyricsProviderOutput(JSON.stringify({
  plain: "Line 1",
  synced: "[00:01.00] Line 1",
  source: "lrclib-get",
  offset: 1.5,
  matchIndex: 1,
  matchCount: 3
}))
assert.equal(parsedLyrics.offset, 1.5)
assert.equal(parsedLyrics.matchIndex, 1)
assert.equal(parsedLyrics.matchCount, 3)

assert.equal(MediaModel.playerDisplayName({ desktopEntry: "spotify", identity: "Spotify" }), "Spotify")
assert.equal(MediaModel.playerKind({ desktopEntry: "chromium" }), "chromium")

const pausedPlayer = {
  dbusName: "org.mpris.MediaPlayer2.paused",
  trackTitle: "Paused track",
  isPlaying: false
}
assert.equal(MediaModel.preferredPlayer(
  [pausedPlayer, { dbusName: "org.mpris.MediaPlayer2.playing", trackTitle: "Playing track", isPlaying: true }],
  pausedPlayer.dbusName
), pausedPlayer)
assert.equal(MediaModel.preferredPlayer([pausedPlayer], "missing"), null)
