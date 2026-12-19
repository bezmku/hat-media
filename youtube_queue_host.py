#!/usr/bin/env python3

import json
import os
from pathlib import Path
import select
import struct
import sys
import tempfile
import time


MAX_MESSAGE_SIZE = 16384
MAX_TRACKS = 3
POLL_TIMEOUT_SECONDS = 2.0
POLL_INTERVAL_SECONDS = 0.25
REQUEST_TTL_MS = 15000


class MessageTooLarge(Exception):
    pass


def cache_dir():
    cache_home = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache"))
    return cache_home / "omarchy" / "hat.media"


def is_valid_id(value, min_length, max_length):
    if not isinstance(value, str):
        return False
    return (
        min_length <= len(value) <= max_length
        and value.isascii()
        and value.replace("-", "").replace("_", "").isalnum()
    )


def read_message(stream):
    header = stream.read(4)
    if not header:
        return None
    if len(header) != 4:
        raise ValueError("Incomplete native-message header")
    size = struct.unpack("<I", header)[0]
    if size > MAX_MESSAGE_SIZE:
        raise MessageTooLarge("Native message exceeds size limit")
    payload = stream.read(size)
    if len(payload) != size:
        raise ValueError("Incomplete native-message body")
    return json.loads(payload.decode("utf-8"))


def bounded_text(value, limit):
    if not isinstance(value, str):
        return ""
    cleaned = "".join(
        character if character >= " " and character != "\x7f" else " "
        for character in value
    )
    return " ".join(cleaned.split())[:limit]


def make_snapshot(message):
    if not isinstance(message, dict) or message.get("type") != "youtube-queue":
        raise ValueError("Unexpected queue message")

    raw_tracks = message.get("tracks")
    if not isinstance(raw_tracks, list):
        raise ValueError("Queue tracks must be a list")
    current_video_id = message.get("currentVideoId", "")
    if not is_valid_id(current_video_id, 11, 11):
        raise ValueError("Current YouTube video ID is invalid")
    playlist_id = message.get("playlistId", "")
    if not is_valid_id(playlist_id, 3, 100):
        raise ValueError("YouTube playlist ID is invalid")

    tracks = []
    for item in raw_tracks[:MAX_TRACKS]:
        if not isinstance(item, dict):
            continue
        title = bounded_text(item.get("title"), 256)
        if title:
            playlist_index = item.get("playlistIndex", 0)
            if (
                not isinstance(playlist_index, int)
                or isinstance(playlist_index, bool)
                or not 1 <= playlist_index <= 10000
            ):
                playlist_index = 0
            tracks.append({
                "title": title,
                "artist": bounded_text(item.get("artist"), 256),
                "videoId": item.get("videoId", "") if is_valid_id(item.get("videoId", ""), 11, 11) else "",
                "playlistIndex": playlist_index,
            })

    return {
        "version": 2,
        "source": "youtube",
        "updatedAt": int(time.time() * 1000),
        "currentTitle": bounded_text(message.get("currentTitle"), 256),
        "currentVideoId": current_video_id,
        "playlistId": playlist_id,
        "tracks": tracks,
    }


def write_json_atomic(directory, prefix, target, payload):
    directory.mkdir(mode=0o700, parents=True, exist_ok=True)
    temporary_path = None
    try:
        with tempfile.NamedTemporaryFile(
            mode="w", encoding="utf-8", dir=directory, prefix=prefix, delete=False
        ) as temporary:
            temporary_path = Path(temporary.name)
            os.chmod(temporary_path, 0o600)
            json.dump(payload, temporary, ensure_ascii=False, separators=(",", ":"))
            temporary.flush()
            os.fsync(temporary.fileno())
        os.replace(temporary_path, target)
    finally:
        if temporary_path and temporary_path.exists():
            temporary_path.unlink()


def write_snapshot(snapshot):
    directory = cache_dir()
    write_json_atomic(directory, ".queue-", directory / "youtube-queue.json", snapshot)


def request_path():
    return cache_dir() / "youtube-play-request.json"


def make_play_request(video_id, playlist_id, playlist_index, now_ms=None):
    if not is_valid_id(video_id, 11, 11):
        raise ValueError("YouTube video ID is invalid")
    if not is_valid_id(playlist_id, 3, 100):
        raise ValueError("YouTube playlist ID is invalid")
    try:
        index = int(playlist_index)
    except Exception:
        index = 0
    if index < 1 or index > 10000:
        index = 0
    return {
        "version": 1,
        "videoId": video_id,
        "playlistId": playlist_id,
        "playlistIndex": index,
        "createdAt": int(time.time() * 1000) if now_ms is None else int(now_ms),
    }


def write_play_request(video_id, playlist_id, playlist_index):
    request = make_play_request(video_id, playlist_id, playlist_index)
    directory = cache_dir()
    write_json_atomic(directory, ".play-", request_path(), request)
    return request


def playlists_match(left, right):
    if not isinstance(left, str) or not isinstance(right, str) or not left or not right:
        return False
    if left == right:
        return True
    # YouTube Mix URLs use both "RD<videoId>" and long "RD...<videoId>" forms
    # for the same radio, so compare their trailing seed video ID.
    return (
        left.startswith("RD")
        and right.startswith("RD")
        and len(left) >= 13
        and len(right) >= 13
        and left[-11:] == right[-11:]
    )


def consume_play_request(playlist_id, now_ms=None):
    path = request_path()
    if not path.is_file() or path.is_symlink():
        return None
    now = int(time.time() * 1000) if now_ms is None else int(now_ms)
    try:
        if path.stat().st_size > 2048:
            path.unlink()
            return None
        request = json.loads(path.read_text(encoding="utf-8"))
    except Exception:
        try:
            path.unlink()
        except Exception:
            pass
        return None

    valid = (
        isinstance(request, dict)
        and request.get("version") == 1
        and is_valid_id(request.get("videoId", ""), 11, 11)
        and is_valid_id(request.get("playlistId", ""), 3, 100)
        and isinstance(request.get("playlistIndex"), int)
        and not isinstance(request.get("playlistIndex"), bool)
        and 0 <= request.get("playlistIndex") <= 10000
    )
    created_at = request.get("createdAt") if isinstance(request, dict) else None
    if not valid or not isinstance(created_at, int) or isinstance(created_at, bool):
        try:
            path.unlink()
        except Exception:
            pass
        return None
    if created_at > now + 30000 or now - created_at > REQUEST_TTL_MS:
        try:
            path.unlink()
        except Exception:
            pass
        return None

    requested_playlist = request.get("playlistId", "")
    if playlist_id and not playlists_match(requested_playlist, playlist_id):
        # Another playlist tab owns this request. Leave it until it expires.
        return None

    try:
        path.unlink()
    except Exception:
        pass
    return {
        "videoId": request["videoId"],
        "playlistId": requested_playlist,
        "playlistIndex": request["playlistIndex"],
    }


def wait_for_play_request(playlist_id, timeout=POLL_TIMEOUT_SECONDS):
    """Wait for a click from the widget, or return early when new host input arrives."""
    deadline = time.monotonic() + timeout
    stdin_fd = sys.stdin.fileno() if hasattr(sys.stdin, "fileno") else None
    while True:
        command = consume_play_request(playlist_id)
        if command is not None:
            return command
        if stdin_fd is not None:
            try:
                readable, _, _ = select.select([stdin_fd], [], [], 0)
            except (OSError, ValueError):
                readable = []
            if readable:
                # Let the main loop handle the pending message first.
                return None
        if time.monotonic() >= deadline:
            return None
        time.sleep(POLL_INTERVAL_SECONDS)


def handle_message(message):
    if not isinstance(message, dict):
        raise ValueError("Unexpected message")
    message_type = message.get("type")
    if message_type == "youtube-queue":
        write_snapshot(make_snapshot(message))
        return {"ok": True}
    if message_type == "youtube-queue-poll":
        playlist_id = message.get("playlistId", "")
        if not is_valid_id(playlist_id, 3, 100):
            playlist_id = ""
        request_id = message.get("requestId", "")
        if not isinstance(request_id, str) or len(request_id) > 32:
            request_id = ""
        return {
            "ok": True,
            "requestId": request_id,
            "command": wait_for_play_request(playlist_id),
        }
    raise ValueError("Unexpected message type")


def write_response(response):
    payload = json.dumps(response, separators=(",", ":")).encode("utf-8")
    sys.stdout.buffer.write(struct.pack("<I", len(payload)))
    sys.stdout.buffer.write(payload)
    sys.stdout.buffer.flush()


def main(argv=None):
    argv = sys.argv if argv is None else argv
    if len(argv) >= 2 and argv[1] == "request":
        try:
            request = write_play_request(
                argv[2] if len(argv) > 2 else "",
                argv[3] if len(argv) > 3 else "",
                argv[4] if len(argv) > 4 else "0",
            )
        except ValueError as error:
            sys.stderr.write(str(error) + "\n")
            return 2
        except OSError as error:
            sys.stderr.write(str(error) + "\n")
            return 1
        print(json.dumps({"ok": True, "videoId": request["videoId"]}))
        return 0

    while True:
        try:
            message = read_message(sys.stdin.buffer)
            if message is None:
                return 0
            write_response(handle_message(message))
        except MessageTooLarge:
            return 1
        except (UnicodeDecodeError, json.JSONDecodeError, ValueError):
            try:
                write_response({"ok": False})
            except OSError:
                return 1
        except OSError:
            return 1


if __name__ == "__main__":
    raise SystemExit(main())
