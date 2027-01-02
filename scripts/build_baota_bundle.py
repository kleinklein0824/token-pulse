#!/usr/bin/env python3
"""Build the self-contained TokenPulse server bundle for Baota Panel deployment.

Usage:
    python scripts/build_baota_bundle.py [--output dist/tokenpulse-server-baota.zip]

Only the cloud server (plus the workspace packages needed by the frozen lockfile
and Docker build) and the Baota deployment helpers are included. Tests, local
node_modules, dist output, data, .env files and real secrets are never added.
"""
from __future__ import annotations

import argparse
import json
import os
import shutil
import stat
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TOP_DIR = "token-pulse-server"

ROOT_FILES = [
    ".dockerignore",
    ".env.example",
    "docker-compose.yml",
    "package.json",
    "pnpm-lock.yaml",
    "pnpm-workspace.yaml",
    "tsconfig.base.json",
]

# Files copied from deploy/baota/ to the zip root.
BAOTA_FILES = [
    "DEPLOY_BAOTA.md",
    "deploy.sh",
    "upgrade.sh",
    "create-token.sh",
    "nginx-baota-snippet.conf",
    "repair-history.sh",
]

WORKSPACE_PACKAGES = ["shared", "server", "collector"]
EXCLUDED_DIRS = {"node_modules", "dist", "coverage", "data", "test", "tests", ".turbo", "__pycache__", ".dsh-grammar"}
EXCLUDED_SUFFIXES = {".log", ".sqlite", ".sqlite-shm", ".sqlite-wal", ".tsbuildinfo", ".zip"}
EXCLUDED_NAMES = {".DS_Store", "Thumbs.db", ".env"}
EXECUTABLE_SUFFIXES = {".sh"}


def is_excluded(rel: Path) -> bool:
    if any(part in EXCLUDED_DIRS for part in rel.parts):
        return True
    name = rel.name
    if name in EXCLUDED_NAMES or name.startswith(".env."):
        return True
    if name.endswith(tuple(EXCLUDED_SUFFIXES)):
        return True
    return False


def collect_files() -> list[tuple[Path, str]]:
    entries: list[tuple[Path, str]] = []
    for name in ROOT_FILES:
        src = ROOT / name
        if not src.is_file():
            raise SystemExit(f"missing required root file: {name}")
        entries.append((src, f"{TOP_DIR}/{name}"))
    for name in BAOTA_FILES:
        src = ROOT / "deploy" / "baota" / name
        if not src.is_file():
            raise SystemExit(f"missing Baota file: deploy/baota/{name}")
        entries.append((src, f"{TOP_DIR}/{name}"))
    for pkg in WORKSPACE_PACKAGES:
        pkg_dir = ROOT / "packages" / pkg
        if not pkg_dir.is_dir():
            raise SystemExit(f"missing workspace package: packages/{pkg}")
        for src in sorted(pkg_dir.rglob("*")):
            if not src.is_file():
                continue
            rel = src.relative_to(pkg_dir)
            if is_excluded(rel):
                continue
            entries.append((src, f"{TOP_DIR}/packages/{pkg}/{rel.as_posix()}"))
    return entries


def build(output: Path) -> int:
    entries = collect_files()
    names = [arc for _, arc in entries]
    if len(names) != len(set(names)):
        raise SystemExit("duplicate archive entries detected")
    for arc in names:
        parts = arc.split("/")
        assert not any(p in {"node_modules", "dist", ".env", ".git"} for p in parts), arc
    output.parent.mkdir(parents=True, exist_ok=True)
    tmp = output.with_suffix(output.suffix + ".tmp")
    with zipfile.ZipFile(tmp, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
        for src, arc in entries:
            info = zipfile.ZipInfo(arc, date_time=(2026, 1, 1, 0, 0, 0))
            info.create_system = 3  # Unix, so unzip keeps permission bits
            mode = 0o755 if src.suffix in EXECUTABLE_SUFFIXES else 0o644
            info.external_attr = (stat.S_IFREG | mode) << 16
            info.compress_type = zipfile.ZIP_DEFLATED
            zf.writestr(info, src.read_bytes())
    verify_bundle(tmp)
    os.replace(tmp, output)
    print(f"built {output.relative_to(ROOT) if output.is_relative_to(ROOT) else output}")
    print(f"files: {len(entries)}, size: {output.stat().st_size} bytes")
    print(f"top-level directory: {TOP_DIR}/")
    return 0


def verify_bundle(archive: Path) -> None:
    """Fail the build if upgrade.sh is missing or loses its executable bit."""
    expected = f"{TOP_DIR}/upgrade.sh"
    with zipfile.ZipFile(archive) as zf:
        try:
            info = zf.getinfo(expected)
        except KeyError as exc:
            raise SystemExit(f"bundle is missing required entry: {expected}") from exc
        unix_mode = (info.external_attr >> 16) & 0o777
        if not stat.S_ISREG(info.external_attr >> 16) or unix_mode != 0o755:
            raise SystemExit(f"{expected} must be a regular file with mode 0755 (got {oct(unix_mode)})")
    print(f"verified {expected} mode 0755")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=ROOT / "dist" / "tokenpulse-server-baota.zip")
    args = parser.parse_args()
    output = args.output if args.output.is_absolute() else (ROOT / args.output)
    resolved = output.resolve()
    code = build(resolved)
    # Keep a versioned copy next to the generic bundle so local dist/ mirrors
    # the asset name published on GitHub Releases.
    if resolved.name == "tokenpulse-server-baota.zip":
        version = json.loads((ROOT / "package.json").read_text(encoding="utf-8"))["version"]
        versioned = resolved.with_name(f"tokenpulse-server-baota-v{version}.zip")
        shutil.copyfile(resolved, versioned)
        print(f"versioned copy: {versioned.relative_to(ROOT).as_posix()}")
    return code


if __name__ == "__main__":
    sys.exit(main())
