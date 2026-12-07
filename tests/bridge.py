"""Exercise the MCP server, Recently settled, and the connection writers against a throwaway HOME."""

import json
import os
import subprocess
import sys
import zipfile
from pathlib import Path
from tempfile import TemporaryDirectory


def env_for(home, sea):
    return dict(os.environ, HOME=str(home), SUBMARINE_HOME=str(sea))


def mcp(executable, env, *messages):
    lines = "\n".join(json.dumps(m) for m in messages) + "\n"
    out = subprocess.run([executable, "--mcp"], input=lines, capture_output=True, text=True, timeout=30, env=env)
    return [json.loads(line) for line in out.stdout.splitlines() if line.strip()]


def call(executable, env, name, **arguments):
    replies = mcp(executable, env,
                  {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "claude-ai", "version": "1"}}},
                  {"jsonrpc": "2.0", "method": "notifications/initialized"},
                  {"jsonrpc": "2.0", "id": 2, "method": "tools/call", "params": {"name": name, "arguments": arguments}})
    reply = replies[-1]["result"]
    return reply["content"][0]["text"], reply["isError"]


def cli(executable, env, *args):
    return subprocess.run([executable, *args], capture_output=True, text=True, timeout=30, env=env)


def main(executable, root):
    home, sea = root / "home", root / "sea"
    home.mkdir(); sea.mkdir()
    env = env_for(home, sea)

    replies = mcp(executable, env,
                  {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "claude-ai", "version": "1"}}},
                  {"jsonrpc": "2.0", "id": 2, "method": "tools/list"})
    assert replies[0]["result"]["serverInfo"]["name"] == "submarine", replies[0]
    names = {t["name"] for t in replies[1]["result"]["tools"]}
    assert names == {"drop_in", "sea", "get", "tell", "add_note", "settle", "let_drift"}, names
    print("PASS: --mcp answers the handshake and lists its seven tools")

    text, err = call(executable, env, "drop_in", title="Renew passport", due="2026-12-30")
    assert not err and "Renew passport" in text, text
    text, err = call(executable, env, "drop_in", title="Tide synth", kind="idea", buoyancy=0.9)
    assert not err, text
    rows = {r["title"]: r for r in json.loads(cli(executable, env, "--list", "--json").stdout)}
    assert rows["Renew passport"]["source"] == "Claude" and "due" in rows["Renew passport"], rows
    assert rows["Tide synth"]["kind"] == "idea" and not rows["Tide synth"]["up"], rows
    print("PASS: drop_in places things from what the agent told it, and records who dropped them in")

    text, err = call(executable, env, "drop_in", title="Dentist", description="bring the insurance card", notes="Front desk asked for the new card")
    assert not err, text
    text, err = call(executable, env, "get", thing="dentist")
    assert "Description: bring the insurance card" in text and "Details:\nFront desk" in text, text
    text, err = call(executable, env, "tell", thing="dentist", description="")
    text, err = call(executable, env, "get", thing="dentist")
    assert "Description:" not in text, text
    call(executable, env, "let_drift", thing="dentist")
    print("PASS: agents set, read and clear the one-line description separately from details")

    sidecar = sea / "descriptions.json"
    saved_sidecar = sidecar.read_bytes()
    sidecar.unlink()
    sidecar.mkdir()
    listing = cli(executable, env, "--list", "--json")
    assert listing.returncode == 0 and "descriptions" in listing.stderr, listing
    assert "Renew passport" in {row["title"] for row in json.loads(listing.stdout)}
    for tool, arguments in [("sea", {}), ("get", {"thing": "renew passport"})]:
        text, err = call(executable, env, tool, **arguments)
        assert not err and "Renew passport" in text and "read descriptions" in text, text
    text, err = call(executable, env, "tell", thing="renew passport", title="Passport renewal", description="Bring a photo")
    assert err and "unchanged" in text, text
    assert "Renew passport" in cli(executable, env, "--list").stdout
    sidecar.rmdir()
    sidecar.write_bytes(saved_sidecar)
    text, err = call(executable, env, "tell", thing="renew passport", title="Passport renewal", description="Bring a photo")
    assert not err and "Passport renewal" in text, text
    text, err = call(executable, env, "get", thing="passport renewal")
    assert not err and "Description: Bring a photo" in text, text
    call(executable, env, "tell", thing="passport renewal", title="Renew passport")
    print("PASS: a broken description store preserves healthy reads and prevents a partial MCP rename")

    for kind in ("creature", "idea"):
        call(executable, env, "drop_in", title=f"Dated {kind}", kind=kind, due="in 3w")
        call(executable, env, "drop_in", title=f"Floating {kind}", kind=kind)
    call(executable, env, "drop_in", title="Chosen creature", kind="creature", due="in 3w", buoyancy=0.9)
    rows = {r["title"]: r for r in json.loads(cli(executable, env, "--list", "--json").stdout)}
    for kind in ("creature", "idea"):
        assert rows[f"Dated {kind}"]["buoyancy"] == 0.58 and not rows[f"Dated {kind}"]["still"], rows[f"Dated {kind}"]
        assert rows[f"Floating {kind}"]["buoyancy"] == 0.18 and rows[f"Floating {kind}"]["still"], rows[f"Floating {kind}"]
        assert rows[f"Dated {kind}"]["kind"] == "idea", rows[f"Dated {kind}"]
    assert rows["Chosen creature"]["buoyancy"] == 0.9, rows["Chosen creature"]
    text, err = call(executable, env, "sea", kind="creature")
    assert not err and "Renew passport" not in text and "Floating creature" in text, text
    call(executable, env, "tell", thing="renew passport", kind="creature")
    rows = {r["title"]: r for r in json.loads(cli(executable, env, "--list", "--json").stdout)}
    assert rows["Renew passport"]["kind"] == "idea", rows["Renew passport"]
    call(executable, env, "tell", thing="renew passport", kind="task")
    print("PASS: 'creature' and 'idea' both work in drop_in, sea and tell; an undated creature floats, a dated one keeps its date")

    text, err = call(executable, env, "tell", thing="tide", surface_now=True)
    assert not err and "Surface" in text, text
    text, err = call(executable, env, "add_note", thing="tide", note="try a sea-shanty drum loop")
    text, err = call(executable, env, "get", thing="tide")
    assert "sea-shanty" in text, text
    print("PASS: tell re-places a thing and add_note appends a dated note")

    text, err = call(executable, env, "settle", thing="nothing like this")
    assert err, text
    text, err = call(executable, env, "settle", thing="renew passport")
    assert not err and "Recently settled" in text, text
    gone = cli(executable, env, "--gone").stdout
    assert "Renew passport" in gone and "just now" in gone, gone
    assert "now ago" not in gone and "tomorrow ago" not in gone, gone
    restored = cli(executable, env, "--restore", "renew")
    assert restored.returncode == 0 and "Back on the surface" in restored.stdout, restored.stdout
    print("PASS: settling goes to Recently settled with Say.ago wording, and it can be restored")

    text, err = call(executable, env, "drop_in", title="Submit forms", due="tomorrow")
    assert not err and "due tomorrow" in text, text
    text, err = call(executable, env, "tell", thing="Submit forms", surface_now=False)
    assert not err and "Surfaces " in text and "due tomorrow" in text, text
    rows = {r["title"]: r for r in json.loads(cli(executable, env, "--list", "--json").stdout)}
    assert not rows["Submit forms"]["up"] and rows["Submit forms"]["earlyDays"] == 0, rows["Submit forms"]

    text, err = call(executable, env, "drop_in", title="Flight check-in", due="tomorrow 3pm", early_minutes=60)
    assert not err and "due tomorrow" in text, text
    text, err = call(executable, env, "get", thing="Flight check-in")
    assert not err and "1h before the deadline" in text, text
    rows = {r["title"]: r for r in json.loads(cli(executable, env, "--list", "--json").stdout)}
    assert rows["Flight check-in"]["hasTime"] is True and rows["Flight check-in"].get("leadMinutes") == 60, rows["Flight check-in"]
    text, err = call(executable, env, "tell", thing="Flight check-in", due="none")
    assert not err, text
    rows = {r["title"]: r for r in json.loads(cli(executable, env, "--list", "--json").stdout)}
    assert "due" not in rows["Flight check-in"], rows["Flight check-in"]
    call(executable, env, "let_drift", thing="Flight check-in")

    # Regression: MCP tell(surface_now=false) on a surfaced timed task with early_days=1 due in 5h must clear
    # earlyDays in sea.json so it agrees with the newly lowered sub-day leadMinutes in deadlines.json.
    call(executable, env, "drop_in", title="Sprint demo", due="in 5 hours", early_days=1)
    call(executable, env, "tell", thing="Sprint demo", surface_now=False)
    sea_raw = json.loads((sea / "sea.json").read_text())
    demo_raw = next(t for t in sea_raw["things"] if t["title"] == "Sprint demo")
    assert "earlyDays" not in demo_raw and not demo_raw.get("pinned", False), demo_raw
    rows = {r["title"]: r for r in json.loads(cli(executable, env, "--list", "--json").stdout)}
    assert not rows["Sprint demo"]["up"] and rows["Sprint demo"].get("hasTime") is True and rows["Sprint demo"].get("leadMinutes", 0) > 0, rows["Sprint demo"]
    # Regression (F12): moving a timed deadline with a sub-day lead to a date-only deadline drops the timed lead
    # rather than leaving hasTime=false, leadMinutes=0 (which would surface at 23:59:59).
    call(executable, env, "tell", thing="Sprint demo", due="in 14 days")
    rows = {r["title"]: r for r in json.loads(cli(executable, env, "--list", "--json").stdout)}
    assert rows["Sprint demo"].get("hasTime") is False and "leadMinutes" not in rows["Sprint demo"], rows["Sprint demo"]
    call(executable, env, "let_drift", thing="Sprint demo")
    print("PASS: MCP supports timed deadlines with early_minutes and reconciles clearing back to undated")
    print("PASS: MCP drop_in says 'due tomorrow' and tell(surface_now=false) sinks a deadline-surfaced task")

    seen = json.loads((sea / "connections.json").read_text())["seen"]
    assert "Claude" in seen, seen
    conn = cli(executable, env, "--connections").stdout
    assert "last used just now" in conn and "now ago" not in conn and "tomorrow ago" not in conn, conn
    assert [line.partition(":")[0] for line in conn.splitlines()] == [
        "Claude Desktop", "Codex", "Claude Code", "Launcher",
    ], conn
    print("PASS: the server remembers which app used it and --connections uses Say.ago wording")

    (home / ".codex").mkdir()
    (home / ".codex" / "config.toml").write_text('model = "gpt-5"\n\n[mcp_servers.other]\ncommand = "x"\n', encoding="utf-8")
    assert cli(executable, env, "--connect", "codex").returncode == 0
    toml = (home / ".codex" / "config.toml").read_text()
    assert "[mcp_servers.submarine]" in toml and "[mcp_servers.other]" in toml and 'model = "gpt-5"' in toml, toml
    assert list((home / ".codex").glob("config.toml.submarine-backup-*")), "no backup"
    launcher = sea / "bin" / "submarine-mcp"
    assert os.access(launcher, os.X_OK)
    replies = subprocess.run([str(launcher)], input=json.dumps({"jsonrpc": "2.0", "id": 1, "method": "tools/list"}) + "\n",
                             capture_output=True, text=True, timeout=30, env=env).stdout
    assert "drop_in" in replies, replies
    assert cli(executable, env, "--disconnect", "codex").returncode == 0
    toml = (home / ".codex" / "config.toml").read_text()
    assert "submarine" not in toml and "[mcp_servers.other]" in toml, toml
    print("PASS: Codex connects through the launcher, keeps the rest of config.toml, and disconnects cleanly")

    (home / ".claude.json").write_text(json.dumps({"numStartups": 3, "mcpServers": {"other": {"command": "x"}}}), encoding="utf-8")
    assert cli(executable, env, "--connect", "claude-code").returncode == 0
    config = json.loads((home / ".claude.json").read_text())
    assert config["mcpServers"]["submarine"]["command"] == str(launcher) and config["numStartups"] == 3 and "other" in config["mcpServers"], config
    assert cli(executable, env, "--disconnect", "claude-code").returncode == 0
    config = json.loads((home / ".claude.json").read_text())
    assert "submarine" not in config["mcpServers"] and "other" in config["mcpServers"], config
    print("PASS: Claude Code connects and disconnects without touching anything else")

    assert cli(executable, env, "--connect", "claude", "--no-open").returncode == 0
    with zipfile.ZipFile(sea / "Submarine.mcpb") as bundle:
        manifest = json.loads(bundle.read("manifest.json"))
        assert "server/submarine-mcp" in bundle.namelist()
    assert manifest["server"]["type"] == "binary" and manifest["name"] == "submarine", manifest
    print("PASS: the Claude Desktop Extension (.mcpb) is built with a manifest and the launcher")


if __name__ == "__main__":
    with TemporaryDirectory(prefix="submarine-bridge-") as directory:
        main(str(Path(sys.argv[1]).resolve()), Path(directory))
