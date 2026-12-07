# Connections

Open the full Submarine window and select **Connections** to connect an agent, turn on notifications, or mirror deadlines to your calendar. These options are off until you enable them.

## Connect an agent

Find your app in **Connections** and click **Connect**.

| App | What happens next |
| --- | --- |
| **Claude Desktop** | Claude opens the Submarine Desktop Extension. Click **Install**, then start a new chat. |
| **Codex** | Submarine adds itself to the shared Codex configuration. Restart your Codex app or session to load it. |
| **Claude Code** | Submarine adds a user-level MCP server. Open a new Claude Code session to use it. |

Ask the connected app to try something like “Put ‘renew passport, due Jan 30’ in Submarine.” When the agent calls the server, its station in **Connections** shows when it last used Submarine.

Use **Disconnect** in Submarine for Codex or Claude Code. To remove the Claude Desktop Extension, open **Settings → Extensions** in Claude.

### What the agent can do

The app and the bundled MCP server use the same local sea file. Changes from an agent can appear in the app while it is open. Agents have the following tools when you ask them to work with your sea.

| Tool | What it does |
| --- | --- |
| `drop_in` | Adds a task or creature with optional notes, buoyancy, deadline, and surfacing lead time. |
| `sea` | Lists items and their placement, with optional zone and kind filters. |
| `get` | Reads one item and its notes. |
| `tell` | Changes an item's details and lets Submarine recalculate its placement. |
| `add_note` | Appends a dated note. |
| `settle` / `let_drift` | Moves an item to **Recently settled**, where you can restore it for 30 days. |

### Command line

The app bundle contains the `submarine` executable in `Contents/MacOS`. Run `submarine --connections` to see the three connection states and whether the launcher is answering. The host names for `--connect` and `--disconnect` are `claude`, `codex`, and `claude-code`.

The MCP server runs over standard input and output with `submarine --mcp`. The built-in connection setup uses the launcher at `~/Library/Application Support/Submarine/bin/submarine-mcp` so the configuration can survive moving or updating the app.

## Notifications

In **Connections**, choose whether you want to hear when a task or creature surfaces, then allow notifications when macOS asks. Submarine schedules them on your Mac for the surfacing time. macOS can deliver them while Submarine is closed.

## Calendar

Turn on **Put tasks with deadlines in my calendar**, grant macOS Calendar access, then choose an existing calendar or use a new **Submarine** calendar. Each dated task gets an all-day event, or a 30-minute event when its deadline has a time, with an alert at its surfacing time. Submarine updates or removes that event as the task changes. Editing the calendar event does not edit the task.

Google calendars appear in the same picker once you add the account under **System Settings → Internet Accounts**.
