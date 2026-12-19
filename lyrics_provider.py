#!/usr/bin/env python3

import hashlib
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

LRCLIB = "https://lrclib.net/api"
USER_AGENT = "hat.media/1.4.0 (Omarchy plugin; https://github.com/bezmku/hat-media)"
TIMEOUT = 6
MAX_BYTES = 262144
LOOKUP_BUDGET_SECONDS = 10.0
MAX_ATTEMPTS = 8
MAX_RESULTS = 10
MAX_STORED_MATCHES = 5
MAX_OFFSETS = 500
MIN_OFFSET_SECONDS = -30.0
MAX_OFFSET_SECONDS = 30.0
SEARCH_THRESHOLD = 60
SEARCH_THRESHOLD_NO_ARTIST = 80
PLACEHOLDER_NAMES = {
    "",
    "youtube",
    "youtube music",
    "youtube.com",
    "music.youtube.com",
    "unknown",
    "unknown artist",
}


def clean_text(value, limit=256):
    text = str(value or "").replace("\x00", " ").strip()
    text = re.sub(r"\s+", " ", text)
    return text[:limit].strip()


def clean_title(value):
    text = clean_text(value, 256)
    if not text:
        return ""
    text = re.sub(
        r"\s*-\s*youtube(?:\s+music)?\s*$", "", text, flags=re.IGNORECASE
    ).strip()
    patterns = [
        r"\s*[\(\[]([^)\]]*(official|video|audio|lyrics?|visualizer|mv|hd|4k|remaster(?:ed)?|live|feat\.?|ft\.?|with)[^)\]]*)[\)\]]",
        r"\s*[\(\[]([^)\]]*\bversion\b[^)\]]*)[\)\]]",
        r"\s*-\s*(remaster(?:ed)?(?:\s*\d{2,4})?.*)$",
        r"\s*\|.*$",
    ]
    cleaned = text
    for pattern in patterns:
        cleaned = re.sub(pattern, "", cleaned, flags=re.IGNORECASE).strip()
    cleaned = re.sub(r"\s+", " ", cleaned).strip(" -|")
    return cleaned or text


def clean_artist(value):
    text = clean_text(value, 256)
    if not text:
        return ""
    if text.lower() in PLACEHOLDER_NAMES:
        return ""
    # "Artist - Topic" channels carry the real artist name.
    text = re.sub(r"\s+-\s+topic\s*$", "", text, flags=re.IGNORECASE).strip()
    if not text or text.lower() in PLACEHOLDER_NAMES:
        return ""
    # Keep primary artist; common separators in YT/streams.
    parts = re.split(r"\s*(?:,|&| x |;|\+|\s/\s|\|| feat\.? | ft\.? | featuring )\s*", text, maxsplit=1, flags=re.IGNORECASE)
    primary = clean_text(parts[0], 256) if parts else text
    return primary or text


def clean_album(value):
    text = clean_text(value, 256)
    if text.lower() in PLACEHOLDER_NAMES:
        return ""
    return text


def artist_title_hint(title):
    # YouTube titles often look like "Artist - Song (Official Video)".
    match = re.match(r"^\s*(.{1,80}?)\s+[-\u2013\u2014]\s+(.{1,200})$", title or "")
    if not match:
        return None
    artist = clean_artist(match.group(1))
    song = clean_title(match.group(2))
    if not artist or not song:
        return None
    if artist.lower() == song.lower():
        return None
    return artist, song


def cache_dir():
    root = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache"))
    return root / "omarchy" / "hat.media" / "lyrics"


def cache_key(payload):
    raw = json.dumps(payload, sort_keys=True, ensure_ascii=False)
    return hashlib.sha1(raw.encode("utf-8")).hexdigest()


def read_cache(key):
    path = cache_dir() / f"{key}.json"
    if not path.is_file() or path.is_symlink():
        return None
    try:
        if path.stat().st_size > MAX_BYTES:
            return None
        data = json.loads(path.read_text(encoding="utf-8"))
    except Exception:
        return None
    if not isinstance(data, dict):
        return None
    return data


def write_cache(key, data):
    directory = cache_dir()
    directory.mkdir(parents=True, exist_ok=True)
    path = directory / f"{key}.json"
    tmp = path.with_suffix(".tmp")
    try:
        tmp.write_text(json.dumps(data, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
        os.chmod(tmp, 0o600)
        os.replace(tmp, path)
    except Exception:
        try:
            if tmp.exists():
                tmp.unlink()
        except Exception:
            pass


def offsets_path():
    return cache_dir() / "offsets.json"


def read_offsets():
    path = offsets_path()
    if not path.is_file() or path.is_symlink():
        return {}
    try:
        if path.stat().st_size > MAX_BYTES:
            return {}
        data = json.loads(path.read_text(encoding="utf-8"))
    except Exception:
        return {}
    if not isinstance(data, dict):
        return {}
    cleaned = {}
    for k, v in list(data.items())[-MAX_OFFSETS:]:
        if isinstance(k, str) and len(k) == 40:
            try:
                num = round(float(v), 2)
            except (TypeError, ValueError):
                continue
            if MIN_OFFSET_SECONDS <= num <= MAX_OFFSET_SECONDS and abs(num) >= 0.01:
                cleaned[k] = num
    return cleaned


def get_track_offset(key):
    return read_offsets().get(key, 0.0)


def save_track_offset(title, artist, album="", duration=0, offset=0.0):
    key = track_cache_key(title, artist, album, duration)
    if not key:
        return 0.0
    try:
        num = round(float(offset), 2)
    except (TypeError, ValueError):
        num = 0.0
    num = max(MIN_OFFSET_SECONDS, min(MAX_OFFSET_SECONDS, num))
    offsets = read_offsets()
    if abs(num) < 0.01:
        offsets.pop(key, None)
        num = 0.0
    else:
        offsets.pop(key, None)
        offsets[key] = num
        while len(offsets) > MAX_OFFSETS:
            oldest = next(iter(offsets))
            del offsets[oldest]

    directory = cache_dir()
    directory.mkdir(parents=True, exist_ok=True)
    path = offsets_path()
    tmp = path.with_suffix(".tmp")
    try:
        tmp.write_text(json.dumps(offsets, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
        os.chmod(tmp, 0o600)
        os.replace(tmp, path)
    except Exception:
        try:
            if tmp.exists():
                tmp.unlink()
        except Exception:
            pass
    return num


def track_cache_key(title, artist, album="", duration=0):
    title = clean_title(title)
    artist = clean_artist(artist)
    album = clean_album(album)
    if not title:
        return ""
    try:
        duration = int(float(duration or 0))
    except Exception:
        duration = 0
    if duration < 0 or duration > 86400:
        duration = 0
    return cache_key({"t": title.lower(), "a": artist.lower(), "al": album.lower(), "d": duration})


def fetch_json(url, timeout=TIMEOUT):
    req = urllib.request.Request(url, headers={"Accept": "application/json", "User-Agent": USER_AGENT})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        payload = resp.read(MAX_BYTES + 1)
    if len(payload) > MAX_BYTES:
        raise RuntimeError("response too large")
    return json.loads(payload.decode("utf-8"))


def normalize_lyrics_item(item):
    if not isinstance(item, dict):
        return None
    if item.get("instrumental") is True:
        return {"plain": "", "synced": "", "instrumental": True}
    plain = item.get("plainLyrics") if isinstance(item.get("plainLyrics"), str) else ""
    synced = item.get("syncedLyrics") if isinstance(item.get("syncedLyrics"), str) else ""
    plain = plain.replace("\r\n", "\n").replace("\r", "\n").strip()
    synced = synced.replace("\r\n", "\n").replace("\r", "\n").strip()
    if not plain and not synced:
        return None
    return {"plain": plain[:6000], "synced": synced[:12000], "instrumental": False}


def duration_close(item_duration, wanted_duration):
    try:
        a = float(item_duration)
        b = float(wanted_duration)
    except Exception:
        return False
    if b <= 0:
        return False
    return abs(a - b) <= 7.0


def score_item(item, title, artist, album, duration):
    if not isinstance(item, dict):
        return -999
    score = 0
    it = clean_title(item.get("trackName"))
    ia = clean_artist(item.get("artistName"))
    ial = clean_album(item.get("albumName"))
    t = (title or "").lower()
    a = (artist or "").lower()
    al = (album or "").lower()
    if t and it.lower() == t:
        score += 100
    elif t and it and (t in it.lower() or it.lower() in t):
        score += 40
    if a:
        if ia.lower() == a:
            score += 80
        elif ia and (a in ia.lower() or ia.lower() in a):
            score += 35
    if al and ial and ial.lower() == al:
        score += 15
    if duration > 0:
        if duration_close(item.get("duration"), duration):
            score += 20
        else:
            score -= 15
    if isinstance(item.get("syncedLyrics"), str) and item.get("syncedLyrics").strip():
        score += 25
    if isinstance(item.get("plainLyrics"), str) and item.get("plainLyrics").strip():
        score += 10
    return score


def build_queries(title, artist, album, duration):
    """Return ordered lookup variants, most specific first.

    Browsers often report a channel name as the artist and decorate the title
    with suffixes such as "(Official Video)". Fallbacks cover title-only
    search and the common "Artist - Song" title shape.
    """
    queries = []
    seen = set()

    def add(kind, q_title, q_artist="", q_album="", q_duration=0):
        q_title = clean_title(q_title)
        q_artist = clean_artist(q_artist)
        q_album = clean_album(q_album)
        if not q_title:
            return
        if kind == "get" and not q_artist:
            return
        key = (kind, q_title.lower(), q_artist.lower(), q_album.lower() if kind == "get" else "", q_duration if kind == "get" else 0)
        if key in seen:
            return
        seen.add(key)
        queries.append({
            "kind": kind,
            "title": q_title,
            "artist": q_artist,
            "album": q_album,
            "duration": q_duration if kind == "get" else 0,
        })

    if duration > 0:
        add("get", title, artist, album, duration)
    add("get", title, artist, album, 0)
    add("search", title, artist)
    hint = artist_title_hint(title)
    if hint:
        hint_artist, hint_song = hint
        add("get", hint_song, hint_artist, "", 0)
        add("search", hint_song, hint_artist)
        add("search", hint_song)
    add("search", title)
    return queries


def run_query_matches(query, deadline):
    """Run one query variant. Returns (matches, not_found). Raises on network errors."""
    remaining = deadline - time.monotonic()
    if remaining <= 0:
        raise TimeoutError("lookup budget exhausted")
    timeout = max(0.5, min(TIMEOUT, remaining))

    if query["kind"] == "get":
        params = {"artist_name": query["artist"], "track_name": query["title"]}
        if query["album"]:
            params["album_name"] = query["album"]
        if query["duration"] > 0:
            params["duration"] = str(query["duration"])
        url = LRCLIB + "/get?" + urllib.parse.urlencode(params)
        try:
            item = fetch_json(url, timeout=timeout)
        except urllib.error.HTTPError as e:
            if e.code == 404:
                return [], True
            raise
        normalized = normalize_lyrics_item(item)
        if not normalized:
            return [], True
        threshold = SEARCH_THRESHOLD if query["artist"] else SEARCH_THRESHOLD_NO_ARTIST
        if score_item(item, query["title"], query["artist"], query["album"], query["duration"]) < threshold:
            return [], True
        return [{**normalized, "source": "lrclib-get"}], False

    params = {"track_name": query["title"]}
    if query["artist"]:
        params["artist_name"] = query["artist"]
    url = LRCLIB + "/search?" + urllib.parse.urlencode(params)
    items = fetch_json(url, timeout=timeout)
    if not isinstance(items, list):
        return [], True
    threshold = SEARCH_THRESHOLD if query["artist"] else SEARCH_THRESHOLD_NO_ARTIST
    scored = []
    for item in items[:MAX_RESULTS]:
        normalized = normalize_lyrics_item(item)
        if not normalized:
            continue
        s = score_item(item, query["title"], query["artist"], "", 0)
        if s >= threshold:
            scored.append((s, {**normalized, "source": "lrclib-search"}))
    if not scored:
        return [], True
    scored.sort(key=lambda pair: pair[0], reverse=True)
    return [pair[1] for pair in scored[:MAX_STORED_MATCHES]], False


def merge_matches(existing, incoming):
    merged = []
    seen = set()
    for item in list(existing) + list(incoming):
        if not isinstance(item, dict):
            continue
        sig = (item.get("plain", ""), item.get("synced", ""), bool(item.get("instrumental")))
        if sig in seen:
            continue
        seen.add(sig)
        merged.append({
            "plain": item.get("plain", ""),
            "synced": item.get("synced", ""),
            "instrumental": bool(item.get("instrumental")),
            "source": item.get("source", "lrclib-search"),
        })
        if len(merged) >= MAX_STORED_MATCHES:
            break
    return merged


def select_match_payload(matches, match_index, cached, offset):
    count = len(matches)
    idx = match_index % count
    chosen = matches[idx]
    return {
        "plain": chosen.get("plain", ""),
        "synced": chosen.get("synced", ""),
        "instrumental": bool(chosen.get("instrumental")),
        "source": chosen.get("source", "cache"),
        "cached": cached,
        "matchIndex": idx,
        "matchCount": count,
        "offset": offset,
    }


def lookup(title, artist, album="", duration=0, match_index=0):
    title = clean_title(title)
    artist = clean_artist(artist)
    album = clean_album(album)
    try:
        duration = int(float(duration or 0))
    except Exception:
        duration = 0
    if duration < 0 or duration > 86400:
        duration = 0
    try:
        match_index = max(0, int(match_index or 0))
    except Exception:
        match_index = 0

    if not title:
        return {"plain": "", "synced": "", "instrumental": False, "source": "none", "error": "missing_query"}

    key = cache_key({"t": title.lower(), "a": artist.lower(), "al": album.lower(), "d": duration})
    offset = get_track_offset(key)
    cached = read_cache(key)
    matches = []
    searched_all = False
    if isinstance(cached, dict) and cached.get("cached") is True:
        raw_matches = cached.get("matches")
        if isinstance(raw_matches, list) and raw_matches:
            matches = merge_matches([], raw_matches)
        elif cached.get("plain") or cached.get("synced") or cached.get("instrumental") is True:
            matches = merge_matches([], [cached])
        searched_all = bool(cached.get("searched"))
        if matches and (match_index == 0 or searched_all or len(matches) > 1):
            return select_match_payload(matches, match_index, True, offset)

    queries = build_queries(title, artist, album, duration)
    deadline = time.monotonic() + LOOKUP_BUDGET_SECONDS
    attempts = 0
    for query in queries:
        if match_index > 0 and query["kind"] == "get" and matches:
            continue
        if attempts >= MAX_ATTEMPTS or time.monotonic() >= deadline:
            break
        attempts += 1
        try:
            found, not_found = run_query_matches(query, deadline)
        except urllib.error.HTTPError:
            if matches:
                break
            return {"plain": "", "synced": "", "instrumental": False, "source": "none", "error": "failed", "cached": False, "offset": offset}
        except Exception:
            if matches:
                break
            # Network failure: stop early; the widget retries with backoff.
            return {"plain": "", "synced": "", "instrumental": False, "source": "none", "error": "failed", "cached": False, "offset": offset}
        if found and not not_found:
            matches = merge_matches(matches, found)
            if match_index == 0:
                write_cache(key, {**matches[0], "matches": matches, "searched": query["kind"] == "search", "cached": True})
                return select_match_payload(matches, 0, False, offset)
            if query["kind"] == "search" and len(matches) >= MAX_STORED_MATCHES:
                break

    if matches:
        write_cache(key, {**matches[0], "matches": matches, "searched": True, "cached": True})
        return select_match_payload(matches, match_index, False, offset)

    return {"plain": "", "synced": "", "instrumental": False, "source": "none", "error": "not_found", "cached": False, "offset": offset}


def main(argv):
    if len(argv) >= 2 and argv[1] == "set-offset":
        if len(argv) < 7:
            print(json.dumps({"ok": False, "error": "bad_args"}))
            return 0
        saved = save_track_offset(argv[2], argv[3], argv[4], argv[5], argv[6])
        print(json.dumps({"ok": True, "offset": saved}, separators=(",", ":")))
        return 0

    if len(argv) < 4 or argv[1] != "lookup":
        print(json.dumps({"plain": "", "synced": "", "instrumental": False, "error": "bad_args"}))
        return 0
    title = argv[2]
    artist = argv[3]
    album = argv[4] if len(argv) > 4 else ""
    duration = argv[5] if len(argv) > 5 else "0"
    match_index = argv[6] if len(argv) > 6 else "0"
    try:
        result = lookup(title, artist, album, duration, match_index)
        print(json.dumps(result, ensure_ascii=False, separators=(",", ":")))
        return 0
    except urllib.error.HTTPError as e:
        err = "not_found" if e.code == 404 else f"http_{e.code}"
        print(json.dumps({"plain": "", "synced": "", "instrumental": False, "error": err}))
        return 0
    except Exception:
        print(json.dumps({"plain": "", "synced": "", "instrumental": False, "error": "failed"}))
        return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
