#!/usr/bin/env python3
"""Install Model Bar with transaction-only staging, never retained app backups. — GPT-6.1 Sol"""
from __future__ import annotations

import datetime
import errno
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import signal
import subprocess
import sys
import time
from collections.abc import Callable


def install_transaction(
    candidate: Path,
    installed: Path,
    copy_app: Callable[[Path, Path], None],
    prepare_replacement: Callable[[], None],
    verify_installed: Callable[[Path], None],
    stop_failed_candidate: Callable[[], None],
    resume_restored_app: Callable[[Path], None],
) -> None:
    """Keep the outgoing app only until verification or immediate restoration. — GPT-6.1 Sol"""
    staging = installed.parent / "Codex Model Bar Install Staging.noindex"
    staging.mkdir()  # Refuse an existing transaction or another owner's files.
    staged = staging / installed.name
    outgoing = staging / "outgoing.app"
    try:
        copy_app(candidate, staged)
        prepare_replacement()
        candidate_placed = False
        try:
            if installed.exists():
                installed.rename(outgoing)
            staged.rename(installed)
            candidate_placed = True
            verify_installed(installed)
        except BaseException:
            if candidate_placed:
                stop_failed_candidate()
                if installed.exists():
                    shutil.rmtree(installed)
            if outgoing.exists():
                if installed.exists():
                    raise RuntimeError(f"Installation changed externally; active recovery remains at {staging}")
                outgoing.rename(installed)
            if installed.exists():
                resume_restored_app(installed)
            raise
        if outgoing.exists():
            shutil.rmtree(outgoing)
    finally:
        # A failed restoration remains an active recovery transaction, not a saved release.
        if not outgoing.exists():
            if staged.exists():
                shutil.rmtree(staged)
            try:
                staging.rmdir()
            except OSError as error:
                if error.errno != errno.ENOTEMPTY:
                    raise
                print(f"Preserved files from another owner in {staging}", file=sys.stderr)


def main(candidate: Path) -> None:
    """Reuse normal signing, idle checks and background launch for the installed app. — GPT-6.1 Sol"""
    candidate = candidate.resolve()
    installed = Path.home() / "Applications/Codex Model Bar.app"
    executable = Path("Contents/MacOS/CodexModelBar")
    bundle_id = "com.ethansk.codex-model-bar"
    if installed.is_symlink():
        raise RuntimeError("Installed path is a symbolic link; leave it untouched")
    if candidate == installed.resolve():
        raise RuntimeError("Use a separate candidate app")
    receipt = candidate.parent / "build-receipt.json"
    source_commit = json.loads(receipt.read_text())["commit"] if receipt.exists() else None

    def run(*arguments: object) -> str:
        return subprocess.check_output([str(a) for a in arguments], text=True,
                                       stderr=subprocess.STDOUT).strip()

    def digest(app: Path) -> str | None:
        path = app / executable
        return hashlib.sha256(path.read_bytes()).hexdigest() if path.exists() else None

    def running_pids() -> list[int]:
        found = subprocess.run(["pgrep", "-x", "CodexModelBar"], capture_output=True, text=True)
        if found.returncode not in (0, 1):
            raise RuntimeError("Cannot establish the running Model Bar process")
        pids = []
        for pid in (int(value) for value in found.stdout.split()):
            process = subprocess.run(["ps", "-p", str(pid), "-o", "comm="], capture_output=True, text=True)
            if process.returncode == 1 and not process.stdout.strip():
                continue  # The process exited between the two reads.
            if process.returncode or process.stdout.strip() != str(installed / executable):
                raise RuntimeError("Another Model Bar copy is running; leave it untouched")
            pids.append(pid)
        if len(pids) > 1:
            raise RuntimeError("Multiple Model Bar processes are running")
        return pids

    def stop(pids: list[int]) -> None:
        for pid in pids:
            try:
                os.kill(pid, signal.SIGTERM)
            except ProcessLookupError:
                pass
        deadline = time.monotonic() + 3
        while set(pids) & set(running_pids()):
            if time.monotonic() >= deadline:
                raise RuntimeError("Cooperative Model Bar exit was not confirmed")
            time.sleep(.05)  # Await actual process exit; no settling delay.

    run("codesign", "--verify", "--deep", "--strict", candidate)
    if run("/usr/libexec/PlistBuddy", "-c", "Print :CFBundleIdentifier",
           candidate / "Contents/Info.plist") != bundle_id:
        raise RuntimeError("Candidate is not Codex Model Bar")
    candidate_info = json.loads(run(candidate / executable, "--check-packaged-launch"))
    candidate_digest = digest(candidate)
    before_digest = digest(installed)
    if installed.exists():
        run("codesign", "--verify", "--deep", "--strict", installed)
        previous_requirement = run("codesign", "-d", "-r-", installed).split("designated => ")[1]
        if run("codesign", "-d", "-r-", candidate).split("designated => ")[1] != previous_requirement:
            raise RuntimeError("Signing identity changed; preserve the installed permissions")
    previous_pids = running_pids()

    def copy_validated_candidate(source: Path, target: Path) -> None:
        run("ditto", source, target)
        run("codesign", "--verify", "--deep", "--strict", target)
        if digest(target) != candidate_digest:
            raise RuntimeError("Staged candidate differs from the validated executable")

    def prepare_replacement() -> None:
        if digest(installed) != before_digest or running_pids() != previous_pids:
            raise RuntimeError("Installed Model Bar changed during preparation")
        if previous_pids:
            log = Path.home() / "Library/Logs/Codex Model Bar/diagnostic.log"
            with log.open("rb") as stream:
                stream.seek(max(0, log.stat().st_size - 4 * 1024 * 1024))
                lines = stream.read().decode(errors="replace").splitlines()
            pending: set[tuple[str, str]] = set()
            now = datetime.datetime.now(datetime.timezone.utc)
            for line in lines:
                if f"pid={previous_pids[0]} " not in line:
                    continue
                event = re.search(r"((?:model|reasoning)-switch) attempt=(\S+) phase=(start|finish)", line)
                if event:
                    key = (event[1], event[2])
                    pending.add(key) if event[3] == "start" else pending.discard(key)
                if re.search(r"(?:model-switch|reasoning-switch|voice-speed|voice-setup|speed-command)", line):
                    stamp = datetime.datetime.fromisoformat(line.split()[0].replace("Z", "+00:00"))
                    if (now - stamp).total_seconds() <= 3:
                        raise RuntimeError("A recent Model Bar action is still settling; installation deferred")
            if pending:
                raise RuntimeError("Model Bar has an unfinished selection; installation deferred")
        try:
            stop(previous_pids)
        except BaseException:
            if previous_pids and digest(installed) == before_digest:
                run("open", "-g", installed)
            raise

    def verify_installed(app: Path) -> None:
        run("codesign", "--verify", "--deep", "--strict", app)
        if digest(app) != candidate_digest:
            raise RuntimeError("Installed executable differs from the candidate")
        actual = json.loads(run(app / executable, "--check-packaged-launch"))
        if (actual["version"], actual["build"]) != (candidate_info["version"], candidate_info["build"]):
            raise RuntimeError("Installed version differs from the candidate")
        run("open", "-g", app)
        deadline = time.monotonic() + 3
        while True:
            pids = running_pids()
            if pids and not set(pids) & set(previous_pids):
                return
            if time.monotonic() >= deadline:
                raise RuntimeError("Installed Model Bar launch was not confirmed")
            time.sleep(.05)

    installed.parent.mkdir(parents=True, exist_ok=True)
    install_transaction(candidate, installed, copy_validated_candidate,
                        prepare_replacement, verify_installed,
                        lambda: stop(running_pids()),
                        lambda app: run("open", "-g", app) if previous_pids else None)
    print(f"Installed and launched {installed} ({candidate_info['version']} build {candidate_info['build']})")
    if source_commit:
        print(f"Recovery source commit: {source_commit}")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("Usage: python3 scripts/install-app.py <candidate.app>")
    main(Path(sys.argv[1]))
