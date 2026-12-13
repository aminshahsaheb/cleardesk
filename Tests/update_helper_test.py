#!/usr/bin/env python3
"""Tests the update helper script that is embedded in Sources/App/Updater.swift.

The script is extracted from the Swift file and run in a temporary folder with stand-ins for `open`,
`pgrep`, `pkill`, `xattr` and `sleep`, so nothing real is touched and it runs in a second.

Run with:  python3 Tests/update_helper_test.py      (scripts/test.sh runs it too)
"""
import os
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SOURCE = open(os.path.join(ROOT, "Sources/App/Updater.swift")).read()

match = re.search(r'private let updateHelperScript = """\n(.*?)\n"""', SOURCE, re.S)
if not match:
    print("FAIL  could not find updateHelperScript in Updater.swift")
    sys.exit(1)
SCRIPT = match.group(1)

failures = 0


def stub(path, body):
    with open(path, "w") as handle:
        handle.write("#!/bin/bash\n" + body + "\n")
    os.chmod(path, 0o755)


def run(name, pgrep_body, dest_name="ClearDesk.app",
        expect_installed=None, expect_pkill=None, expect_exit=0, make_new=True):
    """Runs the helper once. expect_installed is the content of the installed app afterwards."""
    global failures
    root = tempfile.mkdtemp()
    try:
        apps = os.path.join(root, "Applications")
        dest = os.path.join(apps, dest_name)
        os.makedirs(os.path.join(dest, "Contents"))
        with open(os.path.join(dest, "Contents", "version"), "w") as handle:
            handle.write("old")

        work = os.path.join(root, "work")
        new = os.path.join(work, "out", "ClearDesk.app")
        if make_new:
            os.makedirs(os.path.join(new, "Contents"))
            with open(os.path.join(new, "Contents", "version"), "w") as handle:
                handle.write("new")
        else:
            os.makedirs(work)

        bin_dir = os.path.join(root, "bin")
        os.makedirs(bin_dir)
        calls = os.path.join(root, "calls.log")
        for tool in ("open", "pkill", "xattr"):
            stub(os.path.join(bin_dir, tool), 'echo "%s $@" >> "%s"' % (tool, calls))
        stub(os.path.join(bin_dir, "sleep"), "exit 0")
        stub(os.path.join(bin_dir, "pgrep"), pgrep_body.replace("@ROOT@", root))

        script_path = os.path.join(root, "script.sh")
        with open(script_path, "w") as handle:
            handle.write(SCRIPT)

        env = dict(os.environ, PATH=bin_dir + os.pathsep + os.environ["PATH"], HOME=root)
        result = subprocess.run(["bash", script_path, "999999", new, dest, work],
                                env=env, capture_output=True, text=True, timeout=60)

        installed = None
        version_file = os.path.join(dest, "Contents", "version")
        if os.path.exists(version_file):
            installed = open(version_file).read()
        log = open(calls).read() if os.path.exists(calls) else ""
        pkilled = "pkill" in log
        backup_gone = not os.path.exists(dest + ".old")

        problems = []
        if installed != expect_installed:
            problems.append("installed=%r expected %r" % (installed, expect_installed))
        if expect_pkill is not None and pkilled != expect_pkill:
            problems.append("pkill=%r expected %r" % (pkilled, expect_pkill))
        if result.returncode != expect_exit:
            problems.append("exit=%d expected %d" % (result.returncode, expect_exit))
        if not backup_gone:
            problems.append("the .old backup was left behind")
        if problems:
            failures += 1
            print("FAIL  %s: %s" % (name, "; ".join(problems)))
            print(result.stdout, result.stderr)
        else:
            print("ok    %s" % name)
    finally:
        shutil.rmtree(root, ignore_errors=True)


# The new version starts and stays up: it stays, the backup is removed.
run("healthy update keeps the new version", "exit 0", expect_installed="new", expect_pkill=False)

# The new version never starts: the old one is put back.
run("an update that never starts is rolled back", "exit 1", expect_installed="old", expect_pkill=True)

# The new version starts but is gone after the settle time: rolled back.
flaky = 'C="@ROOT@/count"; N=$(cat "$C" 2>/dev/null || echo 0); echo $((N+1)) > "$C"; [ "$N" -eq 0 ] && exit 0 || exit 1'
run("an update that crashes right after starting is rolled back", flaky, expect_installed="old", expect_pkill=True)

# The new app is missing: nothing is touched.
run("a missing new app changes nothing", "exit 0", expect_installed="old", expect_exit=1, make_new=False)

# The target is not an .app: refuse.
run("a target that is not an .app is refused", "exit 0", dest_name="ClearDesk", expect_installed="old", expect_exit=1)

total = 5
print("%d/%d update-helper checks passed" % (total - failures, total))
sys.exit(1 if failures else 0)
