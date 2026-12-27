# hat.media

A media widget for the Omarchy shell. It keeps playback controls in the bar
when the active workspace has a window, and shows a draggable floating card
when the workspace is empty. The card can also be toggled over open windows by
right-clicking the bar widget. When shown over windows, it moves to the top
center of the window that just lost focus as you switch between windows.
If the window under the card becomes active, it stays in place so the pointer
can reach it; following resumes on the next window switch.

The floating card includes animated playback visuals, album/video artwork, and
an interactive preview of the next three queue items for supported players.
Selecting an item keeps the source queue context: Spotify advances through its
current queue, and YouTube opens the selected item in its original Mix. Lyrics
come from player metadata when available. External lookups through
[LRCLIB](https://lrclib.net) are off by default; enable them from the lyrics
panel. When enabled, the track title, artist, album, and duration are sent to
LRCLIB to find a match. The setting persists and can be disabled from the same
panel. Player-provided lyrics do not require external lookup.

## Requirements

- Omarchy with shell plugins enabled
- Python 3 (standard library only) for browser setup and Spotify integration
- Chromium, Google Chrome, or Brave for YouTube Mix queue support
- A Spotify Developer app for Spotify queue support
- Spotify Premium to start a selected Spotify queue item

Basic MPRIS controls work without Spotify authorization or a browser extension.

## Install

Install the plugin and put its widget in the bar:

```sh
omarchy plugin add https://github.com/bezmku/hat-media.git --enable
omarchy bar put hat.media --section right
```

Run the interactive setup:

```sh
python3 ~/.config/omarchy/plugins/hat.media/setup_plugin.py
```

The setup registers the local YouTube native-messaging bridge for detected
Chromium-based browsers. It then offers to configure Spotify. You can also run
`python3 setup_plugin.py install-youtube`, `python3 setup_plugin.py check`, or
`python3 setup_plugin.py remove-youtube` from the plugin directory.

## Enable YouTube Mix queues

After running the setup command:

1. Open `chrome://extensions` (or `brave://extensions`) and enable
   **Developer mode**.
2. Select **Load unpacked** and choose:
   `~/.config/omarchy/plugins/hat.media/assets/youtube-extension`
3. Refresh the YouTube Mix tab.
4. Open an empty workspace and hover the floating card to see the queue.

The extension supports `youtube.com`, `www.youtube.com`, and `music.youtube.com`,
including YouTube opened by Omarchy's `Super+Y` web-app shortcut. After changing
the extension files, reload it from `chrome://extensions` and refresh the web-app
window.

The extension reads the visible YouTube playlist locally. It sends a bounded
snapshot to the local native host only when the current video changes. No
YouTube login data, cookies, or page contents are read. The native host writes
the snapshot to `~/.cache/omarchy/hat.media/youtube-queue.json`.

If the extension says its native host is unavailable, run
`python3 ~/.config/omarchy/plugins/hat.media/setup_plugin.py check` and restart
the browser after correcting any reported setup issue.

## Enable Spotify queues

Create a Spotify app in the
[Spotify Developer Dashboard](https://developer.spotify.com/dashboard) and add
this redirect URI in its settings:

```text
http://127.0.0.1:8765/callback
```

Then run:

```sh
python3 ~/.config/omarchy/plugins/hat.media/spotify_queue.py setup
```

The terminal prompts for your **Client ID** (not the Client Secret), opens
Spotify's approval page, and requests:

- `user-read-playback-state` to read the queue
- `user-modify-playback-state` to select a queued item while preserving the
  current Spotify queue

Tokens are stored with owner-only permissions in
`~/.local/state/omarchy/hat.media/spotify-token.json`. Authorization uses PKCE;
the plugin never needs your Client Secret. To add the playback permission to
an existing authorization, run the same setup command again and approve it.

Queue selection advances Spotify through its existing queue to the chosen
item; it does not start a standalone track. Spotify playback control requires
Premium and an active Spotify playback device.

## Use the widget

- **Empty workspace:** the floating card appears automatically.
- **Right-click the bar widget:** toggle the floating card over windows (or bind `omarchy-shell media toggleFloating`).
- **Middle-click the bar widget:** cycle the active media player.
- **Scroll on the bar widget or volume pill:** adjust the active player's stream volume.
- **Drag the card:** grab its header (double-click the header grip to reset its position). Its position and lyrics visibility persist across reloads.
- **Source pill:** click the player badge in the card header to switch between active players.
- **Progress bar & synced lyrics:** drag the progress bar or click a synced lyric line to seek when supported by the player.
- **Hover the card:** expand the current player's queue.
- **Lyrics button:** show lyrics from the player, or enable LRCLIB lookup if the
  player doesn't expose them. External lookup is off by default; when enabled,
  track title, artist, album, and duration are sent to LRCLIB only while the
  lyrics panel is open. Hover the lyrics header to adjust/save per-track timing
  offsets or cycle alternate LRCLIB matches.
- **Hide button:** hide the widget; use its bar icon to show it again.

Spotify's queue is fetched once per track and again only when the current track
changes. The YouTube extension updates its local queue snapshot when YouTube's
current video changes.

## Remove

Remove the YouTube browser registration, then remove the plugin:

```sh
python3 ~/.config/omarchy/plugins/hat.media/setup_plugin.py remove-youtube
omarchy plugin remove hat.media
```

Spotify authorization can be removed separately by deleting
`~/.local/state/omarchy/hat.media/spotify-token.json`.

## Development

Validate the plugin after making changes:

```sh
omarchy plugin validate ~/.config/omarchy/plugins/hat.media
omarchy agent look plugin ~/.config/omarchy/plugins/hat.media
python3 -m unittest discover -s ~/.config/omarchy/plugins/hat.media/tests
```

## License

This project is released under the MIT License. See [LICENSE](LICENSE).
