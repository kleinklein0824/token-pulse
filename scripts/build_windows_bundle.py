#!/usr/bin/env python3
"""Build TokenPulse Windows desktop deliverables.

Outputs:
  dist/TokenPulse-v<version>-windows-x64-portable.zip  (extract and run)
  dist/TokenPulse-v<version>-windows-x64-setup.exe     (Inno Setup installer)

The staged app bundles the Flutter Windows release together with a self-contained
local backend: node.exe, the compiled collector/server/shared packages, server
migrations and production npm dependencies. Local user data (config, SQLite
databases, logs, tokens) is never copied into the bundle.
"""
from __future__ import annotations

import argparse
import contextlib
import json
import os
import shutil
import string
import subprocess
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FLUTTER_APP = ROOT / "apps" / "ios_flutter"
RELEASE_DIR = FLUTTER_APP / "build" / "windows" / "x64" / "runner" / "Release"
BUNDLE_ROOT = FLUTTER_APP / "build" / "windows-bundle"
STAGE_DIR = BUNDLE_ROOT / "TokenPulse"
DIST_DIR = ROOT / "dist"
ISS_FILE = ROOT / "scripts" / "windows" / "tokenpulse.iss"

FORBIDDEN_NAMES = {
    ".env",
    "config.json",
    "local.json",
    "local-secrets",
    "collector-state.sqlite",
    "server.sqlite",
    "tokens.md",
    "curl-notes.md",
}
FORBIDDEN_SUFFIXES = (".sqlite", ".sqlite3", ".db", ".log", ".pem", ".key")
FORBIDDEN_TEXT = ("local-secrets",)


def log(message: str) -> None:
    print(f"[windows-bundle] {message}", flush=True)


def run(cmd: list[str], cwd: Path | None = None, shell_cmd: bool = False) -> None:
    log("+ " + " ".join(str(part) for part in cmd))
    if shell_cmd and os.name == "nt":
        subprocess.run(["cmd.exe", "/d", "/c", *cmd], cwd=cwd, check=True)
    else:
        subprocess.run(cmd, cwd=cwd, check=True)


def read_version() -> str:
    package = json.loads((ROOT / "package.json").read_text(encoding="utf-8"))
    version = str(package.get("version", "")).strip()
    if not version:
        raise SystemExit("package.json has no version")
    return version


def ensure_node_build() -> None:
    required = [
        ROOT / "packages" / "collector" / "dist" / "cli.js",
        ROOT / "packages" / "collector" / "dist" / "cli-main.js",
        ROOT / "packages" / "server" / "dist" / "app.js",
        ROOT / "packages" / "shared" / "dist" / "index.js",
        ROOT / "packages" / "server" / "migrations",
    ]
    missing = [str(path.relative_to(ROOT)) for path in required if not path.exists()]
    if missing:
        raise SystemExit("missing compiled Node packages (run `pnpm run build` first): " + ", ".join(missing))


@contextlib.contextmanager
def flutter_project_path():
    """Flutter's Windows C++ build breaks on non-ASCII project paths; map the repo to a free drive letter."""
    if all(ord(ch) < 128 for ch in str(ROOT)):
        yield FLUTTER_APP
        return
    used = set()
    listing = subprocess.run(["subst"], capture_output=True, text=True, check=False).stdout
    for line in listing.splitlines():
        if len(line) >= 2 and line[1] == ":":
            used.add(line[0].upper())
    drive = next((letter for letter in reversed(string.ascii_uppercase) if letter not in used and letter >= "D" and not Path(f"{letter}:\\").exists()), None)
    if drive is None:
        raise SystemExit("no free drive letter available for an ASCII Flutter build path")
    subprocess.run(["subst", f"{drive}:", str(ROOT)], check=True)
    log(f"mapped repo to {drive}: for the Flutter Windows build")
    try:
        yield Path(f"{drive}:\\") / "apps" / "ios_flutter"
    finally:
        subprocess.run(["subst", f"{drive}:", "/d"], check=False)


def build_flutter() -> None:
    log("building Flutter Windows release")
    with flutter_project_path() as project_dir:
        run(["flutter", "build", "windows", "--release"], cwd=project_dir, shell_cmd=True)
    if not (RELEASE_DIR / "token_pulse.exe").exists():
        raise SystemExit(f"Flutter release output not found: {RELEASE_DIR}")


def resolve_external_versions(node_exe: str) -> dict[str, str]:
    """Read the exact installed versions from the pnpm workspace so the bundle matches the repo."""
    server_pkg = json.loads((ROOT / "packages" / "server" / "package.json").read_text(encoding="utf-8"))
    collector_pkg = json.loads((ROOT / "packages" / "collector" / "package.json").read_text(encoding="utf-8"))
    names = sorted({
        *[name for name in server_pkg.get("dependencies", {}) if not name.startswith("@token-pulse/")],
        *[name for name in collector_pkg.get("dependencies", {}) if not name.startswith("@token-pulse/")],
    })
    script = (
        "import { createRequire } from 'node:module';"
        "import fs from 'node:fs';"
        "import path from 'node:path';"
        "import { pathToFileURL } from 'node:url';"
        "const require = createRequire(pathToFileURL(process.argv[1]));"
        "const names = JSON.parse(process.argv[2]);"
        "const out = {};"
        "for (const name of names) {"
        "  let file = require.resolve(name);"
        "  let dir = path.dirname(file);"
        "  let version = '';"
        "  while (dir !== path.dirname(dir)) {"
        "    const candidate = path.join(dir, 'package.json');"
        "    if (fs.existsSync(candidate)) {"
        "      const pkg = JSON.parse(fs.readFileSync(candidate, 'utf8'));"
        "      if (pkg.name === name) { version = pkg.version; break; }"
        "    }"
        "    dir = path.dirname(dir);"
        "  }"
        "  if (!version) throw new Error('cannot resolve version for ' + name);"
        "  out[name] = version;"
        "}"
        "console.log(JSON.stringify(out));"
    )
    raw = subprocess.check_output(
        [node_exe, "--input-type=module", "-e", script, str(ROOT / "packages" / "server" / "package.json"), json.dumps(names)],
        cwd=ROOT,
        text=True,
    )
    versions = json.loads(raw.strip().splitlines()[-1])
    return {name: str(version) for name, version in versions.items()}


def copy_package(src: Path, dest: Path, include_migrations: bool = False) -> None:
    dest.mkdir(parents=True, exist_ok=True)
    shutil.copy2(src / "package.json", dest / "package.json")
    shutil.copytree(src / "dist", dest / "dist", dirs_exist_ok=True)
    if include_migrations:
        shutil.copytree(src / "migrations", dest / "migrations", dirs_exist_ok=True)


def stage_backend(version: str) -> None:
    log("staging bundled local backend")
    node_exe = shutil.which("node")
    if not node_exe or not Path(node_exe).exists():
        raise SystemExit("node executable not found on PATH; cannot bundle local backend")
    backend = STAGE_DIR / "local-backend"
    backend.mkdir(parents=True, exist_ok=True)
    shutil.copy2(node_exe, backend / "node.exe")
    (backend / "cli.js").write_text(
        "// TokenPulse bundled local backend entry (used by the desktop launcher).\n"
        "import './packages/collector/dist/cli.js';\n",
        encoding="utf-8",
    )
    collector_pkg = backend / "packages" / "collector"
    collector_pkg.mkdir(parents=True, exist_ok=True)
    shutil.copy2(ROOT / "packages" / "collector" / "package.json", collector_pkg / "package.json")
    shutil.copytree(ROOT / "packages" / "collector" / "dist", collector_pkg / "dist", dirs_exist_ok=True)

    versions = resolve_external_versions(node_exe)
    log("production dependencies: " + ", ".join(f"{name}@{ver}" for name, ver in versions.items()))
    package_json = {
        "name": "token-pulse-local-backend",
        "version": version,
        "private": True,
        "type": "module",
        "dependencies": versions,
    }
    (backend / "package.json").write_text(json.dumps(package_json, indent=2) + "\n", encoding="utf-8")
    run(
        ["npm", "install", "--omit=dev", "--no-audit", "--no-fund", "--no-package-lock"],
        cwd=backend,
        shell_cmd=True,
    )
    copy_package(ROOT / "packages" / "shared", backend / "node_modules" / "@token-pulse" / "shared")
    copy_package(ROOT / "packages" / "server", backend / "node_modules" / "@token-pulse" / "server", include_migrations=True)
    for leftover in [backend / "package-lock.json", backend / "node_modules" / ".package-lock.json"]:
        if leftover.exists():
            leftover.unlink()


def stage_app() -> None:
    log(f"staging Flutter release into {STAGE_DIR}")
    if STAGE_DIR.exists():
        shutil.rmtree(STAGE_DIR)
    STAGE_DIR.mkdir(parents=True)
    shutil.copytree(RELEASE_DIR, STAGE_DIR, dirs_exist_ok=True)


def audit_stage() -> None:
    log("auditing staged bundle for local data / secrets")
    findings: list[str] = []
    text_findings: list[str] = []
    for path in STAGE_DIR.rglob("*"):
        if path.is_dir():
            if path.name.lower() in FORBIDDEN_NAMES:
                findings.append(str(path.relative_to(STAGE_DIR)))
            continue
        rel = path.relative_to(STAGE_DIR)
        name = path.name.lower()
        if name in FORBIDDEN_NAMES or name.endswith(FORBIDDEN_SUFFIXES):
            findings.append(str(rel))
            continue
        if path.stat().st_size <= 4 * 1024 * 1024 and path.suffix.lower() in {".js", ".json", ".mjs", ".cjs", ".txt", ".md", ".yaml", ".yml", ".html", ".css"}:
            try:
                text = path.read_text(encoding="utf-8", errors="ignore").lower()
            except OSError:
                continue
            for needle in FORBIDDEN_TEXT:
                if needle in text:
                    text_findings.append(f"{rel}: contains {needle}")
    if findings:
        raise SystemExit("refusing to package local data / secret-like files: " + "; ".join(sorted(findings)[:20]))
    if text_findings:
        raise SystemExit("refusing to package local references: " + "; ".join(sorted(text_findings)[:20]))
    log("bundle audit passed (no local configs, databases, logs, keys or machine-specific references)")


def zip_stage(out_path: Path) -> None:
    log(f"creating portable zip {out_path}")
    out_path.parent.mkdir(parents=True, exist_ok=True)
    if out_path.exists():
        out_path.unlink()
    count = 0
    with zipfile.ZipFile(out_path, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as archive:
        for path in sorted(STAGE_DIR.rglob("*")):
            if path.is_file():
                arcname = "TokenPulse/" + path.relative_to(STAGE_DIR).as_posix()
                archive.write(path, arcname)
                count += 1
    log(f"portable zip contains {count} files, {out_path.stat().st_size} bytes")


def find_iscc() -> str | None:
    candidates: list[Path] = []
    env_dir = os.environ.get("INNO_SETUP_DIR", "").strip()
    if env_dir:
        candidates.append(Path(env_dir) / "ISCC.exe")
    for base in [os.environ.get("ProgramFiles(x86)"), os.environ.get("ProgramFiles"), os.environ.get("LOCALAPPDATA")]:
        if base:
            candidates.append(Path(base) / "Inno Setup 6" / "ISCC.exe")
            candidates.append(Path(base) / "Programs" / "Inno Setup 6" / "ISCC.exe")
    for candidate in candidates:
        if candidate.exists():
            return str(candidate)
    return shutil.which("ISCC.exe") or shutil.which("iscc")


def build_installer(version: str) -> None:
    iscc = find_iscc()
    if not iscc:
        raise SystemExit(
            "Inno Setup 6 (ISCC.exe) not found; install it or set INNO_SETUP_DIR, "
            "or pass --skip-installer to build only the portable zip"
        )
    log(f"building installer with {iscc}")
    run([iscc, f"/DAppVersion={version}", f"/DSourceDir={STAGE_DIR}", f"/DOutputDir={DIST_DIR}", str(ISS_FILE)])
    installer = DIST_DIR / f"TokenPulse-v{version}-windows-x64-setup.exe"
    if not installer.exists():
        raise SystemExit(f"installer was not produced: {installer}")
    log(f"installer: {installer} ({installer.stat().st_size} bytes)")


def main() -> int:
    if os.name != "nt":
        raise SystemExit("Windows bundles can only be built on Windows")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--skip-flutter-build", action="store_true", help="reuse the existing Flutter Windows release output")
    parser.add_argument("--skip-installer", action="store_true", help="skip building the Inno Setup installer")
    parser.add_argument("--stage-only", action="store_true", help="stop after staging and auditing the bundle")
    args = parser.parse_args()
    version = read_version()
    log(f"TokenPulse version {version}")
    ensure_node_build()
    if not args.skip_flutter_build:
        build_flutter()
    stage_app()
    stage_backend(version)
    audit_stage()
    if args.stage_only:
        log(f"stage ready: {STAGE_DIR}")
        return 0
    zip_path = DIST_DIR / f"TokenPulse-v{version}-windows-x64-portable.zip"
    zip_stage(zip_path)
    if not args.skip_installer:
        build_installer(version)
    log("done")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except subprocess.CalledProcessError as exc:
        print(f"[windows-bundle] command failed with exit code {exc.returncode}", file=sys.stderr)
        sys.exit(exc.returncode or 1)
