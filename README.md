# Codex & Claude Usage KDE Widget

A KDE Plasma 6 widget that displays your [OpenAI Codex](https://github.com/openai/codex) and/or
[Claude Code](https://claude.com/claude-code) subscription rate-limit usage as a circular ring gauge,
similar to the KDE CPU or Memory monitor widgets.

![Codex Usage Widget](screenshots/Screenshot.png)

## Features

- Circular ring chart showing current rate-limit window usage with percentage in the center
- Codex, Claude, or both — with both enabled the popup has a tab per provider, and the panel
  icon shows either two gauges side by side or nested rings (outer = Codex, inner = Claude)
- Weekly usage bar
- Reset countdown timers
- Credit balance (Codex), extra usage and per-model weekly limits (Claude), and plan type display
- Auto-refresh (configurable interval)
- Color-coded: blue (normal), yellow (>= 80%), red (limit reached)
- Configurable Codex binary path

## Prerequisites

For Codex you need **Codex** installed and logged in.

For Claude you need **Claude Code** logged in with a Claude subscription (Pro/Max) and `curl`.
The widget reads the OAuth token from `~/.claude/.credentials.json` (or `$CLAUDE_CONFIG_DIR`).
If the token has expired, running `claude` once refreshes it.

If codex is not on your `PATH` (e.g. managed by an editor like Zed), you can set its path in settings.

## Installation

### From source

```bash
git clone <repo-url> codex_usage_kde
cd codex_usage_kde
./install.sh
```

The install script symlinks the widget into `~/.local/share/plasma/plasmoids/`.

### Manual

```bash
cp -r package ~/.local/share/plasma/plasmoids/com.github.codex.usage
```

Then restart Plasma to pick up the new widget:

```bash
systemctl --user restart plasma-plasmashell
```

## Usage

### Add to panel or desktop

1. Right-click your panel or desktop
2. Select **Add Widgets**
3. Search for **Codex & Claude Usage**
4. Drag it to your panel or desktop

### Test in a window

```bash
plasmawindowed com.github.codex.usage
```

### Configuration

Right-click the widget and select **Configure** to change:

- **Refresh interval** — how often to poll for usage data (default: 300 seconds / 5 minutes)
- **Show** — enable Codex, Claude, and/or Antigravity (Claude and Antigravity are disabled by default)
- **Panel icon** — with both enabled: two gauges side by side, or nested rings in a single icon
  (the center then shows the higher of the two)
- **Claude credentials** — path to Claude Code's `.credentials.json` (default: empty = `~/.claude/.credentials.json`)
- **Codex binary path** — full path to the codex executable (default: empty = auto-detect from `PATH`)

If codex is installed at a custom location (e.g. via Zed's npx cache):

1. Find the path: `whereis codex`
2. Right-click the widget → **Configure**
3. Paste the path, e.g. `/home/dee/.local/share/zed/node/cache/_npx/85780a441511e139/node_modules/.bin/codex`
4. Click **OK**

You can also set it via the `CODEX_BIN` environment variable when running the script manually:

```bash
CODEX_BIN=/path/to/codex bash package/contents/scripts/codex_usage.bash
```

### Refresh manually

Right-click the widget and select **Refresh Now**.

## How it works

The widget runs the bundled scripts via Plasma's `executable` data engine.

### Codex

`contents/scripts/codex_usage.bash`:

1. Starts `codex app-server --listen stdio://` as a coprocess
2. Sends the JSON-RPC handshake (`initialize` / `initialized`)
3. Calls `account/rateLimits/read`
4. Prints the raw JSON-RPC response to stdout

### Claude

`contents/scripts/claude_usage.bash`:

1. Reads the OAuth access token from Claude Code's `.credentials.json`
2. Calls `https://api.anthropic.com/api/oauth/usage` (the same endpoint Claude Code's `/usage` uses)
3. Prints `{"subscription_type": …, "rate_limit_tier": …, "usage": <response>}` to stdout

The 5-hour window becomes the primary gauge and the 7-day window the secondary bar.

### Normalized format

The QML widget parses each script's output into the same shape and renders it:

```json
{
  "primary_used_percent": 100,
  "primary_window_minutes": 300,
  "primary_resets_at": 1783727503,
  "secondary_used_percent": 16,
  "secondary_window_minutes": 10080,
  "secondary_resets_at": 1784314303,
  "plan_type": "plus",
  "rate_limit_reached": "rate_limit_reached",
  "credits_balance": "411.5208125000",
  "credits_unlimited": false
}
```

## Development

### File structure

```
package/
├── metadata.json                         # Widget metadata (id, name, icon, category)
└── contents/
    ├── config/
    │   ├── config.qml                    # Config page tabs
    │   └── main.xml                      # Config schema (refreshInterval, codexBinaryPath)
    ├── scripts/
    │   ├── codex_usage.bash              # Fetches usage from codex app-server
    │   ├── codex_usage_mock.bash         # Mock data for offline testing
    │   ├── claude_usage.bash             # Fetches usage from the Claude OAuth usage API
    │   ├── claude_usage_mock.bash        # Mock data for offline testing
    │   └── antigravity_usage.py          # Fetches usage from Antigravity daemon or CLI
    └── ui/
        ├── main.qml                      # Main widget (data fetching, parsing)
        ├── ProviderState.qml             # Per-provider usage state
        ├── CircularGauge.qml             # Reusable ring gauge component
        ├── CompactRep.qml                # Panel compact representation
        ├── FullRep.qml                   # Expanded representation (provider tabs)
        ├── ProviderView.qml              # Usage view for one provider
        └── configGeneral.qml             # Config UI
```

### Testing without Codex or Claude installed

Mock scripts are bundled. To use them temporarily, edit `main.qml` and change
`codex_usage.bash` / `claude_usage.bash` to `codex_usage_mock.bash` / `claude_usage_mock.bash`.

### Reload after changes

Since `install.sh` symlinks the package directory, edits are live immediately.
To apply QML changes:

```bash
systemctl --user restart plasma-plasmashell
```

Or for quick testing:

```bash
plasmawindowed com.github.codex.usage
```

## Troubleshooting

**Widget shows "!!"** — The script failed to run; open the widget to see the error.
For Claude, check that `claude` is logged in (run it once to refresh an expired token).
For Codex, check that `codex` is available and that you've run `codex login`. You can debug by running
the script manually:

```bash
bash ~/.local/share/plasma/plasmoids/com.github.codex.usage/contents/scripts/codex_usage.bash
```

Or with a custom codex path:

```bash
CODEX_BIN=/path/to/codex bash ~/.local/share/plasma/plasmoids/com.github.codex.usage/contents/scripts/codex_usage.bash
```

**Widget shows "—"** — Data is still loading or no data has been received yet.
Wait for the next refresh.

**Widget not found after install** — Restart Plasma:

```bash
systemctl --user restart plasma-plasmashell
```

## License

MIT

### Antigravity

Enable **Antigravity** in settings to show quota from a signed-in Antigravity
installation on Linux. Requires `python3` (standard library only). No Google API
key is needed.

Discovery order:

1. **Local daemon / language server** — checks `~/.gemini/antigravity/daemon/*.json`,
   `~/.gemini/antigravity-cli/daemon/*.json`, and legacy `/proc` `language_server`
   processes with `--csrf_token`, then queries `RetrieveUserQuotaSummary` and
   `GetUserStatus` over loopback (`127.0.0.1`). When the Antigravity desktop app
   is running, this also retrieves your **AI credits** balance and plan tier.
2. **Antigravity CLI fallback (`usage --json` + `/credits`)** — if no daemon registry or
   language server is detected (for example, when Antigravity is only launched as
   an external agent from Zed, or when no editor is open), the script locates the
   `antigravity` / `agy` CLI binary (from `PATH`, a running `antigravity acp`
   process, or Zed's `~/.local/share/zed/external_agents/registry/antigravity-acp/`)
   and runs `antigravity usage --json` and `antigravity -p /credits --output-format json`.

The gauge shows the highest usage among active quota buckets (configurable under
**Antigravity main gauge**: all groups, **Gemini models**, or **Claude & GPT
models**). The popup always lists all quota groups — shared Gemini and Claude/GPT
groups, each with weekly and 5-hour remaining percentages and reset times. Disabled buckets
are marked inactive and do not drive the gauge. Effort variants share group
quotas and are not listed as separate allowances. Older servers without the
summary RPC fall back to per-model quota data.
The local daemon RPC uses an unofficial API which may change between Antigravity releases.
See the [local API notes](https://github.com/hiroomi0910/Model-usage-display).

If automatic detection fails, enable **Override Antigravity connection (advanced)**
in widget settings to configure:

- **Antigravity CLI path** — explicit path to the `antigravity` / `agy` CLI binary
  (a leading `~` is supported)
- **Antigravity server port** and **Antigravity CSRF token file** — manual
  loopback RPC override (`127.0.0.1`, trying HTTPS then HTTP; port is the
  language server's listening port, not `--extension_server_port`)

Restart Plasma after updating the widget to load new settings fields:

```bash
systemctl --user restart plasma-plasmashell
```

Antigravity's **AI credits** balance is read from the current Google One AI credit
field (`GetUserStatus` on the local daemon, or `/credits` via the CLI fallback),
separately from legacy prompt/flow counters. Set **Antigravity credit rate** to
your purchase price divided by the number of credits to show an approximate
currency value. It uses the shared **Currency symbol** and a separate rate from
Codex. The default rate is `0.011196` (€27.99 / 2,500 credits). Set it to `0` to
display credits without conversion. If the credit balance is unavailable, the
quota groups still display.
