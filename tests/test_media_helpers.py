import importlib.util
import os
from pathlib import Path
import tempfile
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

        def fake_request(url, data=None, headers=None, method=None):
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

        def fake_request(url, data=None, headers=None, method=None):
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
