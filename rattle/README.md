# AIup, in Rattle — experimental pure core

This directory is a second, independent port experiment for
[AIup](https://github.com/Nan0pk/AIup), using
[Rattle](https://github.com/anthropics/rattle). It does **not** replace
`bin/aiup`, the installers, or the existing Blood experiment.

## Status: pure core only, not a deployable updater

Rattle is a research preview. Its own documentation warns that it is not
security audited and is not maintained or accepting contributions. It currently
supports x86-64 Linux only, and its standard library explicitly has **no
`Command` implementation because the program logic cannot model process
creation**. AIup's detection, update, cleanup, and self-update engines all need
to start processes. A complete, verified AIup port is therefore not possible
with the current Rattle standard library.

This crate ports the part that is useful to compare without crossing that
boundary:

- typed `Scope`, `Mode`, `Filter`, `Status`, `Target`, and result models;
- one static target registry, shared by help, planning, and reports;
- command-line parsing, including mode conflicts and target filters;
- pure target selection and dry-run explanations;
- version parsing/comparison without Python or fixed-width integer overflow;
- text parsers for versions, lines, Debian revisions, and package lists;
- text and JSON report renderers with native JSON string escaping.

The binary is deliberately a **preview**, not a drop-in `aiup`. `--help` and
`--version` work; operational modes fail closed with exit status 3 and direct
the user to `bin/aiup`. No update or cleanup command is silently treated as
successful.

## Build and test

Rattle's compiler must first be bootstrapped. Its README requires x86-64 Linux
with AVX2, about 16 GiB of memory and 10 GB of disk, GCC, and Bazelisk; the full
bootstrap also needs Rust tooling and takes hours. The module override in this
example expects a Rattle source checkout at `../rattle` relative to the AIup
repository root:

```sh
# From the AIup repository root:
git clone https://github.com/anthropics/rattle.git ../rattle
# Build Rattle there according to its README, then:
cd rattle
bazel test //:aiup_core_test
bazel run //:aiup -- --help
```

If the toolchain is elsewhere, change `local_path_override.path` in
`MODULE.bazel`. Rattle has no package manager; the crate intentionally uses
only its standard library and handwritten JSON string escaping.

The source contains 28 `#[test]` tests. As a host-side behavioral check, the
same library was compiled with Rust 1.88 and all 28 tests passed; the rendered
JSON was also parsed successfully with Python's JSON parser. These are **not**
Rattle compiler or proof results. The Rattle/Bazel build and test targets remain
unrun in this environment because its compiler toolchain is not installed.

## Running with `aiup --rattle`

`bin/aiup` has an experimental channel for testing this branch without
replacing the installed Bash updater:

```bash
# Must be the first argument; everything after it is forwarded to the preview.
aiup --rattle --help
aiup --rattle --version
```

The channel fetches `AIUP_RATTLE_REF` on every invocation. It defaults to
`arena/f4c3dd01-aiup`, the branch carrying this experiment, and never updates
`main` or `~/.local/bin/aiup`.

There are two ways to execute the fetched preview:

1. **Prebuilt executable:** set `AIUP_RATTLE_BIN=/path/to/aiup-rattle`. The
   executable must have been built from the selected ref. This is useful for
   testing argument forwarding without a compiler.
2. **Build with Bazel:** put `bazel` or `bazelisk` on `PATH`, or set
   `AIUP_RATTLE_BAZEL=/path/to/bazel`, and set `AIUP_RATTLE_ROOT` to an existing
   Rattle source checkout. If `AIUP_RATTLE_ROOT` is unset, the channel tries
   `$HOME/rattle`. It links that checkout into the temporary fetched snapshot;
   it does not modify either checkout.

For example:

```bash
AIUP_RATTLE_ROOT="$HOME/rattle" aiup --rattle --help
AIUP_RATTLE_REF=main AIUP_RATTLE_ROOT="$HOME/rattle" aiup --rattle --version
```

The channel requires `curl` and `tar` to fetch the branch snapshot. Rattle's
compiler and Bazel requirements are described above; a missing runner produces
an actionable error before any fetch.

**The preview is not an operational dry run.** `-c`, inventory, update, and
cleanup modes currently exit `3` with an explanation because this crate cannot
start the processes required to inspect or change the host. Use the Bash engine
for those operations. The channel is an experiment, not a security-audited
release channel; fetching a branch also means executing code from that branch.

## Port map

| Area | Status |
| --- | --- |
| Target registry and typed models | ported |
| CLI parsing and generated help | ported |
| Target selection and dry-run planning | ported |
| Version comparison and text parsers | ported |
| Text dashboard and JSON report model | ported |
| Detection and package-manager probes | blocked: need processes/filesystem adapter |
| CLI/desktop update engines | blocked: need process execution |
| Housekeeping and cache deletion | blocked: need process/filesystem adapter |
| Bounded parallel updater pool | not ported |
| Self-update | not ported; unsafe to replace the running executable here |
| Windows/macOS support | unavailable: Rattle currently targets x86-64 Linux only |

## What improves over the Bash/Blood approach

- **Statuses and scopes are enums.** An unknown status cannot slip through as
  an empty string in a parallel shell array.
- **The registry is data.** Help, selection, and reports use one table instead
  of independently maintained Bash lists.
- **Versions do not overflow.** Numeric runs are compared as normalized decimal
  strings, so even very large components have a defined ordering.
- **JSON is native and dependency-free.** The renderer escapes quotes,
  backslashes, control characters, and Unicode text without jq or Python.
- **Failures are explicit.** The preview does not pretend that an unavailable
  process engine updated anything.
- **Scoped npm names are handled.** `summarize_list_items` removes a version
  suffix at the last `@`, while preserving a leading scope `@`.

## Deliberate divergences

- Missing numeric components are treated as zero (`1.2` and `1.2.0` compare
  equal), rather than relying on Bash/Python list-length behavior.
- Only one leading `v`/`V` is removed.
- The dashboard is a compact plain-text table, not the Bash terminal UI with
  colors, animation, and Unicode badges.
- The process boundary is not hidden behind an unverified FFI or an external
  shell. That would weaken the correctness experiment and conflict with
  Rattle's trust model.

## Layout

```text
src/model.rs       shared enums, target and configuration types
src/registry.rs    the single target table and inventory key mapping
src/cli.rs         argument parser and generated help
src/plan.rs        pure selection and dry-run planning
src/version.rs     overflow-safe version parser/comparator
src/parsers.rs     pure output/text parsers
src/json.rs        JSON string escaping
src/report.rs      typed results, counts, text and JSON renderers
src/lib.rs         library root
src/main.rs        fail-closed experimental entry point
BUILD.bazel        library, test, and preview binary rules
```
