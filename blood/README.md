# AIup, in Blood

A port of `bin/aiup` (the Bash updater for AI CLI harnesses and desktop apps)
from Bash to [Blood](https://github.com/anomalyco/blood), as an experiment:
what does a type-checked systems language with a self-hosted compiler buy for
a 4,500-line shell script?

The port lives in `src/` (3,964 lines, 17 modules, ~144 functions) next to the
original in `bin/aiup` (4,496 lines, 196 KB). **Nothing in this directory
replaces `bin/aiup`.** It is a working, type-checked reimplementation that
currently runs its logic read-only: the parts that parse, plan, and render
are executed and tested; the parts that shell out are compiled but not run.

## How to verify

```console
$ node tools/check.mjs     # type-check every src/*.blood with the wasm compiler
ok: check
files: 17

$ node tools/run_tests.mjs # REPL-evaluate the pure core (44 tests)
44 passed, 0 failed
```

`tools/check.mjs` feeds the whole program to `@sigmasd/blood-wasm`'s `check`
(the same compiler as the native `blood` CLI, exposed over WASM). The wasm
build cannot execute native `std.sys.*` calls, so `main` is compile-verified
end to end, not run. The REPL can evaluate pure expressions, which is where
the test suites run. Both tools pin `@sigmasd/blood-wasm@0.0.30`.

There is no native Blood toolchain in this environment, so `blood run` was
not available. Treat the port as: **the logic is ported and type-checked, the
decision-making paths are exercised by 44 tests, and the I/O paths are not
executed.**

## Port map

| Area | Status | Notes |
| --- | --- | --- |
| Version comparator (`is_version_gt`, `Version.parse`) | done, tested | Prerelease ordering matches the Python fallback in bash |
| Version detection (`get_version` dispatch) | done | `detect(id)`; every arm degrades to "unknown" |
| asar header reader (`get_asar_version`) | done | Bounded 16-byte preamble + header JSON, no Python |
| Args parsing (`parse`, `usage`, `--jobs`, `-o/-s` filters) | done, tested | Error text and exit codes kept |
| Target registry (`targets()`) | done | One table replaces four hand-maintained lists in bash |
| Run planning (`should_run`, `dry_run_skip`, `selected`) | done, tested | |
| Report model + JSON renderer (`report.blood`) | done, tested | `reason` omitted when absent; enum→label map identical |
| Inventory JSON (`inventory.blood`, `emit_inventory_json`) | done | Same keys, two-space indent; printed via `std.json.encode_pretty` |
| winget list table parser (`winget_query_pkg`) | done, tested | Pure parser; column lookup by `Id`/`Version`/`Available` headers |
| Native version string scan (`find_version`) | done, tested | **Fixed a bug** (see below) |
| uv tools / pip AI / npm globals engines | done | Type-checked; I/O not executed here |
| Self-updater engines (agy, claude, codex, …) | done | SKIPPED row when binary absent (bash: silent drop) |
| Hermes Agent engine (`hermes update`) | done | Store/MSIX skip-with-owner; stop-holders/resume on Windows |
| Git workspace sync (CoWork-OS, Orkas) | done | `sync_git_desktop_repo` port; `.None` = no row, like bash |
| Linux repo engines (rpm/dpkg/dnf/apt) | done | `get_linux_pkg_version`, `run_linux_pkg_upgrade`, `dnf_avail_version`, `apt_candidate` |
| GitHub release check (`check_github_release_status`) | done | Read-only `releases/latest` probe |
| CLI orchestration (`main.blood`) | done | One pass over the registry; exit 2 on usage errors, 0 otherwise |
| Parallel self-updater pool (`-j`) | **not ported** | Targets run sequentially; the pool is a bashism with no direct analogue |
| OpenCode Desktop release-manifest engine (latest.yml, SHA-512) | **not ported** | Reports SKIPPED with an explanatory reason |
| Flatpak / brew / gh-copilot desktop engines | **not ported** | SKIPPED with an explanatory reason |
| `clean-*` housekeeping section (uv/npm/pip caches, dumps…) | **not ported** | SKIPPED rows; see blood/README.md below |
| `--self-update` | **not ported** | The port cannot replace `bin/aiup` in place yet |
| `aiup -C` (debloat) | partial | Reaches the planner; engines unported → SKIPPED rows |

Unported paths never disappear from the report: they emit `SKIPPED` with a
`reason` naming the engine and this file. In bash, missing pieces tended to
print nothing or to print misleading text.

## Divergences from `bin/aiup`

1. **`find_version`** (bash: `grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?'`): the Bash
   port double-counted trailing dots in runs like `2.43.0.windows.1`. The
   Blood version ends at the last digit of the run.
2. **Duration strings** come from a monotonic `std.time` timer, not `date +%s%N`.
3. **`first_line`** is exactly "the first line, CR stripped" and does not skip
   leading blank lines (callers in bash never relied on skipping).
4. **Exit codes**: 0 on success/completion, 2 on usage errors — same as bash's
   effective behavior; `--self-update` exits 3 instead of replacing the script.
5. **Ordering**: targets run in registry order; the `-j` pool is gone.
6. **JSON**: `aiup --list --json` prints pretty-printed JSON; bash printed the
   same via python/jq. Field order in structs is the declaration order.
7. `summarize_list_items` keeps bash's `${x%%@*}` semantics, including the
   leading-`@` quirk for scoped npm names (`@qwen-code/x@1.0` → `""`), rather
   than silently fixing it; flagged in the report, not patched.
8. **Section 3 (`clean-*`)** is unimplemented; those targets report SKIPPED
   instead of being absent from the summary (bash would have run them).

## What the port already proves better than bash

These are not aspirations; they happened while porting:

- **Injection/interpolation bugs cannot survive the compiler.** The Bash
  `${VAR}` spelling inside single-quoted PowerShell and Python payloads is a
  standing trap; Blood makes the literal/interpolated distinction explicit
  (`$$` vs `$name`), and every script string in `hermes.blood` is checked.
- **Missing `needs` rows are compile errors.** A function that touches the
  environment, the filesystem, the network, or the process table must say so
  in its signature (`needs { … }`), so the capability surface of every step is
  visible at the call site — the exit-2/Hermes bug class (package refused,
  reported as FAILED) is structurally harder to reintroduce.
- **Ownership bugs are compile errors.** Several bash bugs are
  move-out-of-borrow mistakes (a variable used after being consumed). Blood
  rejected them at check time; the fixes are visible in the diff.
- **The registry is data.** Bash maintains the target list in `usage`,
  `should_run`, `get_version`, and `keys_cli`/`keys_desk` by hand (they can
  and do drift). The port has one `targets()` table; the CLI help, inventory,
  report order, and planner all derive from it.
- **No Python/jq crutch.** JSON encoding, asar parsing, and the winget table
  parser are native code with typed values, not here-docs piped to `python3`.
- **Failures carry reasons as values.** `Result.with_reason` threads the
  "why" alongside the status; bash reconstructed it from log text.

## What bash still does better

- **It runs, everywhere.** `bin/aiup` executes today on Linux, macOS and
  Git Bash (Windows). The Blood port has not executed a single I/O path;
  its engines are unexercised on real winget/brew/dnf/apt/uv/hermes output.
- **3× faster to audit line-by-line** (196 KB of shell anyone can read vs a
  language whose tooling is still pre-alpha, self-hosted, and churning: this
  port was written against Blood v0.0.30).
- **No package manager story.** There is no released Blood binary for most
  platforms; distributing `aiup`-in-Blood means shipping the compiler or a
  build step, which `bin/aiup` (one file + bash) does not need.
- **The parallel pool.** The bash CLI-section pool with its threshold wait has
  no Blood analogue here yet; a sequential port is latency-noticeably slower
  for the CLI section.
- **Error ergonomics.** Blood's error text is precise but alien; bash's
  `set -e`-style failures at least fail loudly in the middle of the worst bug.

## Running the port with `aiup --blood`

`bin/aiup` carries an experimental canary channel. `aiup --blood [args...]`
fetches the tip of the branch that carries this port and runs it through the
`blood` CLI instead of the Bash script.

### Windows PowerShell quick start

`aiup`'s Windows launcher (`bin/aiup.ps1`) is a shim over Git Bash, so a
fresh machine needs both. `main` ships `--blood` (since PR #20):

```powershell
# 1. Execution policy — allow local scripts for your user (once).
Set-ExecutionPolicy -Scope CurrentUser RemoteSigned

# 2. Git for Windows (bash engine) and, optionally, Python 3.
winget install Git.Git
winget install Python.Python.3.12

# 3. Install aiup (from main).
irm https://raw.githubusercontent.com/Nan0pk/AIup/main/install.ps1 | iex
# (bin/aiup.cmd always runs PowerShell with -ExecutionPolicy Bypass,
#  so cmd /c aiup --blood -c works even without changing the policy)

# 4. Install the experimental Blood toolchain for Windows (see below).
#    Then, in a NEW terminal:
aiup --blood -c
```

To install an unmerged branch build instead of `main` (only works with the
installers from PR #21 installed or fetched from that branch), set
`AIUP_INSTALL_REF` first; those installers write
`$env:USERPROFILE\.local\bin\.aiup-channel` with the ref they fetched, and
`aiup --self-update` on that copy then keeps tracking the branch instead of
silently reverting to `main`:

```powershell
$env:AIUP_INSTALL_REF = 'arena/a174c329-aiup'
irm https://raw.githubusercontent.com/Nan0pk/AIup/$env:AIUP_INSTALL_REF/install.ps1 | iex
```

On Windows the equivalent `.cmd` shims (`aiup.cmd` / `uai.cmd`) always run
PowerShell with `-ExecutionPolicy Bypass`, so `cmd /c aiup --blood -c` works
even when the policy forbids scripts.


```console
$ export PATH="$HOME/.blood/bin:$PATH"   # after installing Blood (see below)
$ aiup --blood            # full run of the port (it updates what it can)
$ aiup --blood -c         # dry run — nothing is modified
$ aiup --blood -o agy     # one target only
$ aiup --blood -l         # inventory as JSON
```

- Everything after `aiup --blood` is the port's own argv, verbatim.
- The branch ref defaults to `arena/a174c329-aiup` and can be changed with
  `AIUP_BLOOD_REF` (e.g. `AIUP_BLOOD_REF=main aiup --blood` once the port
  lands there). The Bash channel itself never self-updates from `main`; the
  main `bin/aiup` script keeps its usual release channel untouched.
- `AIUP_BLOOD_BIN=/path/to/blood` points at a non-PATH `blood` binary.
- Each `aiup --blood` run re-fetches the branch tip — this is intentional;
  it is a test channel, not an installed tool. Fetch happens per run and
  never replaces `~/.local/bin/aiup` or the running script.

### Installing the Blood toolchain (v0.0.30, 2027-01-01)

```sh
# Linux x86-64-v3 / arm64, macOS 15+ arm64:
sh <(curl -fsSL https://raw.githubusercontent.com/anomalyco/blood/HEAD/tools/install/install.sh)
export PATH="$HOME/.blood/bin:$PATH"
blood --version
```

Or download a release asset (`blood-0.0.30-linux-x86_64.tar.gz`,
`linux-arm64`, `macos-arm64`, `windows-x86_64.zip`) from
<https://github.com/anomalyco/blood/releases> and put `blood` on PATH.
Windows support for the toolchain is experimental and needs Clang 16+,
`lld-link` and MSVC Build Tools (see `docs/windows-bootstrap.md` in the
Blood repository). Keep `blood` and `std-store` together.

### First-run guidance

The port is compile-verified and its pure core is tested, but its I/O
engines have **never executed**. The sane order is:

1. `aiup --blood -c` — starts no mutations; only read-only probes for the
   few targets with a check mode run (e.g. `hermes update --check`).
2. `aiup --blood -o <target>` — exercise one engine you actually have.
3. `aiup --blood` — full update only when you trust the first two steps.

If anything crashes or misreports, that is exactly what the branch is for;
the failure output plus `blood --version` is what to report.

## Layout

```
src/version.blood     comparator and Version struct (tested)
src/cli.blood         argv parsing, usage text (tested)
src/plan.blood        Config, Mode, Filter, should_run, dry_run_skip
src/registry.blood    the target table (single source of truth)
src/report.blood      Result/Status, counts, text + JSON renderers (tested)
src/inventory.blood   inventory model and JSON emitter
src/detect.blood      get_version dispatch: asar headers, git checkouts, uv/pip/npm listings
src/host.blood        env/fs/path helpers
src/run_core.blood    engines: self-updaters, winget, dnf/apt/GitHub, privileged sudo
src/run_misc.blood    uv tools / pip AI / npm globals engines
src/hermes.blood      Hermes install-shape detection and Windows stop-holders
src/run_hermes.blood  hermes update / --check engine
src/run_git_repo.blood CoWork-OS / Orkas git sync
src/main.blood        entry point: parse → plan → dispatch → report
src/*_tests.blood     REPL test suites (44 tests; run via tools/run_tests.mjs)
tools/check.mjs       wasm type-check harness
tools/run_tests.mjs   REPL test runner (pure code only)
tools/repl.mjs        ad-hoc expression evaluator used while porting
```
