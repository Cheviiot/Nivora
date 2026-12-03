#!/usr/bin/env python3
"""Read the package and lifecycle catalog used by the repository's checks."""

from __future__ import annotations

import argparse
import re
import tomllib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
MATRIX = Path(".github/support-matrix.toml")
PACKAGE_ID = re.compile(r"[a-z0-9][a-z0-9-]*\Z")
LIFECYCLE_FIELDS = {"config_path", "state_path", "required_paths", "setuid_path"}


def recipe_ids(root: Path) -> list[str]:
    return sorted(path.parent.name for path in root.glob("*/Staplerfile") if path.is_file())


def index_packages(
    entries: object, recipes: list[str],
) -> dict[str, dict[str, object]]:
    if not isinstance(entries, list) or not entries:
        raise ValueError("support matrix: expected a nonempty packages array")

    packages = {}
    for entry in entries:
        package = entry.get("id") if isinstance(entry, dict) else None
        if not isinstance(package, str) or not PACKAGE_ID.fullmatch(package):
            raise ValueError(f"support matrix: invalid package ID {package!r}")
        if package in packages:
            raise ValueError(f"support matrix: duplicate package ID {package}")
        if not isinstance(entry.get("showcase", True), bool):
            raise ValueError(f"support matrix: {package}: showcase must be a boolean")
        packages[package] = entry

    missing = sorted(set(recipes) - packages.keys())
    extra = sorted(packages.keys() - set(recipes))
    if missing or extra:
        raise ValueError(
            "support matrix: package IDs differ from repository recipes "
            f"(missing={missing}, extra={extra})"
        )
    return {package: packages[package] for package in sorted(packages)}


def read_packages(root: Path) -> dict[str, dict[str, object]]:
    with (root / MATRIX).open("rb") as stream:
        matrix = tomllib.load(stream)
    return index_packages(matrix.get("packages"), recipe_ids(root))


def lifecycle_entry(package: str, entry: dict[str, object]) -> str:
    lifecycle = entry.get("lifecycle")
    if not isinstance(lifecycle, dict) or lifecycle.keys() - LIFECYCLE_FIELDS:
        raise ValueError(f"lifecycle catalog: {package}: invalid lifecycle table")

    def absolute_path(label: str, path: object) -> str:
        if (
            not isinstance(path, str)
            or not path.startswith("/")
            or any(part in {"", ".", ".."} for part in path.split("/")[1:])
            or any(character in path for character in "|\n\r\0")
        ):
            raise ValueError(
                f"lifecycle catalog: {package}: {label} needs a canonical absolute path"
            )
        return path

    command = absolute_path("smoke_path", entry.get("smoke_path"))
    state = absolute_path("state_path", lifecycle.get("state_path"))
    if not state.startswith(("/home/nivora-test/", "/var/lib/")):
        raise ValueError(
            f"lifecycle catalog: {package}: state must be inside the test home or /var/lib"
        )
    setuid = (
        absolute_path("setuid_path", lifecycle["setuid_path"])
        if "setuid_path" in lifecycle else "-"
    )
    config = (
        absolute_path("config_path", lifecycle["config_path"])
        if "config_path" in lifecycle else "-"
    )
    if config != "-" and not config.startswith("/etc/"):
        raise ValueError(f"lifecycle catalog: {package}: config_path must be inside /etc")
    paths = lifecycle.get("required_paths")
    if not isinstance(paths, list) or not paths:
        raise ValueError(f"lifecycle catalog: {package}: required_paths must be a nonempty array")
    required = [absolute_path("required_paths", path) for path in paths]
    if len(required) != len(set(required)):
        raise ValueError(f"lifecycle catalog: {package}: duplicate required paths")
    return "|".join((package, command, state, setuid, config, *required))


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", choices=("ids", "lifecycle"))
    args = parser.parse_args()
    try:
        packages = read_packages(ROOT)
        rows = (
            list(packages) if args.output == "ids"
            else [lifecycle_entry(package, entry) for package, entry in packages.items()]
        )
    except (OSError, ValueError) as error:
        parser.exit(2, f"package_catalog: {error}\n")
    print("\n".join(rows))


if __name__ == "__main__":
    main()
