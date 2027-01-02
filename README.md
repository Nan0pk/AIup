# ⚡ Aiup (Universal AI Harness & Desktop App Updater)

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Platform](https://img.shields.io/badge/platform-Windows%20%7C%20Linux%20%7C%20macOS-lightgrey.svg)]()
[![Shell](https://img.shields.io/badge/shell-bash%20%7C%20PowerShell-4EAA25.svg)]()

> One command to update every local AI tool you have — CLI agents, desktop apps, and the caches they leave behind — on **Windows**, **Linux**, and **macOS**.

---

## 🚀 Quick Start

### 1. Install

**Windows** (PowerShell):

```powershell
irm https://raw.githubusercontent.com/Nan0pk/AIup/main/install.ps1 | iex
```

**Linux / macOS / Git Bash**:

```bash
curl -fsSL https://raw.githubusercontent.com/Nan0pk/AIup/main/install.sh | bash
```

Or from a clone: `.\install.ps1` on Windows, `./install.sh` everywhere else.

### 2. Run

```bash
aiup                 # Update everything, then debloat caches
aiup -c              # Target dry run: show what would change; AIup may self-update first
aiup -l              # Inventory: what's installed, at which versions
```

`uai` is an identical alias — type whichever is faster.

### Experimental Rattle channel

`aiup --rattle [args...]` fetches the Rattle experiment from a branch and runs
its preview instead of the Bash engine. It defaults to
`arena/f4c3dd01-aiup`; set `AIUP_RATTLE_REF` to test another branch. The
preview currently supports help/version output and fails closed for operational
modes because Rattle cannot start the processes needed for detection and
updates. See [rattle/README.md](rattle/README.md) for toolchain setup and the
`AIUP_RATTLE_BIN`, `AIUP_RATTLE_BAZEL`, and `AIUP_RATTLE_ROOT` options.

```bash
aiup --rattle --help
aiup --rattle --version
```

---

## 🛠️ Commands

| Command | What it does |
| :--- | :--- |
| `aiup` | Update all CLI harnesses and desktop apps, then run housekeeping |
| `aiup -c` | **Target dry run.** Check version sources without changing targets; AIup may self-update first |
| `aiup -C` | Housekeeping and cache debloat only |
| `aiup -c -C` | Target dry-run housekeeping — shows what is reclaimable; AIup may self-update first |
| `aiup -j 4` | Run up to four independent CLI self-updaters concurrently; unsafe/shared targets remain serial |
| `aiup --no-clean` | Update only, skip the debloat pass |
| `aiup -l` | Version dashboard for everything detected |
| `aiup -l --json` | Same inventory as JSON |
| `aiup --self-update` | Update AIup itself, then exit |

### Targeting and filtering

```bash
aiup --cli                 # CLI harnesses only
aiup --desktop             # Desktop apps only
aiup -o zcode,claude       # Run only these targets
aiup -s cowork-os          # Run everything except this one
aiup --json                # Machine-readable results (see below)
```

### Elevation and git

```bash
aiup -S                    # Pre-authenticate sudo once, then run unattended
aiup --no-sudo             # Never prompt; skip privileged steps
aiup --force-git           # Stash dirty checkouts, pull/build, then pop the stash
aiup -j 4                  # Up to four independent CLI self-updaters at once
```

### Bounded parallelism

Runs use a bounded worker pool of four by default. `-j, --jobs N` changes the
limit (1–16); use `-j 1` to force sequential execution. Only a conservative
allowlist of independent, tool-owned CLI updaters currently runs concurrently.
Package-manager installs, desktop installers, shared Python/npm environments,
and housekeeping remain sequential to avoid package/cache locks and file races.
Each worker writes to private result and progress files. AIup reports live worker
activity and collects each result as soon as it finishes, immediately refilling
that slot from the eligible queue; one failure does not hide another. After about
two-thirds of selected parallel CLI updates finish, the remaining workers keep
running alongside the rest of the CLI and desktop work. Their final results are
collected before housekeeping begins. Lower the limit with `-j 2` on constrained
hosts; higher worker counts do not necessarily make network/package operations
faster.

Every valid operational invocation of an installer-managed AIup first checks the
official AIup channel and re-launches the copy in `~/.local/bin` with the original
arguments when either the version is newer or the script contents changed at the
same version. This preflight applies to update, check, inventory, and cleanup
modes, so those modes can update AIup itself before doing their work. Help,
version, argument-error, and missing-JSON-runtime exits do not perform updates.
If the startup check fails, AIup continues with the requested operation; update,
check, and cleanup summaries include the failure, while inventory reports the
diagnostic on stderr and exits nonzero. Each code release should advance the
patch version (for example, `1.3.4` → `1.3.5`).

On Windows, the Bash engine can use PowerShell's HTTPS client when `curl` is
unavailable; Python is not needed for this fallback. If an older installed copy
is stuck at the old combined curl/Python prerequisite error, bootstrap it once
with the native launcher:

```powershell
& "$env:USERPROFILE\.local\bin\aiup.ps1" --self-update
```

This uses the installer-managed path and does not require `curl` or Python.

Parallel runs show an animated worker-pool indicator, completion bar, active
worker timers, and each worker's latest output; completed slots are marked and
refilled immediately. Interactive updater runs also show elapsed time, latest
output, and quiet time on a rolling line. Redirected text runs print a bounded
preview followed by five-second liveness heartbeats during long or quiet steps;
`--json` remains result-only.

---

## 📊 What a run looks like

```text
╭──────────────────────────────────────────────────────────────╮
│  🚀 [UPDATE MODE] Syncing AI Harnesses & Desktop Apps...     │
╰──────────────────────────────────────────────────────────────╯

◈ [SECTION 1] CLI HARNESSES & CORE AGENTS

┌── ◈ [CLI] Claude Code (claude)
  │   ↳ Connecting to Anthropic update manifest...
  └── ✔ [UP-TO-DATE] Current (2.1.258) [1.1s]

❖ [SECTION 2] DESKTOP AI APPS & WORKSPACES

┌── ❖ [DESKTOP] ZhipuAI ZCode Desktop (zcode)
  │   ↳ Querying winget manifest (ZhipuAI.ZCode)...
  │   ↳ Found newer version: 4.0.0 (installed: 3.8.1)
  └── ★ [UPDATE AVAILABLE] 3.8.1 → 4.0.0 [1.4s]

┌── ❖ [DESKTOP] OpenCode Desktop App (opencode-desktop)
  │   ↳ Querying OpenCode release manifest (latest-linux.yml)...
  │   ↳ SHA-512 digest verified against latest-linux.yml
  └── ✔ [UPDATED] Installed v1.19.6 [12.4s]

🧹 [SECTION 3] HOUSEKEEPING & SYSTEM DEBLOAT

┌── 🧹 [CLEANUP] Python uv Cache & Environments
  └── ✔ [CLEANED] Pruned 449 files, 165.1MiB [0.1s]

╭────────────────────────────────────────────────────────────────────────────────────────╮
│  📊 Sync Summary Dashboard                                                            │
├─────────────────────┬────────────┬────────────────────┬────────────────────────┬───────┤
│ Target              │ Scope      │ Status             │ Details                │ Time  │
├─────────────────────┼────────────┼────────────────────┼────────────────────────┼───────┤
│ claude              │ CLI        │ ✔ UP-TO-DATE       │ 2.1.258                │ 1.1s  │
│ zcode               │ DESKTOP    │ ★ AVAILABLE        │ 4.0.0                  │ 1.4s  │
│ opencode-desktop    │ DESKTOP    │ ✔ UPDATED          │ v1.19.6                │ 12.4s │
│ clean-uv            │ CLEAN      │ ✔ CLEANED          │ 449 files, 165.1MiB    │ 0.1s  │
╰─────────────────────┴────────────┴────────────────────┴────────────────────────┴───────╯
  Total: 4 items  │  1 up-to-date  │  1 updated  │  1 cleaned  │  1 available
```

---

## 🤔 Why was something skipped?

A `SKIPPED` status always says *why* — and what to do about it when that differs
from the cause. The card prints it inline, and the run ends with a consolidated
block:

```text
┌── ◈ [CLI] Hermes Agent (hermes)
  │   ↳ Detected a packaged Hermes install (no source checkout)
  │   ↳ Update owner: Open Hermes Desktop > Settings > About > check for updates
  └── ⊘ [SKIPPED] v2026.7946.591.0 (package-managed) [0.0s]

  │   ↳ Why:  this Hermes came from the Microsoft Store and only the Store can
  │           replace its package files; 'hermes update' refuses (exit 2) by design
  │   ↳ Next: Open Hermes Desktop > Settings > About > check for updates, or
  │           update it from the Microsoft Store
...
⊘ Skipped — why, and what to do
  • hermes (CLI)
      Why:  this Hermes came from the Microsoft Store and only the Store can
            replace its package files; 'hermes update' refuses (exit 2) by design
      Next: Open Hermes Desktop > Settings > About > check for updates, or
            update it from the Microsoft Store
```

JSON runs carry it too — `SKIPPED` and `FAILED` rows gain a `reason`, and healthy
rows omit the key entirely rather than emitting an empty string:

```json
{ "target": "hermes", "scope": "CLI", "status": "SKIPPED",
  "details": "Open Hermes Desktop > Settings > About > check for updates, or update it from the Microsoft Store",
  "duration": "0.0s",
  "reason": "this Hermes came from the Microsoft Store and only the Store can replace its package files; 'hermes update' refuses (exit 2) by design" }
```

A skip never makes a run exit non-zero — only `FAILED` does, so a machine where
every target is skipped still exits `0`. Failed targets also appear in a
consolidated `Failed — why, and how to investigate` section. AIup uses the last
meaningful updater output line when it can capture one; otherwise it reports the
specific recorded failure (including the exit code) and an isolated retry
command. `--json` includes a `reason` for failed rows as well as skipped rows.

---

## 🎯 Supported Engines & Applications

### ◈ CLI Harnesses & Agents

| Harness | Target ID | Behavior |
| :--- | :--- | :--- |
| **Google Antigravity** | `agy` | Runs `agy update` (skipped under `-c`, no native `--check`) |
| **Claude Code** | `claude` | Runs `claude update` (skipped under `-c`, no native `--check`) |
| **OpenAI Codex** | `codex` | Runs `codex update`, diffs pre/post version (skipped under `-c`) |
| **Hermes Agent** | `hermes` | Dispatches on install shape: a **source checkout** runs `hermes update --check` / `hermes update --yes [--no-gateway-restart]`; a **Microsoft Store** or **sideloaded MSIX** package is *skipped with a reason*, since only the Store / Windows App Installer may replace its files. Optional flags are detected per build — older checkouts that predate `--no-gateway-restart` get a plain update instead of argparse's "unrecognized arguments". On Windows the venv holders are closed first (Desktop, gateway, any `hermes` REPL — never Meta's unrelated `hermes.exe`), and a gateway that was running is restarted afterwards via `hermes gateway restart` **on every outcome, including a failed update**, so a failed run never leaves the host offline |
| **OpenCode CLI** | `opencode` | Runs `opencode upgrade` (skipped under `-c`) |
| **Xiaomi Mimocode** | `mimo` | Runs `mimo upgrade` (skipped under `-c`) |
| **Kilo Agent** | `kilo` | Runs `kilo upgrade` (skipped under `-c`) |
| **Goose CLI** | `goose` | Runs `goose update` (skipped under `-c`) |
| **Python uv Tools** | `uv-tools` | Checks PyPI JSON under `-c`; runs `uv tool upgrade --all` in update mode |
| **Python pip AI Tools** | `pip-ai` | Checks PyPI for installed tracked tools (`graphifyy`, `aider-chat`, `open-webui`, `llm`, `litellm`, `browser-use`, `pydantic-ai`, `claude-agent-sdk`, `openai-agents`, `crewai`, `smolagents`, `huggingface-hub`, `mcp`, `headroom`, `honcho-ai`) and upgrades via `pip` |
| **NPM AI Globals** | `npm-globals` | Checks `npm view <pkg> version` and upgrades outdated non-symlinked globals (`@google/gemini-cli`, `cline`, `@openai/codex`, `@anthropic-ai/claude-code`, `opencode-ai`, `@kilocode/cli`, `@github/copilot`, `@qwen-code/qwen-code`, `@mariozechner/pi-coding-agent`, `command-code`) |
| **Ollama Runtime** | `ollama` | `winget` on Windows (`Ollama.Ollama`), Homebrew on macOS, the DNF/APT package on Linux; standalone installs check GitHub |
| **LM Studio CLI** | `lms` | Inspects `lms` / LM Studio (`ElementLabs.LMStudio` via `winget` on Windows; self-managed elsewhere) |

### ❖ Desktop AI Apps & Workspaces

| Application | Target ID | Behavior |
| :--- | :--- | :--- |
| **ChatGPT Desktop** | `chatgpt` | Windows: `winget` (`OpenAI.ChatGPT`) or Store MSIX • Linux: `dnf` / `apt` / Flatpak • macOS: `ChatGPT.app` |
| **OpenCode Desktop** | `opencode-desktop` | Windows: `winget`, or `latest.yml` + SHA-512 verified NSIS `/S` • Linux: SHA-512 verified `.rpm`, `.deb`, or `.AppImage` |
| **AionUi Workspace** | `aionui` | Windows: `winget` (`iOfficeAI.AionUi`) or `app.asar` vs GitHub • Linux: DNF/APT for installed packages, GitHub release check for standalone copies |
| **Antigravity IDE** | `antigravity-desktop` | Reads local `app.asar`, or upgrades via `winget` / `dnf` / `apt` when package-managed |
| **ZCode Desktop** | `zcode` | Windows: `winget` (`ZhipuAI.ZCode`) or `zai-org/ZCode` check • Linux: `dnf` / `apt` / `app.asar` / AppImage vs `zai-org/ZCode` |
| **Microsoft Copilot** | `copilot` | Windows: `winget` (`Microsoft.365Copilot` / `Microsoft.Copilot`) and MSIX • Linux: `gh extension upgrade gh-copilot` |
| **Claude Desktop** | `claude-desktop` | Windows: `winget` (`Anthropic.Claude`) • Linux: `dnf` / `apt` / `app.asar` |
| **Codex Desktop** | `codex-desktop` | Detects `OpenAI.Codex` MSIX, `app.asar`, or `dnf` / `apt` installs |
| **CoWork-OS Desktop** | `cowork-os` | Protects dirty trees (optional `--force-git` stash/pop), pulls `origin/main`, runs `npm install && npm run build` |
| **Orkas Desktop** | `orkas` | Protects dirty trees (optional `--force-git` stash/pop), pulls upstream, syncs `npm install` |
| **Hermes Desktop UI** | `hermes-desktop` | Reported, never updated directly: a Windows Store/MSIX build belongs to the package owner, and a source build is rebuilt by the `hermes` step. If you have **both** (packaged UI + source CLI), the skip reason names the two separate owners rather than implying the package covers both |

### 🧹 Housekeeping & System Debloat

| Module | Target ID | Action |
| :--- | :--- | :--- |
| **Python uv Cache** | `clean-uv` | Prunes dangling wheels/venvs (`uv cache prune`); scans `~/.cache/uv` or `%LOCALAPPDATA%\uv\cache` |
| **NPM Cache & Logs** | `clean-npm` | Resolves `npm config get cache`, clears `_logs/*`, runs `npm cache verify` |
| **Python Pip Cache** | `clean-pip` | `pip cache info` under `-c`, `pip cache purge` in update/clean mode |
| **Installer Packages** | `clean-installers` | Removes cached OpenCode (`.rpm`/`.deb`/Windows pending) and ZCode (`@zcodedesktop-updater/installer.exe`) installers once the installed version is at least the cached one |
| **Git Housekeeping** | `clean-git` | Runs `git gc --auto` on local checkouts (`~/CoWork-OS`, `~/Orkas`), reporting only when objects actually pack |
| **Electron Archives** | `clean-electron` | Prunes `~/.cache/electron` or `%LOCALAPPDATA%\electron\Cache` `*.zip` archives older than 7 days |
| **DNF / APT Cache** | `clean-dnf` | `sudo dnf clean packages` or `sudo apt-get autoclean` when a sudo session is already active (skipped, with a reason, without root) |
| **Crash Dumps** | `clean-dumps` | Prunes crash dumps older than 7 days from Chromium/Electron `Crashpad` folders |

---

## 🛡️ Safety & Architecture

- **Target dry run (`-c`)** — self-updater CLIs that lack a `--check` are explicitly skipped rather than run silently; git workspaces use read-only `ls-remote`; PyPI/npm/`winget`/DNF/APT/GitHub lookups never modify target files. AIup's startup self-update may still update the installer-managed AIup executable.
- **Cryptographic package verification** — OpenCode Desktop downloads verify SHA-512 against upstream `latest-linux.yml` / `latest.yml`, plus `rpm -K --nosignature` on RPM.
- **No external JSON dependency** — uses `jq` when present and falls back to Python's standard library `json` module on every platform.
- **Honest failure and timing** — drains piped output cleanly (no `SIGPIPE` aborts), checks real exit codes, records elapsed time after downloads and builds finish, and exits `1` when any step reports `FAILED`.
- **Read-only checks** — version detection never runs an updater just to ask what version you have.

---

## 🧪 Tests

GitHub Actions runs the Bash smoke suite on **Linux and macOS** and the
PowerShell/CMD launcher suite on **Windows**, for every pull request and push to
`main`. These are non-mutating checks: they do not perform live updates.

```bash
./tests/smoke.sh          # Linux / macOS / Git Bash
```

```powershell
.\tests\smoke.ps1         # Windows PowerShell
```

---

## 📄 License

MIT © [Nan0pk](https://github.com/Nan0pk) — see [`LICENSE`](LICENSE).
