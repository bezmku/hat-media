#!/usr/bin/env python3

import json
import os
from pathlib import Path
import struct
import sys
import tempfile
import time


MAX_MESSAGE_SIZE = 16384
MAX_TRACKS = 3


class MessageTooLarge(Exception):
    pass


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
    if not isinstance(current_video_id, str) or not (
        len(current_video_id) == 11
        and current_video_id.isascii()
        and current_video_id.replace("-", "").replace("_", "").isalnum()
    ):
        raise ValueError("Current YouTube video ID is invalid")
    playlist_id = message.get("playlistId", "")
    if not isinstance(playlist_id, str) or not (
        3 <= len(playlist_id) <= 100
        and playlist_id.isascii()
        and playlist_id.replace("-", "").replace("_", "").isalnum()
    ):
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
                "videoId": item.get("videoId", "")
                if isinstance(item.get("videoId"), str)
                and len(item.get("videoId")) == 11
                and item.get("videoId").isascii()
                and item.get("videoId").replace("-", "").replace("_", "").isalnum()
                else "",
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


def write_snapshot(snapshot):
    cache_home = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache"))
    cache_dir = cache_home / "omarchy" / "hat.media"
    cache_dir.mkdir(mode=0o700, parents=True, exist_ok=True)
    cache_file = cache_dir / "youtube-queue.json"

    temporary_path = None
    try:
        with tempfile.NamedTemporaryFile(
            mode="w", encoding="utf-8", dir=cache_dir, prefix=".queue-", delete=False
        ) as temporary:
            temporary_path = Path(temporary.name)
            os.chmod(temporary_path, 0o600)
            json.dump(snapshot, temporary, ensure_ascii=False, separators=(",", ":"))
            temporary.flush()
            os.fsync(temporary.fileno())
        os.replace(temporary_path, cache_file)
    finally:
        if temporary_path and temporary_path.exists():
            temporary_path.unlink()


def write_response(response):
    payload = json.dumps(response, separators=(",", ":")).encode("utf-8")
    sys.stdout.buffer.write(struct.pack("<I", len(payload)))
    sys.stdout.buffer.write(payload)
    sys.stdout.buffer.flush()


def main():
    while True:
        try:
            message = read_message(sys.stdin.buffer)
            if message is None:
                return 0
            write_snapshot(make_snapshot(message))
            write_response({"ok": True})
        except MessageTooLarge:
            return 1
        except (UnicodeDecodeError, json.JSONDecodeError, ValueError, OSError):
            write_response({"ok": False})


if __name__ == "__main__":
    raise SystemExit(main())
