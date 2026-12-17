"""Exercise the macOS installer/uninstaller in temporary configs only."""
from __future__ import annotations

import importlib.util
import json
import shutil
import subprocess as sp
import sys
import tempfile
import types
from pathlib import Path

from cold_start import cold_inventory

repo = Path(__file__).resolve().parents[1]
installer = repo / "tools" / "parfocal_install.py"
cli = shutil.which("rex")
assert cli and Path(cli).is_absolute()
healthy = {"parfocal_toggle", "parfocal_toggle_column", "parfocal_status"}
unrelated_text = (
    'rex.action{name="existing", title="Existing", run=function() end}\n'
    'rex.bind("alt+cmd+9", "existing")\n'
)
unrelated_bindings = {(("alt+cmd+9",), "existing")}
optional = next(line.strip() for line in (repo / "INSTALL.md").read_text().splitlines()
                if line.strip().startswith("rex.bind(") and "parfocal_toggle" in line)
optional_binding = {(("shift+cmd+f",), "parfocal_toggle")}


def run(tool, *args, stdin=sp.DEVNULL, check=False):
    result = sp.run(
        [sys.executable, "-B", str(tool), *map(str, args)],
        cwd=repo,
        stdin=stdin,
        text=True,
        capture_output=True,
    )
    if check and result.returncode != 0:
        raise AssertionError((result.returncode, result.stdout, result.stderr))
    return result


def config_check(path, *, ok=True):
    result = sp.run(
        [cli, "--autostart=false", "config", "check", "--json", str(path)],
        text=True,
        capture_output=True,
    )
    if ok and result.returncode != 0:
        raise AssertionError((result.returncode, result.stdout, result.stderr))
    # Config check can print a guarded Lua message before the JSON object.
    start = result.stdout.find("{")
    data = json.loads(result.stdout[start:])
    return result, data


def lua_actions(data):
    return {a["name"] for a in data.get("actions", []) if a.get("kind") == "lua"}


def make_case(tmp, original=unrelated_text, name="init.lua"):
    base = Path(tmp)
    config_dir = base / "config dir"
    config_dir.mkdir()
    config = config_dir / name
    if original is not None:
        config.write_text(original)
    return base, config_dir, config


with tempfile.TemporaryDirectory(prefix="pf installer ") as tmp:
    base, config_dir, config = make_case(tmp)
    link = config_dir / "parfocal"
    backup_prefix = config.name + ".before-parfocal."

    # Dry run does not change anything.
    dry = run(installer, "install", "--dry-run", "--config", config, "--source", repo)
    assert dry.returncode == 0, (dry.stdout, dry.stderr)
    assert dry.stdout.count("BEGIN Parfocal") == 1
    assert config.read_text() == unrelated_text and not link.exists()
    print("PASS: dry-run shows the config diff without writing")

    # A dry-run must not execute the live config or its load-time side effects.
    side_dir = base / "dry side effect"
    side_dir.mkdir()
    side_config = side_dir / "init.lua"
    sentinel = side_dir / "loaded"
    side_config.write_text(
        "local f = assert(io.open(" + json.dumps(str(sentinel)) + ", 'w'))\n"
        "f:write('loaded')\nf:close()\n" + unrelated_text
    )
    preview = run(installer, "install", "--dry-run", "--config", side_config, "--source", repo)
    assert preview.returncode == 0 and not sentinel.exists()
    print("PASS: dry-run does not execute the live config")

    # A non-interactive apply without --yes refuses and changes nothing.
    refused = run(installer, "install", "--config", config, "--source", repo)
    assert refused.returncode == 1 and "refusing to modify files without --yes" in refused.stderr
    assert config.read_text() == unrelated_text and not link.exists()
    print("PASS: non-interactive apply requires --yes")

    # Fresh install, exact action/binding inventory, backup, and idempotency.
    installed = run(installer, "install", "--yes", "--config", config, "--source", repo, check=True)
    assert "Installed Parfocal." in installed.stdout
    assert link.is_symlink() and link.resolve() == (repo / "lua").resolve()
    assert config.read_text() != unrelated_text
    assert "BEGIN Parfocal" in config.read_text()
    backups = list(config_dir.glob(backup_prefix + "*"))
    assert len(backups) == 1 and backups[0].read_text() == unrelated_text
    _, after = config_check(config)
    assert lua_actions(after) == {"existing"} | healthy
    assert after["bindings"] == 1
    assert "parfocal_load_error" not in lua_actions(after)
    assert cold_inventory(cli, config) == ({"existing"} | healthy, unrelated_bindings)

    again = run(installer, "install", "--yes", "--config", config, "--source", repo, check=True)
    assert "already installed" in again.stdout
    assert len(list(config_dir.glob(backup_prefix + "*"))) == 1
    installed_text = config.read_text()
    print("PASS: clean install, idempotency, backup, actions, bindings and cold start")

    # A user-owned optional binding survives reinstall but blocks uninstall
    # until the user removes it, so Parfocal never leaves a dangling key.
    with_binding = installed_text + optional + "\n"
    config.write_text(with_binding)
    repeated = run(installer, "install", "--yes", "--config", config, "--source", repo, check=True)
    assert "already installed" in repeated.stdout and config.read_text() == with_binding
    assert cold_inventory(cli, config) == (
        {"existing"} | healthy, unrelated_bindings | optional_binding)
    refused = run(installer, "uninstall", "--yes", "--config", config, "--source", repo)
    assert refused.returncode == 1 and "remove user-owned Parfocal binding" in refused.stderr
    assert config.read_text() == with_binding and link.is_symlink()
    config.write_text(installed_text)
    print("PASS: optional binding is preserved on install and must be removed before uninstall")

    # Missing link repair keeps the exact block and only recreates the link.
    link.unlink()
    repaired = run(installer, "install", "--yes", "--config", config, "--source", repo, check=True)
    assert "Link created:" in repaired.stdout
    assert config.read_text() == installed_text and link.is_symlink()
    print("PASS: missing link repair")

    # A modified managed block is refused by install and uninstall.
    modified_text = installed_text.replace("-- END Parfocal", "-- local edit\n-- END Parfocal")
    config.write_text(modified_text)
    for command in ("install", "uninstall"):
        bad = run(installer, command, "--yes", "--config", config, "--source", repo)
        assert bad.returncode == 1 and "local edits" in bad.stderr
        assert config.read_text() == modified_text and link.is_symlink()
    config.write_text(installed_text)
    print("PASS: modified managed block is refused")

    # Uninstall restores the exact original file and removes only our link.
    uninstalled = run(installer, "uninstall", "--yes", "--config", config, "--source", repo, check=True)
    assert "Uninstalled Parfocal." in uninstalled.stdout
    assert config.read_text() == unrelated_text
    assert not link.exists() and not link.is_symlink()
    assert len(list(config_dir.glob(backup_prefix + "*"))) == 2
    _, clean = config_check(config)
    assert lua_actions(clean) == {"existing"} and clean["bindings"] == 1
    assert cold_inventory(cli, config) == ({"existing"}, unrelated_bindings)
    again = run(installer, "uninstall", "--yes", "--config", config, "--source", repo, check=True)
    assert "not installed" in again.stdout
    assert len(list(config_dir.glob(backup_prefix + "*"))) == 2
    print("PASS: uninstall restores baseline, removes link, and is idempotent")

    # Separator and final-newline bytes outside the block round-trip exactly.
    for suffix in ("\n", ""):
        original = unrelated_text + suffix
        sep_dir = base / ("separator " + ("blank" if suffix else "nonewline"))
        sep_dir.mkdir()
        sep_config = sep_dir / "init.lua"
        sep_config.write_text(original)
        run(installer, "install", "--yes", "--config", sep_config, "--source", repo, check=True)
        run(installer, "uninstall", "--yes", "--config", sep_config, "--source", repo, check=True)
        assert sep_config.read_text() == original
    print("PASS: uninstall preserves original separators and final newline")

    # A clean config cannot prove ownership of an existing module link.
    run(installer, "install", "--yes", "--config", config, "--source", repo, check=True)
    config.write_text(unrelated_text)
    orphan = run(installer, "uninstall", "--yes", "--config", config, "--source", repo)
    assert orphan.returncode == 1 and "no managed Parfocal block proves ownership" in orphan.stderr
    assert link.is_symlink() and config.read_text() == unrelated_text
    link.unlink()
    print("PASS: uninstall refuses an orphan link without a managed block")

    # Legacy/unrecognized references are refused instead of guessed.
    legacy = base / "legacy.lua"
    legacy.write_text('dofile("/somewhere/parfocal/action.lua")\n')
    for command in ("install", "uninstall"):
        bad = run(installer, command, "--yes", "--config", legacy, "--source", repo)
        assert bad.returncode == 1 and "unrecognized Parfocal reference" in bad.stderr
    assert legacy.read_text() == 'dofile("/somewhere/parfocal/action.lua")\n'
    print("PASS: legacy/unrecognized Parfocal references are refused")

    # Conflicting link targets, files and directories are never replaced.
    for kind in ("file", "directory", "other-link"):
        conflict_dir = base / ("conflict " + kind)
        conflict_dir.mkdir()
        conflict_config = conflict_dir / "init.lua"
        conflict_config.write_text(unrelated_text)
        conflict_link = conflict_dir / "parfocal"
        if kind == "file":
            conflict_link.write_text("mine")
        elif kind == "directory":
            conflict_link.mkdir()
        else:
            conflict_link.symlink_to(base / "elsewhere")
            (base / "elsewhere").mkdir()
        if conflict_link.is_symlink():
            before_target = str(conflict_link.readlink())
            inode = conflict_link.lstat().st_ino
        else:
            inode = conflict_link.lstat().st_ino
        bad = run(installer, "install", "--yes", "--config", conflict_config, "--source", repo)
        assert bad.returncode == 1 and "refusing to replace existing" in bad.stderr
        assert conflict_config.read_text() == unrelated_text
        assert conflict_link.lstat().st_ino == inode
        if conflict_link.is_symlink():
            assert str(conflict_link.readlink()) == before_target
    print("PASS: conflicting link targets are preserved")

    # A symlinked config file is refused, and an absent config is created.
    real_config = base / "real.lua"
    real_config.write_text(unrelated_text)
    symlink_dir = base / "symlink config"
    symlink_dir.mkdir()
    symlink_config = symlink_dir / "init.lua"
    symlink_config.symlink_to(real_config)
    bad = run(installer, "install", "--yes", "--config", symlink_config, "--source", repo)
    assert bad.returncode == 1 and "symlinked config" in bad.stderr
    assert real_config.read_text() == unrelated_text
    absent_dir = base / "absent config"
    absent_dir.mkdir()
    absent = absent_dir / "init.lua"
    run(installer, "install", "--yes", "--config", absent, "--source", repo, check=True)
    assert absent.is_file() and (absent.stat().st_mode & 0o777) == 0o600
    assert lua_actions(config_check(absent)[1]) == healthy
    assert cold_inventory(cli, absent) == (healthy, set())
    run(installer, "uninstall", "--yes", "--config", absent, "--source", repo, check=True)
    assert absent.read_text() == "" and not (absent_dir / "parfocal").exists()
    print("PASS: symlinked config refused; absent config created and uninstalled")

    # Uninstall refuses to delete an unrecognized link and leaves the block alone.
    other_dir = base / "other link"
    other_dir.mkdir()
    other_config = other_dir / "init.lua"
    other_config.write_text(unrelated_text)
    run(installer, "install", "--yes", "--config", other_config, "--source", repo, check=True)
    installed_other = other_config.read_text()
    (other_dir / "parfocal").unlink()
    (other_dir / "parfocal").symlink_to(base / "elsewhere")
    bad = run(installer, "uninstall", "--yes", "--config", other_config, "--source", repo)
    assert bad.returncode == 1 and "not a recognized Parfocal symlink" in bad.stderr
    assert other_config.read_text() == installed_other
    assert (other_dir / "parfocal").readlink() == base / "elsewhere"
    print("PASS: uninstall refuses an unrecognized symlink")

    # A user-owned binding in a required config module also blocks uninstall.
    keys_dir = base / "keys module"
    keys_dir.mkdir()
    keys_config = keys_dir / "init.lua"
    keys_config.write_text(unrelated_text)
    run(installer, "install", "--yes", "--config", keys_config, "--source", repo, check=True)
    keys_text = keys_config.read_text()
    keys_module = keys_dir / "keys.lua"
    keys_module.write_text('rex.bind(\n  "shift+cmd+f",\n  "parfocal_toggle"\n)\n')
    keys_config.write_text("require('keys')\n" + keys_text)
    bad = run(installer, "uninstall", "--yes", "--config", keys_config, "--source", repo)
    assert bad.returncode == 1 and "remove user-owned Parfocal binding" in bad.stderr
    assert "keys.lua" in bad.stderr
    assert keys_config.read_text().startswith("require('keys')\n") and (keys_dir / "parfocal").is_symlink()
    keys_module.unlink()
    keys_config.write_text(keys_text)
    print("PASS: uninstall refuses a user binding in a required module")

    # A clean config must not remove a link another config may still use.
    shared_dir = base / "shared configs"
    shared_dir.mkdir()
    shared_a = shared_dir / "init.lua"
    shared_a.write_text(unrelated_text)
    run(installer, "install", "--yes", "--config", shared_a, "--source", repo, check=True)
    shared_b = shared_dir / "other.lua"
    shared_b.write_text(unrelated_text)
    bad = run(installer, "uninstall", "--yes", "--config", shared_b, "--source", repo)
    assert bad.returncode == 1 and "no managed Parfocal block proves ownership" in bad.stderr
    assert (shared_dir / "parfocal").is_symlink() and "-- BEGIN Parfocal" in shared_a.read_text()
    run(installer, "install", "--yes", "--config", shared_b, "--source", repo, check=True)
    bad = run(installer, "uninstall", "--yes", "--config", shared_a, "--source", repo)
    assert bad.returncode == 1 and "another config may use it" in bad.stderr
    assert (shared_dir / "parfocal").is_symlink() and "-- BEGIN Parfocal" in shared_a.read_text()
    print("PASS: link removal is refused while a sibling config still uses it")

    # Other config filenames in the same directory also block link removal.
    conf_dir = base / "conf sibling"
    conf_dir.mkdir()
    conf_init = conf_dir / "init.lua"
    conf_init.write_text(unrelated_text)
    conf_other = conf_dir / "work.conf"
    conf_other.write_text(unrelated_text)
    run(installer, "install", "--yes", "--config", conf_init, "--source", repo, check=True)
    run(installer, "install", "--yes", "--config", conf_other, "--source", repo, check=True)
    bad = run(installer, "uninstall", "--yes", "--config", conf_init, "--source", repo)
    assert bad.returncode == 1 and "another config may use it" in bad.stderr
    assert (conf_dir / "parfocal").is_symlink()
    hidden_conf = conf_dir / ".hidden profile.lua"
    hidden_conf.write_text(unrelated_text)
    run(installer, "install", "--yes", "--config", hidden_conf, "--source", repo, check=True)
    bad = run(installer, "uninstall", "--yes", "--config", conf_init, "--source", repo)
    assert bad.returncode == 1 and "another config may use it" in bad.stderr
    assert (conf_dir / "parfocal").is_symlink()
    for profile_name in (".parfocal-dev.lua", ".profile.parfocal-dev.lua"):
        parfocal_named = conf_dir / profile_name
        parfocal_named.write_text(unrelated_text)
        run(installer, "install", "--yes", "--config", parfocal_named, "--source", repo, check=True)
    bad = run(installer, "uninstall", "--yes", "--config", conf_init, "--source", repo)
    assert bad.returncode == 1 and "another config may use it" in bad.stderr
    assert (conf_dir / "parfocal").is_symlink()
    print("PASS: hidden sibling profiles block link removal")

    # A pre-existing module link is preserved by uninstall; only blocks are removed.
    reused_dir = base / "reused link"
    reused_dir.mkdir()
    reused_config = reused_dir / "init.lua"
    reused_config.write_text(unrelated_text)
    reused_link = reused_dir / "parfocal"
    reused_link.symlink_to(repo / "lua")
    run(installer, "install", "--yes", "--config", reused_config, "--source", repo, check=True)
    run(installer, "uninstall", "--yes", "--config", reused_config, "--source", repo, check=True)
    assert reused_link.is_symlink() and reused_link.resolve() == (repo / "lua").resolve()
    assert reused_config.read_text() == unrelated_text

    # A retargeted installer-owned link is refused rather than deleted.
    retargeted_dir = base / "retargeted owner"
    retargeted_dir.mkdir()
    retargeted_config = retargeted_dir / "init.lua"
    retargeted_config.write_text(unrelated_text)
    retargeted_link = retargeted_dir / "parfocal"
    run(installer, "install", "--yes", "--config", retargeted_config, "--source", repo, check=True)
    other_checkout = base / "other checkout"
    shutil.copytree(repo / "lua", other_checkout)
    retargeted_link.unlink()
    retargeted_link.symlink_to(other_checkout)
    bad = run(installer, "uninstall", "--yes", "--config", retargeted_config, "--source", repo)
    assert bad.returncode == 1 and "target changed since installation" in bad.stderr
    assert retargeted_link.is_symlink() and "-- BEGIN Parfocal" in retargeted_config.read_text()
    print("PASS: reused links are preserved and retargeted links are refused")

    # A dangling installer-owned link (checkout moved) can still be uninstalled.
    moved_source = base / "movable checkout"
    shutil.copytree(repo / "lua", moved_source / "lua")
    moved_dir = base / "moved link"
    moved_dir.mkdir()
    moved_config = moved_dir / "init.lua"
    moved_config.write_text(unrelated_text)
    moved_link = moved_dir / "parfocal"
    run(installer, "install", "--yes", "--config", moved_config, "--source", moved_source, check=True)
    assert moved_link.is_symlink() and moved_link.resolve() == (moved_source / "lua").resolve()
    shutil.rmtree(moved_source)
    uninstalled_moved = run(installer, "uninstall", "--yes", "--config", moved_config,
                            "--source", repo, check=True)
    assert "Uninstalled Parfocal." in uninstalled_moved.stdout
    assert moved_config.read_text() == unrelated_text
    assert not moved_link.exists() and not moved_link.is_symlink()
    print("PASS: uninstall removes a dangling installer-owned symlink")

    # Missing controller dependencies are rejected, not only missing action.lua.
    bad_source = base / "bad source"
    bad_source.mkdir()
    bad = run(installer, "install", "--yes", "--config", legacy, "--source", bad_source)
    assert bad.returncode == 1 and "not a complete Parfocal module" in bad.stderr
    partial_source = base / "partial source"
    shutil.copytree(repo / "lua", partial_source / "lua")
    (partial_source / "lua" / "parfocal" / "geometry.lua").unlink()
    partial_dir = base / "partial config"
    partial_dir.mkdir()
    partial_config = partial_dir / "init.lua"
    partial_config.write_text(unrelated_text)
    bad = run(installer, "install", "--yes", "--config", partial_config, "--source", partial_source)
    assert bad.returncode == 1 and "not a complete Parfocal module" in bad.stderr
    assert "geometry.lua" in bad.stderr and not partial_config.read_text().count("BEGIN Parfocal")
    print("PASS: source validation requires the controller modules")

    # Re-running install on a broken in-place checkout cannot report healthy success.
    broken_source = base / "broken checkout"
    shutil.copytree(repo / "lua", broken_source)
    broken_dir = base / "broken installed"
    broken_dir.mkdir()
    broken_config = broken_dir / "init.lua"
    broken_config.write_text(unrelated_text)
    run(installer, "install", "--yes", "--config", broken_config,
        "--source", broken_source, check=True)
    (broken_source / "action.lua").write_text('return function() error("broken checkout") end\n')
    again_broken = run(installer, "install", "--yes", "--config", broken_config,
                       "--source", broken_source)
    assert again_broken.returncode == 1
    assert "already installed" not in again_broken.stdout
    print("PASS: reinstall validates an existing checkout before reporting success")

    spec = importlib.util.spec_from_file_location("parfocal_install", installer)
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    rollback_dir = base / "rollback"
    rollback_dir.mkdir()
    rollback_config = rollback_dir / "init.lua"
    rollback_config.write_text(unrelated_text)
    rollback_link = rollback_dir / "parfocal"
    rex = module.canonical_rex(cli)
    target = module.locate_module(repo)
    _, baseline = module.run_config_check(rex, rollback_config)
    old_text = module.read_config(rollback_config)
    plan = module.plan_install(rex, rollback_config, target, rollback_link, baseline, old_text)
    module.validate_install_plan(rex, rollback_config, target, rollback_link, plan)
    original_check = module.run_config_check
    calls = {"n": 0}

    def fail_verification(*args, **kwargs):
        calls["n"] += 1
        raise module.InstallError("simulated post-apply verification failure")

    module.run_config_check = fail_verification
    try:
        module.apply_install(rex, rollback_config, target, rollback_link, baseline, plan)
    except module.InstallError:
        pass
    else:
        raise AssertionError("expected simulated verification failure")
    finally:
        module.run_config_check = original_check
    assert calls["n"] >= 1
    assert rollback_config.read_text() == unrelated_text
    assert not rollback_link.exists() and not rollback_link.is_symlink()
    assert len(list(rollback_dir.glob("init.lua.before-parfocal.*"))) == 1
    print("PASS: post-apply verification failure rolls back config and link")

    # An edit made while confirmation is pending is never overwritten.
    race_dir = base / "race"
    race_dir.mkdir()
    race_config = race_dir / "init.lua"
    race_config.write_text(unrelated_text)
    race_link = race_dir / "parfocal"
    original_confirm = module.confirm_apply

    def edit_while_confirming(yes):
        race_config.write_text(unrelated_text + "-- external edit\n")
        return True

    module.confirm_apply = edit_while_confirming
    try:
        try:
            module.install_command(types.SimpleNamespace(dry_run=False, yes=True),
                                   rex, race_config, target, race_link)
        except module.InstallError as error:
            assert "changed after review" in str(error)
        else:
            raise AssertionError("expected config-change refusal")
    finally:
        module.confirm_apply = original_confirm
    assert race_config.read_text() == unrelated_text + "-- external edit\n"
    assert not race_link.exists() and not race_link.is_symlink()
    print("PASS: config edit during confirmation aborts without overwriting it")

    # Discovery asks the running server's keymap; explicit --rex is honored exactly.
    fake_dir = base / "fake rex"
    fake_dir.mkdir()
    fake_rex = fake_dir / "rex"
    discovered_path = str(base / "server config" / "init.lua")
    payload = json.dumps({"config": {"path": discovered_path}})
    local_identity = json.dumps({"principal": {"kind": "peer", "transport": "unix", "uid": __import__("os").getuid()},
                                 "endpoint": "unix:///tmp/parfocal-test.sock"})
    fake_rex.write_text(
        "#!/bin/sh\ncase \"$*\" in\n"
        "  *whoami*) printf '%s\\n' '" + local_identity + "';;\n"
        "  *) printf '%s\\n' '" + payload + "';;\n"
        "esac\n"
    )
    fake_rex.chmod(0o700)
    assert module.discover_config(fake_rex) == Path(discovered_path)
    remote_identity = json.dumps({"principal": {"kind": "tailscale_owner", "transport": "tcp", "uid": 501},
                                  "endpoint": "tcp://other-host:1234"})
    fake_rex.write_text(
        "#!/bin/sh\ncase \"$*\" in\n"
        "  *whoami*) printf '%s\\n' '" + remote_identity + "';;\n"
        "  *) printf '%s\\n' '" + payload + "';;\n"
        "esac\n"
    )
    try:
        module.discover_config(fake_rex)
    except module.InstallError as error:
        assert "remote or non-local" in str(error)
    else:
        raise AssertionError("expected remote discovery refusal")
    fake_rex.write_text("#!/bin/sh\necho unavailable >&2\nexit 1\n")
    try:
        module.discover_config(fake_rex)
    except module.InstallError as error:
        assert "running server" in str(error)
    else:
        raise AssertionError("expected discovery refusal")

    versioned = base / "Versions" / "2429" / "rex"
    versioned.parent.mkdir(parents=True)
    (base / "Versions" / "Current").mkdir()
    versioned.write_text("#!/bin/sh\nexit 0\n")
    versioned.chmod(0o700)
    current = base / "Versions" / "Current" / "rex"
    current.write_text("#!/bin/sh\nexit 0\n")
    current.chmod(0o700)
    assert module.canonical_rex(str(versioned)) == versioned
    print("PASS: server discovery and explicit --rex selection are honored")

    # Uninstall verifies after removing the link and rolls back both on failure.
    uninstall_dir = base / "uninstall rollback"
    uninstall_dir.mkdir()
    uninstall_config = uninstall_dir / "init.lua"
    uninstall_config.write_text(unrelated_text)
    uninstall_link = uninstall_dir / "parfocal"
    run(installer, "install", "--yes", "--config", uninstall_config, "--source", repo, check=True)
    installed_un = uninstall_config.read_text()
    _, baseline = module.run_config_check(rex, uninstall_config)
    plan = module.plan_uninstall(rex, uninstall_config, uninstall_link, baseline, installed_un)
    module.validate_uninstall_plan(rex, uninstall_config, uninstall_link, plan)
    original_check = module.run_config_check
    module.run_config_check = lambda *a, **k: (_ for _ in ()).throw(
        module.InstallError("simulated final uninstall failure"))
    try:
        module.apply_uninstall(rex, uninstall_config, uninstall_link, baseline, plan)
    except module.InstallError:
        pass
    else:
        raise AssertionError("expected simulated final uninstall failure")
    finally:
        module.run_config_check = original_check
    assert uninstall_config.read_text() == installed_un
    assert uninstall_link.is_symlink() and uninstall_link.resolve() == (repo / "lua").resolve()
    print("PASS: final uninstall verification failure rolls back config and link")

    # An external edit during verification is preserved, not clobbered by rollback.
    edit_dir = base / "edit during verify"
    edit_dir.mkdir()
    edit_config = edit_dir / "init.lua"
    edit_config.write_text(unrelated_text)
    edit_link = edit_dir / "parfocal"
    _, edit_baseline = module.run_config_check(rex, edit_config)
    edit_text = module.read_config(edit_config)
    edit_plan = module.plan_install(rex, edit_config, target, edit_link, edit_baseline, edit_text)
    module.validate_install_plan(rex, edit_config, target, edit_link, edit_plan)

    def edit_and_fail(*args, **kwargs):
        edit_config.write_text(edit_config.read_text() + "-- external edit\n")
        raise module.InstallError("simulated verification failure")

    module.run_config_check = edit_and_fail
    try:
        module.apply_install(rex, edit_config, target, edit_link, edit_baseline, edit_plan)
    except module.InstallError:
        pass
    else:
        raise AssertionError("expected simulated verification failure")
    finally:
        module.run_config_check = original_check
    assert "-- external edit" in edit_config.read_text()
    assert edit_link.is_symlink() and edit_link.resolve() == (repo / "lua").resolve()
    print("PASS: external edit during verification is preserved with its module link")

    # A retargeted module link is refused after confirmation.
    retarget_dir = base / "retarget"
    retarget_dir.mkdir()
    retarget_config = retarget_dir / "init.lua"
    retarget_config.write_text(unrelated_text)
    run(installer, "install", "--yes", "--config", retarget_config, "--source", repo, check=True)
    retarget_link = retarget_dir / "parfocal"
    original_retarget = module.confirm_apply

    def retarget_while_confirming(yes):
        retarget_link.unlink()
        retarget_link.symlink_to(base / "elsewhere")
        (base / "elsewhere").mkdir(exist_ok=True)
        return True

    module.confirm_apply = retarget_while_confirming
    try:
        try:
            module.uninstall_command(types.SimpleNamespace(dry_run=False, yes=True),
                                     rex, retarget_config, retarget_link)
        except module.InstallError as error:
            assert "changed after review" in str(error)
        else:
            raise AssertionError("expected link-change refusal")
    finally:
        module.confirm_apply = original_retarget
    assert retarget_link.is_symlink() and retarget_link.readlink() == base / "elsewhere"
    assert "-- BEGIN Parfocal" in retarget_config.read_text()
    print("PASS: retargeted module link aborts uninstall after confirmation")

    # Auto-discovery keeps a runnable numbered binary when Current is absent.
    numbered = base / "fallback" / "Versions" / "9999" / "rex"
    numbered.parent.mkdir(parents=True)
    numbered.write_text("#!/bin/sh\nexit 0\n")
    numbered.chmod(0o700)
    original_which = module.shutil.which
    module.shutil.which = lambda name: str(numbered)
    try:
        assert module.canonical_rex(None) == numbered
    finally:
        module.shutil.which = original_which
    print("PASS: automatic Rex discovery falls back when Current is unavailable")

    # A required module that changes a binding when Parfocal loads is refused.
    binding_dir = base / "binding redirect"
    binding_dir.mkdir()
    binding_config = binding_dir / "init.lua"
    binding_config.write_text(unrelated_text + "require('switch')\n")
    (binding_dir / "switch.lua").write_text(
        "local loaded = pcall(function() require('parfocal.action') end)\n"
        "rex.bind('alt+cmd+8', loaded and 'parfocal_toggle' or 'existing')\n"
    )
    bad = run(installer, "install", "--yes", "--config", binding_config, "--source", repo)
    assert bad.returncode == 1 and "changed effective key bindings" in bad.stderr
    assert "-- BEGIN Parfocal" not in binding_config.read_text()
    print("PASS: effective binding changes are refused")

    # A config replaced by a symlink to identical contents during confirmation is refused.
    symlink_race_dir = base / "symlink race"
    symlink_race_dir.mkdir()
    symlink_race_config = symlink_race_dir / "init.lua"
    symlink_race_config.write_text(unrelated_text)
    symlink_race_link = symlink_race_dir / "parfocal"
    real_target = symlink_race_dir / "real.lua"
    real_target.write_text(unrelated_text)

    def symlink_while_confirming(yes):
        symlink_race_config.unlink()
        symlink_race_config.symlink_to(real_target)
        return True

    module.confirm_apply = symlink_while_confirming
    try:
        try:
            module.install_command(types.SimpleNamespace(dry_run=False, yes=True),
                                   rex, symlink_race_config, target, symlink_race_link)
        except module.InstallError as error:
            assert "config changed after review" in str(error)
        else:
            raise AssertionError("expected symlink-change refusal")
    finally:
        module.confirm_apply = original_confirm
    assert symlink_race_config.is_symlink() and real_target.read_text() == unrelated_text
    assert not symlink_race_link.exists() and not symlink_race_link.is_symlink()
    print("PASS: config replaced by a symlink during confirmation is refused")

    # Rollback does not unlink a replacement link created during verification.
    replace_dir = base / "replace link during verify"
    replace_dir.mkdir()
    replace_config = replace_dir / "init.lua"
    replace_config.write_text(unrelated_text)
    replace_link = replace_dir / "parfocal"
    _, replace_baseline = module.run_config_check(rex, replace_config)
    replace_text = module.read_config(replace_config)
    replace_plan = module.plan_install(rex, replace_config, target, replace_link,
                                        replace_baseline, replace_text)
    module.validate_install_plan(rex, replace_config, target, replace_link, replace_plan)
    other_target = base / "other module"
    other_target.mkdir()

    def replace_and_fail(*args, **kwargs):
        replace_link.unlink()
        replace_link.symlink_to(other_target)
        raise module.InstallError("simulated verification failure")

    module.run_config_check = replace_and_fail
    try:
        module.apply_install(rex, replace_config, target, replace_link,
                             replace_baseline, replace_plan)
    except module.InstallError:
        pass
    else:
        raise AssertionError("expected simulated verification failure")
    finally:
        module.run_config_check = original_check
    assert replace_link.is_symlink() and replace_link.readlink() == other_target
    print("PASS: install rollback preserves a replacement module link")

    # A symlink failure in a racing process must not restore its stale backup.
    rollback_race_dir = base / "rollback race"
    rollback_race_dir.mkdir()
    rollback_race_config = rollback_race_dir / "init.lua"
    rollback_race_config.write_text(unrelated_text)
    rollback_race_link = rollback_race_dir / "parfocal"
    _, race_baseline = module.run_config_check(rex, rollback_race_config)
    race_text = module.read_config(rollback_race_config)
    race_plan = module.plan_install(rex, rollback_race_config, target, rollback_race_link,
                                    race_baseline, race_text)
    module.validate_install_plan(rex, rollback_race_config, target, rollback_race_link, race_plan)
    original_symlink = module.os.symlink

    def raced_symlink(source, destination):
        rollback_race_config.write_text(race_plan.new_text)
        raise FileExistsError("simulated racing install")

    module.os.symlink = raced_symlink
    try:
        module.apply_install(rex, rollback_race_config, target, rollback_race_link,
                             race_baseline, race_plan)
    except FileExistsError:
        pass
    else:
        raise AssertionError("expected simulated symlink race")
    finally:
        module.os.symlink = original_symlink
    assert rollback_race_config.read_text() == race_plan.new_text
    print("PASS: failed symlink creation leaves a racing config write intact")

    # Binding order for the same chord is part of the effective keymap.
    first = {"keys": ["cmd+b"], "action": "first"}
    second = {"keys": ["cmd+b"], "action": "second"}
    assert module.binding_signatures([first, second]) != module.binding_signatures([second, first])
    assert module.binding_signatures([{"keys": ["cmd+b"], "action": "first", "source": "a"}]) == (
        module.binding_signatures([{"keys": ["cmd+b"], "action": "first", "source": "b"}])
    )
    print("PASS: binding precedence order is compared")

    # A symlinked sibling profile using the link blocks link removal.
    sym_profile_dir = base / "sym profile"
    sym_profile_dir.mkdir()
    target_profile_dir = base / "sym profile target"
    target_profile_dir.mkdir()
    (target_profile_dir / "init.lua").write_text(unrelated_text)
    (sym_profile_dir / "linked").symlink_to(target_profile_dir)
    sym_main = sym_profile_dir / "init.lua"
    sym_main.write_text(unrelated_text)
    run(installer, "install", "--yes", "--config", sym_main, "--source", repo, check=True)
    run(installer, "install", "--yes", "--config", target_profile_dir / "init.lua",
        "--source", repo, check=True)
    bad = run(installer, "uninstall", "--yes", "--config", sym_main, "--source", repo)
    assert bad.returncode == 1 and "another config may use it" in bad.stderr
    assert (sym_profile_dir / "parfocal").is_symlink()
    print("PASS: symlinked sibling profiles block link removal")

    # A trailing top-level return needs manual placement, not appending after it.
    return_dir = base / "return config"
    return_dir.mkdir()
    return_config = return_dir / "init.lua"
    return_config.write_text("local ok = true\nreturn ok\n")
    bad = run(installer, "install", "--yes", "--config", return_config, "--source", repo)
    assert bad.returncode == 1 and "top-level return" in bad.stderr
    assert return_config.read_text() == "local ok = true\nreturn ok\n"
    print("PASS: terminal top-level return is detected before appending")

    # A link retargeted after plan validation is not unlinked.
    changed_dir = base / "changed link"
    changed_dir.mkdir()
    changed_config = changed_dir / "init.lua"
    changed_config.write_text(unrelated_text)
    changed_link = changed_dir / "parfocal"
    run(installer, "install", "--yes", "--config", changed_config, "--source", repo, check=True)
    installed_changed = changed_config.read_text()
    _, changed_baseline = module.run_config_check(rex, changed_config)
    changed_plan = module.plan_uninstall(rex, changed_config, changed_link,
                                         changed_baseline, installed_changed)
    module.validate_uninstall_plan(rex, changed_config, changed_link, changed_plan)
    other_link = base / "other link target"
    shutil.copytree(repo / "lua", other_link)
    changed_link.unlink()
    changed_link.symlink_to(other_link)
    try:
        module.apply_uninstall(rex, changed_config, changed_link,
                               changed_baseline, changed_plan)
    except module.InstallError as error:
        assert "changed during validation" in str(error)
    else:
        raise AssertionError("expected link-change refusal at apply")
    assert changed_link.is_symlink() and "-- BEGIN Parfocal" in changed_config.read_text()
    print("PASS: apply uninstall refuses a link retargeted after validation")

    # Replacing the link with a different inode to the same target is refused.
    same_dir = base / "same target link"
    same_dir.mkdir()
    same_config = same_dir / "init.lua"
    same_config.write_text(unrelated_text)
    same_link = same_dir / "parfocal"
    run(installer, "install", "--yes", "--config", same_config, "--source", repo, check=True)
    same_text = same_config.read_text()
    _, same_baseline = module.run_config_check(rex, same_config)
    same_plan = module.plan_uninstall(rex, same_config, same_link, same_baseline, same_text)
    module.validate_uninstall_plan(rex, same_config, same_link, same_plan)
    target_text = same_link.readlink()
    same_link.unlink()
    same_link.symlink_to(target_text)
    try:
        module.apply_uninstall(rex, same_config, same_link, same_baseline, same_plan)
    except module.InstallError as error:
        assert "changed during validation" in str(error)
    else:
        raise AssertionError("expected same-target link replacement refusal")
    assert same_link.is_symlink() and same_link.readlink() == target_text
    print("PASS: apply uninstall refuses same-target replacement inode")

    # Removing a block does not glue text that was appended below it.
    glue_dir = base / "glue boundary"
    glue_dir.mkdir()
    glue_config = glue_dir / "init.lua"
    glue_config.write_text("-- first line without newline")
    run(installer, "install", "--yes", "--config", glue_config, "--source", repo, check=True)
    glue_config.write_text(glue_config.read_text() + "local later = true\n")
    run(installer, "uninstall", "--yes", "--config", glue_config, "--source", repo, check=True)
    uninstalled_glue = glue_config.read_text()
    assert "-- first line without newline\nlocal later = true\n" == uninstalled_glue
    print("PASS: uninstall keeps a line boundary before appended text")

    # Scanner bounds and chunk-boundary marker detection.
    scan_dir = base / "scan"
    scan_dir.mkdir()
    boundary = scan_dir / "boundary.lua"
    boundary.write_bytes(b"x" * 65530 + b"parfocal/action.lua\n")
    assert module.file_mentions_parfocal(boundary, [module.MAX_CONFIG_SCAN_BYTES])
    try:
        module.file_mentions_parfocal(boundary, [16])
    except module.InstallError as error:
        assert "byte budget" in str(error)
    else:
        raise AssertionError("expected scan budget error")
    broken = scan_dir / "broken"
    broken.symlink_to(scan_dir / "missing")
    try:
        module.file_mentions_parfocal(broken, [module.MAX_CONFIG_SCAN_BYTES])
    except module.InstallError as error:
        assert "could not read config candidate" in str(error)
    else:
        raise AssertionError("expected unreadable candidate refusal")
    try:
        list(module.config_files_in(boundary, skip_dir=None))
    except module.InstallError as error:
        assert "dangling symlink" in str(error)
    else:
        raise AssertionError("expected dangling symlink refusal during scan")
    print("PASS: installer scanner chunk boundary, budget, unreadable and dangling candidate")

print("PASS: installer/uninstaller checks")
