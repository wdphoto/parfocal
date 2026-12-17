#!/usr/bin/env python3
"""Safely install or uninstall Parfocal for the current local macOS Rex setup.

The installer only edits the server's effective init.lua and the sibling
`parfocal` module symlink. It never reloads config, starts the account's
server, creates a login service, downloads anything, or touches running
controllers or recovery records. Validation may briefly start isolated
private servers with their own socket and state directory to inspect config
and keymaps. It keeps a backup of any config it changes and rolls back on a
failed verification.
"""
from __future__ import annotations

import argparse
import difflib
import json
import os
import re
import shlex
import shutil
import stat
import subprocess
import sys
import tempfile
import time
from dataclasses import dataclass, field
from enum import Enum
from pathlib import Path

BEGIN = "-- BEGIN Parfocal (palette only)"
END = "-- END Parfocal"
PROVENANCE = "-- parfocal installer: "
ERROR_ACTION = "parfocal_load_error"
PARFOCAL_ACTIONS = {
    "parfocal_toggle",
    "parfocal_toggle_column",
    "parfocal_status",
}
REQUIRED_FILES = (
    "action.lua",
    "platform/macos.lua",
    "toggle.sh",
    "accordion.lua",
    "parfocal/controller.lua",
    "parfocal/geometry.lua",
    "parfocal/journal.lua",
    "parfocal/policy.lua",
)
OPTIONAL_BIND = re.compile(
    r'''^\s*rex\.bind\(\s*(['"])(?:[^'"\\]|\\.)*\1\s*,\s*'''
    r'''(['"])(parfocal_toggle|parfocal_toggle_column|parfocal_status)\2\s*\)\s*(?:--.*)?$'''
)


class InstallError(RuntimeError):
    pass


class LinkAction(str, Enum):
    CREATE = "create"
    SAME = "same"
    REMOVE = "remove"
    PRESERVE = "preserve"
    CONFLICT = "conflict"
    ABSENT = "absent"

    def __str__(self) -> str:
        return self.value


@dataclass
class Plan:
    old_text: str
    new_text: str
    link_action: LinkAction
    link_detail: str | None = None
    link_identity: object = None
    warnings: list[str] = field(default_factory=list)
    block: str | None = None
    span: tuple[int, int] | None = None
    lines: list[str] = field(default_factory=list)
    baseline_bindings: object = None
    baseline: object = None


def lua_string(value: str) -> str:
    if any(ord(ch) < 32 for ch in value):
        raise InstallError("path contains a control character and cannot be quoted in Lua")
    return "'" + value.replace("\\", "\\\\").replace("'", "\\'") + "'"


def expected_block(link_path: Path, cli_path: Path, target: Path | None = None,
                   created: bool | None = None, separator: str | None = None) -> str:
    link = lua_string(str(link_path))
    cli = lua_string(str(cli_path))
    prefix = BEGIN + "\n"
    if target is not None:
        meta = {"link": str(link_path), "target": str(target), "created": bool(created),
                "separator": separator}
        prefix += PROVENANCE + json.dumps(meta, sort_keys=True) + "\n"
    return prefix + f"""do
  local ok, err = pcall(function()
    require('parfocal.action')({link}, {cli})
  end)
  if not ok then
    local reason = type(err) == 'string' and err or 'Lua registration failed'
    local message = 'Parfocal load failed: check the parfocal link and run rex config check. ' .. reason
    print(message)
    rex.action{{
      name='parfocal_load_error', title='Parfocal: Load failed — check installation',
      category='Parfocal', description=message,
      run=function() error(message) end,
    }}
  end
end
{END}
"""


def unescape_lua_string(text: str):
    if not (len(text) >= 2 and text[0] == "'" and text[-1] == "'"):
        return None
    body = text[1:-1]
    out = []
    i = 0
    while i < len(body):
        ch = body[i]
        if ch == "\\":
            if i + 1 >= len(body):
                return None
            nxt = body[i + 1]
            if nxt not in ("\\", "'"):
                return None
            out.append(nxt)
            i += 2
        else:
            out.append(ch)
            i += 1
    return "".join(out)


def block_paths(block: str):
    match = re.search(
        r"^    require\('parfocal\.action'\)\(('(?:[^'\\]|\\.)*'), ('(?:[^'\\]|\\.)*')\)$",
        block,
        re.MULTILINE,
    )
    if not match:
        return None
    link = unescape_lua_string(match.group(1))
    cli = unescape_lua_string(match.group(2))
    if link is None or cli is None:
        return None
    return Path(link), Path(cli)


def block_provenance(block: str):
    for line in block.splitlines():
        if line.startswith(PROVENANCE):
            try:
                data = json.loads(line[len(PROVENANCE):])
            except json.JSONDecodeError:
                return None
            if (isinstance(data, dict) and isinstance(data.get("link"), str)
                    and isinstance(data.get("target"), str)
                    and isinstance(data.get("created"), bool)
                    and (data.get("separator") is None or isinstance(data.get("separator"), str))):
                return data
            return None
    return None


def canonical_rex(value: str | None) -> Path:
    explicit = value is not None
    if explicit:
        path = Path(value).expanduser()
        if not path.is_absolute():
            raise InstallError("--rex must be an absolute path")
    else:
        found = shutil.which("rex")
        if not found:
            raise InstallError("rex not found on PATH; pass --rex /absolute/path/to/rex")
        path = Path(found)
    path = Path(os.path.abspath(path))
    # Prefer Rex's stable Current path only for auto-discovery, and only when
    # that binary is actually runnable; an explicit --rex is honored exactly.
    if not explicit:
        parts = list(path.parts)
        for i in range(len(parts) - 2):
            if parts[i] == "Versions" and parts[i + 1].isdigit():
                candidate = Path(*parts[: i + 1], "Current", *parts[i + 2 :])
                if candidate.is_file() and os.access(candidate, os.X_OK):
                    path = candidate
                break
    if not path.is_file() or not os.access(path, os.X_OK):
        raise InstallError(f"Rex executable is not runnable: {path}")
    return path


def locate_module(path: Path) -> Path:
    path = Path(path).expanduser()
    if not path.is_absolute():
        path = Path.cwd() / path
    path = Path(os.path.abspath(path))
    candidates = [path / "lua", path]
    target = next(
        (candidate for candidate in candidates if all((candidate / f).is_file() for f in REQUIRED_FILES)),
        None,
    )
    if target is None:
        missing = [f for f in REQUIRED_FILES if not (path / f).is_file() and not (path / "lua" / f).is_file()]
        raise InstallError(
            f"source checkout is not a complete Parfocal module ({path}); missing: {', '.join(missing)}"
        )
    return target.resolve()


def parse_config_check(stdout: str):
    decoder = json.JSONDecoder()
    index = stdout.find("{")
    while index >= 0:
        try:
            data, _ = decoder.raw_decode(stdout, index)
            if isinstance(data, dict) and "path" in data and "actions" in data:
                return data
        except json.JSONDecodeError:
            pass
        index = stdout.find("{", index + 1)
    raise ValueError("no config check JSON object found")


def run_config_check(rex: Path, config: Path):
    command = [str(rex), "--autostart=false", "config", "check", "--json", str(config)]
    result = subprocess.run(command, text=True, capture_output=True)
    try:
        data = parse_config_check(result.stdout)
    except ValueError as exc:
        detail = (result.stderr or result.stdout).strip()
        raise InstallError(f"config check produced no JSON for {config}: {detail or exc}") from exc
    if result.returncode != 0:
        diagnostics = data.get("diagnostics") or []
        detail = "; ".join(str(item) for item in diagnostics) or (result.stderr or "").strip()
        raise InstallError(f"config check failed for {config}: {detail or 'exit ' + str(result.returncode)}")
    return result.returncode, data


def discover_config(rex: Path) -> Path:
    # Ask the running server which config it actually loaded. config check
    # without a path only resolves the invoking process's default file.
    base = [str(rex), "--autostart=false", "--timeout=5s"]
    identity = subprocess.run(base + ["whoami", "--json"], text=True, capture_output=True)
    if identity.returncode != 0:
        detail = (identity.stderr or identity.stdout).strip()
        raise InstallError(
            "could not identify the running server; start the local server or pass --config"
            + (": " + detail if detail else "")
        )
    try:
        me = json.loads(identity.stdout)
    except json.JSONDecodeError as exc:
        raise InstallError(f"could not read the running server identity: {exc}") from exc
    principal = me.get("principal") if isinstance(me, dict) else None
    endpoint = me.get("endpoint") if isinstance(me, dict) else None
    if not (isinstance(principal, dict) and principal.get("kind") == "peer"
            and principal.get("transport") == "unix"
            and isinstance(endpoint, str) and endpoint.startswith("unix://")
            and principal.get("uid") in (None, os.getuid())):
        raise InstallError(
            "refusing to edit the config of a remote or non-local server; "
            "connect to the local server or pass --config"
        )
    command = base + ["keymap", "--json"]
    result = subprocess.run(command, text=True, capture_output=True)
    if result.returncode != 0:
        detail = (result.stderr or result.stdout).strip()
        raise InstallError(
            "could not determine the running server's config path; start the local server or pass --config"
            + (": " + detail if detail else "")
        )
    try:
        data = json.loads(result.stdout)
    except json.JSONDecodeError as exc:
        raise InstallError(f"could not read the running server's keymap: {exc}") from exc
    config = data.get("config") if isinstance(data, dict) else None
    raw = config.get("path") if isinstance(config, dict) else None
    if not isinstance(raw, str) or not raw:
        raise InstallError("Rex did not report the running server's config path")
    return Path(os.path.abspath(raw))


def resolve_config(value: str | None, rex: Path) -> Path:
    config = discover_config(rex) if value is None else Path(os.path.abspath(Path(value).expanduser()))
    if not config.is_absolute():
        raise InstallError("config path must be absolute")
    if not config.parent.is_dir():
        raise InstallError(f"config directory does not exist: {config.parent}")
    if os.path.lexists(config) and config.is_symlink():
        raise InstallError(f"refusing to edit a symlinked config: {config}; if intentional, keep sibling modules resolvable for the server's effective config path and pass --config with that actual path")
    if config.exists() and not config.is_file():
        raise InstallError(f"config is not a regular file: {config}")
    return config


def read_config(path: Path) -> str:
    if not path.exists():
        return ""
    try:
        return path.read_bytes().decode("utf-8")
    except UnicodeDecodeError as exc:
        raise InstallError(f"config is not valid UTF-8: {path}: {exc}") from exc
    except OSError as exc:
        raise InstallError(f"could not read config {path}: {exc}") from exc


def normalize_diag(item) -> str:
    if isinstance(item, str):
        return item
    return json.dumps(item, sort_keys=True, ensure_ascii=False)


def action_names(data) -> set[str]:
    return {
        action.get("name")
        for action in (data.get("actions") or [])
        if isinstance(action, dict) and action.get("kind") == "lua" and action.get("name")
    }


def normalize_diagnostics(data, replacements=()):
    result = []
    for item in (data.get("diagnostics") or []):
        text = normalize_diag(item)
        for old, new in replacements:
            text = text.replace(old, new)
        result.append(text)
    return result


def diagnostic_messages(data, replacements=()):
    result = []
    for item in (data.get("diagnostics") or []):
        text = item.get("message", "") if isinstance(item, dict) else str(item)
        for old, new in replacements:
            text = text.replace(old, new)
        result.append(text)
    return result


def validate_result(baseline, staged, operation: str):
    base_actions = action_names(baseline) - PARFOCAL_ACTIONS - {ERROR_ACTION}
    got = action_names(staged)
    if ERROR_ACTION in got:
        raise InstallError("staged config registered parfocal_load_error")
    expected = base_actions | PARFOCAL_ACTIONS if operation == "install" else base_actions
    if got != expected:
        missing = sorted(expected - got)
        extra = sorted(got - expected)
        raise InstallError(
            "staged config actions do not match the expected inventory"
            + (f"; missing: {', '.join(missing)}" if missing else "")
            + (f"; unexpected: {', '.join(extra)}" if extra else "")
        )
    if staged.get("bindings") != baseline.get("bindings"):
        raise InstallError(
            f"staged config changed the binding count ({baseline.get('bindings')} -> {staged.get('bindings')})"
        )
    replacements = staged.get("_path_replacements", ())
    baseline_diags = normalize_diagnostics(baseline)
    staged_diags = normalize_diagnostics(staged, replacements)
    staged_messages = diagnostic_messages(staged, replacements)
    if any("parfocal" in item.lower() for item in staged_messages):
        raise InstallError("staged config reported a Parfocal diagnostic: " + "; ".join(staged_diags))
    new_diags = [item for item in staged_diags if item not in baseline_diags]
    if new_diags:
        raise InstallError("staged config introduced diagnostics: " + "; ".join(new_diags))


def effective_bindings(rex: Path, config: Path):
    # Always verify in the private server context: config check's cwd/env can
    # differ from the server's and register a different effective keymap.
    return binding_signatures(keymap_bindings(rex, config))


def validate_staged(rex: Path, config: Path, new_text: str, baseline, *, operation: str,
                    link_name: str, link_target: Path | None, baseline_bindings=None):
    mode = (config.stat().st_mode & 0o777) if config.exists() else 0o600
    with tempfile.TemporaryDirectory(prefix=".parfocal-stage-", dir=str(config.parent)) as temp_dir:
        stage = Path(temp_dir)
        staged_config = stage / config.name
        staged_config.write_bytes(new_text.encode("utf-8"))
        os.chmod(staged_config, mode)
        for entry in os.scandir(config.parent):
            if entry.name in (config.name, stage.name, link_name):
                continue
            os.symlink(str(Path(entry.path)), str(stage / entry.name))
        if link_target is not None:
            os.symlink(str(link_target), str(stage / link_name))
        _, data = run_config_check(rex, staged_config)
        if not data.get("exists"):
            raise InstallError("staged config was not readable by Rex")
        data["_path_replacements"] = ((str(stage), str(config.parent)),)
        validate_result(baseline, data, operation)
        if baseline_bindings is None:
            baseline_bindings = effective_bindings(rex, config)
        if baseline_bindings != effective_bindings(rex, staged_config):
            raise InstallError("staged config changed effective key bindings")


def split_block(text: str):
    lines = text.splitlines(keepends=True)
    begins = [i for i, line in enumerate(lines) if line.rstrip("\r\n") == BEGIN]
    ends = [i for i, line in enumerate(lines) if line.rstrip("\r\n") == END]
    if not begins and not ends:
        return None, lines
    if len(begins) != 1 or len(ends) != 1 or begins[0] >= ends[0]:
        raise InstallError(
            f"ambiguous Parfocal markers in config; expected one {BEGIN!r} followed by one {END!r}"
        )
    return (begins[0], ends[0]), lines


def is_optional_binding(line: str) -> bool:
    return OPTIONAL_BIND.match(line.strip()) is not None


def outside_lines(text: str, span, lines):
    if span is None:
        return text.splitlines()
    start, end = span
    return "".join(lines[:start] + lines[end + 1 :]).splitlines()


def reject_outside_references(text: str, span, lines):
    hits = [
        f"line {number}: {line.strip()}"
        for number, line in enumerate(outside_lines(text, span, lines), 1)
        if "parfocal" in line.lower() and not is_optional_binding(line)
    ]
    if hits:
        raise InstallError(
            "unrecognized Parfocal reference outside the managed block; repair or remove it manually:\n  "
            + "\n  ".join(hits[:8])
        )


MAX_CONFIG_SCAN_ENTRIES = 5000


def config_files_in(config: Path, skip_dir: Path | None = None):
    seen_files, seen_dirs = set(), set()
    scanned = 0

    def visit(directory: Path):
        nonlocal scanned
        try:
            real_dir = os.path.realpath(directory)
        except OSError as exc:
            raise InstallError(f"could not inspect config directory {directory}: {exc}") from exc
        if real_dir in seen_dirs:
            return
        seen_dirs.add(real_dir)
        entries = []
        try:
            with os.scandir(directory) as iterator:
                for entry in iterator:
                    scanned += 1
                    if scanned > MAX_CONFIG_SCAN_ENTRIES:
                        raise InstallError(
                            "config directory scan exceeded its bound; refusing to assume no other "
                            "config uses the shared module link"
                        )
                    entries.append(entry)
        except OSError as exc:
            raise InstallError(f"could not inspect config directory {directory}: {exc}") from exc
        entries.sort(key=lambda entry: entry.name)
        for entry in entries:
            name = entry.name
            if (".before-parfocal." in name or name.startswith(".parfocal-tmp-")
                    or name.startswith(".parfocal-stage-")):
                continue
            path = Path(entry.path)
            if skip_dir is not None and path == skip_dir:
                continue
            try:
                is_dir = entry.is_dir(follow_symlinks=True)
                is_file = entry.is_file(follow_symlinks=True)
                dangling = entry.is_symlink() and not is_dir and not is_file
            except OSError as exc:
                raise InstallError(f"could not inspect config candidate {path}: {exc}") from exc
            if dangling:
                raise InstallError(
                    f"config candidate {path} is a dangling symlink; refusing to assume it "
                    "does not use the shared module link"
                )
            if is_dir:
                yield from visit(path)
            elif is_file and path != config:
                try:
                    key = path.resolve()
                except OSError as exc:
                    raise InstallError(f"could not resolve config candidate {path}: {exc}") from exc
                if key not in seen_files:
                    seen_files.add(key)
                    yield path

    yield from visit(config.parent)


MAX_CONFIG_FILE_BYTES = 8 * 1024 * 1024
MAX_CONFIG_SCAN_BYTES = 64 * 1024 * 1024


def file_mentions_parfocal(path: Path, budget: list[int]) -> bool:
    # Stream bounded chunks so a large symlinked profile cannot exhaust memory.
    # Exceeding a file or aggregate budget, or failing to read, fails closed.
    markers = (
        b"parfocal.", b"parfocal/", b"require('parfocal", b'require("parfocal',
        b'require "parfocal',
    )
    tail = b""
    read_total = 0
    try:
        with path.open("rb") as handle:
            while True:
                chunk = handle.read(65536)
                if not chunk:
                    return False
                read_total += len(chunk)
                budget[0] -= len(chunk)
                if read_total > MAX_CONFIG_FILE_BYTES or budget[0] < 0:
                    raise InstallError(
                        "config scan byte budget exceeded; refusing to assume no other config "
                        "uses the shared module link"
                    )
                data = (tail + chunk).lower()
                if any(marker in data for marker in markers):
                    return True
                tail = data[-(max(len(m) for m in markers) - 1):]
    except OSError as exc:
        raise InstallError(
            f"could not read config candidate {path}: {exc}; refusing to assume it does not "
            "use the shared module link"
        ) from exc


def block_separator(text: str) -> str:
    if text == "":
        return ""
    separator = ""
    if not text.endswith("\n"):
        separator += "\n"
    if not (text + separator).endswith("\n\n"):
        separator += "\n"
    return separator


def append_block(text: str, block: str, separator: str | None = None) -> str:
    if text == "":
        return block
    if separator is None:
        separator = block_separator(text)
    return text + separator + block


def remove_block(text: str, span, lines, separator: str | None = None) -> str:
    start, end = span
    before = "".join(lines[:start])
    after = "".join(lines[end + 1 :])
    if separator is not None:
        if separator and before.endswith(separator):
            before = before[: -len(separator)]
    else:
        # Legacy block without recorded separator: take back one inserted blank line.
        if before.endswith("\r\n\r\n"):
            before = before[:-2]
        elif before.endswith("\n\n"):
            before = before[:-1]
    if before and after and not before.endswith(("\n", "\r")) and not after.startswith(("\n", "\r")):
        before += "\n"
    return before + after


def backup_config(config: Path) -> Path:
    fd, name = tempfile.mkstemp(prefix=config.name + ".before-parfocal.", dir=str(config.parent))
    with os.fdopen(fd, "wb") as handle:
        handle.write(config.read_bytes())
    shutil.copymode(config, name)
    return Path(name)


def atomic_write(path: Path, text: str, mode: int):
    fd, temp_name = tempfile.mkstemp(prefix=".parfocal-tmp-", dir=str(path.parent))
    temp_path = Path(temp_name)
    try:
        with os.fdopen(fd, "wb") as handle:
            handle.write(text.encode("utf-8"))
            handle.flush()
            os.fsync(handle.fileno())
        os.chmod(temp_path, mode)
        os.replace(temp_path, path)
    except BaseException:
        try:
            temp_path.unlink()
        except FileNotFoundError:
            pass
        raise


def inspect_link(link: Path, target: Path | None, operation: str):
    if link.is_symlink():
        current = os.readlink(link)
        if target is not None and current == str(target):
            return "same", current
        if operation == "install":
            return "conflict", current
        resolved = Path(current)
        if not resolved.is_absolute():
            resolved = (link.parent / resolved).resolve()
        if resolved.is_dir() and all((resolved / f).is_file() for f in REQUIRED_FILES):
            return "remove", current
        return "conflict", current
    if os.path.lexists(link):
        return "conflict", "not a symlink"
    return ("create" if operation == "install" else "absent"), None


def show_plan(config: Path, old_text: str, new_text: str, link: Path, link_action: str,
              link_target: Path | None, warnings: list[str]):
    print(f"Config: {config}")
    if link_action == "create":
        print(f"Link:   {link} -> {link_target} (create)")
    elif link_action == "same":
        print(f"Link:   {link} -> {link_target} (already correct)")
    elif link_action == "remove":
        print(f"Link:   {link} -> {os.readlink(link)} (remove)")
    elif link_action == "preserve":
        print(f"Link:   {link} -> {os.readlink(link) if link.is_symlink() else 'exists'} "
              "(preserve; not created by this installer)")
    elif link_action == "conflict":
        print(f"Link:   {link} ({os.readlink(link) if link.is_symlink() else 'exists'}) (conflict)")
    else:
        print(f"Link:   {link} (absent)")
    for warning in warnings:
        print(f"Warning: {warning}")
    if old_text == new_text:
        print("Config block: already correct (no changes).")
    else:
        diff = difflib.unified_diff(
            old_text.splitlines(keepends=True),
            new_text.splitlines(keepends=True),
            fromfile=str(config),
            tofile=str(config) + " (proposed)",
        )
        print("".join(diff), end="")


def confirm_apply(yes: bool) -> bool:
    if yes:
        return True
    if not sys.stdin.isatty():
        raise InstallError("refusing to modify files without --yes or an interactive terminal")
    answer = input("Apply these changes? [y/N] ").strip().lower()
    return answer in ("y", "yes")


def validate_install_plan(rex: Path, config: Path, target: Path, link: Path, plan, baseline=None):
    if baseline is None:
        baseline = plan.baseline
    if baseline is None:
        _, baseline = run_config_check(rex, config)
    baseline_bindings = effective_bindings(rex, config)
    validate_staged(rex, config, plan.new_text, baseline, operation="install",
                    link_name=link.name, link_target=target,
                    baseline_bindings=baseline_bindings)
    plan.baseline_bindings = baseline_bindings
    plan.baseline = baseline
    return plan


def source_warnings(target: Path):
    warnings = []
    source = target.parent if target.name == "lua" else target
    git_dir = source / ".git"
    if git_dir.exists():
        try:
            head = subprocess.run(
                ["git", "-C", str(source), "rev-parse", "--short", "HEAD"],
                text=True, capture_output=True, check=True,
            ).stdout.strip()
            dirty = subprocess.run(
                ["git", "-C", str(source), "status", "--porcelain", "--untracked-files=no"],
                text=True, capture_output=True, check=True,
            ).stdout.strip()
            print(f"Source: {source} (git {head}{', dirty working tree' if dirty else ''})")
            if dirty:
                warnings.append("source checkout has uncommitted changes; the symlink exposes them immediately")
        except (OSError, subprocess.CalledProcessError):
            pass
    return warnings


def plan_install(rex: Path, config: Path, target: Path, link: Path, baseline, old_text: str):
    span, lines = split_block(old_text)
    reject_outside_references(old_text, span, lines)
    link_action, link_detail = inspect_link(link, target, "install")
    link_action = LinkAction(link_action)
    if link_action == "conflict":
        raise InstallError(
            f"refusing to replace existing {link} ({link_detail}); inspect it and resolve the conflict first"
        )
    existing_block, existing_meta = None, None
    if span is not None:
        start, end = span
        existing_block = "".join(lines[start : end + 1])
        existing_meta = block_provenance(existing_block)
    if link_action == "create":
        desired_created = True
    elif (existing_meta is not None and existing_meta.get("link") == str(link)
          and existing_meta.get("target") == str(target)):
        desired_created = existing_meta["created"]
    else:
        desired_created = False
    separator = existing_meta.get("separator") if existing_meta else None
    if span is None:
        significant = [line for line in old_text.splitlines()
                       if line.strip() and not line.strip().startswith("--")]
        if significant and re.match(r"^return(?:\s|$)", significant[-1]):
            raise InstallError(
                f"config {config} ends with a top-level return; add the Parfocal block "
                "manually before that return"
            )
        separator = block_separator(old_text)
    desired_block = expected_block(link, rex, target, desired_created, separator)
    if span is not None:
        if existing_block == desired_block:
            new_text = old_text
        else:
            legacy = existing_meta is None and existing_block == expected_block(link, rex)
            previous = (
                existing_meta is not None
                and existing_meta.get("link") == str(link)
                and existing_meta.get("target") == str(target)
                and existing_block == expected_block(
                    link, rex, target, existing_meta.get("created"),
                    existing_meta.get("separator"))
            )
            if not (legacy or previous):
                raise InstallError(
                    f"existing Parfocal block at {config} differs from the expected installer block "
                    "(local edits or different paths); inspect or uninstall it before installing again"
                )
            if legacy:
                separator = None
                desired_block = expected_block(link, rex, target, desired_created, separator)
            new_text = "".join(lines[:start]) + desired_block + "".join(lines[end + 1 :])
    else:
        new_text = append_block(old_text, desired_block, separator)
    return Plan(old_text=old_text, new_text=new_text, link_action=link_action,
                link_detail=link_detail, block=desired_block, span=span, lines=lines,
                baseline=baseline)


def binding_signatures(bindings):
    groups = {}
    for binding in bindings:
        data = {k: v for k, v in binding.items() if k != "source"}
        group = json.dumps({"keys": binding.get("keys"), "mode": binding.get("mode")},
                           sort_keys=True, ensure_ascii=False)
        groups.setdefault(group, []).append(json.dumps(data, sort_keys=True, ensure_ascii=False))
    return tuple(sorted((group, tuple(stack)) for group, stack in groups.items()))


def keymap_bindings(rex: Path, config: Path):
    # Load the candidate config in a private server to inspect the bindings
    # Rex actually registers, including required modules and multi-line calls.
    # The temporary Unix socket path must stay short for macOS sockaddr_un.
    with tempfile.TemporaryDirectory(dir="/tmp", prefix="parfocal-keymap-") as home:
        endpoint = "unix://" + home + "/rex.sock"
        env = dict(os.environ, TMPDIR=home)
        with tempfile.TemporaryFile() as log:
            server = subprocess.Popen(
                [str(rex), "--autostart=false", "server", "run", "--listen", endpoint,
                 "--restore=false", "--tailscale=false", "--state-dir", home + "/state",
                 "--config", str(config)],
                env=env, cwd=home, stdin=subprocess.DEVNULL, stdout=log, stderr=log,
            )
            try:
                cmd = [str(rex), "--autostart=false", "--server", endpoint, "--timeout=2s"]
                for _ in range(100):
                    if server.poll() is not None:
                        break
                    if Path(home, "rex.sock").exists():
                        info = subprocess.run(cmd + ["whoami", "--json"], env=env,
                                              capture_output=True, text=True)
                        if info.returncode == 0:
                            result = subprocess.run(cmd + ["keymap", "--json"], env=env,
                                                    capture_output=True, text=True)
                            if result.returncode != 0:
                                raise InstallError(
                                    f"could not inspect keymap for {config}: "
                                    + (result.stderr or result.stdout).strip()
                                )
                            try:
                                data = json.loads(result.stdout)
                            except json.JSONDecodeError as exc:
                                raise InstallError(
                                    f"could not parse keymap for {config}: {exc}"
                                ) from exc
                            if not isinstance(data, dict):
                                raise InstallError(f"keymap for {config} was not a JSON object")
                            raw_bindings = data.get("bindings")
                            if raw_bindings is None:
                                bindings = []
                            elif (not isinstance(raw_bindings, list)
                                    or not all(isinstance(b, dict) for b in raw_bindings)):
                                raise InstallError(
                                    f"keymap for {config} reported malformed bindings"
                                )
                            else:
                                bindings = raw_bindings
                            return bindings
                    time.sleep(.05)
                log.seek(0)
                detail = log.read().decode(errors="replace").strip()
                raise InstallError(
                    f"could not load {config} in a private server to inspect keymap"
                    + (": " + detail[-800:] if detail else "")
                )
            finally:
                if server.poll() is None:
                    server.terminate()
                    try:
                        server.wait(timeout=5)
                    except subprocess.TimeoutExpired:
                        server.kill()
                        server.wait()


def validate_uninstall_plan(rex: Path, config: Path, link: Path, plan, baseline=None):
    if baseline is None:
        baseline = plan.baseline
    if baseline is None:
        _, baseline = run_config_check(rex, config)
    if plan.new_text != plan.old_text or plan.link_action == LinkAction.REMOVE:
        # Always inspect the original config in the private-server context so
        # the baseline matches the staged comparison even if cwd/env matters.
        registered = keymap_bindings(rex, config)
        dangling = [
            f"{'/'.join(b.get('keys') or [])} -> {b.get('action')}"
            + (f" at {b.get('source')}" if b.get("source") else "")
            for b in registered if b.get("action") in PARFOCAL_ACTIONS
        ]
        if dangling:
            raise InstallError(
                "remove user-owned Parfocal binding(s) before uninstalling: "
                + ", ".join(sorted(dangling)[:8])
            )
        baseline_bindings = binding_signatures(registered)
        preserved = None
        if plan.link_action == LinkAction.PRESERVE:
            preserved = Path(plan.link_detail)
            if not preserved.is_absolute():
                preserved = link.parent / preserved
        validate_staged(rex, config, plan.new_text, baseline, operation="uninstall",
                        link_name=link.name, link_target=preserved,
                        baseline_bindings=baseline_bindings)
        plan.baseline_bindings = baseline_bindings
    else:
        plan.baseline_bindings = ()
    plan.baseline = baseline
    return plan


def plan_uninstall(rex: Path, config: Path, link: Path, baseline, old_text: str):
    span, lines = split_block(old_text)
    owned_link, expected_target = False, None
    if span is not None:
        reject_outside_references(old_text, span, lines)
        start, end = span
        block = "".join(lines[start : end + 1])
        paths = block_paths(block)
        if paths is None:
            raise InstallError(f"managed Parfocal block at {config} has local edits; remove it manually")
        link_path, cli_path = paths
        if link_path != link:
            raise InstallError(
                f"managed Parfocal block at {config} references a different link path ({link_path}); "
                "remove it manually"
            )
        meta = block_provenance(block)
        separator = None
        if meta is not None:
            expected_target = meta["target"]
            owned_link = meta["created"] and meta["link"] == str(link_path)
            separator = meta.get("separator")
            expected = expected_block(link_path, cli_path, Path(expected_target),
                                      meta["created"], separator)
        else:
            expected = expected_block(link_path, cli_path)
        if block != expected:
            raise InstallError(f"managed Parfocal block at {config} has local edits; remove it manually")
        new_text = remove_block(old_text, span, lines, separator)
    else:
        reject_outside_references(old_text, None, lines)
        new_text = old_text
    link_action, link_detail = inspect_link(link, None, "uninstall")
    link_action = LinkAction(link_action)
    if (link_action == LinkAction.CONFLICT and link.is_symlink() and owned_link
            and link_detail == expected_target):
        link_action = LinkAction.REMOVE
    if link_action == LinkAction.CONFLICT:
        raise InstallError(
            f"refusing to remove {link} because it is not a recognized Parfocal symlink ({link_detail}); "
            "inspect it and remove it manually"
        )
    if span is None and link_action == LinkAction.REMOVE:
        raise InstallError(
            f"refusing to remove {link} because no managed Parfocal block proves ownership; "
            "remove the symlink manually after checking it is not shared"
        )
    if span is not None and link_action == LinkAction.REMOVE:
        if owned_link:
            if link_detail != expected_target:
                raise InstallError(
                    f"refusing to remove {link}: its target changed since installation; inspect it manually"
                )
        else:
            link_action, link_detail = LinkAction.PRESERVE, link_detail
    if link_action == LinkAction.REMOVE:
        others = []
        budget = [MAX_CONFIG_SCAN_BYTES]
        for path in config_files_in(config, skip_dir=link):
            if file_mentions_parfocal(path, budget):
                others.append(str(path))
                break
        if others:
            raise InstallError(
                f"refusing to remove {link} because another config may use it: {', '.join(others[:8])}; "
                "remove it manually after confirming no other config needs it"
            )
    identity = link_identity(link) if link_action == LinkAction.REMOVE else None
    return Plan(old_text=old_text, new_text=new_text, link_action=link_action,
                link_detail=link_detail, link_identity=identity, span=span,
                lines=lines, baseline=baseline)


def restore_config_if_ours(config: Path, plan, backup, old_mode: int):
    if not config.exists():
        return False
    if read_config(config) != plan.new_text:
        detail = f" from {backup}" if backup is not None else ""
        print(
            f"Rollback skipped for {config}: file changed during verification; restore manually{detail}",
            file=sys.stderr,
        )
        return False
    if backup is not None:
        atomic_write(config, backup.read_bytes().decode("utf-8"), old_mode)
    elif not plan.old_text:
        config.unlink()
    return True


def apply_install(rex: Path, config: Path, target: Path, link: Path, baseline, plan, expected=None):
    config_changed = plan.new_text != plan.old_text
    link_create = plan.link_action == LinkAction.CREATE
    backup = None
    link_created = False
    config_written = False
    old_mode = (config.stat().st_mode & 0o777) if config.exists() else 0o600
    try:
        if link_create:
            os.symlink(str(target), str(link))
            link_created = True
        if config_changed:
            if expected is not None:
                recheck_config(config, expected[0], expected[1])
            if config.exists():
                backup = backup_config(config)
            atomic_write(config, plan.new_text, old_mode)
            config_written = True
        _, after = run_config_check(rex, config)
        validate_result(baseline, after, "install")
        if effective_bindings(rex, config) != plan.baseline_bindings:
            raise InstallError("installed config changed effective key bindings")
    except BaseException:
        config_restored = True
        if config_written:
            try:
                config_restored = restore_config_if_ours(config, plan, backup, old_mode)
            except BaseException as rollback_error:
                config_restored = False
                print(f"Rollback failed for {config}: {rollback_error}", file=sys.stderr)
        if link_created:
            if not config_restored:
                print(
                    f"Rollback partial for {link}: kept link because the config edit was preserved",
                    file=sys.stderr,
                )
            else:
                try:
                    if link.is_symlink() and os.readlink(link) == str(target):
                        link.unlink()
                    else:
                        print(
                            f"Rollback skipped for {link}: link was replaced during verification",
                            file=sys.stderr,
                        )
                except OSError as rollback_error:
                    print(f"Rollback failed for {link}: {rollback_error}", file=sys.stderr)
        raise
    return backup, config_changed, link_created


def apply_uninstall(rex: Path, config: Path, link: Path, baseline, plan, expected=None):
    config_changed = plan.new_text != plan.old_text
    backup = None
    config_written = False
    old_mode = (config.stat().st_mode & 0o777) if config.exists() else 0o600
    link_target = os.readlink(link) if plan.link_action == LinkAction.REMOVE else None
    link_removed = False
    try:
        if config_changed:
            if expected is not None:
                recheck_config(config, expected[0], expected[1])
            if config.exists():
                backup = backup_config(config)
            atomic_write(config, plan.new_text, old_mode)
            config_written = True
        if plan.link_action == LinkAction.REMOVE:
            if (not link.is_symlink() or os.readlink(link) != plan.link_detail
                    or link_identity(link) != plan.link_identity):
                raise InstallError(
                    f"{link} changed during validation; refusing to remove the replacement"
                )
            # The post-write config must be exactly what the plan wrote before
            # we capture its identity for the scan/recheck window.
            if read_config(config) != plan.new_text:
                raise InstallError(
                    "config changed during uninstall; refusing to remove the shared link"
                )
            config_identity_before = config_identity(config)
            # Recheck sibling profiles immediately before unlinking so a
            # config added after planning cannot lose its shared link.
            others = []
            budget = [MAX_CONFIG_SCAN_BYTES]
            for path in config_files_in(config, skip_dir=link):
                if file_mentions_parfocal(path, budget):
                    others.append(str(path))
                    break
            if others:
                raise InstallError(
                    f"refusing to remove {link} because another config may use it: {', '.join(others[:8])}; "
                    "remove it manually after confirming no other config needs it"
                )
            # Repeat both checks immediately before unlinking: the scan above
            # may have taken time while another process edited files.
            if (not link.is_symlink() or os.readlink(link) != plan.link_detail
                    or link_identity(link) != plan.link_identity
                    or config_identity(config) != config_identity_before
                    or read_config(config) != plan.new_text):
                raise InstallError(
                    f"config or {link} changed during uninstall validation; refusing to remove it"
                )
            try:
                link.unlink()
            except OSError as error:
                raise InstallError(f"removing {link} failed: {error}") from error
            link_removed = True
        _, after = run_config_check(rex, config)
        validate_result(baseline, after, "uninstall")
        if effective_bindings(rex, config) != plan.baseline_bindings:
            raise InstallError("uninstalled config changed effective key bindings")
    except BaseException:
        if link_removed and link_target is not None:
            try:
                os.symlink(link_target, str(link))
            except OSError as rollback_error:
                print(f"Rollback failed for {link}: {rollback_error}", file=sys.stderr)
        if config_written:
            try:
                restore_config_if_ours(config, plan, backup, old_mode)
            except BaseException as rollback_error:
                print(f"Rollback failed for {config}: {rollback_error}", file=sys.stderr)
        raise
    return backup, config_changed, link_removed


def config_identity(config: Path):
    if not os.path.lexists(config):
        return None
    info = config.lstat()
    if not stat.S_ISREG(info.st_mode):
        raise InstallError(f"config is no longer a regular file: {config}")
    return (info.st_dev, info.st_ino, info.st_mode, info.st_size, info.st_mtime_ns)


def link_identity(link: Path):
    try:
        info = os.lstat(link)
    except FileNotFoundError:
        return None
    except OSError as error:
        raise InstallError(f"could not inspect {link}: {error}") from error
    return (info.st_dev, info.st_ino, info.st_mode, info.st_size, info.st_mtime_ns)


def recheck_config(config: Path, old_text: str, identity):
    try:
        current = config_identity(config)
    except InstallError as error:
        raise InstallError(f"config changed after review; re-run to inspect a fresh diff ({error})") from error
    if current != identity or read_config(config) != old_text:
        raise InstallError("config changed after review; re-run to inspect a fresh diff")


def recheck_link(link: Path, target, plan, operation: str):
    action, detail = inspect_link(link, target, operation)
    if (plan.link_action == LinkAction.REMOVE and link.is_symlink()
            and detail == plan.link_detail):
        action = LinkAction.REMOVE.value
    expected_action = (LinkAction.REMOVE.value if plan.link_action == LinkAction.PRESERVE
                       else plan.link_action.value)
    if action != expected_action or detail != plan.link_detail:
        raise InstallError(f"{link} changed after review; re-run to inspect a fresh plan")
    if plan.link_action == LinkAction.REMOVE and link_identity(link) != plan.link_identity:
        raise InstallError(f"{link} changed after review; re-run to inspect a fresh plan")


def install_command(args, rex: Path, config: Path, target: Path, link: Path):
    identity = config_identity(config)
    old_text = read_config(config)
    plan = plan_install(rex, config, target, link, None, old_text)
    plan.warnings = source_warnings(target)
    no_changes = plan.new_text == old_text and plan.link_action == LinkAction.SAME
    show_plan(config, old_text, plan.new_text, link, plan.link_action, target, plan.warnings)
    if args.dry_run:
        print("Preview only: Rex config validation runs after confirmation before any change.")
        return 0
    if no_changes:
        if args.yes:
            validate_install_plan(rex, config, target, link, plan)
            print("Parfocal is already installed; verified healthy.")
        else:
            print("Parfocal is already installed; no changes made.")
        return 0
    if not confirm_apply(args.yes):
        print("Aborted; no changes made.")
        return 1
    recheck_config(config, old_text, identity)
    recheck_link(link, target, plan, "install")
    plan = validate_install_plan(rex, config, target, link, plan)
    recheck_config(config, old_text, identity)
    recheck_link(link, target, plan, "install")
    backup, config_changed, link_created = apply_install(
        rex, config, target, link, plan.baseline, plan, expected=(old_text, identity))
    print("\nInstalled Parfocal.")
    if config_changed:
        print(f"Config updated: {config}")
        if backup is not None:
            print(f"Backup: {backup}")
    if link_created:
        print(f"Link created: {link} -> {target}")
    print("Reload config when ready (it affects the whole account):")
    print(f"  {shlex.quote(str(rex))} --autostart=false config reload")
    print("Then verify `actions` has parfocal_toggle, parfocal_toggle_column, parfocal_status")
    print("and no parfocal_load_error, and `keymap` has no unexpected binding changes.")
    return 0


def uninstall_command(args, rex: Path, config: Path, link: Path):
    identity = config_identity(config)
    old_text = read_config(config)
    plan = plan_uninstall(rex, config, link, None, old_text)
    no_changes = plan.new_text == old_text and plan.link_action == LinkAction.ABSENT
    show_plan(config, old_text, plan.new_text, link, plan.link_action, None, [])
    if args.dry_run:
        print("Preview only: Rex config validation runs after confirmation before any change.")
        return 0
    if no_changes:
        print("Parfocal is not installed; nothing changed.")
        return 0
    if not confirm_apply(args.yes):
        print("Aborted; no changes made.")
        return 1
    recheck_config(config, old_text, identity)
    recheck_link(link, None, plan, "uninstall")
    plan = validate_uninstall_plan(rex, config, link, plan)
    recheck_config(config, old_text, identity)
    recheck_link(link, None, plan, "uninstall")
    backup, config_changed, link_removed = apply_uninstall(
        rex, config, link, plan.baseline, plan, expected=(old_text, identity))
    print("\nUninstalled Parfocal.")
    if config_changed:
        print(f"Config updated: {config}")
        if backup is not None:
            print(f"Backup: {backup}")
    if link_removed:
        print(f"Link removed: {link}")
    elif plan.link_action == LinkAction.PRESERVE:
        print(f"Link kept: {link} (not created by this installer)")
    print("Reload config when ready (it affects the whole account):")
    print(f"  {shlex.quote(str(rex))} --autostart=false config reload")
    print("Then verify all parfocal_* actions are absent and unrelated actions/bindings remain.")
    return 0


def build_parser():
    parser = argparse.ArgumentParser(
        description="Safely install or uninstall Parfocal for a local macOS Rex setup.",
    )
    parser.add_argument("command", nargs="?", choices=("install", "uninstall"), default="install")
    parser.add_argument("--config", help="absolute path to Rex init.lua (default: the running server's keymap/config path)")
    parser.add_argument("--source", default=str(Path(__file__).resolve().parent.parent),
                        help="Parfocal checkout or module directory (default: this repository)")
    parser.add_argument("--rex", help="absolute path to the rex executable (default: rex on PATH)")
    parser.add_argument("--dry-run", action="store_true", help="show the plan and diff without changing files")
    parser.add_argument("--yes", action="store_true", help="apply without prompting (required when not interactive)")
    return parser


def main(argv=None):
    parser = build_parser()
    args = parser.parse_args(argv)
    try:
        rex = canonical_rex(args.rex)
        config = resolve_config(args.config, rex)
        link = config.parent / "parfocal"
        if args.command == "install":
            target = locate_module(Path(args.source))
            return install_command(args, rex, config, target, link)
        return uninstall_command(args, rex, config, link)
    except InstallError as error:
        print(f"error: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
