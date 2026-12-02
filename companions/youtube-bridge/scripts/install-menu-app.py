#!/usr/bin/env python3
"""Replace the Bridge menu app without using Applications for staging."""

import ctypes
import fcntl
import json
import os
from pathlib import Path
import plistlib
import shutil
import signal
import stat
import subprocess
import sys
import tempfile
import time


class MenuAppInstall:
    def __init__(self, destination, state, applications):
        self.destination = destination
        self.state = state
        self.applications = applications
        self.receipt = state / "transaction.json"

    def run(self, source=None):
        if not self.outside_applications(self.state):
            raise RuntimeError("The Bridge installer state intersects Applications.")
        self.state.mkdir(mode=0o700, parents=True, exist_ok=True)
        require_private_directory(self.state)
        flags = os.O_RDWR | os.O_CREAT | os.O_NOFOLLOW | os.O_NONBLOCK
        with os.fdopen(os.open(self.state / "lock", flags, 0o600), "r+b") as lock:
            lock_info = os.fstat(lock.fileno())
            if lock_info.st_uid != os.getuid() or not stat.S_ISREG(lock_info.st_mode):
                raise RuntimeError("The Bridge installer lock is foreign.")
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            self.lock = lock.fileno()
            self.reconcile()
            if source is not None:
                self.replace(source)

    def replace(self, source):
        previous = directory_id(self.destination)
        self.check_other_installation(first_install=previous is None)
        source_id = directory_id(source)
        previous_executable = self.verify_app(self.destination) if previous else None
        candidate_executable = self.verify_app(source, trusted=self.destination if previous else None)
        root = self.allocate()
        record = {"root": str(root), "root_id": directory_id(root),
                  "destination": str(self.destination), "previous": previous,
                  "incoming": None, "committed": False, "relaunch": False,
                  "previous_executable": previous_executable,
                  "candidate_executable": candidate_executable}
        try:
            self.save(record)
        except BaseException:
            root.rmdir()
            raise

        candidate = self.candidate(root)
        try:
            candidate.parent.mkdir(mode=0o700)
            candidate.mkdir(mode=0o700)
            record["incoming"] = directory_id(candidate)
            self.save(record)
            self.command("/usr/bin/ditto", source, candidate)
            staged_executable = self.verify_app(candidate, trusted=self.destination if previous else None)
            if directory_id(source) != source_id or staged_executable != candidate_executable:
                raise RuntimeError("The Bridge source changed during staging.")
            self.verify_state(record)
            if directory_id(self.destination) != previous or directory_id(candidate) != record["incoming"]:
                raise RuntimeError("The source or destination changed during Bridge staging.")
            if previous_executable and process_ids(self.destination, {previous_executable}):
                record["relaunch"] = True
                self.save(record)
                self.stop(self.destination, {previous_executable})
            # An exclusive rename protects a fresh install. A swap keeps the old app
            # in the same transaction until the new app is verified. — GPT-6.2 Sol
            if directory_id(self.destination) != previous or directory_id(candidate) != record["incoming"]:
                raise RuntimeError("The Bridge destination changed before replacement.")
            rename(candidate, self.destination, swap=previous is not None)
            self.verify_app(self.destination, trusted=candidate if previous else None)
            self.start(self.destination, candidate_executable)
            record["committed"] = True
            self.save(record)
        except BaseException:
            self.reconcile()
            raise
        self.reconcile()

    def reconcile(self):
        if not os.path.lexists(self.receipt):
            return
        receipt_info = self.receipt.lstat()
        if receipt_info.st_uid != os.getuid() or not stat.S_ISREG(receipt_info.st_mode):
            raise RuntimeError("The Bridge installation receipt is foreign.")
        record = json.loads(self.receipt.read_text())
        root = Path(record["root"])
        candidate = self.candidate(root)
        self.verify_state(record)
        current, staged = directory_id(self.destination), directory_id(candidate)
        old, incoming = record["previous"], record["incoming"]
        if incoming is None and staged is not None and current == old:
            # A stop after mkdir but before journaling can leave an empty candidate.
            # An unexpected file is preserved by rmdir. — GPT-6.2 Sol
            candidate.rmdir()
            staged = None

        if record["committed"]:
            if current != incoming or staged not in (None, old):
                raise RuntimeError("The completed Bridge install changed. Recovery files were preserved.")
        elif current == incoming and incoming is not None and staged == old:
            self.stop(self.destination, {record["candidate_executable"]})
            if old:
                rename(candidate, self.destination, swap=True)
            else:
                rename(self.destination, candidate, swap=False)
        elif current != old or staged not in (None, incoming):
            raise RuntimeError("The Bridge install has an unrecognized state. Recovery files were preserved.")

        if record["relaunch"] and not record["committed"]:
            self.start(self.destination, record["previous_executable"])
        self.clean(record)

    def check_other_installation(self, *, first_install):
        other = next((self.destination.with_name(name) for name in INSTALL_NAMES
                      if name != self.destination.name), None)
        if other is None or not other.is_dir():
            return
        if process_ids(other, EXECUTABLES):
            raise RuntimeError(f"Quit Bridge at {other} before installing this copy.")
        if first_install:
            try:
                with (other / "Contents/Info.plist").open("rb") as info_file:
                    other_bundle = plistlib.load(info_file).get("CFBundleIdentifier")
            except (FileNotFoundError, plistlib.InvalidFileException):
                return
            if other_bundle == BUNDLE_ID:
                raise RuntimeError(f"Bridge is already installed at {other}. Use its owning installer.")

    def allocate(self):
        parent = self.destination.parent
        appropriate = self.destination if directory_id(self.destination) else parent
        try:
            root = Path(self.command(
                "/usr/bin/swift", Path(__file__).with_name("bridge-app-staging.swift"), appropriate
            ).stdout.strip())
        except (OSError, subprocess.CalledProcessError):
            root = None
        if root is not None:
            try:
                self.verify_root(root)
            except (OSError, RuntimeError):
                pass
            else:
                return root
        for base in (Path(tempfile.gettempdir()), self.state):
            try:
                base = base.resolve(strict=True)
                if not self.outside_applications(base) or directory_id(base)[0] != directory_id(parent)[0]:
                    continue
                root = Path(tempfile.mkdtemp(prefix="agent-flow-bridge.", dir=base))
                self.verify_root(root)
                return root
            except (OSError, RuntimeError):
                continue
        raise RuntimeError("No temporary location is available outside Applications on the destination volume.")

    def verify_state(self, record):
        if record["destination"] != str(self.destination):
            raise RuntimeError("The Bridge install record belongs to a different destination.")
        root = Path(record["root"])
        if not os.path.lexists(root):
            return
        self.verify_root(root)
        candidate = self.candidate(root)
        if directory_id(root) != record["root_id"]:
            raise RuntimeError("The Bridge staging directory identity changed.")
        if set(root.iterdir()) - {candidate.parent}:
            raise RuntimeError(f"Unrecognized files in Bridge staging at {root}.")
        if directory_id(candidate.parent) and set(candidate.parent.iterdir()) - {candidate}:
            raise RuntimeError(f"Unrecognized files in the Bridge staged payload at {candidate.parent}.")

    def clean(self, record):
        self.verify_state(record)
        root = Path(record["root"])
        candidate = self.candidate(root)
        candidate_id = directory_id(candidate)
        expected = record["previous"] if record["committed"] else record["incoming"]
        if candidate_id is not None:
            if candidate_id != expected:
                raise RuntimeError(f"The Bridge installer will preserve unrecognized content at {candidate}.")
            shutil.rmtree(candidate)
        if candidate.parent.is_dir():
            candidate.parent.rmdir()
        if root.is_dir():
            root.rmdir()
        self.receipt.unlink()

    def verify_root(self, root):
        require_private_directory(root)
        if not root.is_absolute() or not self.outside_applications(root):
            raise RuntimeError(f"Bridge staging intersects Applications at {root}.")
        if directory_id(root)[0] != directory_id(self.destination.parent)[0]:
            raise RuntimeError(f"Bridge staging is on a different filesystem at {root}.")

    def outside_applications(self, location):
        visited = (location.absolute(), location.resolve())
        roots = (root for app_dir in self.applications for root in (app_dir.absolute(), app_dir.resolve()))
        for root in roots:
            folded_root = str(root).casefold().rstrip("/")
            if any(str(path).casefold() == folded_root or
                   str(path).casefold().startswith(folded_root + "/") for path in visited):
                return False
        return True

    def save(self, record):
        fd, name = tempfile.mkstemp(prefix="receipt.", dir=self.state)
        temporary = Path(name)
        try:
            with os.fdopen(fd, "w") as output:
                json.dump(record, output)
                output.flush()
                os.fsync(output.fileno())
            temporary.replace(self.receipt)
        finally:
            temporary.unlink(missing_ok=True)

    def candidate(self, root):
        return root / "payload.noindex" / self.destination.name

    def verify_app(self, app, trusted=None):
        if directory_id(app) is None:
            raise RuntimeError(f"Missing Bridge bundle: {app}")
        with (app / "Contents/Info.plist").open("rb") as info_file:
            info = plistlib.load(info_file)
        executable = info["CFBundleExecutable"]
        if (info["CFBundleIdentifier"] != BUNDLE_ID or executable not in EXECUTABLES or
                not os.access(app / "Contents/MacOS" / executable, os.X_OK)):
            raise RuntimeError(f"Unexpected Bridge bundle identity or executable: {app}")
        self.command("/usr/bin/codesign", "--verify", "--deep", "--strict", app)
        if trusted:
            signature = self.command("/usr/bin/codesign", "-d", "--verbose=4", trusted).stderr
            if any(line.startswith("TeamIdentifier=") and line != "TeamIdentifier=not set"
                   for line in signature.splitlines()):
                result = self.command("/usr/bin/codesign", "-d", "-r-", trusted)
                # With a captured pipe codesign writes the requirement to stdout.
                # Read both streams so display diagnostics cannot prevent a valid upgrade.
                # Found and fixed by GPT-6.2 Sol.
                output = f"{result.stdout}\n{result.stderr}"
                try:
                    requirement = next(line[len("designated => "):] for line in output.splitlines()
                                       if line.startswith("designated => "))
                except StopIteration:
                    raise RuntimeError(f"Could not read the signing requirement for {trusted}.") from None
                self.command("/usr/bin/codesign", "--verify", "-R=" + requirement, app)
        return executable

    def stop(self, app, executables):
        pids = process_ids(app, executables)
        for pid in pids:
            try:
                os.kill(pid, signal.SIGTERM)
            except ProcessLookupError:
                pass
        wait_for(lambda: not process_ids(app, executables), "The Bridge menu app is still running.")

    def start(self, app, executable):
        if process_ids(app, {executable}):
            return
        launched = self.command("/usr/bin/open", "-g", app, check=False)
        if launched.returncode and not process_ids(app, {executable}):
            # LaunchServices may fail even when the signed executable can start.
            # Keep the direct-launch fallback scoped to this bundle. — GPT-6.2 Sol
            with open(os.devnull, "wb") as quiet:
                subprocess.Popen((app / "Contents/MacOS" / executable,), start_new_session=True,
                                 stdin=subprocess.DEVNULL, stdout=quiet, stderr=quiet)
        wait_for(lambda: process_ids(app, {executable}), f"The Bridge menu app did not relaunch from {app}.")

    def command(self, *command, check=True):
        return subprocess.run(command, capture_output=True, text=True, check=check, pass_fds=(self.lock,))


def directory_id(path):
    try:
        info = path.lstat()
    except FileNotFoundError:
        return None
    if not stat.S_ISDIR(info.st_mode):
        raise RuntimeError(f"Expected a real directory at {path}.")
    return [info.st_dev, info.st_ino]


def require_private_directory(path):
    directory_id(path)
    info = path.lstat()
    if info.st_uid != os.getuid() or info.st_mode & 0o077:
        raise RuntimeError(f"Directory is not private to this user: {path}.")


def rename(source, destination, *, swap):
    operation = ctypes.CDLL(None, use_errno=True).renamex_np
    operation.argtypes = (ctypes.c_char_p, ctypes.c_char_p, ctypes.c_uint)
    if operation(os.fsencode(source), os.fsencode(destination), RENAME_SWAP if swap else RENAME_EXCL):
        error = ctypes.get_errno()
        raise OSError(error, os.strerror(error), str(destination))


def process_ids(app, executable_names):
    # Match kernel-reported executable paths so another checkout or another app
    # with an identical process name is never stopped. — GPT-6.2 Sol
    proc_pidpath = ctypes.CDLL("/usr/lib/libproc.dylib").proc_pidpath
    proc_pidpath.argtypes = (ctypes.c_int, ctypes.c_void_p, ctypes.c_uint)
    paths = {os.fsencode((app / "Contents/MacOS" / name).resolve()) for name in executable_names}
    pids = []
    for name in executable_names:
        result = subprocess.run(("/usr/bin/pgrep", "-f", name), capture_output=True, text=True)
        if result.returncode not in (0, 1):
            raise RuntimeError(f"Could not list Bridge processes: {result.stderr.strip()}")
        for value in result.stdout.split():
            buffer = ctypes.create_string_buffer(4096)
            if proc_pidpath(int(value), buffer, len(buffer)) > 0 and buffer.value in paths:
                pids.append(int(value))
    return pids


def wait_for(check, error):
    deadline = time.monotonic() + 5
    while not check():
        if time.monotonic() >= deadline:
            raise RuntimeError(error)
        time.sleep(0.05)


BUNDLE_ID = "com.ethan.youtubeSpotifyMediaKey"
INSTALL_NAMES = ("Agent Flow Bridge.app", "YouTube Spotify Media Key.app")
EXECUTABLES = {"AgentFlowBridge", "youtube-spotify-media-key-app"}
RENAME_SWAP = 0x02
RENAME_EXCL = 0x04


if __name__ == "__main__":
    home = Path.home()
    state = home / "Library/Application Support/Agent Flow Bridge/app-install"
    apps = (Path("/Applications"), home / "Applications")
    try:
        source, destination = sys.argv[1:]
        source = None if source == "--recover" else Path(source).absolute()
        MenuAppInstall(Path(destination).absolute(), state, apps).run(source)
    except (OSError, RuntimeError, ValueError, KeyError, subprocess.CalledProcessError) as error:
        print(f"Bridge installation was stopped: {error}", file=sys.stderr)
        if isinstance(error, subprocess.CalledProcessError) and error.stderr:
            print(error.stderr.strip(), file=sys.stderr)
        sys.exit(1)
