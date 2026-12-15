#!/usr/bin/env python3

import argparse
import base64
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile


PLUGIN_DIR = Path(__file__).resolve().parent
HOST_SCRIPT = PLUGIN_DIR / "youtube_queue_host.py"
EXTENSION_DIR = PLUGIN_DIR / "assets" / "youtube-extension"
HOST_NAME = "hat.media.youtube_queue"
BROWSER_PROFILES = (
    ("Chromium", "chromium", ("chromium", "chromium-browser")),
    ("Google Chrome", "google-chrome", ("google-chrome", "google-chrome-stable")),
    ("Google Chrome Beta", "google-chrome-beta", ("google-chrome-beta",)),
    (
        "Brave",
        "BraveSoftware/Brave-Browser",
        ("brave-browser", "brave"),
    ),
)


def config_home():
    return Path(os.environ.get("XDG_CONFIG_HOME", Path.home() / ".config"))


def extension_id():
    manifest_path = EXTENSION_DIR / "manifest.json"
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    public_key = manifest.get("key")
    if not isinstance(public_key, str):
        raise RuntimeError("The YouTube extension manifest is missing its public key")
    try:
        key_bytes = base64.b64decode(public_key, validate=True)
    except ValueError:
        raise RuntimeError("The YouTube extension public key is invalid") from None
    digest = hashlib.sha256(key_bytes).digest()[:16]
    return "".join(
        chr(ord("a") + (byte >> 4)) + chr(ord("a") + (byte & 15))
        for byte in digest
    )


def browser_config_dirs():
    root = config_home()
    found = []
    for label, relative_path, executables in BROWSER_PROFILES:
        path = root / relative_path
        if path.is_dir() or any(shutil.which(executable) for executable in executables):
            found.append((label, path))
    return found


def write_manifest(path, contents):
    if path.is_symlink():
        raise RuntimeError(f"Refusing to overwrite a symlink: {path}")
    path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
    temporary_path = None
    try:
        with tempfile.NamedTemporaryFile(
            mode="w", encoding="utf-8", dir=path.parent, prefix=".hat-media-", delete=False
        ) as temporary:
            temporary_path = Path(temporary.name)
            os.chmod(temporary_path, 0o644)
            json.dump(contents, temporary, indent=2)
            temporary.write("\n")
            temporary.flush()
            os.fsync(temporary.fileno())
        os.replace(temporary_path, path)
    finally:
        if temporary_path and temporary_path.exists():
            temporary_path.unlink()


def install_youtube_host():
    if not HOST_SCRIPT.is_file():
        raise RuntimeError(f"YouTube native host script is missing: {HOST_SCRIPT}")
    if not EXTENSION_DIR.is_dir():
        raise RuntimeError(f"YouTube extension folder is missing: {EXTENSION_DIR}")

    extension_origin = f"chrome-extension://{extension_id()}/"
    host_manifest = {
        "name": HOST_NAME,
        "description": "Local YouTube queue bridge for the Omarchy media widget",
        "path": str(HOST_SCRIPT),
        "type": "stdio",
        "allowed_origins": [extension_origin],
    }

    os.chmod(HOST_SCRIPT, 0o755)
    browsers = browser_config_dirs()
    if not browsers:
        raise RuntimeError(
            "No supported Chromium browser was found. Install Chromium or Chrome, "
            "then run this setup command again."
        )

    installed = []
    for label, browser_path in browsers:
        manifest_path = browser_path / "NativeMessagingHosts" / f"{HOST_NAME}.json"
        write_manifest(manifest_path, host_manifest)
        installed.append((label, manifest_path))

    print("Registered the local YouTube queue bridge:")
    for label, manifest_path in installed:
        print(f"  {label}: {manifest_path}")
    print(f"\nNext, load this unpacked extension in your browser:\n  {EXTENSION_DIR}")
    print("Open chrome://extensions, enable Developer mode, choose Load unpacked,")
    print("select that folder, then refresh any open YouTube Mix tab.")


def remove_youtube_host():
    removed = []
    mismatched = []
    browsers = browser_config_dirs()
    if not browsers:
        print("No supported Chromium browser was found.")
        return 1

    for label, browser_path in browsers:
        manifest_path = browser_path / "NativeMessagingHosts" / f"{HOST_NAME}.json"
        if not manifest_path.exists():
            continue
        if manifest_path.is_symlink():
            mismatched.append((label, manifest_path))
            continue
        try:
            manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        except (OSError, UnicodeDecodeError, json.JSONDecodeError):
            mismatched.append((label, manifest_path))
            continue
        if manifest.get("name") != HOST_NAME or manifest.get("path") != str(HOST_SCRIPT):
            mismatched.append((label, manifest_path))
            continue
        manifest_path.unlink()
        removed.append((label, manifest_path))

    if removed:
        print("Removed the YouTube native host registration:")
        for label, manifest_path in removed:
            print(f"  {label}: {manifest_path}")
    else:
        print("No matching YouTube native host registration was found.")
    if mismatched:
        print("Left unrelated or unrecognized files untouched:")
        for label, manifest_path in mismatched:
            print(f"  {label}: {manifest_path}")


def check_setup():
    try:
        expected_origin = f"chrome-extension://{extension_id()}/"
    except (OSError, ValueError, RuntimeError) as error:
        print(f"YouTube extension check failed: {error}")
        return 1

    failures = 0
    if not HOST_SCRIPT.is_file() or not os.access(HOST_SCRIPT, os.X_OK):
        print(f"Native host is missing or not executable: {HOST_SCRIPT}")
        failures += 1

    for label, browser_path in browser_config_dirs():
        manifest_path = browser_path / "NativeMessagingHosts" / f"{HOST_NAME}.json"
        try:
            manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        except (OSError, UnicodeDecodeError, json.JSONDecodeError):
            print(f"{label}: native host registration is missing or invalid")
            failures += 1
            continue
        if (
            manifest.get("name") != HOST_NAME
            or manifest.get("path") != str(HOST_SCRIPT)
            or manifest.get("allowed_origins") != [expected_origin]
        ):
            print(f"{label}: native host registration does not match this plugin install")
            failures += 1
            continue
        print(f"{label}: YouTube native host is ready")

    print(f"Load the unpacked browser extension from: {EXTENSION_DIR}")
    if failures:
        return 1
    print("Native messaging setup looks good.")
    return 0


def run_spotify_setup():
    helper = PLUGIN_DIR / "spotify_queue.py"
    result = subprocess.run([sys.executable, str(helper), "setup"], check=False)
    if result.returncode:
        raise RuntimeError(f"Spotify setup exited with status {result.returncode}")


def interactive_setup():
    install_youtube_host()
    print()
    answer = input("Set up Spotify queue access now? [y/N]: ").strip().lower()
    if answer in {"y", "yes"}:
        run_spotify_setup()
    else:
        print("You can set up Spotify later with:")
        print(f"  python3 {PLUGIN_DIR / 'spotify_queue.py'} setup")
    print("\nAdd the widget to the bar with:")
    print("  omarchy bar put hat.media --section right")


def main():
    parser = argparse.ArgumentParser(
        description="Install or check the Omarchy media plugin's local browser integration."
    )
    commands = parser.add_subparsers(dest="command")
    commands.add_parser("install-youtube", help="register the YouTube native messaging host")
    commands.add_parser("remove-youtube", help="remove this plugin's browser registrations")
    commands.add_parser("check", help="check the native messaging host registration")
    arguments = parser.parse_args()

    try:
        if arguments.command == "install-youtube":
            install_youtube_host()
        elif arguments.command == "remove-youtube":
            remove_youtube_host()
        elif arguments.command == "check":
            return check_setup()
        else:
            interactive_setup()
    except (EOFError, OSError, RuntimeError, subprocess.SubprocessError) as error:
        print(f"Media plugin setup failed: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
