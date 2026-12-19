#!/usr/bin/env python3

import argparse
import base64
import hashlib
import json
import os
import re
import secrets
import signal
import sys
import tempfile
import time
import urllib.error
import urllib.parse
import urllib.request
import webbrowser
from contextlib import contextmanager
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path


AUTH_URL = "https://accounts.spotify.com/authorize"
TOKEN_URL = "https://accounts.spotify.com/api/token"
QUEUE_URL = "https://api.spotify.com/v1/me/player/queue"
CURRENTLY_PLAYING_URL = "https://api.spotify.com/v1/me/player/currently-playing"
NEXT_URL = "https://api.spotify.com/v1/me/player/next"
REGISTERED_REDIRECT_URI = "http://127.0.0.1:8765/callback"
REDIRECT_PATH = urllib.parse.urlsplit(REGISTERED_REDIRECT_URI).path
READ_SCOPE = "user-read-playback-state"
PLAY_SCOPE = "user-modify-playback-state"
SCOPES = f"{READ_SCOPE} {PLAY_SCOPE}"
MAX_RESPONSE_SIZE = 131072
API_REQUEST_TIMEOUT = 10
AUTHORIZATION_TIMEOUT = 180
QUEUE_OPERATION_TIMEOUT = 20
PLAY_OPERATION_TIMEOUT = 60
CALLBACK_CONNECTION_TIMEOUT = 5
NEXT_REQUEST_INTERVAL = 1.2


class OperationDeadlineExceeded(RuntimeError):
    pass


@contextmanager
def operation_deadline(seconds, message):
    started = time.monotonic()
    deadline = started + seconds
    previous_handler = signal.getsignal(signal.SIGALRM)
    previous_timer = signal.getitimer(signal.ITIMER_REAL)

    def handle_timeout(signum, frame):
        raise OperationDeadlineExceeded(message)

    signal.signal(signal.SIGALRM, handle_timeout)
    signal.setitimer(signal.ITIMER_REAL, seconds)
    try:
        yield deadline
    finally:
        signal.setitimer(signal.ITIMER_REAL, 0)
        signal.signal(signal.SIGALRM, previous_handler)
        if previous_timer[0] > 0:
            remaining = previous_timer[0] - (time.monotonic() - started)
            signal.setitimer(
                signal.ITIMER_REAL,
                max(0.001, remaining),
                previous_timer[1],
            )


class NotAuthorized(Exception):
    pass


class SpotifyRequestError(Exception):
    def __init__(self, status):
        super().__init__(f"Spotify request failed with HTTP {status}")
        self.status = status


class SpotifyRedirectHandler(urllib.request.HTTPRedirectHandler):
    def __init__(self, allowed_host):
        super().__init__()
        self.allowed_host = allowed_host

    def redirect_request(self, request, file_pointer, code, message, headers, new_url):
        target = urllib.parse.urlsplit(new_url)
        if target.scheme != "https" or target.hostname != self.allowed_host:
            raise urllib.error.HTTPError(
                new_url, code, "Refusing cross-host Spotify redirect", headers, file_pointer
            )
        return super().redirect_request(
            request, file_pointer, code, message, headers, new_url
        )


def credentials_path():
    state_home = Path(os.environ.get("XDG_STATE_HOME", Path.home() / ".local/state"))
    return state_home / "omarchy" / "hat.media" / "spotify-token.json"


def request_json(url, data=None, headers=None, method=None, deadline=None, expect_json=True):
    timeout = API_REQUEST_TIMEOUT
    if deadline is not None:
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            raise OperationDeadlineExceeded("Spotify operation timed out")
        timeout = min(timeout, remaining)

    request = urllib.request.Request(
        url,
        data=data,
        headers=headers or {},
        method=method or ("POST" if data is not None else "GET"),
    )
    allowed_host = urllib.parse.urlsplit(url).hostname
    opener = urllib.request.build_opener(SpotifyRedirectHandler(allowed_host))
    try:
        with opener.open(request, timeout=timeout) as response:
            payload = response.read(MAX_RESPONSE_SIZE + 1)
    except urllib.error.HTTPError as error:
        raise SpotifyRequestError(error.code) from None
    except urllib.error.URLError:
        raise RuntimeError("Spotify request failed because of a network or TLS error") from None

    if deadline is not None and time.monotonic() >= deadline:
        raise OperationDeadlineExceeded("Spotify operation timed out")
    if len(payload) > MAX_RESPONSE_SIZE:
        raise RuntimeError("Spotify response exceeded the size limit")
    if not payload or not expect_json:
        # Spotify control endpoints sometimes return a non-JSON body even when
        # the command succeeds, so their body is ignored.
        return {}
    try:
        result = json.loads(payload.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError):
        raise RuntimeError("Spotify returned invalid JSON") from None
    if not isinstance(result, dict):
        raise RuntimeError("Spotify returned an unexpected response")
    return result


def save_credentials(credentials):
    path = credentials_path()
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    temporary_path = None
    try:
        with tempfile.NamedTemporaryFile(
            mode="w", encoding="utf-8", dir=path.parent, prefix=".spotify-", delete=False
        ) as temporary:
            temporary_path = Path(temporary.name)
            os.chmod(temporary_path, 0o600)
            json.dump(credentials, temporary, separators=(",", ":"))
            temporary.flush()
            os.fsync(temporary.fileno())
        os.replace(temporary_path, path)
    finally:
        if temporary_path and temporary_path.exists():
            temporary_path.unlink()


def load_credentials():
    path = credentials_path()
    if path.is_symlink() or not path.is_file():
        raise NotAuthorized("Spotify queue is not authorized")
    file_stat = path.stat()
    if file_stat.st_size > 16384 or file_stat.st_mode & 0o077:
        raise RuntimeError("Spotify token file is invalid or has unsafe permissions")
    try:
        credentials = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, UnicodeDecodeError, json.JSONDecodeError):
        raise RuntimeError("Spotify token file is invalid; authorize again") from None
    if not isinstance(credentials, dict) or not all(
        isinstance(credentials.get(key), str)
        for key in ("client_id", "refresh_token", "access_token")
    ):
        raise RuntimeError("Spotify token file is incomplete; authorize again")
    if (
        not re.fullmatch(r"[A-Za-z0-9_-]{8,128}", credentials["client_id"])
        or not credentials["refresh_token"]
        or len(credentials["refresh_token"]) > 8192
        or not credentials["access_token"]
        or len(credentials["access_token"]) > 8192
    ):
        raise RuntimeError("Spotify token file is invalid; authorize again")
    if not isinstance(credentials.get("scope"), str):
        credentials["scope"] = ""
    if not isinstance(credentials.get("expires_at"), int) or isinstance(
        credentials.get("expires_at"), bool
    ):
        raise RuntimeError("Spotify token expiry is invalid; authorize again")
    return credentials


def expires_at(token):
    try:
        expires_in = int(token.get("expires_in", 3600))
    except (TypeError, ValueError):
        raise RuntimeError("Spotify returned an invalid token expiry") from None
    if expires_in < 1 or expires_in > 86400:
        raise RuntimeError("Spotify returned an invalid token expiry")
    return int(time.time()) + expires_in


def token_request(fields, deadline=None):
    data = urllib.parse.urlencode(fields).encode("ascii")
    return request_json(
        TOKEN_URL,
        data=data,
        headers={"Content-Type": "application/x-www-form-urlencoded"},
        deadline=deadline,
    )


def ensure_access_token(credentials, deadline=None):
    if credentials["expires_at"] > int(time.time()) + 60:
        return credentials["access_token"]

    token = token_request({
        "grant_type": "refresh_token",
        "refresh_token": credentials["refresh_token"],
        "client_id": credentials["client_id"],
    }, deadline=deadline)
    access_token = token.get("access_token")
    if not isinstance(access_token, str) or not access_token or len(access_token) > 8192:
        raise RuntimeError("Spotify did not return a refreshed access token")

    credentials["access_token"] = access_token
    credentials["expires_at"] = expires_at(token)
    if isinstance(token.get("refresh_token"), str):
        credentials["refresh_token"] = token["refresh_token"]
    if isinstance(token.get("scope"), str):
        credentials["scope"] = token["scope"]
    save_credentials(credentials)
    return access_token


def bounded_text(value, limit=256):
    if not isinstance(value, str):
        return ""
    cleaned = "".join(
        character if character >= " " and character != "\x7f" else " "
        for character in value
    )
    return " ".join(cleaned.split())[:limit]


def normalized(value):
    return " ".join(bounded_text(value).casefold().split())


def item_summary(item):
    if not isinstance(item, dict):
        return None
    title = bounded_text(item.get("name"))
    if not title:
        return None

    artist_names = []
    artists = item.get("artists")
    if isinstance(artists, list):
        artist_names = [
            bounded_text(artist.get("name"))
            for artist in artists
            if isinstance(artist, dict) and bounded_text(artist.get("name"))
        ]
    show = item.get("show")
    if not artist_names and isinstance(show, dict):
        show_name = bounded_text(show.get("name"))
        if show_name:
            artist_names = [show_name]

    art_url = ""
    images = item.get("album", {}).get("images", []) if isinstance(item.get("album"), dict) else []
    if not images and isinstance(item.get("show"), dict):
        images = item["show"].get("images", [])
    if isinstance(images, list):
        for image in images[:5]:
            if not isinstance(image, dict):
                continue
            candidate = image.get("url")
            if (
                isinstance(candidate, str)
                and len(candidate) <= 2048
                and re.fullmatch(r"https://i\.scdn\.co/[A-Za-z0-9/_-]+", candidate)
            ):
                art_url = candidate
                break

    uri = item.get("uri")
    if not isinstance(uri, str) or not re.fullmatch(r"spotify:(?:track|episode):[A-Za-z0-9]{22}", uri):
        uri = ""
    return {"title": title, "artist": ", ".join(artist_names), "uri": uri, "artUrl": art_url}


def queue_for_current_track(response, current_title, current_artist):
    if not isinstance(response, dict):
        return []
    current = item_summary(response.get("currently_playing"))
    expected_title = normalized(current_title)
    if not current or not expected_title or normalized(current["title"]) != expected_title:
        return []

    expected_artist = normalized(current_artist)
    current_artists = [normalized(name) for name in current["artist"].split(", ") if name]
    if expected_artist and current_artists and not any(
        name in expected_artist for name in current_artists
    ):
        return []

    queue = response.get("queue")
    if not isinstance(queue, list):
        return []
    tracks = []
    for queue_index, item in enumerate(queue):
        summary = item_summary(item)
        if summary:
            summary["queueIndex"] = queue_index
            tracks.append(summary)
        if len(tracks) == 3:
            break
    return tracks


def make_handler(expected_state, result, deadline):
    class CallbackHandler(BaseHTTPRequestHandler):
        def setup(self):
            super().setup()
            remaining = max(0.1, deadline - time.monotonic())
            self.connection.settimeout(min(CALLBACK_CONNECTION_TIMEOUT, remaining))

        def handle(self):
            try:
                super().handle()
            except TimeoutError:
                return

        def do_GET(self):
            parsed = urllib.parse.urlsplit(self.path)
            if parsed.path != REDIRECT_PATH:
                self.send_error(404)
                return

            parameters = urllib.parse.parse_qs(parsed.query)
            state = parameters.get("state", [""])[0]
            if not secrets.compare_digest(state, expected_state):
                result["error"] = "Spotify authorization state did not match"
            elif parameters.get("error"):
                result["error"] = "Spotify authorization was declined"
            else:
                result["code"] = parameters.get("code", [""])[0]
                if not result["code"]:
                    result["error"] = "Spotify did not return an authorization code"

            result["done"] = True
            body = (
                b"Spotify authorization complete. You can close this tab."
                if "code" in result
                else b"Spotify authorization failed. Close this tab and retry."
            )
            self.send_response(200 if "code" in result else 400)
            self.send_header("Content-Type", "text/plain; charset=utf-8")
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, format_string, *args):
            return

    return CallbackHandler


class ReusableHTTPServer(HTTPServer):
    allow_reuse_address = True


def authorize(client_id=None):
    if not client_id:
        client_id = load_credentials()["client_id"]
    if not re.fullmatch(r"[A-Za-z0-9_-]{8,128}", client_id):
        raise RuntimeError("Spotify Client ID has an unexpected format")

    verifier = secrets.token_urlsafe(64)
    challenge = base64.urlsafe_b64encode(
        hashlib.sha256(verifier.encode("ascii")).digest()
    ).rstrip(b"=").decode("ascii")
    state = secrets.token_urlsafe(32)
    result = {}

    parsed_redirect = urllib.parse.urlsplit(REGISTERED_REDIRECT_URI)
    redirect_host = parsed_redirect.hostname or "127.0.0.1"
    redirect_port = parsed_redirect.port or 8765
    deadline = time.monotonic() + AUTHORIZATION_TIMEOUT
    try:
        server = ReusableHTTPServer(
            (redirect_host, redirect_port), make_handler(state, result, deadline)
        )
    except OSError as error:
        raise RuntimeError(
            f"Could not listen on {redirect_host}:{redirect_port} for Spotify callback: {error}"
        ) from None
    server.timeout = 1
    redirect_uri = f"http://{redirect_host}:{server.server_port}{REDIRECT_PATH}"
    parameters = urllib.parse.urlencode({
        "client_id": client_id,
        "response_type": "code",
        "redirect_uri": redirect_uri,
        "scope": SCOPES,
        "state": state,
        "code_challenge_method": "S256",
        "code_challenge": challenge,
    })
    authorization_url = f"{AUTH_URL}?{parameters}"

    try:
        with operation_deadline(AUTHORIZATION_TIMEOUT, "Spotify authorization timed out"):
            print("Opening Spotify authorization in your browser.")
            if not webbrowser.open(authorization_url):
                print("Open this URL to authorize the widget:")
                print(authorization_url)
            print("Waiting for Spotify authorization...")

            while not result.get("done") and time.monotonic() < deadline:
                server.timeout = min(1, max(0.01, deadline - time.monotonic()))
                server.handle_request()

            if "error" in result:
                raise RuntimeError(result["error"])
            if not result.get("code"):
                raise RuntimeError("Spotify authorization timed out")

            token = token_request({
                "grant_type": "authorization_code",
                "code": result["code"],
                "redirect_uri": redirect_uri,
                "client_id": client_id,
                "code_verifier": verifier,
            }, deadline=deadline)
    finally:
        server.server_close()

    access_token = token.get("access_token")
    refresh_token = token.get("refresh_token")
    scopes = token.get("scope", "")
    granted_scopes = set(scopes.split()) if isinstance(scopes, str) else set()
    required_scopes = set(SCOPES.split())
    if (
        not isinstance(access_token, str) or not access_token or len(access_token) > 8192
        or not isinstance(refresh_token, str) or not refresh_token or len(refresh_token) > 8192
        or not required_scopes.issubset(granted_scopes)
    ):
        raise RuntimeError("Spotify did not return the required authorization tokens")

    save_credentials({
        "client_id": client_id,
        "access_token": access_token,
        "refresh_token": refresh_token,
        "expires_at": expires_at(token),
        "scope": scopes,
    })
    print("Spotify queue authorization completed.")


def setup_spotify():
    try:
        saved_client_id = load_credentials()["client_id"]
    except NotAuthorized:
        saved_client_id = ""

    if saved_client_id:
        prompt = "Spotify Client ID (Enter reuses the saved ID): "
    else:
        prompt = "Spotify Client ID (from your Spotify Developer Dashboard): "
    client_id = input(prompt).strip() or saved_client_id
    if not client_id:
        raise RuntimeError("A Spotify Client ID is required")
    authorize(client_id)


def queue(current_title, current_artist):
    with operation_deadline(QUEUE_OPERATION_TIMEOUT, "Spotify queue request timed out") as deadline:
        credentials = load_credentials()
        access_token = ensure_access_token(credentials, deadline=deadline)
        response = request_json(
            QUEUE_URL,
            headers={"Authorization": f"Bearer {access_token}"},
            deadline=deadline,
        )
        print(json.dumps({
            "tracks": queue_for_current_track(response, current_title, current_artist)
        }, ensure_ascii=False, separators=(",", ":")))


def currently_playing(access_token, deadline=None):
    response = request_json(
        CURRENTLY_PLAYING_URL,
        headers={"Authorization": f"Bearer {access_token}"},
        deadline=deadline,
    )
    item = response.get("item")
    uri = item.get("uri") if isinstance(item, dict) else None
    try:
        progress_ms = int(response.get("progress_ms"))
    except (TypeError, ValueError):
        progress_ms = -1
    if not isinstance(uri, str) or not re.fullmatch(
        r"spotify:(?:track|episode):[A-Za-z0-9]{22}", uri
    ):
        return {"uri": "", "progress_ms": -1}
    return {"uri": uri, "progress_ms": progress_ms}


def wait_for_track(access_token, expected_uri, previous_uri, previous_progress, deadline):
    track_deadline = min(time.monotonic() + 15, deadline)
    while time.monotonic() < track_deadline:
        state = currently_playing(access_token, deadline=deadline)
        if state["uri"] == expected_uri:
            if expected_uri != previous_uri:
                return state
            if previous_progress >= 1000 and state["progress_ms"] < previous_progress - 500:
                return state
        time.sleep(min(0.25, max(0, track_deadline - time.monotonic())))
    raise RuntimeError("Spotify did not advance to the selected queue item")


def play(uri, queue_index):
    if not re.fullmatch(r"spotify:(?:track|episode):[A-Za-z0-9]{22}", uri):
        raise RuntimeError("Spotify queue item has an invalid URI")
    if queue_index < 0 or queue_index > 2:
        raise RuntimeError("Spotify queue index is out of range")

    with operation_deadline(PLAY_OPERATION_TIMEOUT, "Spotify playback action timed out") as deadline:
        credentials = load_credentials()
        if PLAY_SCOPE not in credentials["scope"].split():
            raise PermissionRequired("Spotify playback permission is missing; reauthorize the widget")

        access_token = ensure_access_token(credentials, deadline=deadline)
        authorization = {"Authorization": f"Bearer {access_token}"}
        queue_response = request_json(QUEUE_URL, headers=authorization, deadline=deadline)
        current_summary = item_summary(queue_response.get("currently_playing"))
        queue_items = queue_response.get("queue")
        if not current_summary or not isinstance(queue_items, list):
            raise RuntimeError("Spotify returned no active queue")
        if queue_index >= len(queue_items):
            raise RuntimeError("Spotify's queue changed; wait for the next track and try again")

        selected = item_summary(queue_items[queue_index])
        if not selected or selected["uri"] != uri:
            raise RuntimeError("Spotify's queue changed; wait for the next track and try again")

        state = currently_playing(access_token, deadline=deadline)
        if state["uri"] != current_summary["uri"]:
            raise RuntimeError("Spotify's current track changed; try selecting the queue item again")

        last_next_at = None
        for next_item in queue_items[:queue_index + 1]:
            target = item_summary(next_item)
            if not target or not target["uri"]:
                raise RuntimeError("Spotify returned an invalid item in its queue")

            if target["uri"] == state["uri"] and 0 <= state["progress_ms"] < 1000:
                progress_deadline = min(time.monotonic() + 3, deadline)
                while time.monotonic() < progress_deadline and state["progress_ms"] < 1000:
                    time.sleep(min(0.25, max(0, progress_deadline - time.monotonic())))
                    state = currently_playing(access_token, deadline=deadline)
                    if state["uri"] != target["uri"]:
                        raise RuntimeError("Spotify's queue changed during playback")
                if state["progress_ms"] < 1000:
                    raise RuntimeError("Spotify playback is paused; resume it before selecting a queue item")

            previous_uri = state["uri"]
            previous_progress = state["progress_ms"]
            if last_next_at is not None:
                delay = NEXT_REQUEST_INTERVAL - (time.monotonic() - last_next_at)
                if delay > 0:
                    time.sleep(delay)
            request_json(
                NEXT_URL,
                headers=authorization,
                method="POST",
                deadline=deadline,
                expect_json=False,
            )
            last_next_at = time.monotonic()
            state = wait_for_track(
                access_token,
                target["uri"],
                previous_uri,
                previous_progress,
                deadline,
            )


class PermissionRequired(Exception):
    pass


def main():
    parser = argparse.ArgumentParser()
    subparsers = parser.add_subparsers(dest="command", required=True)
    subparsers.add_parser("setup", help="prompt for a Spotify Client ID and authorize")
    authorize_parser = subparsers.add_parser("authorize")
    authorize_parser.add_argument("--client-id")
    queue_parser = subparsers.add_parser("queue")
    queue_parser.add_argument("title")
    queue_parser.add_argument("artist")
    play_parser = subparsers.add_parser("play")
    play_parser.add_argument("uri")
    play_parser.add_argument("queue_index", type=int)
    arguments = parser.parse_args()

    try:
        if arguments.command == "setup":
            setup_spotify()
        elif arguments.command == "authorize":
            authorize(arguments.client_id)
        elif arguments.command == "queue":
            queue(arguments.title, arguments.artist)
        else:
            play(arguments.uri, arguments.queue_index)
    except NotAuthorized as error:
        print(str(error), file=sys.stderr)
        return 3
    except PermissionRequired as error:
        print(str(error), file=sys.stderr)
        return 4
    except (OSError, RuntimeError, SpotifyRequestError) as error:
        print(str(error), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
