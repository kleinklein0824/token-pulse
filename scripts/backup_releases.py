#!/usr/bin/env python3
"""Backup published GitHub Release assets into dist/archive/vX.Y.Z/.

Downloads every asset of each published (non-draft, non-prerelease) release of
kleinklein0824/token-pulse into dist/archive/<tag>/ and writes a SHA256SUMS.txt
per version. Existing local build outputs in dist/ are migrated next to the
matching version folder:

* identical file (same name and SHA-256 as a release asset) -> deduplicated
* different file (local build of the same version) -> <tag>/local-builds/
* no version in the file name -> dist/archive/local-misc/

dist/ is git-ignored, so the archive never leaves this machine.

Usage:
    python scripts/backup_releases.py              # all published releases
    python scripts/backup_releases.py v0.3.5       # one tag
    python scripts/backup_releases.py --no-download  # only reorganize local files
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import shutil
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DIST = ROOT / "dist"
ARCHIVE = DIST / "archive"
REPO = "kleinklein0824/token-pulse"
RELEASES_API = f"https://api.github.com/repos/{REPO}/releases?per_page=100"
USER_AGENT = "tokenpulse-release-backup"
TAG_RE = re.compile(r"^v\d+\.\d+\.\d+$")
VERSION_IN_NAME = re.compile(r"v(\d+\.\d+\.\d+)")


def log(message: str) -> None:
    print(message, flush=True)


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def fetch_releases() -> list[dict]:
    headers = {"User-Agent": USER_AGENT, "Accept": "application/vnd.github+json"}
    token = os.environ.get("GITHUB_TOKEN")
    if token:
        headers["Authorization"] = f"Bearer {token}"
    request = urllib.request.Request(RELEASES_API, headers=headers)
    with urllib.request.urlopen(request, timeout=30) as response:
        return json.load(response)


def download_asset(url: str, dest: Path, expected_size: int | None) -> None:
    dest.parent.mkdir(parents=True, exist_ok=True)
    partial = dest.with_name(dest.name + ".part")
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    last_error: Exception | None = None
    for attempt in range(1, 4):
        try:
            with urllib.request.urlopen(request, timeout=120) as response, partial.open("wb") as handle:
                shutil.copyfileobj(response, handle, 1024 * 1024)
            break
        except Exception as error:  # noqa: BLE001 - retried below
            last_error = error
            partial.unlink(missing_ok=True)
            log(f"    retry {attempt}/3 after {error}")
            time.sleep(3)
    else:
        raise RuntimeError(f"failed to download {url}: {last_error}")
    if expected_size is not None and partial.stat().st_size != expected_size:
        partial.unlink(missing_ok=True)
        raise RuntimeError(f"size mismatch for {dest.name}: expected {expected_size}")
    partial.replace(dest)


def backup_release(release: dict, download: bool) -> list[tuple[str, str]]:
    tag = release["tag_name"]
    version_dir = ARCHIVE / tag
    version_dir.mkdir(parents=True, exist_ok=True)
    assets = release.get("assets") or []
    entries: list[tuple[str, str]] = []
    log(f"[{tag}] {len(assets)} assets -> {version_dir.relative_to(ROOT)}")
    for asset in assets:
        name = asset["name"]
        dest = version_dir / name
        expected_size = asset.get("size")
        digest = (asset.get("digest") or "").removeprefix("sha256:")
        if dest.exists():
            if expected_size is not None and dest.stat().st_size == expected_size and (
                not digest or sha256_file(dest) == digest
            ):
                log(f"    = {name} (already backed up)")
                entries.append((sha256_file(dest), name))
                continue
            if not download:
                entries.append((sha256_file(dest), name))
                continue
            log(f"    ~ {name} (size mismatch, re-downloading)")
        if not download:
            log(f"    ! {name} (missing, download disabled)")
            continue
        log(f"    + {name} ({asset.get('size', 0) / 1024 / 1024:.1f} MB)")
        download_asset(asset["browser_download_url"], dest, expected_size)
        actual = sha256_file(dest)
        if digest and actual != digest:
            raise RuntimeError(f"SHA-256 mismatch for {name}")
        entries.append((actual, name))
    if entries:
        sums = version_dir / "SHA256SUMS.txt"
        sums.write_text("".join(f"{value}  {name}\n" for value, name in sorted(entries)), encoding="utf-8")
    return entries


def migrate_local_files(release_dirs: dict[str, Path]) -> None:
    misc = ARCHIVE / "local-misc"
    if not DIST.exists():
        return
    for path in sorted(DIST.iterdir()):
        if not path.is_file():
            continue
        match = VERSION_IN_NAME.search(path.name)
        if match and f"v{match.group(1)}" in release_dirs:
            version_dir = release_dirs[f"v{match.group(1)}"]
            canonical = version_dir / path.name
            if canonical.exists() and sha256_file(canonical) == sha256_file(path):
                log(f"  dedupe {path.name}: identical to release asset")
                path.unlink()
                continue
            target_dir = version_dir / "local-builds"
            target_dir.mkdir(parents=True, exist_ok=True)
            target = target_dir / path.name
            if target.exists() and sha256_file(target) == sha256_file(path):
                path.unlink()
                continue
            shutil.move(str(path), str(target))
            log(f"  local  {path.name} -> {target.relative_to(ROOT)}")
        elif match:
            # Version without a published release: keep the local build as-is.
            target_dir = ARCHIVE / f"v{match.group(1)}" / "local-builds"
            target_dir.mkdir(parents=True, exist_ok=True)
            target = target_dir / path.name
            if not target.exists():
                shutil.move(str(path), str(target))
                log(f"  local  {path.name} -> {target.relative_to(ROOT)}")
        else:
            misc.mkdir(parents=True, exist_ok=True)
            target = misc / path.name
            if not target.exists():
                shutil.move(str(path), str(target))
                log(f"  misc   {path.name} -> {target.relative_to(ROOT)}")


def write_readme(releases: list[dict]) -> None:
    lines = [
        "# TokenPulse 本地发布归档",
        "",
        "本目录由 `python scripts/backup_releases.py` 维护（dist/ 已被 .gitignore 忽略，不会提交到仓库）。",
        "",
        "- `vX.Y.Z/`：GitHub Release 的规范附件镜像（与 GitHub 上同名文件 SHA-256 一致），同目录 `SHA256SUMS.txt` 可校验。",
        "- `vX.Y.Z/local-builds/`：本地开发机构建的同期产物（与 CI 发布包哈希不同，单独保留）。",
        "- `local-misc/`：文件名不含版本号的本地临时产物（如通用别名 zip、历史修复包）。",
        "",
        "重新拉取/校验：`python scripts/backup_releases.py`（全部版本）或 `python scripts/backup_releases.py v0.3.5`。",
        "",
        "| 版本 | 发布日期 | 附件数 |",
        "| --- | --- | --- |",
    ]
    for release in sorted(releases, key=lambda item: item["tag_name"], reverse=True):
        lines.append(
            f"| {release['tag_name']} | {str(release.get('published_at', ''))[:10]} | {len(release.get('assets') or [])} |"
        )
    lines.append("")
    ARCHIVE.mkdir(parents=True, exist_ok=True)
    (ARCHIVE / "README.md").write_text("\n".join(lines), encoding="utf-8")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("tags", nargs="*", help="only these tags (default: all published releases)")
    parser.add_argument("--no-download", action="store_true", help="skip downloading, only reorganize local files")
    args = parser.parse_args()

    ARCHIVE.mkdir(parents=True, exist_ok=True)
    releases: list[dict] = []
    if not args.no_download:
        log(f"fetching releases for {REPO} ...")
        releases = [
            item
            for item in fetch_releases()
            if not item.get("draft") and not item.get("prerelease") and TAG_RE.match(item.get("tag_name", ""))
        ]
        if args.tags:
            wanted = set(args.tags)
            releases = [item for item in releases if item["tag_name"] in wanted]
            missing = wanted - {item["tag_name"] for item in releases}
            if missing:
                log(f"unknown or unpublished tags: {', '.join(sorted(missing))}")
                return 2
        releases.sort(key=lambda item: item["tag_name"])
        for release in releases:
            backup_release(release, download=True)
        release_dirs = {release["tag_name"]: ARCHIVE / release["tag_name"] for release in releases}
        write_readme(releases)
    else:
        release_dirs = {path.name: path for path in ARCHIVE.iterdir() if path.is_dir() and TAG_RE.match(path.name)}

    migrate_local_files(release_dirs)
    log("done.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
