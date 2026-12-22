# Agy CLI Statusline

Minimal, fast **Bash 3.2 + `jq`** status line for the **Google Antigravity CLI (`agy`)** — no Node.js runtime, no dependencies beyond `jq`, and **~37 ms** cold render latency.

[![CI](https://img.shields.io/github/actions/workflow/status/LeanoA/agy-cli-statusline/ci.yml?branch=main&style=flat-square&label=CI)](https://github.com/LeanoA/agy-cli-statusline/actions/workflows/ci.yml)
[![Bash 3.2+](https://img.shields.io/badge/bash-3.2%2B-4EAA25?style=flat-square)](https://www.gnu.org/software/bash/)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue?style=flat-square)](LICENSE)
[![AI Friendly](https://img.shields.io/badge/🤖_AI-Friendly-blue?style=flat-square)](#-for-ai-agents)

![Agy Statusline Showcase](images/agy_status_line_nerdfont.png)

## Quick Start

```bash
# Install
curl -fsSL https://raw.githubusercontent.com/LeanoA/agy-cli-statusline/main/install.sh | sh

# Verify dependencies, settings, caches, and a live smoke render
~/.local/share/agy-statusline/statusline.sh --doctor
```

No `curl`? Use `wget -qO- https://raw.githubusercontent.com/LeanoA/agy-cli-statusline/main/install.sh | sh`.

From a local clone:

```bash
./install.sh
```

`install.sh` copies the scripts to `~/.local/share/agy-statusline`, backs up `~/.gemini/antigravity-cli/settings.json` once (preserving the original on reinstalls), and wires up `statusLine` without touching your shell profile.

## What It Shows

| Segment | Description |
| :--- | :--- |
| **State** | Current agent state: Idle, Thinking, Working, or Blocked. |
| **App** | Fixed `Agy CLI` label. |
| **Model** | Active model. In `Orchestrator` mode, resolves planner/executor from `AGY_SETTINGS_FILE` as `Orch: <Planner> → <Executor>` (`->` in Classic Mode). |
| **Git** | Branch (or 7-char detached SHA) and dirty flag. Reads `.git/HEAD` directly, including worktrees. |
| **Context** | 5-cell progress bar and percentage with warning (`>=75%`) and critical (`>=90%`) colors. |
| **Workers** | Active subagents (`running`/`active`) and background task count when non-zero. |
| **Quotas** | `5H` and `7D` remaining quota plus reset countdown (`N/A` when a bucket is absent). |

### Quota Routing & Mid-Turn Staleness

- **Dynamic bucket routing**: Selects Argon (`gemini-argon-wtu-weekly`, falling back to unified `gemini-*` when no Argon bucket exists), Gemini (`gemini-5h` / `gemini-weekly`), or third-party (`3p-5h` / `3p-weekly`) using whole-word model matching. In `Orchestrator` mode, routes from the **executor** by default and switches to the **planner** when `plan` mode is reported.
- **Staleness & `5H` projection**: Because `agy` only refreshes `.quota` at prompt completion, long active turns show a staleness badge (`⟳Xm`, default after `120s`) on both `5H` and `7D`. On `5H`, when the prior sample spans at least `60s` or `5000` tokens, remaining quota is projected (`~X%`) with warning (`<=40%`) and critical (`<=15%`) colors. `7D` avoids linear per-turn extrapolation to prevent false alarms.

## Why Bash + `jq`?

- **Fast & simple**: Single-pass `jq` payload/bucket extraction and a single-pass atomic `quota-state.json` update (no rewrite when unchanged). Cold render latency on macOS (Bash 3.2.57, `jq` 1.7.1, N=10): **~37 ms** with `vcs` payload or cached Git status (down from ~89–113 ms).
- **Safe VCS fallback**: Reads `.git/HEAD` in pure Bash without spawning `git` outside repos or for branch names. Checks `.git/config` (and worktree `commondir/config`) for risky directives (`filter`, `include`, `includeIf`, `diff`, `fsmonitor`, `promisor`, `partialClone`, `sshCommand`) before running `git -c protocol.allow=never -c core.fsmonitor=false --no-optional-locks status --porcelain -uno`, cached atomically with a 10s TTL.
- **Resilient**: Atomic temp-file + rename writes, auto-recovery from corrupt `quota-state.json`, and silent fallbacks so cache or debug I/O failures never break rendering.

## Requirements

- **OS**: macOS, Linux, or Windows (via WSL)
- **Required**: `bash` 3.2+ (works with macOS default Bash) and `jq`
- **Optional**: `git` (only used on cache miss for dirty state when `vcs` metadata is omitted)
- **Font**: A [Nerd Font](https://www.nerdfonts.com/) (JetBrains Mono, FiraCode, etc.) is recommended; otherwise enable Classic Mode below.

## Classic Mode (No Nerd Font)

```bash
export AGY_CLASSIC_MODE=1
```

Replaces Nerd Font icons with ASCII/Unicode equivalents and uses fixed 7-column status labels (`[IDLE] `, `[THINK]`, `[RUN]  `, `[BLOCK]`) to prevent horizontal jitter when state changes.

## Configuration

All settings are optional environment variables:

| Variable | Default | Description |
| :--- | :--- | :--- |
| `AGY_CLASSIC_MODE` | `0` | Set to `1` to use ASCII/Unicode icons (`~4m` instead of `⟳4m`). |
| `AGY_SETTINGS_FILE` | `~/.gemini/antigravity-cli/settings.json` | Antigravity CLI settings file used to resolve Orchestrator planner/executor models. |
| `AGY_CACHE_DIR` | `~/.cache/agy-statusline` | Directory for quota state, VCS dirty cache, and debug captures. |
| `AGY_QUOTA_STALE_SECONDS` | `120` | Seconds before an unchanged quota snapshot during an active turn shows the staleness badge. |
| `AGY_QUOTA_STATE_FILE` | `$AGY_CACHE_DIR/quota-state.json` | Per-session quota snapshots for staleness and `5H` burn-rate projection. |
| `AGY_VCS_CACHE_FILE` | `$AGY_CACHE_DIR/vcs-cache.tsv` | Atomic TTL cache for Git dirty state per repo root. |
| `AGY_VCS_CACHE_TTL` | `10` | Seconds to reuse cached Git dirty state (`0` disables caching). |
| `AGY_STATUSLINE_DEBUG` | `0` | Set to `1` to append raw payloads as JSONL. |
| `AGY_STATUSLINE_DEBUG_FILE` | `$AGY_CACHE_DIR/payloads.jsonl` | Destination file for captured payloads. |
| `AGY_STATUSLINE_DEBUG_FLAG` | `<debug_file_dir>/debug.on` | Sentinel file to toggle payload capture live without restarting `agy`. |

## Diagnostics & Debugging

### Health check (`--doctor`)

Runs a read-only check of `bash`, `jq`, `git`, `settings.json`, cache files, debug capture status, and a synthetic smoke render with timing:

```bash
~/.local/share/agy-statusline/statusline.sh --doctor
```

### Payload capture

Log raw JSON payloads emitted by `agy` as JSONL (`{"ts": "...", "payload": {...}}`):

```bash
# Via environment variable before starting agy
export AGY_STATUSLINE_DEBUG=1

# Or toggle live without restarting agy
mkdir -p ~/.cache/agy-statusline && touch ~/.cache/agy-statusline/debug.on
```

Capture is off by default and never affects rendering.

## Uninstall

Removes installed scripts and restores `settings.json` from the original `settings.json.bak`:

```bash
~/.local/share/agy-statusline/uninstall.sh
```

## Development & Testing

```bash
bash -n statusline.sh
shellcheck statusline.sh install.sh uninstall.sh
bats tests/
```

The [BATS](https://github.com/bats-core/bats-core) suite (`tests/statusline.bats`, `tests/install.bats`, `tests/uninstall.bats`) covers rendering, wrapping, quota routing, staleness/projection floors, VCS caching and config hardening, atomic state recovery, `--doctor`, and install/uninstall idempotency.

## Disclaimer

This is a personal configuration tailored to my daily workflow, shared in the hope that others find it useful and easy to hack on.

## Future Work

- **Direct Mid-Turn Quota Telemetry**: Adopt live mid-turn quota fields if `agy` exposes them natively (currently `.quota[*].remaining_fraction` updates only at prompt completion).

---

## 🤖 For AI Agents

**Purpose**: Minimal Bash 3.2 + `jq` status line (`statusline.sh`), XDG deployment wrappers (`install.sh`, `uninstall.sh`), and BATS test suite (`tests/`) for Antigravity CLI.

**Constraints when modifying this repo**:
1. **Bash 3.2+ compatibility**: Avoid Bash 4+ features (`declare -A`, `mapfile`, `${var,,}`).
2. **Performance**: Keep subprocess count minimal (at most 2 `jq` calls on normal renders; read `.git/HEAD` directly; cache `git status` with TTL).
3. **Safety & fault tolerance**: Write cache/state files atomically (`tmp` + `mv -f`), guard against unsafe `.git/config` directives before invoking `git status`, and never let cache/debug I/O failures break rendering.
4. **Standardization & idempotency**: Keep installs under `~/.local/share/agy-statusline`, preserve the original `settings.json.bak` on reinstall, and never modify shell profiles (`.bashrc`, `.zshrc`).
5. **Verification**: Follow Strict TDD with `bats tests/` (observe RED before GREEN), plus `bash -n statusline.sh` and `shellcheck statusline.sh install.sh uninstall.sh`.
