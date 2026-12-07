"""Disposable v1.0.0 migration and a standard Sparkle GUI upgrade on loopback."""

import argparse
from contextlib import contextmanager
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import importlib.util
import json
import os
from pathlib import Path
import plistlib
import select
import shutil
import signal
import subprocess
from tempfile import TemporaryDirectory
from threading import Thread
import time
import uuid

from package import REPO_ROOT, run

EXECUTABLE = Path("Contents/MacOS/submarine")
INFO = Path("Contents/Info.plist")
PACKAGE = REPO_ROOT / "macos/package"


@contextmanager
def mcp_server(executable, env):
    with subprocess.Popen([executable], cwd=REPO_ROOT, env=env, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          stderr=subprocess.DEVNULL, text=True) as server:
        identifier = 0

        def request(method, **params):
            nonlocal identifier
            identifier += 1
            server.stdin.write(json.dumps({"jsonrpc": "2.0", "id": identifier, "method": method, "params": params}) + "\n")
            server.stdin.flush()
            assert select.select([server.stdout], [], [], 15)[0], "Timed out reading MCP"
            response = json.loads(server.stdout.readline())
            assert response["id"] == identifier, response
            return response["result"]

        try:
            yield request
        finally:
            server.stdin.close()
            if server.poll() is None:
                try:
                    server.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    server.terminate()


def migrate(previous, candidate, root):
    destination = root / "Applications/Submarine.app"
    destination.parent.mkdir()
    sea = root / "sea"
    env = dict(os.environ, HOME=str(root), SUBMARINE_HOME=str(sea))
    (root / ".codex").mkdir()
    run(["ditto", previous, destination])
    executable = destination / EXECUTABLE
    assert plistlib.loads((destination / INFO).read_bytes())["CFBundleVersion"] == "5"
    run([executable, "--add", "Dated task due tomorrow"], env=env)
    run([executable, "--add", "Undated task"], env=env)
    run([executable, "--add", "Archived task"], env=env)
    run([executable, "--settle", "Archived task"], env=env)
    run([executable, "--connect", "codex"], env=env)
    launcher = sea / "bin/submarine-mcp"
    registered = launcher.read_bytes()

    def version(request):
        reply = request("initialize", protocolVersion="2025-06-18", capabilities={},
                        clientInfo={"name": "migration fixture", "version": "1"})
        return reply["serverInfo"]["version"]

    with mcp_server(launcher, env) as old_mcp:
        assert version(old_mcp) == "1.0.0"
        staged = root / "Applications/Candidate.app"
        run(["ditto", candidate, staged])
        old = destination.with_name("Old.app")
        destination.rename(old)
        staged.rename(destination)
        shutil.rmtree(old)
        sidecar = sea / "buoy-stacks.json"
        sidecar.write_bytes(b"[]\n")
        undated_id = next(r["id"] for r in json.loads(run([executable, "--list", "--json"], env=env).stdout) if r["title"] == "Undated task")
        descriptions = sea / "descriptions.json"
        descriptions.write_text(json.dumps({undated_id: "kept across old writers"}))
        old_reply = old_mcp("tools/call", name="drop_in", arguments={"title": "Written by pre-update MCP"})
        assert not old_reply["isError"], old_reply
        assert sidecar.read_bytes() == b"[]\n"
        assert json.loads(descriptions.read_text()) == {undated_id: "kept across old writers"}, "an old v1.0.0 writer must not erase descriptions"
        rows = json.loads(run([executable, "--list", "--json"], env=env).stdout)
        assert {row["title"] for row in rows} == {"Dated task", "Undated task", "Written by pre-update MCP"}
        assert "Archived task" in run([executable, "--gone"], env=env).stdout
        assert launcher.read_bytes() == registered
    candidate_version = plistlib.loads((candidate / INFO).read_bytes())["CFBundleShortVersionString"]
    with mcp_server(launcher, env) as reconnected:
        assert version(reconnected) == candidate_version
        f = reconnected("tools/call", name="sea", arguments={})
        assert not f["isError"], f
    print(f"PASS: public v1.0.0 replacement preserves dated, undated and settled items; old MCP can still write; "
          f"the same launcher reconnects to {candidate_version}")


def gui(candidate, fixture, root):
    spec = importlib.util.spec_from_file_location("submarine_appcast", PACKAGE / "appcast.py")
    appcast = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(appcast)
    distribution = Path(run(["bash", PACKAGE / "fetch-sparkle.sh"]).stdout.strip())
    seed = root / "seed"
    public = run(["xcrun", "swift", PACKAGE / "test-sparkle-key.swift", "--generate", seed]).stdout.strip()
    signer = appcast.Signer(distribution, "unused-fixture", seed)
    web = root / "serve"
    web.mkdir()
    requests = []

    class Handler(SimpleHTTPRequestHandler):
        def log_message(self, _format, *_args):
            requests.append(self.path)

    with ThreadingHTTPServer(("127.0.0.1", 0), partial(Handler, directory=web)) as server:
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            for mode in ["tampered-feed", "tampered-zip", "offline", "up-to-date", "install",
                         "background", "background-retry", "draft-retry", "quit"]:
                case = root / mode
                case.mkdir()
                identifier = "local.submarine.updatefixture." + uuid.uuid4().hex
                feed_url = f"http://localhost:{server.server_port}/{mode}/appcast.xml"
                (case / "scenario").write_text(mode)
                served = web / mode
                served.mkdir()
                app = case / "Submarine.app"
                source = case / "source/Submarine.app"
                source.parent.mkdir()
                info = plistlib.loads((candidate / INFO).read_bytes())
                info.update(CFBundleIdentifier=identifier, SUFeedURL=feed_url, SUPublicEDKey=public,
                            NSAppTransportSecurity={"NSAllowsLocalNetworking": True})
                # Register a distinct bundle ID for each fixture's local preferences and Sparkle cache.
                for path, build in [(app, "8" if mode == "up-to-date" else "6"), (source, "7")]:
                    run(["ditto", candidate, path])
                    shutil.copy2(fixture, path / EXECUTABLE)
                    versions = {"6": "1.0.2", "7": "1.0.3", "8": "1.0.4"}
                    info.update(CFBundleVersion=build, CFBundleShortVersionString=versions[build])
                    (path / INFO).write_bytes(plistlib.dumps(info))
                    run(["codesign", "--force", "--sign", "-", path])
                    run(["codesign", "--verify", "--deep", "--strict", path])
                if mode != "offline":
                    archive = served / "Submarine-7.zip"
                    run(["ditto", "-c", "-k", "--sequesterRsrc", "--keepParent", source, archive])
                    feed = served / "appcast.xml"
                    appcast.make_feed(info, archive, feed, "A test update only", signer)
                    if mode == "tampered-feed":
                        feed.write_bytes(feed.read_bytes().replace(b"A test update", b"A bad update!"))
                    elif mode == "tampered-zip":
                        zip_bytes = archive.read_bytes()
                        archive.write_bytes(zip_bytes[:100] + bytes([zip_bytes[100] ^ 1]) + zip_bytes[101:])
                run([candidate / EXECUTABLE, "--add", "Keep this edit"], env={"SUBMARINE_HOME": str(case / "sea")})
                result = case / "result"
                events = case / "events"
                with (case / "console").open("w") as console:
                    app_process = subprocess.Popen([app / EXECUTABLE], cwd=case, stdout=console, stderr=console)
                    try:
                        deadline = time.monotonic() + 45
                        while not result.exists() and time.monotonic() < deadline:
                            # A quit install does not relaunch the app to write a result.
                            if mode == "quit":
                                try:
                                    if plistlib.loads((app / INFO).read_bytes())["CFBundleVersion"] == "7":
                                        break
                                except FileNotFoundError:
                                    pass  # Sparkle can briefly be between bundles.
                            time.sleep(0.18)
                        contents = events.read_text() if events.exists() else "(no events)"
                        diagnostic = f"{mode} HTTP requests: {requests}\n{contents}\n{(case / 'console').read_text()}"
                        assert result.exists() or mode == "quit", diagnostic
                        outcome = result.read_text() if result.exists() else ""
                        assert "ERROR:" not in outcome, diagnostic
                        build = plistlib.loads((app / INFO).read_bytes())["CFBundleVersion"]
                        requested_zip = f"/{mode}/Submarine-7.zip" in requests
                        if mode == "install":
                            assert build == "7" and requested_zip, diagnostic
                            assert "edit pending on disk: true" in contents, diagnostic
                            assert "pending edit and preferences survived" in outcome, diagnostic
                            assert "confirmed Install Update" in contents and "confirmed Install and Relaunch" in contents, diagnostic
                        elif mode in {"background", "background-retry", "draft-retry", "quit"}:
                            assert build == "7" and requested_zip, diagnostic
                            assert "restart offered for 1.0.3, edit pending on disk: true" in contents, diagnostic
                            assert "Install Update" not in contents, diagnostic
                            if mode == "quit":
                                assert "requested ordinary Quit with the update staged" in contents, diagnostic
                                saved = run([candidate / EXECUTABLE, "--list"], env={"SUBMARINE_HOME": str(case / "sea")})
                                assert "Edit pending before Sparkle relaunched" in saved.stdout, diagnostic
                                outcome = "ordinary Quit installed the update and kept the pending edit"
                            else:
                                assert "restarted into the update, pending edits survived" in outcome, diagnostic
                                if mode == "background-retry":
                                    assert "blocked restart because the description could not be saved" in contents, diagnostic
                                    assert "retained the edit after Cancel; retrying the staged update" in contents, diagnostic
                                if mode == "draft-retry":
                                    assert "ordinary Quit asked before discarding the hatch" in contents, diagnostic
                                    assert "staged restart asked before discarding the hatch" in contents, diagnostic
                        elif mode == "tampered-zip":
                            assert build == "6" and requested_zip, diagnostic
                            assert "confirmed Install Update" in contents and "Install and Relaunch" not in contents, diagnostic
                            assert "The update is improperly signed" in outcome, diagnostic
                        elif mode == "up-to-date":
                            assert build == "8" and not requested_zip and "up to date" in outcome, diagnostic
                        else:
                            assert build == "6" and not requested_zip and "confirmed Install Update" not in contents, diagnostic
                            if mode == "tampered-feed":
                                assert "The update feed is improperly signed" in outcome, diagnostic
                            else:
                                assert "error occurred in retrieving update information" in outcome, diagnostic
                        assert f"/{mode}/appcast.xml" in requests, diagnostic
                        print(f"PASS: Sparkle standard UI {mode}. {outcome}", flush=True)
                    finally:
                        if app_process.poll() is None:
                            try:
                                app_process.wait(timeout=3)
                            except subprocess.TimeoutExpired:
                                app_process.terminate()
                                app_process.wait(timeout=5)
                        if events.exists():
                            for line in events.read_text().splitlines():
                                if line.startswith("launched build ") and ", pid " in line:
                                    pid = int(line.rsplit(", pid ", 1)[1])
                                    # Only the probe processes launched from this isolated fixture.
                                    command = subprocess.run(["ps", "-p", str(pid), "-o", "command="], capture_output=True, text=True)
                                    if str(app / EXECUTABLE) in command.stdout:
                                        os.kill(pid, signal.SIGTERM)
                        subprocess.run(["defaults", "delete", identifier], capture_output=True)
                        shutil.rmtree(Path.home() / "Library/Caches" / identifier, ignore_errors=True)
        finally:
            server.shutdown()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--candidate", type=Path, required=True)
    parser.add_argument("--public-v1-app", type=Path)
    parser.add_argument("--gui-fixture", type=Path)
    args = parser.parse_args()
    if not args.public_v1_app and not args.gui_fixture:
        parser.error("Select --public-v1-app, --gui-fixture, or both")
    candidate = args.candidate.resolve()
    with TemporaryDirectory(prefix="submarine-upgrade-") as raw:
        root = Path(raw)
        if args.public_v1_app:
            migrate(args.public_v1_app.resolve(), candidate, root)
        if args.gui_fixture:
            gui(candidate, args.gui_fixture.resolve(), root)


if __name__ == "__main__":
    main()
