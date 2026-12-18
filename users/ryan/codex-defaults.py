"""Merge shared Codex defaults at Home Manager activation time."""

import hashlib
import json
from pathlib import Path
import sys
from tempfile import NamedTemporaryFile
import tomllib

import tomlkit


THEME = "mocha-context-green.tmTheme"
KEYS = ("theme", "status_line", "notifications")


def read(path):
    if path.is_symlink():
        raise ValueError(f"refusing to replace a symlink at {path}")
    try:
        return path.read_bytes()
    except FileNotFoundError:
        return None


def install(path, before, after):
    if before == after:
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    # Keep private files at 0600. Check again in case Codex saved an edit.
    with NamedTemporaryFile(dir=path.parent, delete_on_close=False) as tmp:
        tmp.write(after)
        tmp.close()
        if read(path) != before:
            raise ValueError(f"{path} changed during activation")
        Path(tmp.name).replace(path)


def merge_config(raw, defaults, previous):
    text = (raw or b"").decode()
    expected = tomllib.loads(text)
    tui = expected.setdefault("tui", {})
    if not isinstance(tui, dict):
        raise ValueError("expected a [tui] table")
    updates = {}
    for key, value in defaults.items():
        if key not in tui or (tui[key] == previous.get(key) and tui[key] != value):
            updates[key] = value
    if not updates:
        return raw

    # Preserve comments and layout. Verify that no other value changed.
    doc = tomlkit.parse(text)
    if "tui" not in doc:
        doc["tui"] = tomlkit.table()
    doc["tui"].update(updates)
    merged = tomlkit.dumps(doc)
    tui.update(updates)
    if tomllib.loads(merged) != expected:
        raise ValueError("unexpected changes outside the shared keys")
    return merged.encode()


def sync(home, source):
    config = home / ".codex/config.toml"
    theme = home / ".codex/themes" / THEME
    state = home / ".local/state/nixos/codex-defaults.json"

    # Only record the repo defaults. Never save values from the user's config.
    shared = tomllib.loads((source / "tui.toml").read_text())
    defaults = {key: shared["tui"][key] for key in KEYS}
    data = (source / THEME).read_bytes()
    current = {"tui": defaults, "theme_sha256": hashlib.sha256(data).hexdigest()}
    saved = read(state)
    previous = json.loads(saved) if saved else {}
    if not isinstance(previous, dict) or not isinstance(previous.get("tui", {}), dict):
        raise ValueError("invalid Codex defaults state")

    raw = read(config)
    merged = merge_config(raw, defaults, previous.get("tui", {}))
    local = read(theme)
    if local is None or hashlib.sha256(local).hexdigest() == previous.get("theme_sha256"):
        install(theme, local, data)
    install(config, raw, merged)
    install(state, saved, json.dumps(current, indent=2).encode() + b"\n")


if __name__ == "__main__":
    try:
        sync(Path.home(), Path(sys.argv[1]))
    except (OSError, ValueError, tomlkit.exceptions.TOMLKitError) as error:
        # Parser errors can contain private config text.
        print(f"Warning: could not sync Codex defaults ({type(error).__name__}). "
              "Check ~/.codex and ~/.local/state/nixos/codex-defaults.json.", file=sys.stderr)
