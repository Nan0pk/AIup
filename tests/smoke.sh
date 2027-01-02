#!/usr/bin/env bash
# Smoke & unit tests for aiup (non-mutating, cross-platform Linux/macOS/Windows)
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
AIUP="${ROOT_DIR}/bin/aiup"
PASS=0
FAIL=0
FAILURES=()

# Keep failing assertions visible in GitHub's check annotations as well as the
# raw job log, so a red check is diagnosable without downloading its log bundle.
trap 'rc=$?; trap - ERR; if [[ "${GITHUB_ACTIONS:-}" == "true" ]]; then echo "::error title=Smoke command failed::line ${LINENO}: ${BASH_COMMAND} (exit ${rc})"; fi; exit "$rc"' ERR

IS_WINDOWS=0
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) IS_WINDOWS=1 ;;
esac

if [[ $IS_WINDOWS -eq 1 ]]; then
  export PYTHONIOENCODING="utf-8"
  export PYTHONUTF8="1"
fi

PY_BIN=""
for _cand in python3 python; do
  if command -v "$_cand" &>/dev/null && "$_cand" -c "import sys" &>/dev/null; then
    PY_BIN="$_cand"
    break
  fi
done
if [[ -z "$PY_BIN" ]]; then
  echo "ERROR: Python 3 is required to run smoke tests." >&2
  exit 1
fi

json_field() {
  local expr="$1"
  "$PY_BIN" -c '
import json, sys
data = json.load(sys.stdin)
cur = data
for part in sys.argv[1].split("."):
    if not part:
        continue
    if isinstance(cur, list) and part.isdigit() and int(part) < len(cur):
        cur = cur[int(part)]
    elif isinstance(cur, dict):
        cur = cur.get(part)
    else:
        cur = None
        break
print("" if cur is None else cur)
' "$expr"
}

assert_eq() {
  local name="$1" expected="$2" actual="$3"
  if [[ "$expected" == "$actual" ]]; then
    echo "PASS: $name"
    ((PASS++)) || true
  else
    echo "FAIL: $name (expected '$expected', got '$actual')" >&2
    FAILURES+=("$name: expected [$expected], got [$actual]")
    ((FAIL++)) || true
  fi
}

# 1. Syntax check
bash -n "$AIUP"
bash -n "${ROOT_DIR}/install.sh"
echo "PASS: bash -n syntax checks"
((PASS++)) || true
reported_version="$("$AIUP" --version | awk '{print $3}')"
source_version="$(sed -nE 's/^VERSION="([^"]+)"$/\1/p' "$AIUP")"
assert_eq "CLI reports the current bumped version" "$source_version" "$reported_version"

# Experimental Rattle channel: use local mocks so the test does not download
# or execute a branch, and does not require a Rattle toolchain on CI.
rattle_fixture="$(mktemp -d)"
mkdir -p "$rattle_fixture/bin"
cat >"$rattle_fixture/bin/curl" <<'MOCK_RATTLE_CURL'
#!/bin/sh
printf '%s\n' "$*" >> "$RATTLE_CURL_LOG"
output=""
previous=""
for argument in "$@"; do
  if [ "$previous" = "-o" ]; then output="$argument"; fi
  previous="$argument"
done
[ -z "$output" ] || : > "$output"
MOCK_RATTLE_CURL
cat >"$rattle_fixture/bin/tar" <<'MOCK_RATTLE_TAR'
#!/bin/sh
destination=""
while [ "$#" -gt 0 ]; do
  if [ "$1" = "-C" ]; then
    destination="$2"
    shift 2
  else
    shift
  fi
done
[ -n "$destination" ] || exit 2
mkdir -p "$destination/repo-fixture/rattle"
MOCK_RATTLE_TAR
cat >"$rattle_fixture/preview" <<'MOCK_RATTLE_PREVIEW'
#!/bin/sh
printf '%s\n' "$@" > "$RATTLE_ARGS_LOG"
printf 'cwd=%s\n' "$PWD"
printf 'rattle-preview\n'
MOCK_RATTLE_PREVIEW
chmod +x "$rattle_fixture/bin/curl" "$rattle_fixture/bin/tar" "$rattle_fixture/preview"
rattle_channel_rc=0
rattle_channel_output="$(
  RATTLE_CURL_LOG="$rattle_fixture/curl.log" RATTLE_ARGS_LOG="$rattle_fixture/args.log" \
    AIUP_RATTLE_REF=fixture-branch AIUP_RATTLE_BIN="$rattle_fixture/preview" \
    PATH="$rattle_fixture/bin:$PATH" "$AIUP" --rattle --version 'argument with spaces' 2>&1
)" || rattle_channel_rc=$?
rattle_args="$(cat "$rattle_fixture/args.log" 2>/dev/null || true)"
rattle_fetch_log="$(cat "$rattle_fixture/curl.log" 2>/dev/null || true)"
assert_eq "Rattle channel exits successfully with a preview" "0" "$rattle_channel_rc"
assert_eq "Rattle channel forwards arguments verbatim" $'--version\nargument with spaces' "$rattle_args"
assert_eq "Rattle channel fetches the selected branch" "1" \
  "$(printf '%s\n' "$rattle_fetch_log" | grep -c 'refs/heads/fixture-branch' || true)"
if [[ "$rattle_channel_output" == *"rattle-preview"* && "$rattle_channel_output" == *"/rattle"* ]]; then
  echo "PASS: Rattle channel runs inside the fetched rattle directory"
  ((PASS++)) || true
else
  echo "FAIL: Rattle channel did not run inside the fetched rattle directory" >&2
  FAILURES+=("Rattle channel working directory")
  ((FAIL++)) || true
fi
rm -rf "$rattle_fixture"

rattle_missing_rc=0
AIUP_RATTLE_BIN= AIUP_RATTLE_BAZEL=/definitely/missing AIUP_RATTLE_ROOT= \
  "$AIUP" --rattle --help >/dev/null 2>&1 || rattle_missing_rc=$?
assert_eq "Rattle channel reports a missing runner" "127" "$rattle_missing_rc"

# 2. Missing arg guards (-o / -s)
if "$AIUP" -o >/dev/null 2>&1; then
  echo "FAIL: -o without value should fail" >&2
  FAILURES+=("-o missing-value validation")
  ((FAIL++)) || true
else
  echo "PASS: -o missing value rejected cleanly"
  ((PASS++)) || true
fi

if "$AIUP" -s >/dev/null 2>&1; then
  echo "FAIL: -s without value should fail" >&2
  FAILURES+=("-s missing-value validation")
  ((FAIL++)) || true
else
  echo "PASS: -s missing value rejected cleanly"
  ((PASS++)) || true
fi

# 3. --no-color works regardless of argument position
help_out="$("$AIUP" -h --no-color)"
if printf '%s' "$help_out" | grep -q $'\x1b'; then
  echo "FAIL: -h --no-color emitted ANSI escapes" >&2
  FAILURES+=("--no-color output")
  ((FAIL++)) || true
else
  echo "PASS: -h --no-color strips ANSI escapes"
  ((PASS++)) || true
fi

# 4. Flag order invariance: -c -C == -C -c (both mode=check, only clean scope)
json_cC="$("$AIUP" -c -C -o clean-dumps --json)"
json_Cc="$("$AIUP" -C -c -o clean-dumps --json)"
mode_cC="$(printf '%s' "$json_cC" | json_field 'mode')"
mode_Cc="$(printf '%s' "$json_Cc" | json_field 'mode')"
assert_eq "-c -C mode is check" "check" "$mode_cC"
assert_eq "-C -c mode is check" "check" "$mode_Cc"

# 4b. Bounded worker mode aggregates valid JSON results in the parent.
parallel_json="$("$AIUP" -c -C -j 2 -o clean-dumps --json)"
parallel_mode="$(printf '%s' "$parallel_json" | json_field 'mode')"
parallel_target="$(printf '%s' "$parallel_json" | json_field 'results.0.target')"
assert_eq "parallel check preserves check mode" "check" "$parallel_mode"
assert_eq "parallel worker result is aggregated" "clean-dumps" "$parallel_target"
parallel_bad_rc=0
"$AIUP" --jobs 0 >/dev/null 2>&1 || parallel_bad_rc=$?
assert_eq "--jobs rejects zero" "2" "$parallel_bad_rc"

# 4c. Two independent updater fixtures wait for each other, proving overlap.
parallel_fixture="$(mktemp -d)"
parallel_barrier="$parallel_fixture/barrier"
mkdir -p "$parallel_barrier" "$parallel_fixture/bin"
for tool in agy claude; do
  cat >"$parallel_fixture/bin/$tool" <<'MOCK'
#!/bin/sh
name="${0##*/}"
if [ "${1:-}" = "--version" ]; then printf '%s 1.0\n' "$name"; exit 0; fi
touch "$AIUP_BARRIER/$name.started"
i=0
while [ "$i" -lt 50 ]; do
  [ -f "$AIUP_BARRIER/agy.started" ] && [ -f "$AIUP_BARRIER/claude.started" ] && break
  sleep 0.1
  i=$((i + 1))
done
if [ ! -f "$AIUP_BARRIER/agy.started" ] || [ ! -f "$AIUP_BARRIER/claude.started" ]; then
  echo 'fixture diagnostic: sibling updater never started'
  exit 88
fi
echo 'already on the latest'
MOCK
  chmod +x "$parallel_fixture/bin/$tool"
done
parallel_overlap_rc=0
parallel_overlap_json="$(AIUP_BARRIER="$parallel_barrier" PATH="$parallel_fixture/bin:$PATH" "$AIUP" -o agy,claude --json 2>/dev/null)" || parallel_overlap_rc=$?
parallel_overlap_count="$(printf '%s' "$parallel_overlap_json" | json_field 'counts.total')"
rm -rf "$parallel_fixture"
assert_eq "bounded workers execute independent updaters concurrently" "0" "$parallel_overlap_rc"
assert_eq "both concurrent worker results are collected" "2" "$parallel_overlap_count"

# 4d. A bounded pool refills freed slots and exposes live worker activity.
pool_fixture="$(mktemp -d)"
mkdir -p "$pool_fixture/bin"
for tool in agy claude codex mimo kilo goose; do
  cat >"$pool_fixture/bin/$tool" <<'MOCK'
#!/bin/sh
name="${0##*/}"
if [ "${1:-}" = "--version" ]; then printf '%s 1.0\n' "$name"; exit 0; fi
sleep 2
echo 'already on the latest'
MOCK
  chmod +x "$pool_fixture/bin/$tool"
done
pool_rc=0
pool_text="$(PATH="$pool_fixture/bin:$PATH" "$AIUP" -j 4 -o agy,claude,codex,mimo,kilo,goose --no-color 2>/dev/null)" || pool_rc=$?
pool_launches="$(printf '%s\n' "$pool_text" | grep -c '\[parallel\] ▶' || true)"
pool_progress="$(printf '%s\n' "$pool_text" | grep -c '\[parallel\].*\[' || true)"
pool_results="$(printf '%s' "$pool_text" | grep -c '\[parallel\] ✓' || true)"
pool_summary_outcome="$(printf '%s' "$pool_text" | grep -c 'No change needed' || true)"
first_finish_line="$(printf '%s\n' "$pool_text" | grep -n -m1 '\[parallel\] ✓' | cut -d: -f1)"
refill_line="$(printf '%s\n' "$pool_text" | grep -n -m1 '▶ kilo' | cut -d: -f1)"
rm -rf "$pool_fixture"
assert_eq "bounded worker pool exits successfully" "0" "$pool_rc"
assert_eq "worker pool launches queued targets into freed slots" "6" "$pool_launches"
if [[ "$pool_progress" =~ ^[0-9]+$ ]] && (( pool_progress > 0 )); then
  echo "PASS: worker pool reports per-worker live progress"
  ((PASS++)) || true
else
  echo "FAIL: worker pool did not report live progress" >&2
  FAILURES+=("live parallel progress")
  ((FAIL++)) || true
fi
assert_eq "all queued worker results are displayed" "6" "$pool_results"
if (( pool_summary_outcome > 0 )); then
  echo "PASS: summary outcomes explain status instead of echoing raw version fragments"
  ((PASS++)) || true
else
  echo "FAIL: summary outcome was not normalized" >&2
  FAILURES+=("normalized summary outcome")
  ((FAIL++)) || true
fi
if [[ "$first_finish_line" =~ ^[0-9]+$ && "$refill_line" =~ ^[0-9]+$ ]] && (( first_finish_line < refill_line )); then
  echo "PASS: worker slot refills immediately after a completion"
  ((PASS++)) || true
else
  echo "FAIL: worker pool did not visibly refill a slot after completion" >&2
  FAILURES+=("immediate worker slot refill")
  ((FAIL++)) || true
fi

# 4e. Failed updater output is preserved as a structured reason in worker JSON.
mock_bin="$(mktemp -d)"
cat >"$mock_bin/agy" <<'MOCK'
#!/bin/sh
if [ "${1:-}" = "--version" ]; then echo 'agy 1.0'; exit 0; fi
printf '%s\n' 'fixture diagnostic: updater refused __AIUP_SEP__ "quoted"'
exit 23
MOCK
chmod +x "$mock_bin/agy"
parallel_fail_rc=0
parallel_fail_json="$(PATH="$mock_bin:$PATH" "$AIUP" -j 2 -o agy --json 2>/dev/null)" || parallel_fail_rc=$?
parallel_text_rc=0
parallel_fail_text="$(PATH="$mock_bin:$PATH" "$AIUP" -o agy --no-color 2>/dev/null)" || parallel_text_rc=$?
rm -rf "$mock_bin"
parallel_fail_status="$(printf '%s' "$parallel_fail_json" | json_field 'results.0.status')"
parallel_fail_reason="$(printf '%s' "$parallel_fail_json" | json_field 'results.0.reason')"
assert_eq "parallel worker preserves failure exit status" "1" "$parallel_fail_rc"
assert_eq "parallel worker reports failed target" "FAILED" "$parallel_fail_status"
assert_eq "failure reason preserves updater diagnostic, delimiter, and quotes" \
  'fixture diagnostic: updater refused __AIUP_SEP__ "quoted"' "$parallel_fail_reason"
assert_eq "text-mode failed update exits non-zero" "1" "$parallel_text_rc"
if printf '%s' "$parallel_fail_text" | grep -Fq 'Failed — why, and how to investigate' && printf '%s' "$parallel_fail_text" | grep -Fq 'fixture diagnostic: updater refused'; then
  echo "PASS: text failure report explains the updater diagnostic"
  ((PASS++)) || true
else
  echo "FAIL: text failure report omitted its diagnostic" >&2
  FAILURES+=("text-mode failure diagnostic")
  printf '%s\n' "$parallel_fail_text" >&2
  ((FAIL++)) || true
fi

# 4f. PowerShell can invoke Git Bash with a native Windows engine path. The
# worker and self-update paths must both be derived after normalizing it.
engine_path_fixture="$(mktemp -d)"
mkdir -p "$engine_path_fixture/bin"
engine_path_expected="$(cd "$engine_path_fixture/bin" && pwd -P)/aiup"
engine_path_out="$(
  ENGINE_FIXTURE="$engine_path_fixture" AIUP_PATH="$AIUP" bash -c '
    set -uo pipefail
    IS_WINDOWS=1
    cygpath() {
      if [[ "$1" == "-u" && "$2" == "C:\\Users\\TTT\\.local\\bin\\aiup" ]]; then
        printf "%s\\n" "$ENGINE_FIXTURE/bin/aiup"
      else
        printf "%s\\n" "$2"
      fi
    }
    eval "$(sed -n "/^to_posix_path()/,/^}/p" "$AIUP_PATH")"
    eval "$(sed -n "/^resolve_engine_path()/,/^}/p" "$AIUP_PATH")"
    resolve_engine_path "C:\\Users\\TTT\\.local\\bin\\aiup"
  '
)" || engine_path_out=""
rm -rf "$engine_path_fixture"
assert_eq "native Windows engine path is normalized before worker launch" \
  "$engine_path_expected" "$engine_path_out"

# 4g. Colored worker progress must render ANSI codes, not leak their literal
# backslash notation into the terminal output.
progress_fixture="$(mktemp -d)"
printf 'updating\n' >"$progress_fixture/agy.progress"
progress_out="$(
  PROGRESS_FIXTURE="$progress_fixture" AIUP_PATH="$AIUP" bash -c '
    set -uo pipefail
    OUTPUT_FORMAT=text
    CYAN="\\033[1;36m"
    RESET="\\033[0m"
    GREEN="\\033[1;32m"
    DIM="\\033[2m"
    JOBS=1
    PARALLEL_TOTAL=1
    PARALLEL_DONE=0
    PARALLEL_SLOT_PIDS=(123)
    PARALLEL_SLOT_TARGETS=(agy)
    PARALLEL_SLOT_STARTED=(0)
    PARALLEL_TMP="$PROGRESS_FIXTURE"
    SECONDS=1
    eval "$(sed -n "/^parallel_show_progress()/,/^}/p" "$AIUP_PATH")"
    parallel_show_progress
  '
)" || progress_out=""
rm -rf "$progress_fixture"
if [[ "$progress_out" != *\\033* && "$progress_out" == *$'\033[1;36m'* ]]; then
  echo "PASS: colored worker progress renders ANSI without leaking escape text"
  ((PASS++)) || true
else
  echo "FAIL: colored worker progress leaked literal escape text" >&2
  FAILURES+=("colored parallel progress ANSI rendering")
  ((FAIL++)) || true
  printf '%s\n' "$progress_out" >&2
fi

# 4h. JSON workers and reports must use the documented jq fallback when
# Python is unavailable. Failing interpreter shims make the fixture independent
# of the host Python installation; the jq wrapper proves the fallback ran.
runtime_fixture="$(mktemp -d)"
mkdir -p "$runtime_fixture/bin" "$runtime_fixture/home"
for py in python python3 py; do
  cat >"$runtime_fixture/bin/$py" <<'MOCK'
#!/bin/sh
exit 1
MOCK
  chmod +x "$runtime_fixture/bin/$py"
done
for tool in agy claude; do
  version=1.0
  [[ "$tool" == "claude" ]] && version=2.0
  cat >"$runtime_fixture/bin/$tool" <<MOCK
#!/bin/sh
if [ "\${1:-}" = "--version" ]; then echo '$version'; exit 0; fi
echo 'already on the latest'
MOCK
  chmod +x "$runtime_fixture/bin/$tool"
done
real_jq="$(command -v jq 2>/dev/null || true)"
if [[ -n "$real_jq" ]]; then
  cat >"$runtime_fixture/bin/jq" <<'MOCK'
#!/bin/sh
printf '%s\n' "$*" >> "$AIUP_JQ_LOG"
exec "$AIUP_REAL_JQ" "$@"
MOCK
  chmod +x "$runtime_fixture/bin/jq"
  jq_only_rc=0
  jq_only_json="$(HOME="$runtime_fixture/home" AIUP_REAL_JQ="$real_jq" AIUP_JQ_LOG="$runtime_fixture/jq.log" \
    PATH="$runtime_fixture/bin:$PATH" "$AIUP" -j 2 -o agy,claude --no-clean --no-sudo --json 2>"$runtime_fixture/jq.stderr")" || jq_only_rc=$?
  jq_only_total="$(printf '%s' "$jq_only_json" | json_field 'counts.total' 2>/dev/null || true)"
  jq_only_status="$(printf '%s' "$jq_only_json" | json_field 'results.0.status' 2>/dev/null || true)"
  assert_eq "jq-only parallel workers return valid JSON" "0" "$jq_only_rc"
  assert_eq "jq-only parallel workers aggregate both targets" "2" "$jq_only_total"
  assert_eq "jq-only parallel workers preserve target status" "UP TO DATE" "$jq_only_status"
  jq_only_inventory_rc=0
  jq_only_inventory="$(HOME="$runtime_fixture/home" AIUP_REAL_JQ="$real_jq" AIUP_JQ_LOG="$runtime_fixture/jq.log" \
    PATH="$runtime_fixture/bin:$PATH" "$AIUP" -l --json 2>"$runtime_fixture/jq-inventory.stderr")" || jq_only_inventory_rc=$?
  jq_only_shape="$(printf '%s' "$jq_only_inventory" | "$PY_BIN" -c 'import json, sys; d = json.load(sys.stdin); print(len(d["cli_harnesses"]), len(d["desktop_apps"]))' 2>/dev/null || true)"
  assert_eq "jq-only inventory command succeeds" "0" "$jq_only_inventory_rc"
  assert_eq "jq-only inventory preserves the schema" "13 11" "$jq_only_shape"
  jq_only_agy="$(printf '%s' "$jq_only_inventory" | json_field 'cli_harnesses.agy' 2>/dev/null || true)"
  assert_eq "jq-only inventory maps version fields correctly" "1.0" "$jq_only_agy"
  jq_fallback_used=no
  if [[ -s "$runtime_fixture/jq.log" ]] && grep -q 'results' "$runtime_fixture/jq.log"; then
    jq_fallback_used=yes
  fi
  assert_eq "jq fallback is exercised by worker collection" "yes" "$jq_fallback_used"
else
  echo "SKIP: jq is not installed; jq fallback integration checks skipped"
fi

# Without either JSON runtime, text mode must not run workers and then fail to
# collect their empty JSON files. JSON mode must fail before doing any updates.
cat >"$runtime_fixture/bin/jq" <<'MOCK'
#!/bin/sh
exit 1
MOCK
chmod +x "$runtime_fixture/bin/jq"
no_runtime_text_rc=0
no_runtime_text="$(HOME="$runtime_fixture/home" PATH="$runtime_fixture/bin:$PATH" \
  "$AIUP" -j 2 -o agy --no-clean --no-sudo --no-color 2>"$runtime_fixture/no-runtime-text.stderr")" || no_runtime_text_rc=$?
assert_eq "text mode succeeds without Python or jq" "0" "$no_runtime_text_rc"
if printf '%s' "$no_runtime_text" | grep -q 'running eligible CLI updaters sequentially' &&
    ! printf '%s' "$no_runtime_text" | grep -q 'invalid JSON'; then
  echo "PASS: text mode uses sequential fallback without invalid worker JSON"
  ((PASS++)) || true
else
  echo "FAIL: text mode did not use a clean sequential fallback" >&2
  FAILURES+=("sequential fallback without JSON runtime")
  ((FAIL++)) || true
  printf '%s\n' "$no_runtime_text" >&2
fi
no_runtime_json_rc=0
no_runtime_json="$(HOME="$runtime_fixture/home" PATH="$runtime_fixture/bin:$PATH" \
  "$AIUP" -o agy --no-clean --no-sudo --json 2>"$runtime_fixture/no-runtime-json.stderr")" || no_runtime_json_rc=$?
assert_eq "JSON mode rejects a missing JSON runtime" "2" "$no_runtime_json_rc"
assert_eq "JSON mode does not emit an empty or partial report" "" "$no_runtime_json"
if grep -q 'requires Python 3 or jq' "$runtime_fixture/no-runtime-json.stderr"; then
  echo "PASS: missing JSON runtime has an actionable diagnostic"
  ((PASS++)) || true
else
  echo "FAIL: missing JSON runtime diagnostic was not preserved" >&2
  FAILURES+=("missing JSON runtime diagnostic")
  ((FAIL++)) || true
fi
rm -rf "$runtime_fixture"

# 5. Inventory JSON is valid and contains expected schema keys
inv_json="$("$AIUP" -l --json)"
printf '%s' "$inv_json" | "$PY_BIN" -c '
import json, sys
d = json.load(sys.stdin)
assert "cli_harnesses" in d and "desktop_apps" in d
assert "version" in d and "arch" in d and "pkg_manager" in d
for k in ("agy", "claude", "codex", "pip_ai", "ollama", "lms"):
    assert k in d["cli_harnesses"], f"missing cli key {k}"
for k in ("chatgpt", "opencode_desktop", "zcode", "copilot", "claude_desktop", "codex_desktop"):
    assert k in d["desktop_apps"], f"missing desktop key {k}"
print("PASS: inventory JSON schema valid")
'
((PASS++)) || true

# 6. stream_progress never causes SIGPIPE under pipefail when producer exceeds max_lines
rc=0
bash -c '
set -uo pipefail
eval "$(sed -n -e "/^OUTPUT_FORMAT=/p" -e "/^stream_progress()/,/^}/p" "'"$AIUP"'")"
OUTPUT_FORMAT="text" BOLD="" DIM="" RESET="" GRAY=""
PYTHON_CMD=()
'"$PY_BIN"' -c "import time
for i in range(25):
    print(f\"line {i}\", flush=True)
    time.sleep(0.01)" | stream_progress 3 >/dev/null
' || rc=$?
assert_eq "stream_progress drains without SIGPIPE" "0" "$rc"

# Long quiet operations now emit periodic text-mode liveness heartbeats.
heartbeat_out="$(PY_TEST="$PY_BIN" bash -c '
set -uo pipefail
eval "$(sed -n "/^stream_progress()/,/^}/p" "$1")"
PYTHON_CMD=("$PY_TEST")
OUTPUT_FORMAT=text
sleep 7 | stream_progress 3
' bash "$AIUP")"
if printf '%s' "$heartbeat_out" | grep -q 'Still running'; then
  echo "PASS: stream_progress reports quiet-operation heartbeat"
  ((PASS++)) || true
else
  echo "FAIL: stream_progress omitted its quiet-operation heartbeat" >&2
  FAILURES+=("stream_progress quiet heartbeat")
  ((FAIL++)) || true
fi

# Exercise a non-C collation when en_US is installed, and assert the actual output.
progress_locale="$(locale -a 2>/dev/null | awk '!found && tolower($0) ~ /^en_us\.utf-?8$/ { print; found = 1 }')"
progress_rc=0
progress_out="$(LC_ALL="${progress_locale:-C}" bash -c '
set -uo pipefail
eval "$(sed -n "/^stream_progress()/,/^}/p" "$1")"
PYTHON_CMD=()
OUTPUT_FORMAT=text
printf "\033[31mfirst\033[0m\rsecond\n" | stream_progress 3
' bash "$AIUP" 2>&1)" || progress_rc=$?
assert_eq "stream_progress locale test exit" "0" "$progress_rc"
assert_eq "stream_progress strips ANSI under non-C collation" $'  │   ↳ first\n  │   ↳ second' "$progress_out"

# 7. Version comparison helper accuracy
rc_gt=0; rc_eq=0; rc_lt=0; rc_win=0
bash -c 'eval "$(sed -n "/^is_version_gt()/,/^}/p" "'"$AIUP"'")"; is_version_gt "v1.19.6" "1.19.5"' || rc_gt=$?
bash -c 'eval "$(sed -n "/^is_version_gt()/,/^}/p" "'"$AIUP"'")"; is_version_gt "1.19.6" "1.19.6"' || rc_eq=$?
bash -c 'eval "$(sed -n "/^is_version_gt()/,/^}/p" "'"$AIUP"'")"; is_version_gt "1.19.5" "1.19.6"' || rc_lt=$?
bash -c 'eval "$(sed -n "/^is_version_gt()/,/^}/p" "'"$AIUP"'")"; is_version_gt "4.0.0" "3.8.1"' || rc_win=$?
assert_eq "is_version_gt 1.19.6 > 1.19.5" "0" "$rc_gt"
assert_eq "is_version_gt 1.19.6 == 1.19.6" "1" "$rc_eq"
assert_eq "is_version_gt 1.19.5 < 1.19.6" "1" "$rc_lt"
assert_eq "is_version_gt 4.0.0 > 3.8.1" "0" "$rc_win"

# 8. Safe dry-run across self-updater CLI skips instead of mutating & avoids 'vv' prefix
dry_cli="$("$AIUP" -c -o agy --json)"
dry_status="$(printf '%s' "$dry_cli" | json_field 'results.0.status')"
if [[ -n "$dry_status" ]]; then
  assert_eq "-c skips self-updater CLI without dry-run flag" "SKIPPED" "$dry_status"
else
  # Fallback synthetic check when agy is not installed on test host
  echo "PASS: -c self-updater CLI check skipped cleanly (agy absent on host)"
  ((PASS++)) || true
fi

dry_text="$("$AIUP" -c -o agy,claude,codex,opencode --no-color)"
if printf '%s' "$dry_text" | grep -q 'vv[0-9]'; then
  echo "FAIL: duplicate 'vv' version prefix found" >&2
  FAILURES+=("duplicate version prefix")
  ((FAIL++)) || true
else
  echo "PASS: clean single 'v' prefix in CLI skip output"
  ((PASS++)) || true
fi

# 9. SHA-512 & SHA-256 verification helpers work accurately
tmp_hash_f="$(mktemp)"
printf 'hello aiup checksum\n' > "$tmp_hash_f"
tmp_hash_native="$tmp_hash_f"
if [[ $IS_WINDOWS -eq 1 ]] && command -v cygpath &>/dev/null; then
  tmp_hash_native="$(cygpath -w "$tmp_hash_f")"
fi
good_b64="$("$PY_BIN" -c 'import base64, hashlib, sys; print(base64.b64encode(hashlib.sha512(open(sys.argv[1],"rb").read()).digest()).decode())' "$tmp_hash_native")"
good_sha256="$("$PY_BIN" -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1],"rb").read()).hexdigest())' "$tmp_hash_native")"
rc_sha_ok=0; rc_sha_bad=0
bash -c 'eval "$(sed -n "/^verify_sha512_b64()/,/^}/p" "'"$AIUP"'")"; verify_sha512_b64 "'"$tmp_hash_f"'" "'"$good_b64"'"' || rc_sha_ok=$?
bash -c 'eval "$(sed -n "/^verify_sha512_b64()/,/^}/p" "'"$AIUP"'")"; verify_sha512_b64 "'"$tmp_hash_f"'" "AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=="' || rc_sha_bad=$?
assert_eq "verify_sha512_b64 accepts matching digest" "0" "$rc_sha_ok"
assert_eq "verify_sha512_b64 rejects tampered digest" "1" "$rc_sha_bad"

rc_256_ok=0; rc_256_bad=0
bash -c '
set -uo pipefail
IS_WINDOWS='"$IS_WINDOWS"'
PYTHON_CMD=("'"$PY_BIN"'")
run_py() { "${PYTHON_CMD[@]}" "$@"; }
to_native_path() {
  if [[ $IS_WINDOWS -eq 1 ]] && command -v cygpath &>/dev/null; then cygpath -w "$1"; else printf "%s\n" "$1"; fi
}
eval "$(sed -n "/^verify_sha256_hex()/,/^}/p" "'"$AIUP"'")"
verify_sha256_hex "'"$tmp_hash_f"'" "'"$good_sha256"'"
' || rc_256_ok=$?
bash -c '
set -uo pipefail
IS_WINDOWS='"$IS_WINDOWS"'
PYTHON_CMD=("'"$PY_BIN"'")
run_py() { "${PYTHON_CMD[@]}" "$@"; }
to_native_path() {
  if [[ $IS_WINDOWS -eq 1 ]] && command -v cygpath &>/dev/null; then cygpath -w "$1"; else printf "%s\n" "$1"; fi
}
eval "$(sed -n "/^verify_sha256_hex()/,/^}/p" "'"$AIUP"'")"
verify_sha256_hex "'"$tmp_hash_f"'" "0000000000000000000000000000000000000000000000000000000000000000"
' || rc_256_bad=$?
rm -f "$tmp_hash_f"
assert_eq "verify_sha256_hex accepts matching digest" "0" "$rc_256_ok"
assert_eq "verify_sha256_hex rejects tampered digest" "1" "$rc_256_bad"

# 10. Installer-managed self-update refreshes same-version code on normal update runs.
self_home="$(mktemp -d)"
# Resolve macOS /var -> /private paths because aiup canonicalizes BASH_SOURCE
# before comparing the installer-managed ~/.local/bin location.
self_home="$(cd "$self_home" && pwd -P)"
self_bin="$self_home/.local/bin"
self_mock_bin="$self_home/mock-bin"
mkdir -p "$self_bin" "$self_mock_bin"
cp "$AIUP" "$self_bin/aiup"
chmod +x "$self_bin/aiup"
self_update_fixture="$self_home/aiup-next"
head -n 1 "$AIUP" >"$self_update_fixture"
printf '%s\n' '# same-version self-update fixture' >>"$self_update_fixture"
tail -n +2 "$AIUP" >>"$self_update_fixture"
cat >"$self_mock_bin/curl" <<'MOCK_CURL'
#!/bin/sh
out=""
while [ "$#" -gt 0 ]; do
  if [ "$1" = "-o" ]; then shift; out="${1:-}"; fi
  shift
done
[ -n "$out" ] || exit 2
cp "$AIUP_SELF_UPDATE_FIXTURE" "$out"
MOCK_CURL
chmod +x "$self_mock_bin/curl"
self_version="$(sed -nE 's/^VERSION="([0-9]+\.[0-9]+\.[0-9]+)"$/\1/p' "$AIUP")"
self_update_rc=0
self_update_json="$(HOME="$self_home" PATH="$self_mock_bin:$PATH" AIUP_SELF_UPDATE_FIXTURE="$self_update_fixture" \
  "$self_bin/aiup" --self-update --json 2>"$self_home/self-update.stderr")" || self_update_rc=$?
self_update_stderr="$(cat "$self_home/self-update.stderr" 2>/dev/null || true)"
assert_eq "same-version self-update command succeeds" "0" "$self_update_rc${self_update_stderr:+: $self_update_stderr}"
self_update_count="$(printf '%s' "$self_update_json" | json_field 'counts.updated')"
self_update_detail="$(printf '%s' "$self_update_json" | json_field 'results.0.details')"
assert_eq "self-update refreshes changed code at the same version" "1" "$self_update_count"
assert_eq "same-version self-update explains content refresh" "Refreshed v${self_version} (code changed)" "$self_update_detail"
if cmp -s "$self_update_fixture" "$self_bin/aiup"; then
  echo "PASS: self-update atomically installs same-version code"
  ((PASS++)) || true
else
  echo "FAIL: self-update did not replace changed same-version code" >&2
  FAILURES+=("same-version self-update replacement")
  ((FAIL++)) || true
fi
rm -rf "$self_home"

# 10b. Every operational mode performs the online self-update preflight before
# doing its own work. Each mode gets a fresh installer-managed copy and a newer
# online fixture; the child must not download a second time after re-launching.
preflight_root="$(mktemp -d)"
preflight_root="$(cd "$preflight_root" && pwd -P)"
preflight_mock="$preflight_root/mock-bin"
mkdir -p "$preflight_mock"
preflight_current_version="$(sed -nE 's/^VERSION="([^"]+)"$/\1/p' "$AIUP")"
preflight_next_version="$("$PY_BIN" -c 'import sys; parts = sys.argv[1].split("."); parts[-1] = str(int(parts[-1]) + 1); print(".".join(parts))' "$preflight_current_version")"
awk -v new="$preflight_next_version" '{if ($0 ~ /^VERSION=/) print "VERSION=\"" new "\""; else print}' \
  "$AIUP" >"$preflight_root/online-aiup"
cat >"$preflight_mock/curl" <<'MOCK'
#!/bin/sh
printf 'curl\n' >> "$AIUP_PREFLIGHT_LOG"
out=""
while [ "$#" -gt 0 ]; do
  if [ "$1" = "-o" ]; then shift; out="${1:-}"; fi
  shift
done
[ -n "$out" ] || exit 2
cp "$AIUP_PREFLIGHT_FIXTURE" "$out"
MOCK
cat >"$preflight_mock/agy" <<'MOCK'
#!/bin/sh
printf 'agy\n' >> "$AIUP_PREFLIGHT_LOG"
if [ "${1:-}" = "--version" ]; then echo '1.0'; exit 0; fi
echo 'already on the latest'
MOCK
chmod +x "$preflight_mock/curl" "$preflight_mock/agy"
for preflight_mode in check list clean; do
  preflight_home="$preflight_root/$preflight_mode-home"
  mkdir -p "$preflight_home/.local/bin"
  cp "$AIUP" "$preflight_home/.local/bin/aiup"
  chmod +x "$preflight_home/.local/bin/aiup"
  case "$preflight_mode" in
    check) preflight_args=(-c -o agy --no-sudo --json) ;;
    list) preflight_args=(-l --no-sudo --json) ;;
    clean) preflight_args=(-C -o clean-dumps --no-sudo --json) ;;
  esac
  preflight_log="$preflight_root/$preflight_mode.log"
  : >"$preflight_log"
  preflight_rc=0
  HOME="$preflight_home" PATH="$preflight_mock:$PATH" \
    AIUP_PREFLIGHT_FIXTURE="$preflight_root/online-aiup" AIUP_PREFLIGHT_LOG="$preflight_log" \
    "$preflight_home/.local/bin/aiup" "${preflight_args[@]}" \
    >"$preflight_root/$preflight_mode.out" 2>"$preflight_root/$preflight_mode.err" || preflight_rc=$?
  preflight_curl_count="$(grep -c '^curl$' "$preflight_log" || true)"
  preflight_installed_version="$(sed -nE 's/^VERSION="([^"]+)"$/\1/p' "$preflight_home/.local/bin/aiup")"
  assert_eq "$preflight_mode preflight succeeds" "0" "$preflight_rc"
  assert_eq "$preflight_mode preflight checks online once" "1" "$preflight_curl_count"
  assert_eq "$preflight_mode preflight installs the newest version" "$preflight_next_version" "$preflight_installed_version"
  if [[ "$preflight_mode" != "clean" ]]; then
    preflight_order="$(awk '
      /^curl$/ && !curl_seen { curl_seen = NR }
      /^agy$/ && !agy_seen { agy_seen = NR }
      END { print (curl_seen && agy_seen && curl_seen < agy_seen) ? "yes" : "no" }
    ' "$preflight_log")"
    assert_eq "$preflight_mode preflight precedes target inspection" "yes" "$preflight_order"
  fi
done

# Self-update must also work without Python; JSON output retains its own runtime
# requirement, while this text-mode update uses the portable version comparator.
for py in python python3 py; do
  cat >"$preflight_mock/$py" <<'MOCK'
#!/bin/sh
exit 1
MOCK
  chmod +x "$preflight_mock/$py"
done
no_python_home="$preflight_root/no-python-home"
mkdir -p "$no_python_home/.local/bin"
cp "$AIUP" "$no_python_home/.local/bin/aiup"
chmod +x "$no_python_home/.local/bin/aiup"
: >"$preflight_root/no-python.log"
no_python_rc=0
HOME="$no_python_home" PATH="$preflight_mock:$PATH" \
  AIUP_PREFLIGHT_FIXTURE="$preflight_root/online-aiup" AIUP_PREFLIGHT_LOG="$preflight_root/no-python.log" \
  "$no_python_home/.local/bin/aiup" --self-update --no-color \
  >"$preflight_root/no-python.out" 2>"$preflight_root/no-python.err" || no_python_rc=$?
no_python_installed_version="$(sed -nE 's/^VERSION="([^"]+)"$/\1/p' "$no_python_home/.local/bin/aiup")"
assert_eq "self-update succeeds without Python" "0" "$no_python_rc"
assert_eq "self-update without Python installs the newest version" "$preflight_next_version" "$no_python_installed_version"

# Exercise the Windows downloader fallback without depending on a host PowerShell.
# The command shim makes curl unavailable only inside this isolated function test.
powershell_fixture="$preflight_root/powershell-fixture"
mkdir -p "$powershell_fixture"
cat >"$powershell_fixture/powershell.exe" <<'MOCK'
#!/bin/sh
printf '%s\n' "$*" >> "$AIUP_PS_LOG"
cp "$AIUP_PS_FIXTURE" "$AIUP_DOWNLOAD_OUT"
MOCK
chmod +x "$powershell_fixture/powershell.exe"
powershell_staged="$preflight_root/powershell-staged"
powershell_rc=0
AIUP_PATH="$AIUP" AIUP_POWERSHELL="$powershell_fixture/powershell.exe" \
  AIUP_PS_FIXTURE="$preflight_root/online-aiup" AIUP_PS_LOG="$preflight_root/powershell.log" \
  AIUP_PS_OUT="$powershell_staged" bash -c '
    set -uo pipefail
    IS_WINDOWS=1
    to_posix_path() { printf "%s\n" "$1"; }
    to_native_path() { printf "%s\n" "$1"; }
    stream_progress() { cat; }
    command() {
      if [[ "${1:-}" == "-v" && "${2:-}" == "curl" ]]; then return 1; fi
      builtin command "$@"
    }
    eval "$(sed -n "/^aiup_channel_ref()/,/^}/p" "$AIUP_PATH")"
    eval "$(sed -n "/^find_powershell()/,/^}/p" "$AIUP_PATH")"
    eval "$(sed -n "/^download_aiup_update()/,/^}/p" "$AIUP_PATH")"
    download_aiup_update "$AIUP_PS_OUT"
  ' || powershell_rc=$?
powershell_cmp=0
cmp -s "$preflight_root/online-aiup" "$powershell_staged" || powershell_cmp=$?
assert_eq "self-update PowerShell fallback succeeds without curl" "0" "$powershell_rc"
assert_eq "self-update PowerShell fallback downloads the engine" "0" "$powershell_cmp"

# Inventory must retain valid JSON and return failure when its preflight fails.
preflight_fail_mock="$preflight_root/fail-mock"
preflight_fail_home="$preflight_root/fail-home"
mkdir -p "$preflight_fail_mock" "$preflight_fail_home/.local/bin"
cp "$AIUP" "$preflight_fail_home/.local/bin/aiup"
chmod +x "$preflight_fail_home/.local/bin/aiup"
cat >"$preflight_fail_mock/curl" <<'MOCK'
#!/bin/sh
exit 22
MOCK
chmod +x "$preflight_fail_mock/curl"
preflight_fail_rc=0
HOME="$preflight_fail_home" PATH="$preflight_fail_mock:$PATH" \
  "$preflight_fail_home/.local/bin/aiup" -l --json \
  >"$preflight_root/fail.out" 2>"$preflight_root/fail.err" || preflight_fail_rc=$?
preflight_fail_version="$(json_field 'version' <"$preflight_root/fail.out" 2>/dev/null || true)"
preflight_fail_diagnostic="$(grep -c 'self-update failed: Self-update failed' "$preflight_root/fail.err" || true)"
assert_eq "inventory returns nonzero after preflight failure" "1" "$preflight_fail_rc"
assert_eq "inventory preserves JSON after preflight failure" "$preflight_current_version" "$preflight_fail_version"
assert_eq "inventory exposes the preflight diagnostic" "1" "$preflight_fail_diagnostic"
rm -rf "$preflight_root"

# 10c. The .aiup-channel marker written by the installers steers the
# self-update download to the ref this copy was installed from.
channel_root="$(mktemp -d)"
channel_root="$(cd "$channel_root" && pwd -P)"
channel_home="$channel_root/home"
channel_mock="$channel_root/mock"
mkdir -p "$channel_home/.local/bin" "$channel_mock"
cp "$AIUP" "$channel_home/.local/bin/aiup"
chmod +x "$channel_home/.local/bin/aiup"
head -n 1 "$AIUP" >"$channel_root/channel-fixture"
printf '%s\n' '# channel fixture' >>"$channel_root/channel-fixture"
tail -n +2 "$AIUP" >>"$channel_root/channel-fixture"
cat >"$channel_mock/curl" <<'MOCK'
#!/bin/sh
printf '%s\n' "$*" >> "$AIUP_CHANNEL_LOG"
out=""
while [ "$#" -gt 0 ]; do
  if [ "$1" = "-o" ]; then shift; out="${1:-}"; fi
  shift
done
[ -n "$out" ] || exit 2
cp "$AIUP_CHANNEL_FIXTURE" "$out"
MOCK
chmod +x "$channel_mock/curl"
assert_channel_url() {
  local name="$1" expected_ref="$2" marker_content="$3"
  local log="$channel_root/channel.log"
  if [[ -z "$marker_content" ]]; then
    rm -f "$channel_home/.local/bin/.aiup-channel"
  else
    printf '%s' "$marker_content" >"$channel_home/.local/bin/.aiup-channel"
  fi
  : >"$log"
  HOME="$channel_home" PATH="$channel_mock:$PATH" \
    AIUP_CHANNEL_LOG="$log" AIUP_CHANNEL_FIXTURE="$channel_root/channel-fixture" \
    "$channel_home/.local/bin/aiup" --self-update --json >/dev/null 2>&1 || true
  assert_eq "$name" "1" "$(grep -c "AIup/${expected_ref}/bin/aiup" "$log" || true)"
}
assert_channel_url "channel marker steers self-update to the installed ref" "arena/a174c329-aiup" "arena/a174c329-aiup"
assert_channel_url "missing channel marker falls back to main" "main" ""
assert_channel_url "invalid channel marker falls back to main" "main" "not a ref; rm -rf /"
rm -rf "$channel_root"

# 11. Sandbox idempotency check for install.sh (Bash + Zsh + Windows shims when on Windows)
tmp_home="$(mktemp -d)"
HOME="$tmp_home" PATH="/usr/bin:/bin" SHELL="/bin/zsh" "${ROOT_DIR}/install.sh" >/dev/null
HOME="$tmp_home" PATH="/usr/bin:/bin" SHELL="/bin/zsh" "${ROOT_DIR}/install.sh" >/dev/null
rc_lines="$(grep -c "Added by aiup installer" "${tmp_home}/.zshrc" || echo 0)"
assert_eq "install.sh PATH line appended once across re-runs" "1" "$rc_lines"
assert_eq "install.sh writes the default main channel marker" "main" "$(cat "${tmp_home}/.local/bin/.aiup-channel" 2>/dev/null || true)"
ref_home="$(mktemp -d)"
AIUP_INSTALL_REF='arena/a174c329-aiup' HOME="$ref_home" PATH="/usr/bin:/bin" SHELL="/bin/zsh" "${ROOT_DIR}/install.sh" >/dev/null
assert_eq "install.sh honors AIUP_INSTALL_REF for the channel marker" "arena/a174c329-aiup" "$(cat "$ref_home/.local/bin/.aiup-channel" 2>/dev/null || true)"
rm -rf "$ref_home"
if [[ -f "${tmp_home}/.local/bin/aiup" && -f "${tmp_home}/.local/share/bash-completion/completions/aiup" && -f "${tmp_home}/.local/share/zsh/site-functions/_aiup" ]]; then
  if [[ $IS_WINDOWS -eq 1 ]]; then
    if [[ -f "${tmp_home}/.local/bin/aiup.cmd" && -f "${tmp_home}/.local/bin/aiup.ps1" && -f "${tmp_home}/.local/bin/uai" ]]; then
      echo "PASS: install.sh places binaries, Windows shims & bash/zsh completions"
      ((PASS++)) || true
    else
      echo "FAIL: install.sh missing Windows shims" >&2
      ((FAIL++)) || true
    fi
  elif [[ -L "${tmp_home}/.local/bin/uai" ]]; then
    echo "PASS: install.sh places binaries & bash/zsh completions"
    ((PASS++)) || true
  else
    echo "FAIL: install.sh missing uai symlink" >&2
    ((FAIL++)) || true
  fi
else
  echo "FAIL: install.sh missing installed assets" >&2
  ((FAIL++)) || true
fi
rm -rf "$tmp_home"

# 11. winget output parser handles tables with and without Available column
winget_parsed_avail="$("$PY_BIN" -c '
import re, sys
raw = "   - \rName        Id            Version Available Source\n--------------------------------------------------\nZCode 3.8.1 ZhipuAI.ZCode 3.8.1   4.0.0     winget\n"
pkg_id = "ZhipuAI.ZCode"
lines = [b.split("\r")[-1] for b in raw.splitlines() if b.split("\r")[-1].strip()]
sep_idx = next(i for i, l in enumerate(lines) if len(l.strip()) >= 10 and set(l.strip()) == {"-"})
hdr = lines[sep_idx - 1]
idx_avail = hdr.find("Available")
row = lines[sep_idx + 1]
m = re.search(re.escape(pkg_id), row, re.I)
toks = row[m.end():].strip().split()
print(f"{toks[0]}|{toks[1]}|{toks[2]}")
')"
assert_eq "winget parser extracts installed|available|source" "3.8.1|4.0.0|winget" "$winget_parsed_avail"

# 12. SKIPPED results explain themselves (text + JSON), and the Hermes update
#     owner is classified from the real Store/MSIX package identities.
skip_json="$("$AIUP" -c -o clean-git --json 2>/dev/null || true)"
skip_status="$(printf '%s' "$skip_json" | json_field 'results.0.status')"
skip_reason="$(printf '%s' "$skip_json" | json_field 'results.0.reason')"
if [[ "$skip_status" == "SKIPPED" ]]; then
  if [[ -n "$skip_reason" ]]; then
    echo "PASS: JSON SKIPPED row carries a reason"
    ((PASS++)) || true
  else
    echo "FAIL: JSON SKIPPED row has no reason" >&2
    ((FAIL++)) || true
  fi
else
  echo "PASS: skip-reason JSON check skipped (clean-git not skipped on host)"
  ((PASS++)) || true
fi

skip_text="$("$AIUP" -c -o clean-git --no-color 2>/dev/null || true)"
if printf '%s' "$skip_text" | grep -q "Why:"; then
  echo "PASS: text SKIPPED result prints a Why line"
  ((PASS++)) || true
elif [[ "$skip_status" != "SKIPPED" ]]; then
  echo "PASS: skip-reason text check skipped (nothing skipped on host)"
  ((PASS++)) || true
else
  echo "FAIL: text SKIPPED result printed no Why line" >&2
  ((FAIL++)) || true
fi

# The summary section must list each skip with its cause (not just a count).
if printf '%s' "$skip_text" | grep -q "Skipped — why, and what to do"; then
  echo "PASS: summary has a dedicated skip-reason block"
  ((PASS++)) || true
elif [[ "$skip_status" != "SKIPPED" ]]; then
  echo "PASS: summary skip block check skipped (nothing skipped on host)"
  ((PASS++)) || true
else
  echo "FAIL: summary missing skip-reason block" >&2
  ((FAIL++)) || true
fi

# Hermes helpers: portable lowercase (bash 3.2 has no ${x,,}) and package
# classification against the two real Appx identities.
# awk, not sed: BSD sed (macOS) has no \\| address delimiter, so a sed-based
# extraction silently produces nothing there and the helpers never load.
smoke_extract_fn() {
  awk -v h="$1() {" 'index($0, h) == 1 { on = 1 } on { print } on && /^}/ { exit }' "$AIUP"
}
hermes_helpers=""
for _fn in lower hermes_home_dir hermes_checkout_dir hermes_package hermes_install_kind hermes_package_version; do
  hermes_helpers+="$(smoke_extract_fn "$_fn")"$'\n'
done
hermes_kind_out="$(HERMES_HELPERS="$hermes_helpers" bash -c '
set -uo pipefail
IS_WINDOWS=1
HOME="'"$(mktemp -d)"'"
LOCALAPPDATA_DIR="$HOME/AppData/Local"
to_posix_path() { printf "%s\\n" "$1"; }
resolve_bin() { return 1; }
eval "$HERMES_HELPERS"
ensure_appx_cache() { _APPX_CACHE="$MOCK_APPX"; return 0; }
out=""
for MOCK_APPX in \
  "NousResearchInc.HermesAgent_sznbd6dv1j3v4|2026.7946.591.0" \
  "NousResearch.HermesBundled_e60prshbsznhj|2026.6864.2132.0" \
  "Microsoft.365Copilot_8wekyb3d8bbwe|1.0"; do
  out="$out$(hermes_install_kind || echo none)/$(hermes_package_version || echo none) "
done
lower "MiXeD-CaSe"
printf "|%s" "$out"
')"
assert_eq "lower() is portable and Hermes kinds classify correctly" \
  "mixed-case|store/2026.7946.591.0 msix/2026.6864.2132.0 none/none " "$hermes_kind_out"

# The gateway we closed before updating must come back even when the update
# itself fails or is refused -- otherwise a failed update leaves the host off
# the air. Also assert we only drive subcommands the real CLI has: there is no
# `hermes gateway start`, only run/restart/stop/status/install/uninstall.
hermes_tmp="$(mktemp -d)"
mkdir -p "$hermes_tmp/bin"
cat > "$hermes_tmp/bin/hermes" <<'FAKE_HERMES'
#!/bin/sh
case "$1 $2" in
  "gateway restart") echo restart >> "$HERMES_CALL_LOG"; echo "ok"; exit 0 ;;
  "gateway start")   echo BAD_SUBCOMMAND >> "$HERMES_CALL_LOG"; exit 2 ;;
  "gateway status")  echo "✓ Gateway is running (systemd)"; exit 0 ;;
esac
exit 0
FAKE_HERMES
chmod +x "$hermes_tmp/bin/hermes"

hermes_gw_out="$(HERMES_TMP="$hermes_tmp" AIUP_PATH="$AIUP" bash -c '
set -uo pipefail
export HERMES_CALL_LOG="$HERMES_TMP/calls.log"; : > "$HERMES_CALL_LOG"
export PATH="$HERMES_TMP/bin:$PATH"
HERMES_STOPPED_GATEWAY=0
HERMES_STOPPED_DESKTOP=0
log_step() { :; }
resolve_bin() { printf "%s\n" "$HERMES_TMP/bin/hermes"; }
eval "$(awk -v h="hermes_resume_after_update() {" '"'"'index($0,h)==1{on=1} on{print} on&&/^}/{exit}'"'"' "$AIUP_PATH")"
hermes_resume_after_update                      # nothing stopped: must be a no-op
noop_calls="$(wc -l < "$HERMES_CALL_LOG" | tr -d " ")"
HERMES_STOPPED_GATEWAY=1                        # gateway was closed pre-update
hermes_resume_after_update
echo "noop=${noop_calls} restarted=$(grep -c restart "$HERMES_CALL_LOG") flags=${HERMES_STOPPED_GATEWAY}${HERMES_STOPPED_DESKTOP}"
grep -q BAD_SUBCOMMAND "$HERMES_CALL_LOG" && echo "USED_NONEXISTENT_SUBCOMMAND" || true
' 2>&1)"
assert_eq "resume restarts a stopped gateway only, with a real subcommand" \
  "noop=0 restarted=1 flags=00" "$hermes_gw_out"
rm -rf "$hermes_tmp"

# 13. Boxed output must be internally aligned. printf's %-Ns and wc -m count
#     characters (and wc -m counts bytes without a UTF-8 locale), so a
#     double-width emoji shifted every right border. Count real columns.
align_py="$(mktemp)"
cat > "$align_py" <<'ALIGNPY'
import os, subprocess, unicodedata
def width(s):
    return sum(2 if unicodedata.east_asian_width(c) in ("W", "F") else 1 for c in s)
aiup = os.environ["AIUP_PATH"]
bad = []
for label, args in (("help", ["-h"]), ("check", ["-c"])):
    out = subprocess.run([aiup] + args + ["--no-color"],
                         capture_output=True, text=True).stdout
    block = []
    for line in out.split("\n") + [""]:
        if line[:1] in ("\u256d", "\u2502", "\u251c", "\u2570", "\u250c", "\u2514"):
            block.append(line.rstrip())
        else:
            if len(block) > 1:
                widths = {width(b) for b in block}
                if len(widths) > 1:
                    bad.append(label + ": " + str(sorted(widths)))
            block = []
print("; ".join(bad) if bad else "aligned")
ALIGNPY
align_check="$(AIUP_PATH="$AIUP" "$PY_BIN" "$align_py" 2>/dev/null)"
rm -f "$align_py"
assert_eq "boxed borders align on display width, not character count" "aligned" "$align_check"

# 14. Hermes update flags degrade with the build. Older checkouts predate
#     --no-gateway-restart and reject it with argparse's exit 2, which used to
#     be reported as "Hermes refused an in-place update".
flags_tmp="$(mktemp -d)"
mkdir -p "$flags_tmp/bin"
printf '%s\n' '#!/bin/sh
case "$*" in
  "update --help") echo "usage: hermes update [-h] [--check] [--yes]"; exit 0 ;;
esac
exit 0' > "$flags_tmp/bin/hermes-old"
printf '%s\n' '#!/bin/sh
case "$*" in
  "update --help") echo "usage: hermes update [-h] [--check] [--yes] [--no-gateway-restart]"; exit 0 ;;
esac
exit 0' > "$flags_tmp/bin/hermes-new"
chmod +x "$flags_tmp/bin/hermes-old" "$flags_tmp/bin/hermes-new"
flags_out="$("$PY_BIN" - "$AIUP" "$flags_tmp/bin" <<'FLAGPY'
import subprocess, sys
aiup, binn = sys.argv[1], sys.argv[2]
def extract(name):
    lines = open(aiup, encoding="utf-8").read().split("\n")
    for i, l in enumerate(lines):
        if l.startswith(name + "() {"):
            j = i
            while lines[j].rstrip() != "}":
                j += 1
            return "\n".join(lines[i:j + 1])
    return ""
prelude = "\n".join(extract(n) for n in ("hermes_update_flags", "hermes_is_argparse_error"))
script = prelude + f"""
printf '%s|%s\n' "$(hermes_update_flags {binn}/hermes-old)" "$(hermes_update_flags {binn}/hermes-new)"
out=$(printf 'hermes: error: unrecognized arguments: --no-gateway-restart')
hermes_is_argparse_error "$out" && printf 'argparse\n' || printf 'refusal\n'
"""
print(subprocess.run(["bash", "-c", script], capture_output=True, text=True).stdout.strip())
FLAGPY
)"
assert_eq "hermes update flags adapt to the installed build" \
  "--yes|--yes --no-gateway-restart
argparse" "$flags_out"
rm -rf "$flags_tmp"

# An installer without a published checksum must be refused, not installed unverified.
if [[ "$(uname -s)" == "Linux" ]]; then
  nosum_tmp="$(mktemp -d)"
  mkdir -p "$nosum_tmp/bin" "$nosum_tmp/home/Applications"
  printf '#!/bin/sh\necho 1.0.0\n' > "$nosum_tmp/home/Applications/OpenCode-1.0.0.AppImage"
  chmod +x "$nosum_tmp/home/Applications/OpenCode-1.0.0.AppImage"
  cp "$nosum_tmp/home/Applications/OpenCode-1.0.0.AppImage" "$nosum_tmp/original"
  # The manifest is unreachable, the releases API answers, and any download "succeeds".
  cat > "$nosum_tmp/bin/curl" <<'CURL'
#!/bin/sh
echo "$*" >> "$CURL_LOG"
out=""; prev=""
for a in "$@"; do [ "$prev" = "-o" ] && out="$a"; prev="$a"; done
case "$*" in
  *latest-linux.yml*) exit 22 ;;
  *api.github.com*) echo '{"tag_name":"v99.0.0"}' ;;
  *) [ -n "$out" ] && echo unverified > "$out" ;;
esac
CURL
  chmod +x "$nosum_tmp/bin/curl"
  nosum_out="$(HOME="$nosum_tmp/home" CURL_LOG="$nosum_tmp/log" PATH="$nosum_tmp/bin:$PATH" \
    bash "$AIUP" -o opencode-desktop --no-clean --no-sudo 2>&1 || true)"
  nosum_refused=no
  [[ "$nosum_out" == *"No published SHA-512"* ]] && nosum_refused=yes
  assert_eq "an installer without a checksum is refused" "yes" "$nosum_refused"
  assert_eq "an installer without a checksum is never downloaded" "0" \
    "$(grep -c 'releases/download' "$nosum_tmp/log" || true)"
  assert_eq "the installed app is left untouched" "same" \
    "$(cmp -s "$nosum_tmp/original" "$nosum_tmp/home/Applications/OpenCode-1.0.0.AppImage" && echo same || echo changed)"
  rm -rf "$nosum_tmp"
fi

# 12. aiup --blood self-bootstraps Blood on Windows when blood is absent:
# download -> SHA-256 verify -> extract -> smoke test -> winget for the
# native toolchain -> run the port. Fully stubbed (no network, no winget).
blood_boot_root="$(mktemp -d)"
blood_boot_root="$(cd "$blood_boot_root" && pwd -P)"
blood_boot_fix="$blood_boot_root/fixture"
blood_boot_stubs="$blood_boot_root/stubs"
mkdir -p "$blood_boot_fix" "$blood_boot_stubs"
"$PY_BIN" - "$blood_boot_fix" <<'PYEOF2'
import zipfile, hashlib, os, sys
fix = sys.argv[1]
stub = "#!/bin/sh\nprintf 'BLOOD-STUB argv=%s cwd=%s\\n' \"$*\" \"$(pwd)\"\n"
zip_path = os.path.join(fix, "blood-0.0.30-windows-x86_64.zip")
with zipfile.ZipFile(zip_path, "w") as z:
    zi = zipfile.ZipInfo("bin/blood.exe")
    zi.external_attr = 0o755 << 16
    z.writestr(zi, stub)
digest = hashlib.sha256(open(zip_path, "rb").read()).hexdigest()
with open(os.path.join(fix, "SHA256SUMS.txt"), "w") as f:
    f.write("deadbeef  blood-0.0.30-macos-arm64.tar.gz\n")
    f.write("%s  blood-0.0.30-windows-x86_64.zip\n" % digest)
PYEOF2
"$PY_BIN" - "$blood_boot_fix" <<'PYEOF3'
import tarfile, io, os, sys
fix = sys.argv[1]
def add(t, name, data):
    info = tarfile.TarInfo(name)
    info.size = len(data)
    t.addfile(info, io.BytesIO(data))
with tarfile.open(os.path.join(fix, "branch.tar.gz"), "w:gz") as t:
    add(t, "AIup-fake/blood/package.blood", b'Package { name: "aiup", entry: "aiup.main" }\n')
    add(t, "AIup-fake/blood/src/main.blood", b"// main\n")
PYEOF3
cat >"$blood_boot_stubs/curl" <<'MOCK'
#!/bin/sh
url=""; out=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    -o) shift; out="${1:-}";;
    -*) ;;
    *) url="$1";;
  esac
  shift
done
case "$url" in
  *windows-x86_64.zip) cp "$AIUP_FIXTURE_DIR/blood-0.0.30-windows-x86_64.zip" "$out";;
  *SHA256SUMS.txt) cp "$AIUP_FIXTURE_DIR/SHA256SUMS.txt" "$out";;
  *codeload*) cp "$AIUP_FIXTURE_DIR/branch.tar.gz" "$out";;
  *) exit 22;;
esac
MOCK
chmod +x "$blood_boot_stubs/curl"
cat >"$blood_boot_stubs/powershell" <<'MOCK'
#!/bin/sh
case "$*" in
  *Expand-Archive*)
    "$PY_STUB" -c '
import zipfile, os
zipfile.ZipFile(os.environ["AIUP_BLOOD_ZIP"]).extractall(os.environ["AIUP_BLOOD_DEST"])
for root, dirs, files in os.walk(os.environ["AIUP_BLOOD_DEST"]):
    for f in files:
        os.chmod(os.path.join(root, f), 0o755)
';;
  *) echo "unexpected powershell call: $*" >&2; exit 3;;
esac
MOCK
sed -i "s+\"\$PY_STUB\"+$PY_BIN+" "$blood_boot_stubs/powershell"
chmod +x "$blood_boot_stubs/powershell"
cat >"$blood_boot_stubs/winget" <<'MOCK'
#!/bin/sh
echo "$*" >> "$AIUP_WINGET_LOG"
exit 0
MOCK
chmod +x "$blood_boot_stubs/winget"
blood_boot_log="$blood_boot_root/winget.log"
: >"$blood_boot_log"
blood_boot_rc=0
blood_boot_out="$(HOME="$blood_boot_root/home" AIUP_FIXTURE_DIR="$blood_boot_fix" \
  AIUP_BLOOD_HOME="$blood_boot_root/aiup-home" AIUP_WINGET_LOG="$blood_boot_log" \
  AIUP_POWERSHELL="$blood_boot_stubs/powershell" \
  PATH="$blood_boot_stubs:$PATH" \
  bash -c '
    set -uo pipefail
    IS_WINDOWS=1
    mkdir -p "$HOME"
    ROOT="'"$ROOT_DIR"'"
    eval "$(sed -n "/^to_posix_path()/,/^}/p" "$ROOT/bin/aiup")"
    eval "$(sed -n "/^to_native_path()/,/^}/p" "$ROOT/bin/aiup")"
    eval "$(sed -n "/^find_powershell()/,/^}/p" "$ROOT/bin/aiup")"
    eval "$(sed -n "/^blood_sha256_file()/,/^}/p" "$ROOT/bin/aiup")"
    eval "$(sed -n "/^blood_windows_bootstrap()/,/^}/p" "$ROOT/bin/aiup")"
    eval "$(sed -n "/^blood_windows_toolchain()/,/^}/p" "$ROOT/bin/aiup")"
    eval "$(sed -n "/^blood_channel()/,/^}/p" "$ROOT/bin/aiup")"
    blood_channel -c
  ' 2>&1)" || blood_boot_rc=$?
assert_eq "aiup --blood bootstraps and runs the port on Windows" "0" "$blood_boot_rc"
assert_eq "bootstrap extracts the Windows Blood release" "1" \
  "$(find "$blood_boot_root/aiup-home/blood-0.0.30/bin" -name 'blood.exe' | wc -l | tr -d ' ')"
assert_eq "bootstrap smoke-tested and runs blood from the port snapshot" "1" \
  "$(printf '%s' "$blood_boot_out" | grep -c 'BLOOD-STUB argv=run -- -c' || true)"
assert_eq "bootstrap provisions the Windows SDK via winget" "1" \
  "$(grep -c 'BuildTools' "$blood_boot_log" || true)"
# SHA mismatch for the release zip must abort before extraction.
blood_boot_bad="$blood_boot_root/bad-home"
"$PY_BIN" -c '
import sys
lines = open(sys.argv[1]).read().splitlines()
bad = []
for line in lines:
    bad.append("0" * 64 + "  blood-0.0.30-windows-x86_64.zip" if "windows-x86_64.zip" in line else line)
open(sys.argv[1], "w").write("\n".join(bad) + "\n")
' "$blood_boot_fix/SHA256SUMS.txt"
blood_boot_bad_rc=0
blood_boot_bad_out="$(HOME="$blood_boot_root/home" AIUP_FIXTURE_DIR="$blood_boot_fix" \
  AIUP_BLOOD_HOME="$blood_boot_bad" PATH="$blood_boot_stubs:$PATH" \
  bash -c '
    set -uo pipefail
    IS_WINDOWS=1
    ROOT="'"$ROOT_DIR"'"
    eval "$(sed -n "/^blood_sha256_file()/,/^}/p" "$ROOT/bin/aiup")"
    eval "$(sed -n "/^blood_windows_bootstrap()/,/^}/p" "$ROOT/bin/aiup")"
    blood_windows_bootstrap
  ' 2>&1)" || blood_boot_bad_rc=$?
assert_eq "SHA-256 mismatch aborts the bootstrap" "1" "$blood_boot_bad_rc"
assert_eq "SHA-256 mismatch leaves no install behind" "0" \
  "$(find "$blood_boot_bad" 2>/dev/null | wc -l | tr -d ' ')"
rm -rf "$blood_boot_root"

echo ""
echo "Summary: ${PASS} passed, ${FAIL} failed"
if [[ $FAIL -gt 0 && "${GITHUB_ACTIONS:-}" == "true" ]]; then
  for failed_test in "${FAILURES[@]}"; do
    echo "::error title=Smoke assertion failed::$failed_test"
  done
fi
[[ $FAIL -eq 0 ]]
