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


def spotify_item(uri, title):
    return {
        "name": title,
        "artists": [{"name": "Test artist"}],
        "uri": uri,
    }


class SpotifyQueueTests(unittest.TestCase):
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

    def test_selecting_queue_item_advances_existing_queue(self):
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

        def fake_request(url, data=None, headers=None, method=None, deadline=None):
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
                        patch.object(spotify.time, "sleep"):
                    spotify.play(selected_uri, 1)

        self.assertEqual(state["uri"], selected_uri)
        self.assertEqual(len(next_calls), 2)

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


if __name__ == "__main__":
    unittest.main()
