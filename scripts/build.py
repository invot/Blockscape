#!/usr/bin/env python3
"""Build the Windows release of Blockscape, with live progress and errors.

    build.bat                 # double-click, or run from any terminal
    python scripts/build.py   # same thing, without the pause at the end
      --tests                 # also run the full test suite before exporting
      --run                   # launch the game when the build succeeds

The export goes to build/.staging and only replaces build/blockscape.* once it has
passed every step, so a failed build never damages the last good one.

The parse check is not optional: Godot 4.8-beta3 exports a project containing broken
scripts without reporting anything and still exits 0.
"""
import argparse
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BUILD = ROOT / "build"
STAGING = BUILD / ".staging"
LOG = BUILD / "build.log"
PRESET = "Windows Desktop"
EXE, PCK = "blockscape.exe", "blockscape.pck"
SMOKE_TIMEOUT = 60

ANSI = re.compile(r"\x1b\[[0-9;]*[A-Za-z]")
PROGRESS = re.compile(r"^\[\s*(\d+)% \]\s*(\w+)\s*\|\s*(.*)")
DONE = re.compile(r"^\[ DONE \]\s*(\w+)")
ERROR = re.compile(r"\bERROR:|Parse Error|^FAIL\b")
WARNING = re.compile(r"\bWARNING:")
PHASES = {"first_scan_filesystem": "Scanning project", "reimport": "Importing assets",
          "savepack": "Packing game"}

TTY = sys.stdout.isatty()


class BuildError(Exception):
    pass


def color(code: str, text: str) -> str:
    return f"\x1b[{code}m{text}\x1b[0m" if TTY else text


class Output:
    """Prints lines above a single live status line, and keeps the full log."""

    def __init__(self, log) -> None:
        self.log = log
        self.errors: list[str] = []
        self.warnings = 0
        self._live = False
        self._last_mark = ""

    def clear(self) -> None:
        if self._live:
            sys.stdout.write("\r\x1b[K")
            self._live = False

    def line(self, text: str = "") -> None:
        self.clear()
        print(text, flush=True)

    def progress(self, percent: int, phase: str, detail: str) -> None:
        if not TTY:  # piped to a file: one line per 25% instead of a live bar
            mark = f"{phase} {percent // 25 * 25}%"
            if mark != self._last_mark:
                self._last_mark = mark
                print(f"    {mark}", flush=True)
            return
        filled = percent * 30 // 100
        text = f"    [{'#' * filled}{'.' * (30 - filled)}] {percent:3d}%  {phase}  {detail}"
        width = shutil.get_terminal_size().columns - 1
        sys.stdout.write("\r\x1b[K" + text[:width])
        sys.stdout.flush()
        self._live = True

    def feed(self, raw: str, in_problem: bool) -> bool:
        """Handle one line of tool output. Returns True while inside an error block."""
        text = ANSI.sub("", raw).rstrip()
        self.log.write(text + "\n")
        if match := PROGRESS.match(text):
            percent, task, detail = match.groups()
            detail = detail.removeprefix("Storing File: ").removeprefix("res://")
            self.progress(int(percent), PHASES.get(task, task), detail)
            return False
        if match := DONE.match(text):
            self.progress(100, PHASES.get(match[1], match[1]), "")
            self.clear()
            return False
        if ERROR.search(text):
            self.errors.append(text.strip())
            self.line("    " + color("91", text))
            return True
        if WARNING.search(text):
            self.warnings += 1
            self.line("    " + color("93", text))
            return True
        # Godot indents the "at: file:line" details that belong to the line above.
        if in_problem and text[:1].isspace():
            self.line("    " + color("90", text))
            return True
        return False


def run(out: Output, command: list, timeout: float | None = None) -> int:
    """Run a command, streaming its output. Returns the exit code."""
    out.log.write(f"\n$ {subprocess.list2cmdline(map(str, command))}\n")
    process = subprocess.Popen(
        command, cwd=ROOT, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT, text=True, encoding="utf-8", errors="replace")
    try:
        if timeout is not None:
            try:
                text, _ = process.communicate(timeout=timeout)
            except subprocess.TimeoutExpired:
                raise BuildError(f"No exit after {timeout:.0f}s: {Path(command[0]).name}") from None
            lines = text.splitlines()
        else:
            lines = process.stdout
        in_problem = False
        for raw in lines:
            in_problem = out.feed(raw, in_problem)
        return process.wait()
    finally:
        out.clear()
        if process.poll() is None:
            process.kill()
            process.wait()


def find_bash() -> str:
    """Git Bash. A plain "bash" lookup can find the WSL launcher in System32 instead."""
    roots = [Path(os.environ.get("ProgramFiles", r"C:\Program Files")) / "Git"]
    if git := shutil.which("git"):
        roots.append(Path(git).resolve().parent.parent)
    for root in roots:
        candidate = root / "bin" / "bash.exe"
        if candidate.is_file():
            return str(candidate)
    raise BuildError("Git Bash was not found. Install Git for Windows.")


def find_godot(bash: str) -> str:
    result = subprocess.run([bash, "scripts/godot.sh"], cwd=ROOT, capture_output=True, text=True)
    if result.returncode != 0:
        raise BuildError(result.stderr.strip() or "scripts/godot.sh found no engine")
    # /c/Program Files/... -> C:/Program Files/...
    return re.sub(r"^/([a-zA-Z])/", lambda m: m[1].upper() + ":/", result.stdout.strip())


def check_script(out: Output, bash: str, script: str, failure: str) -> None:
    before = len(out.errors)
    if run(out, [bash, script]) != 0:
        if len(out.errors) == before:
            out.errors.append(f"{script} failed without an ERROR line; see the log")
        raise BuildError(failure)


def export(out: Output, godot: str) -> None:
    if STAGING.exists():
        shutil.rmtree(STAGING)
    STAGING.mkdir(parents=True)
    before = len(out.errors)
    code = run(out, [godot, "--headless", "--path", str(ROOT),
                     "--export-release", PRESET, str(STAGING / EXE)])
    if code != 0:
        raise BuildError(f"Godot export failed (exit {code}).")
    for name in (EXE, PCK):
        path = STAGING / name
        if not path.is_file() or path.stat().st_size == 0:
            raise BuildError(f"Godot reported success but did not write {name}.")
    if len(out.errors) > before:
        raise BuildError("Godot reported errors while exporting.")


def smoke_test(out: Output) -> None:
    before = len(out.errors)
    code = run(out, [str(STAGING / EXE), "--headless", "--quit-after", "60"], SMOKE_TIMEOUT)
    if code != 0:
        raise BuildError(f"The new build crashed on launch (exit {code}).")
    if len(out.errors) > before:
        raise BuildError("The new build printed errors on launch.")


def install() -> None:
    # Test both files for locks first, so a running game can't leave a mixed exe/pck pair.
    try:
        for name in (EXE, PCK):
            if (BUILD / name).exists():
                with open(BUILD / name, "r+b"):
                    pass
        for name in (PCK, EXE):
            os.replace(STAGING / name, BUILD / name)
    except PermissionError as error:
        raise BuildError(f"{Path(error.filename).name} is in use. Close the game and build again.") from None


def build(out: Output, args: argparse.Namespace) -> None:
    bash = find_bash()
    godot = find_godot(bash)
    out.line(f"Engine: {godot}")

    steps = [("Checking scripts", lambda: check_script(
        out, bash, "scripts/check.sh", "Some scripts have errors."))]
    if args.tests:
        steps.append(("Running tests", lambda: check_script(
            out, bash, "scripts/test.sh", "Some tests failed.")))
    steps += [("Exporting game", lambda: export(out, godot)),
              ("Launch-testing the new build", lambda: smoke_test(out)),
              ("Replacing the old build", install)]

    for number, (title, action) in enumerate(steps, 1):
        out.line(color("96", f"\n[{number}/{len(steps)}] {title}..."))
        started = time.monotonic()
        action()
        out.line(color("92", f"    OK ({time.monotonic() - started:.1f}s)"))


def main() -> int:
    parser = argparse.ArgumentParser(description="Build the Windows release of Blockscape.")
    parser.add_argument("--tests", action="store_true", help="run the full test suite first")
    parser.add_argument("--run", action="store_true", help="launch the game after building")
    args = parser.parse_args()

    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    if TTY:
        os.system("")  # switches on ANSI colours in the classic Windows console
    BUILD.mkdir(exist_ok=True)
    started = time.monotonic()
    failure = ""
    with open(LOG, "w", encoding="utf-8") as log:
        out = Output(log)
        try:
            build(out, args)
        except BuildError as error:
            failure = str(error)
        except KeyboardInterrupt:
            failure = "Cancelled."
        except OSError as error:
            failure = f"{type(error).__name__}: {error}"
        finally:
            shutil.rmtree(STAGING, ignore_errors=True)
        if failure:
            log.write(f"\nBUILD FAILED: {failure}\n")

    elapsed = time.monotonic() - started
    out.line()
    if failure:
        out.line(color("91", f"BUILD FAILED after {elapsed:.0f}s: {failure}"))
        for error in out.errors[:20]:
            out.line(color("91", f"  - {error}"))
        if len(out.errors) > 20:
            out.line(f"  ...and {len(out.errors) - 20} more")
        out.line(f"The previous build was not changed. Full log: {LOG}")
        return 1

    size = sum((BUILD / name).stat().st_size for name in (EXE, PCK)) / 1e6
    out.line(color("92", f"BUILD SUCCEEDED in {elapsed:.0f}s") + f" ({size:.0f} MB, {out.warnings} warnings)")
    out.line(f"Game: {BUILD / EXE}")
    if args.run:
        subprocess.Popen([str(BUILD / EXE)], cwd=BUILD)
    return 0


if __name__ == "__main__":
    sys.exit(main())
