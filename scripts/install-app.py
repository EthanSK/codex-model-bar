#!/usr/bin/env python3
"""Install Model Bar with transaction-only staging, never retained app backups. — GPT-6.1 Sol"""
from __future__ import annotations

import datetime
import errno
import fcntl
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
import tempfile
from collections.abc import Callable
from typing import TypedDict


class TransactionState(TypedDict):
    """Ownership needed to reconcile this install, not a retained release archive. — GPT-6.1 Sol"""
    version: int
    installed: str
    root: str
    root_identity: list[int] | None
    work_identity: list[int] | None
    before: list[int] | None
    incoming: list[int] | None
    verified: bool


def arm_selection_trace(directory: Path, build: str, now: float) -> None:
    """Opt-in development install only. Preserve the original deadline across restarts. — GPT-6.3 Astra"""
    directory.mkdir(mode=0o700, parents=True, exist_ok=True)
    marker = directory / "selection-trace.json"
    if marker.exists() and json.loads(marker.read_text())["build"] == build:
        return
    payload = {"build": build, "expires": now + 3 * 3600}
    with tempfile.NamedTemporaryFile("w", dir=directory, delete=False) as stream:
        json.dump(payload, stream)
    os.replace(stream.name, marker)


def install_transaction(
    candidate: Path,
    installed: Path,
    copy_app: Callable[[Path, Path], None],
    prepare_replacement: Callable[[], None],
    verify_installed: Callable[[Path], None],
    stop_failed_candidate: Callable[[], None],
    resume_restored_app: Callable[[Path], None],
    *,
    transaction_record: Path,
    allocate_staging: Callable[[Path], Path] | None = None,
    applications_roots: tuple[Path, ...] | None = None,
) -> None:
    """Replace through owned native staging; reconcile interruptions before reuse. — GPT-6.1 Sol"""
    applications_roots = applications_roots or (Path("/Applications"), Path.home() / "Applications")
    transaction_record.parent.mkdir(parents=True, exist_ok=True)
    descriptor = os.open(transaction_record, os.O_RDWR | os.O_CREAT | os.O_NOFOLLOW, 0o600)
    with os.fdopen(descriptor, "r+") as journal:
        # Keep one inode locked even when empty; deleting a lock can admit a second installer.
        fcntl.flock(journal, fcntl.LOCK_EX | fcntl.LOCK_NB)

        def save(state: TransactionState | dict) -> None:
            journal.seek(0)
            json.dump(state, journal)
            journal.truncate()
            journal.flush()
            os.fsync(journal.fileno())

        previous = journal.read()
        if previous:
            state = json.loads(previous)
            if state:
                reconcile_transaction(state, installed, applications_roots, prepare_replacement,
                                      stop_failed_candidate, resume_restored_app)
                save({})
                # Recovery changes the baseline captured by main. Validate it anew on the next run.
                raise RuntimeError("Interrupted installation reconciled; rerun with the restored baseline")

        root = (allocate_staging or create_staging_directory)(installed)
        validate_staging_directory(root, installed, applications_roots)
        work = root / "CodexModelBar.noindex"
        work.mkdir(mode=0o700)
        staged = work / installed.name
        outgoing = work / "outgoing.app"
        state: TransactionState = {"version": 1, "installed": str(installed.resolve()), "root": str(root),
                 "root_identity": directory_identity(root), "work_identity": directory_identity(work),
                 "before": directory_identity(installed), "incoming": None, "verified": False}
        save(state)
        prepared = False
        try:
            copy_app(candidate, staged)
            state["incoming"] = directory_identity(staged)
            save(state)
            prepare_replacement()
            prepared = True
            require_identity(root, state["root_identity"])
            require_identity(work, state["work_identity"])
            require_identity(installed, state["before"])
            require_identity(staged, state["incoming"])
            validate_staging_directory(root, installed, applications_roots)
            if installed.exists():
                installed.rename(outgoing)
            staged.rename(installed)
            verify_installed(installed)
            require_identity(installed, state["incoming"])
            state["verified"] = True
            save(state)
        except BaseException:
            # A synchronous copy failure still owns its partial app; a killed copy stays unknown.
            if state["incoming"] is None:
                state["incoming"] = directory_identity(staged)
                save(state)
            restore_transaction(state, installed, stop_failed_candidate, resume_restored_app,
                                resume_intact=prepared)
            clean_transaction(state, installed)
            save({})
            raise
        clean_transaction(state, installed)
        save({})


def reconcile_transaction(
    state: TransactionState, installed: Path, applications_roots: tuple[Path, ...],
    prepare_replacement: Callable[[], None], stop_failed_candidate: Callable[[], None],
    resume_restored_app: Callable[[Path], None],
) -> None:
    """Use recorded directory identities, never guessed paths, on interrupted re-entry. — GPT-6.1 Sol"""
    if state.get("version") != 1 or state.get("installed") != str(installed.resolve()):
        raise RuntimeError("Unrecognized installer ownership record; preserve it for recovery")
    root = Path(state["root"])
    if not root.exists():
        expected = state["incoming"] if state["verified"] else state["before"]
        require_identity(installed, expected)
        return  # No remaining staging, and the recorded installed state is intact.
    validate_staging_directory(root, installed, applications_roots)
    require_identity(root, state["root_identity"])
    work = root / "CodexModelBar.noindex"
    if not work.exists():
        expected = state["incoming"] if state["verified"] else state["before"]
        require_identity(installed, expected)
        remove_empty_staging_directory(root)
        return
    require_identity(work, state["work_identity"])
    outgoing = work / "outgoing.app"
    if state["verified"]:
        require_identity(installed, state["incoming"])
    elif outgoing.exists() or directory_identity(installed) != state["before"]:
        # Establish ownership before the busy/process callback can stop any current app.
        if state["before"] is not None:
            require_identity(outgoing, state["before"])
        current = directory_identity(installed)
        if current is not None:
            if state["incoming"] is None:
                raise RuntimeError("Unrecorded current app; preserve interrupted recovery")
            require_identity(installed, state["incoming"])
        prepare_replacement()  # Normal busy/process checks still apply to interrupted recovery.
        restore_transaction(state, installed, stop_failed_candidate, resume_restored_app)
    clean_transaction(state, installed)


def restore_transaction(
    state: TransactionState, installed: Path, stop_failed_candidate: Callable[[], None],
    resume_restored_app: Callable[[Path], None], *, resume_intact: bool = True,
) -> None:
    """Restore only the recorded original; leave changed or live copies untouched. — GPT-6.1 Sol"""
    work = Path(state["root"]) / "CodexModelBar.noindex"
    outgoing = work / "outgoing.app"
    if outgoing.exists():
        require_identity(outgoing, state["before"])
    current = directory_identity(installed)
    if current != state["before"]:
        if state["before"] is not None:
            require_identity(outgoing, state["before"])  # Never remove the only remaining app.
        if current is not None:
            if state["incoming"] is None:
                raise RuntimeError("Unrecorded installed app; preserve active recovery")
            require_identity(installed, state["incoming"])
            stop_failed_candidate()
            require_identity(installed, state["incoming"])
            shutil.rmtree(installed)
        if state["before"] is not None:
            require_identity(outgoing, state["before"])
            outgoing.rename(installed)
    if installed.exists():
        require_identity(installed, state["before"])
        if resume_intact:
            resume_restored_app(installed)


def clean_transaction(state: TransactionState, installed: Path) -> None:
    """Remove only recorded app copies, retaining foreign files in either directory. — GPT-6.1 Sol"""
    root = Path(state["root"])
    require_identity(root, state["root_identity"])
    work = root / "CodexModelBar.noindex"
    require_identity(work, state["work_identity"])
    for path, identity in [(work / installed.name, state["incoming"]),
                           (work / "outgoing.app", state["before"])]:
        if path.exists() or path.is_symlink():
            if identity is None:
                raise RuntimeError(f"Unrecorded copy preserved for recovery: {path}")
            require_identity(path, identity)
            shutil.rmtree(path)
    for directory in (work, root):
        remove_empty_staging_directory(directory)


def remove_empty_staging_directory(directory: Path) -> None:
    """An unrecognized file is another owner's data, never installation rubbish. — GPT-6.1 Sol"""
    try:
        directory.rmdir()
    except OSError as error:
        if error.errno != errno.ENOTEMPTY:
            raise
        print(f"Preserved files from another owner in {directory}", file=sys.stderr)


def create_staging_directory(
    installed: Path, *, native_allocator: Callable[[Path], Path] | None = None,
    fallback_parents: tuple[Path, ...] | None = None,
    applications_roots: tuple[Path, ...] | None = None,
) -> Path:
    """Ask Foundation for this volume first; use a validated unique fallback only on failure. — GPT-6.1 Sol"""
    roots = applications_roots or (Path("/Applications"), Path.home() / "Applications")
    try:
        root = (native_allocator or native_replacement_directory)(installed)
    except (OSError, subprocess.SubprocessError, RuntimeError) as error:
        print(f"Native replacement directory unavailable: {type(error).__name__}", file=sys.stderr)
        for parent in fallback_parents if fallback_parents is not None else (
            Path(tempfile.gettempdir()), Path.home() / "Library/Caches"
        ):
            try:
                validate_staging_directory(parent, installed, roots)
            except (OSError, RuntimeError):
                continue
            try:
                root = Path(tempfile.mkdtemp(prefix="CodexModelBar-", dir=parent))
            except OSError:
                continue
            validate_staging_directory(root, installed, roots)
            return root
        raise RuntimeError("No safe temporary directory on the destination filesystem") from error
    validate_staging_directory(root, installed, roots)
    return root


def native_replacement_directory(installed: Path) -> Path:
    """Use the system Foundation bridge without building or launching an app. — GPT-6.1 Sol"""
    script = '''ObjC.import("Foundation");
function run(args) {
    const error = Ref();
    const url = $.NSFileManager.defaultManager.URLForDirectoryInDomainAppropriateForURLCreateError(
        $.NSItemReplacementDirectory, $.NSUserDomainMask, $.NSURL.fileURLWithPath(args[0]), true, error);
    if (!url) throw Error("Foundation could not create a replacement directory");
    return ObjC.unwrap(url.path);
}'''
    appropriate = installed if installed.exists() else installed.parent
    result = subprocess.check_output(["/usr/bin/osascript", "-l", "JavaScript", "-e", script,
                                      str(appropriate.resolve())], text=True).strip()
    if not result:
        raise RuntimeError("Foundation returned no directory")
    return Path(result)


def validate_staging_directory(root: Path, installed: Path, applications_roots: tuple[Path, ...]) -> None:
    """Check the actual filesystem and resolved Applications boundaries before any swap. — GPT-6.1 Sol"""
    if root.is_symlink() or not root.is_dir():
        raise RuntimeError("Staging must be a real directory")
    resolved = root.resolve()
    if any(resolved.is_relative_to(path.resolve()) for path in applications_roots):
        raise RuntimeError("Staging is inside Applications")
    if root.stat().st_dev != installed.parent.stat().st_dev:
        raise RuntimeError("Staging is on a different filesystem")


def directory_identity(path: Path) -> list[int] | None:
    """Directory identity survives rename and detects replaced paths without following links. — GPT-6.1 Sol"""
    try:
        status = path.lstat()
    except FileNotFoundError:
        return None
    if path.is_symlink() or not path.is_dir():
        raise RuntimeError(f"Not an owned app directory: {path}")
    return [status.st_dev, status.st_ino]


def require_identity(path: Path, expected: list[int] | None) -> None:
    """Refuse external changes before deleting or moving an owned directory. — GPT-6.1 Sol"""
    if directory_identity(path) != expected:
        raise RuntimeError(f"Directory changed externally; preserve recovery at {path}")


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
        if os.environ.get("CODEX_MODEL_BAR_DEVELOPMENT") == "1":
            try:
                arm_selection_trace(Path.home() / "Library/Logs/Codex Model Bar", str(actual["build"]), time.time())
            except (OSError, ValueError, KeyError, TypeError) as error:
                print(f"Optional selection diagnostics unavailable: {error}", file=sys.stderr)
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
                        lambda app: run("open", "-g", app) if previous_pids else None,
                        transaction_record=Path.home() / "Library/Application Support/Codex Model Bar/install-transaction.json")
    print(f"Installed and launched {installed} ({candidate_info['version']} build {candidate_info['build']})")
    if source_commit:
        print(f"Recovery source commit: {source_commit}")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("Usage: python3 scripts/install-app.py <candidate.app>")
    main(Path(sys.argv[1]))
