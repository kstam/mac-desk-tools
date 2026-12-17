"""Configure the Dell input shortcut in the selected Karabiner-Elements profile."""

import argparse
import json
import os
import shlex
import sys
import tempfile
from contextlib import contextmanager
from copy import deepcopy
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "scripts/switch-dell-input"
ASSET = ROOT / "config/karabiner-switch-dell-input.json"
(RULE,) = json.loads(ASSET.read_bytes())["rules"]
# Distinguish an installer-owned rule from one enabled manually via the rule library.
MANAGED = {**RULE, "description": RULE["description"] + " [wd25-ddc]"}


def unique_keys(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError(f"Duplicate JSON key {key!r}. Check karabiner.json.")
        result[key] = value
    return result


def matches_shortcut(source):
    """Check ordinary K mappings, including side-specific and wildcard modifiers."""
    if source.get("key_code") != "k" and source.get("any") != "key_code":
        return False
    modifiers = source.get("modifiers", {})
    required = set(modifiers.get("mandatory", []))
    optional = set(modifiers.get("optional", []))
    # Karabiner accepts all active modifiers as soon as mandatory contains "any".
    if "any" in required:
        return True
    keys = {"control", "option", "command"}

    def generic(names):
        return {name.removeprefix("left_").removeprefix("right_") for name in names}

    return generic(required) <= keys | {"caps_lock"} and (
        "any" in optional or keys <= generic(required | optional)
    )


def manual_rule(destination):
    # The original hand-configured shortcut used the Mac's absolute path.
    rule = deepcopy(RULE)
    rule["manipulators"][0]["to"][0]["shell_command"] = "/bin/zsh " + shlex.quote(
        str(destination)
    )
    return rule


def edit_profile(profile, destination, uninstall):
    mods = profile.get("complex_modifications", {})
    rules = mods.get("rules", [])
    if not isinstance(rules, list):
        raise TypeError("Expected a list of complex modification rules.")
    if uninstall:
        matches = [r for r in rules if r.get("description") == MANAGED["description"]]
        if not matches:
            return False
        if len(matches) != 1:
            raise ValueError("Multiple managed rules found. Review them in Karabiner.")
        if matches[0] != MANAGED:
            raise ValueError(
                "The managed rule was edited. Review it in Karabiner before removal."
            )
        rules.remove(MANAGED)
        return True

    existing = False
    manual = manual_rule(destination)
    for rule in rules:
        if rule in (RULE, MANAGED, manual) and not existing:
            existing = True
            continue
        name = rule.get("description", "(unnamed)")
        if name in (RULE["description"], MANAGED["description"]) or any(
            matches_shortcut(m.get("from", {})) for m in rule.get("manipulators", [])
        ):
            raise ValueError(
                f"Conflicting Karabiner rule: {name}. Review it before installing."
            )
    if existing:
        return False
    profile.setdefault("complex_modifications", {}).setdefault("rules", []).append(
        MANAGED
    )
    return True


def read_file(path):
    if path.is_symlink():
        raise ValueError(f"Refusing to replace a symbolic link: {path}")
    return path.read_bytes() if path.exists() else None


@contextmanager
def staged_file(directory, contents):
    fd, name = tempfile.mkstemp(dir=directory)
    path = Path(name)
    try:
        with os.fdopen(fd, "wb") as temp:
            temp.write(contents)
            temp.flush()
            os.fsync(temp.fileno())
        yield path
    finally:
        path.unlink(missing_ok=True)


def install_script(destination, contents):
    destination.parent.mkdir(parents=True, exist_ok=True)
    with staged_file(destination.parent, contents) as temp:
        temp.chmod(0o700)
        installed = temp.stat()
        os.link(temp, destination)  # Never overwrite a newly created file.
        return installed


def save_backup(home, original):
    backups = home / "Library/Application Support/wd25-ddc/karabiner"
    backups.mkdir(parents=True, mode=0o700, exist_ok=True)
    with staged_file(backups, original) as temp:
        backup = backups / f"before-{temp.name}.json"
        os.link(temp, backup)
    print(f"Backup: {backup}")


def write_config(config, original, data):
    contents = json.dumps(data, indent=4, ensure_ascii=False, allow_nan=False) + "\n"
    with staged_file(config.parent, contents.encode()) as temp:
        if read_file(config) != original:
            raise ValueError("Karabiner settings changed during setup. Preview again.")
        os.replace(temp, config)


def setup(home, *, apply=False, uninstall=False):
    config = home / ".config/karabiner/karabiner.json"
    destination = home / ".local/bin/switch-dell-input"
    original = read_file(config)
    if original is None:
        raise ValueError(
            "Open Karabiner-Elements and finish setup to save a profile first."
        )
    data = json.loads(original, object_pairs_hook=unique_keys)
    selected = [p for p in data["profiles"] if p.get("selected") is True]
    if len(selected) != 1:
        raise ValueError("Select exactly one profile in Karabiner-Elements first.")
    profile = selected[0]
    print(f"Selected profile: {profile['name']}")
    change_rule = edit_profile(profile, destination, uninstall)
    add_script = False
    if not uninstall:
        script_bytes = SOURCE.read_bytes()
        installed = read_file(destination)
        if installed is not None and installed != script_bytes:
            raise ValueError(
                f"Different script already exists at {destination}. Review it before replacing."
            )
        if installed is not None and not os.access(destination, os.X_OK):
            raise ValueError(
                f"Script is not executable. Run chmod u+x {shlex.quote(str(destination))}"
            )
        add_script = installed is None

    if not change_rule and not add_script:
        print(
            "No managed rule to remove."
            if uninstall
            else "Already configured. No changes needed."
        )
        return
    if add_script:
        print(f"Install {destination}")
    if change_rule:
        print("Remove" if uninstall else "Enable", MANAGED["description"])
    if not apply:
        return

    created = install_script(destination, script_bytes) if add_script else None
    if change_rule:
        try:
            save_backup(home, original)
            write_config(config, original, data)
        except (Exception, KeyboardInterrupt):
            if created is not None:
                try:
                    if (
                        os.path.samestat(created, destination.lstat())
                        and read_file(destination) == script_bytes
                    ):
                        destination.unlink(missing_ok=True)
                except (OSError, ValueError) as exc:
                    print(
                        f"Could not check or remove {destination}: {exc}",
                        file=sys.stderr,
                    )
            raise
    print(
        "Done. The shared switch script remains installed."
        if uninstall
        else "Setup complete."
    )


def main():
    parser = argparse.ArgumentParser(
        prog="setup-karabiner.sh",
        description=__doc__,
        epilog="Finish Karabiner-Elements setup first. No dock or monitor is required.",
    )
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--dry-run", action="store_true", help="Preview only (default)")
    mode.add_argument(
        "--apply",
        action="store_true",
        help="Apply the changes and back up edited settings",
    )
    parser.add_argument(
        "--uninstall",
        action="store_true",
        help="Remove only the managed rule (keep script)",
    )
    args = parser.parse_args()
    if not args.apply:
        print("Dry run. No writes.")
    setup(Path.home(), apply=args.apply, uninstall=args.uninstall)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, TypeError, AttributeError) as exc:
        sys.exit(f"Setup stopped: {exc}")
