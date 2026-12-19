import importlib.util
import os
from pathlib import Path
import socket
import tempfile
import threading
import time
import unittest
from unittest.mock import patch


PLUGIN_DIR = Path(__file__).resolve().parents[1]


def load_module(name, filename):
    spec = importlib.util.spec_from_file_location(name, PLUGIN_DIR / filename)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


spotify = load_module("hat_media_spotify_queue", "spotify_queue.py")
youtube_host = load_module("hat_media_youtube_host", "youtube_queue_host.py")
lyrics = load_module("hat_media_lyrics_provider", "lyrics_provider.py")


def spotify_item(uri, title):
    return {
        "name": title,
        "artists": [{"name": "Test artist"}],
        "uri": uri,
    }


class SpotifyQueueTests(unittest.TestCase):
    def test_control_command_ignores_non_json_response_body(self):
        class FakeResponse:
            def __enter__(self):
                return self

            def __exit__(self, *arguments):
                return False

            def read(self, size):
                return b"not-json"

        class FakeOpener:
            def open(self, request, timeout=None):
                return FakeResponse()

        with patch.object(spotify.urllib.request, "build_opener", return_value=FakeOpener()):
            self.assertEqual(spotify.request_json(
                spotify.NEXT_URL, method="POST", expect_json=False
            ), {})
            with self.assertRaisesRegex(RuntimeError, "invalid JSON"):
                spotify.request_json(spotify.QUEUE_URL)

    def test_authorization_callback_connection_is_bounded(self):
        result = {}
        deadline = time.monotonic() + 0.1
        server = spotify.HTTPServer(
            ("127.0.0.1", 0),
            spotify.make_handler("expected-state", result, deadline),
        )
        server.timeout = 1
        worker = threading.Thread(target=server.handle_request, daemon=True)
        worker.start()
        try:
            with socket.create_connection(server.server_address) as client:
                client.sendall(b"GET /callback HTTP/1.1\r\n")
                worker.join(timeout=1)
        finally:
            server.server_close()

        self.assertFalse(worker.is_alive())
        self.assertNotIn("code", result)

    def test_queue_request_has_an_end_to_end_deadline(self):
        def slow_request(*args, **kwargs):
            time.sleep(0.5)

        with patch.object(spotify, "QUEUE_OPERATION_TIMEOUT", 0.05), \
                patch.object(spotify, "load_credentials", return_value={}), \
                patch.object(spotify, "ensure_access_token", return_value="token"), \
                patch.object(spotify, "request_json", side_effect=slow_request):
            with self.assertRaisesRegex(
                spotify.OperationDeadlineExceeded, "queue request timed out"
            ):
                spotify.queue("Current", "Artist")

    def test_playback_action_has_an_end_to_end_deadline(self):
        def slow_request(*args, **kwargs):
            time.sleep(0.5)

        credentials = {"scope": spotify.PLAY_SCOPE}
        with patch.object(spotify, "PLAY_OPERATION_TIMEOUT", 0.05), \
                patch.object(spotify, "load_credentials", return_value=credentials), \
                patch.object(spotify, "ensure_access_token", return_value="token"), \
                patch.object(spotify, "request_json", side_effect=slow_request):
            with self.assertRaisesRegex(
                spotify.OperationDeadlineExceeded, "playback action timed out"
            ):
                spotify.play("spotify:track:0000000000000000000001", 0)

    def test_queue_results_keep_the_original_spotify_queue_positions(self):
        response = {
            "currently_playing": spotify_item(
                "spotify:track:0000000000000000000001", "Current"
            ),
            "queue": [
                {"name": "", "uri": "spotify:track:0000000000000000000002"},
                spotify_item("spotify:track:0000000000000000000003", "Second"),
                spotify_item("spotify:track:0000000000000000000004", "Third"),
            ],
        }

        tracks = spotify.queue_for_current_track(response, "Current", "Test artist")

        self.assertEqual([track["queueIndex"] for track in tracks], [1, 2])

    def test_selecting_later_queue_items_advances_at_a_safe_pace(self):
        current_uri = "spotify:track:0000000000000000000001"
        first_uri = "spotify:track:0000000000000000000002"
        selected_uri = "spotify:track:0000000000000000000003"
        last_uri = "spotify:track:0000000000000000000004"
        items = [
            spotify_item(first_uri, "First"),
            spotify_item(selected_uri, "Selected"),
            spotify_item(last_uri, "Last"),
        ]
        state = {"uri": current_uri, "progress_ms": 5000}
        next_calls = []
        sleep_calls = []

        next_expect_json = []

        def fake_request(url, data=None, headers=None, method=None, deadline=None, expect_json=True):
            if url == spotify.QUEUE_URL:
                return {
                    "currently_playing": spotify_item(current_uri, "Current"),
                    "queue": items,
                }
            if url == spotify.CURRENTLY_PLAYING_URL:
                return {
                    "item": spotify_item(state["uri"], "Playing"),
                    "progress_ms": state["progress_ms"],
                }
            if url == spotify.NEXT_URL and method == "POST":
                next_calls.append(url)
                next_expect_json.append(expect_json)
                state["uri"] = {
                    current_uri: first_uri,
                    first_uri: selected_uri,
                    selected_uri: last_uri,
                }[state["uri"]]
                state["progress_ms"] = 100
                return {}
            raise AssertionError(f"Unexpected Spotify endpoint: {url}")

        with tempfile.TemporaryDirectory(prefix="hat-media-test-") as state_home:
            credentials = {
                "client_id": "exampleClientID1234567890",
                "access_token": "test-token",
                "refresh_token": "test-refresh",
                "expires_at": int(time.time()) + 3600,
                "scope": spotify.SCOPES,
            }
            with patch.dict(os.environ, {"XDG_STATE_HOME": state_home}):
                spotify.save_credentials(credentials)
                with patch.object(spotify, "request_json", side_effect=fake_request), \
                        patch.object(
                            spotify.time, "sleep",
                            side_effect=lambda delay: sleep_calls.append(delay),
                        ):
                    for target_uri, queue_index, expected_skips in (
                        (selected_uri, 1, 2),
                        (last_uri, 2, 3),
                    ):
                        state.update(uri=current_uri, progress_ms=5000)
                        next_calls.clear()
                        next_expect_json.clear()
                        sleep_calls.clear()
                        spotify.play(target_uri, queue_index)
                        self.assertEqual(state["uri"], target_uri)
                        self.assertEqual(len(next_calls), expected_skips)
                        self.assertEqual(next_expect_json, [False] * expected_skips)
                        self.assertEqual(len(sleep_calls), expected_skips - 1)
                        self.assertTrue(all(
                            delay > 0 and delay <= spotify.NEXT_REQUEST_INTERVAL
                            for delay in sleep_calls
                        ))

    def test_queue_position_mismatch_does_not_skip(self):
        current_uri = "spotify:track:0000000000000000000001"
        first_uri = "spotify:track:0000000000000000000002"
        wrong_uri = "spotify:track:0000000000000000000003"
        next_calls = []

        def fake_request(url, data=None, headers=None, method=None, deadline=None):
            if url == spotify.QUEUE_URL:
                return {
                    "currently_playing": spotify_item(current_uri, "Current"),
                    "queue": [spotify_item(first_uri, "First")],
                }
            if url == spotify.NEXT_URL:
                next_calls.append(url)
                return {}
            raise AssertionError(f"Unexpected Spotify endpoint: {url}")

        with tempfile.TemporaryDirectory(prefix="hat-media-test-") as state_home:
            credentials = {
                "client_id": "exampleClientID1234567890",
                "access_token": "test-token",
                "refresh_token": "test-refresh",
                "expires_at": int(time.time()) + 3600,
                "scope": spotify.SCOPES,
            }
            with patch.dict(os.environ, {"XDG_STATE_HOME": state_home}):
                spotify.save_credentials(credentials)
                with patch.object(spotify, "request_json", side_effect=fake_request):
                    with self.assertRaisesRegex(RuntimeError, "queue changed"):
                        spotify.play(wrong_uri, 0)

        self.assertEqual(next_calls, [])

    def test_authorize_binds_registered_redirect_port(self):
        bound_addresses = []

        class FakeServer:
            server_port = 8765
            timeout = 1

            def handle_request(self):
                raise RuntimeError("stop-early")

            def server_close(self):
                pass

        def fake_server(address, handler):
            bound_addresses.append(address)
            return FakeServer()

        with patch.object(spotify, "ReusableHTTPServer", side_effect=fake_server), \
                patch.object(spotify.webbrowser, "open", return_value=True):
            with self.assertRaisesRegex(RuntimeError, "stop-early"):
                spotify.authorize("exampleClientID1234567890")

        self.assertEqual(bound_addresses, [("127.0.0.1", 8765)])


class YouTubeNativeHostTests(unittest.TestCase):
    def test_snapshot_bounds_queue_and_sanitizes_text(self):
        snapshot = youtube_host.make_snapshot({
            "type": "youtube-queue",
            "currentTitle": "Current\nvideo",
            "currentVideoId": "abcdefghijk",
            "playlistId": "PL1234567890",
            "tracks": [
                {"title": f"Next {index}", "artist": "Test\x01artist",
                 "videoId": "lmnopqrstuv", "playlistIndex": index + 2}
                for index in range(5)
            ],
        })

        self.assertEqual(snapshot["version"], 2)
        self.assertEqual(snapshot["currentTitle"], "Current video")
        self.assertEqual(snapshot["currentVideoId"], "abcdefghijk")
        self.assertEqual(snapshot["playlistId"], "PL1234567890")
        self.assertEqual(len(snapshot["tracks"]), 3)
        self.assertEqual(snapshot["tracks"][0]["artist"], "Test artist")
        self.assertEqual(snapshot["tracks"][0]["playlistIndex"], 2)

    def test_rejects_invalid_playlist_identifier(self):
        with self.assertRaisesRegex(ValueError, "playlist ID"):
            youtube_host.make_snapshot({
                "type": "youtube-queue",
                "currentTitle": "Current",
                "currentVideoId": "abcdefghijk",
                "playlistId": "invalid;https://example.test",
                "tracks": [],
            })

    def test_play_request_is_consumed_once_by_the_matching_playlist(self):
        with tempfile.TemporaryDirectory(prefix="hat-media-test-") as cache_home:
            with patch.dict(os.environ, {"XDG_CACHE_HOME": cache_home}):
                youtube_host.write_play_request("lmnopqrstuv", "PL1234567890", 7)
                self.assertIsNone(youtube_host.consume_play_request("PLother"))
                command = youtube_host.consume_play_request("PL1234567890")
                self.assertEqual(command, {
                    "videoId": "lmnopqrstuv",
                    "playlistId": "PL1234567890",
                    "playlistIndex": 7,
                })
                self.assertIsNone(youtube_host.consume_play_request("PL1234567890"))

    def test_play_request_matches_both_youtube_mix_id_forms(self):
        with tempfile.TemporaryDirectory(prefix="hat-media-test-") as cache_home:
            with patch.dict(os.environ, {"XDG_CACHE_HOME": cache_home}):
                youtube_host.write_play_request("lmnopqrstuv", "RD4tLWQ8ByBqs", 6)
                long_mix = "RDGMEMQ1dJ7wXfLlqCjwV0xfSNbAVM4tLWQ8ByBqs"
                command = youtube_host.consume_play_request(long_mix)
                self.assertEqual(command, {
                    "videoId": "lmnopqrstuv",
                    "playlistId": "RD4tLWQ8ByBqs",
                    "playlistIndex": 6,
                })
                youtube_host.write_play_request("lmnopqrstuv", "RD4tLWQ8ByBqs", 6)
                self.assertIsNone(youtube_host.consume_play_request("RDotherMix123"))

    def test_expired_play_request_is_dropped(self):
        with tempfile.TemporaryDirectory(prefix="hat-media-test-") as cache_home:
            with patch.dict(os.environ, {"XDG_CACHE_HOME": cache_home}):
                now_ms = int(time.time() * 1000)
                request = youtube_host.make_play_request("lmnopqrstuv", "PL1234567890", 7, now_ms)
                self.assertEqual(request["playlistIndex"], 7)
                youtube_host.write_play_request("lmnopqrstuv", "PL1234567890", 7)
                self.assertIsNone(youtube_host.consume_play_request(
                    "PL1234567890", now_ms + youtube_host.REQUEST_TTL_MS + 1000
                ))

    def test_request_cli_writes_a_command_for_the_extension(self):
        with tempfile.TemporaryDirectory(prefix="hat-media-test-") as cache_home:
            with patch.dict(os.environ, {"XDG_CACHE_HOME": cache_home}):
                self.assertEqual(youtube_host.main(
                    ["host", "request", "lmnopqrstuv", "PL1234567890", "7"]
                ), 0)
                command = youtube_host.consume_play_request("PL1234567890")
                self.assertEqual(command["videoId"], "lmnopqrstuv")
                self.assertEqual(command["playlistIndex"], 7)
                self.assertEqual(youtube_host.main(
                    ["host", "request", "short", "PL1234567890", "1"]
                ), 2)


class LyricsProviderTests(unittest.TestCase):
    def lyric_item(self, title, artist, duration=200):
        return {
            "trackName": title,
            "artistName": artist,
            "duration": duration,
            "plainLyrics": "Line one\nLine two",
            "syncedLyrics": "[00:01.00] Line one\n[00:05.00] Line two",
        }

    def test_cleans_browser_placeholders_and_youtube_suffix(self):
        self.assertEqual(lyrics.clean_title("Ordinary (Official Video) - YouTube"), "Ordinary")
        self.assertEqual(lyrics.clean_artist("YouTube"), "")
        self.assertEqual(lyrics.clean_artist("YouTube Music"), "")
        self.assertEqual(lyrics.clean_artist("Alex Warren - Topic"), "Alex Warren")
        self.assertEqual(lyrics.clean_album("YouTube"), "")
        self.assertEqual(lyrics.artist_title_hint("Alex Warren - Ordinary (Lyrics)"),
                         ("Alex Warren", "Ordinary"))
        self.assertEqual(lyrics.artist_title_hint("AC/DC - Thunderstruck"),
                         ("AC/DC", "Thunderstruck"))

    def test_channel_name_artist_falls_back_to_title_hint(self):
        calls = []

        def fake_fetch(url, timeout=None):
            calls.append(url)
            if "/get?" in url:
                if "artist_name=Alex+Warren" in url:
                    return self.lyric_item("Ordinary", "Alex Warren")
                raise lyrics.urllib.error.HTTPError(url, 404, "Not Found", {}, None)
            return []

        with tempfile.TemporaryDirectory(prefix="hat-media-test-") as cache_home:
            with patch.dict(os.environ, {"XDG_CACHE_HOME": cache_home}):
                with patch.object(lyrics, "fetch_json", side_effect=fake_fetch):
                    result = lyrics.lookup("Alex Warren - Ordinary (Lyrics)", "Dan Music", "YouTube", 0)

        self.assertEqual(result["plain"], "Line one\nLine two")
        self.assertEqual(result["source"], "lrclib-get")
        self.assertIn("[00:01.00]", result["synced"])
        self.assertTrue(any("track_name=Ordinary" in url and "Alex+Warren" in url for url in calls))

    def test_missing_artist_uses_title_only_search(self):
        calls = []

        def fake_fetch(url, timeout=None):
            calls.append(url)
            if "/search?" in url and "track_name=Some+Song" in url and "artist_name" not in url:
                return [self.lyric_item("Some Song", "Some Artist")]
            return []

        with tempfile.TemporaryDirectory(prefix="hat-media-test-") as cache_home:
            with patch.dict(os.environ, {"XDG_CACHE_HOME": cache_home}):
                with patch.object(lyrics, "fetch_json", side_effect=fake_fetch):
                    result = lyrics.lookup("Some Song", "", "", 0)

        self.assertEqual(result["source"], "lrclib-search")
        self.assertEqual(result["plain"], "Line one\nLine two")
        self.assertTrue(all("artist_name" not in url for url in calls))

    def test_network_failure_stops_after_one_attempt(self):
        calls = []

        def fake_fetch(url, timeout=None):
            calls.append(url)
            raise OSError("network down")

        with tempfile.TemporaryDirectory(prefix="hat-media-test-") as cache_home:
            with patch.dict(os.environ, {"XDG_CACHE_HOME": cache_home}):
                with patch.object(lyrics, "fetch_json", side_effect=fake_fetch):
                    result = lyrics.lookup("Ordinary", "Alex Warren", "", 0)

        self.assertEqual(result["error"], "failed")
        self.assertEqual(len(calls), 1)

    def test_lookup_result_is_cached(self):
        calls = []

        def fake_fetch(url, timeout=None):
            calls.append(url)
            if "/get?" in url:
                return self.lyric_item("Ordinary", "Alex Warren")
            return []

        with tempfile.TemporaryDirectory(prefix="hat-media-test-") as cache_home:
            with patch.dict(os.environ, {"XDG_CACHE_HOME": cache_home}):
                with patch.object(lyrics, "fetch_json", side_effect=fake_fetch):
                    first = lyrics.lookup("Ordinary", "Alex Warren", "", 0)
                    second = lyrics.lookup("Ordinary", "Alex Warren", "", 0)

        self.assertEqual(first["plain"], second["plain"])
        self.assertTrue(second["cached"])
        self.assertEqual(len(calls), 1)

    def test_alternate_match_cycling_and_offset_persistence(self):
        first_item = {
            "trackName": "Ordinary",
            "artistName": "Alex Warren",
            "duration": 200,
            "plainLyrics": "Original lyrics",
            "syncedLyrics": "[00:01.00] Original lyrics",
        }
        second_item = {
            "trackName": "Ordinary",
            "artistName": "Alex Warren",
            "duration": 205,
            "plainLyrics": "Live version lyrics",
            "syncedLyrics": "[00:02.00] Live version lyrics",
        }

        def fake_fetch(url, timeout=None):
            if "/get?" in url:
                return first_item
            if "/search?" in url:
                return [first_item, second_item]
            return []

        with tempfile.TemporaryDirectory(prefix="hat-media-test-") as cache_home:
            with patch.dict(os.environ, {"XDG_CACHE_HOME": cache_home}):
                lyrics.save_track_offset("Ordinary", "Alex Warren", "", 200, 1.5)
                with patch.object(lyrics, "fetch_json", side_effect=fake_fetch):
                    initial = lyrics.lookup("Ordinary", "Alex Warren", "", 200, 0)
                    alternate = lyrics.lookup("Ordinary", "Alex Warren", "", 200, 1)

        self.assertEqual(initial["plain"], "Original lyrics")
        self.assertEqual(initial["offset"], 1.5)
        self.assertEqual(alternate["plain"], "Live version lyrics")
        self.assertEqual(alternate["matchIndex"], 1)
        self.assertEqual(alternate["matchCount"], 2)
        self.assertEqual(alternate["offset"], 1.5)


if __name__ == "__main__":
    unittest.main()
