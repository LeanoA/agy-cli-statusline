#!/usr/bin/env bats

setup() {
  export DIR="$BATS_TEST_DIRNAME/.."
  export SCRIPT="$DIR/statusline.sh"
  export AGY_CACHE_DIR="$BATS_TEST_TMPDIR/cache"
  export AGY_SETTINGS_FILE="$BATS_TEST_TMPDIR/settings.json"
  unset AGY_STATUSLINE_DEBUG AGY_STATUSLINE_DEBUG_FILE AGY_STATUSLINE_DEBUG_FLAG
}

@test "wraps to multiple lines on small width (terminal_width=40)" {
  run bash -c "echo '{\"product\":\"Test\",\"model\":{\"display_name\":\"TestModel\"},\"context_window\":{\"used_percentage\":50},\"task_count\":2,\"terminal_width\":40}' | bash \"$SCRIPT\""
  
  [ "$status" -eq 0 ]
  # Model is TestModel (should NOT be hidden)
  [[ "$output" == *"TestModel"* ]]
  # Tasks is 2 (should NOT be hidden)
  [[ "$output" == *"󰦕 2"* ]]
  # Output must contain newlines indicating a wrap
  [[ "$output" == *$'\n'* ]]
}

@test "shows all segments without wrapping on large width (terminal_width=200)" {
  run bash -c "echo '{\"product\":\"Test\",\"model\":{\"display_name\":\"gemini-test\"},\"context_window\":{\"used_percentage\":50},\"task_count\":2,\"terminal_width\":200,\"quota\":{\"gemini-5h\":{\"remaining_fraction\":0.5,\"reset_in_seconds\":18000},\"gemini-weekly\":{\"remaining_fraction\":0.8,\"reset_in_seconds\":604800}}}' | bash \"$SCRIPT\""
  
  [ "$status" -eq 0 ]
  # All segments shown
  [[ "$output" == *"gemini-test"* ]] || false
  [[ "$output" == *"󰦕 2"* ]] || false
  [[ "$output" == *"5H: "* ]] || false
  [[ "$output" == *"7D: "* ]] || false
  
  # Ensure it is a single line (no newlines other than the final one)
  # Wait, standard output always has a trailing newline from printf "%b\n" "$OUT"
  # Let's count newlines. There should be exactly 1 newline.
  newline_count=$(echo -n "$output" | wc -l)
  [ "$newline_count" -eq 0 ] # echo -n of a single line has 0 newlines
}

@test "wraps exactly at term_width - 1" {
  # "Agy CLI" (7), " | " (3), "󰚩 B" (3). Total = 13 characters.
  # If term_width=12, 7 + 3 + 3 = 13 > 12, so it wraps.
  run bash -c "echo '{\"model\":{\"display_name\":\"B\"},\"task_count\":0,\"terminal_width\":12}' | bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  
  # Check that it wrapped
  [[ "$output" == *"Agy CLI"*$'\n'*"󰚩 B"* ]]
}

@test "get_visible_length strips \e ANSI sequences properly" {
  run bash -c "eval \"\$(awk '/get_visible_length\(\) \\{/,/^\\}/' \"\$SCRIPT\")\"; get_visible_length \"\\e[38;5;255mhello\\e[0m\"; echo \"\$REPLY\""
  [ "$status" -eq 0 ]
  [ "$output" = "5" ]
}

@test "routes to 3p-* quota keys when model is claude-sonnet" {
  run bash -c "echo '{\"product\":\"Test\",\"model\":{\"display_name\":\"claude-sonnet\"},\"context_window\":{\"used_percentage\":10},\"task_count\":0,\"terminal_width\":200,\"quota\":{\"3p-5h\":{\"remaining_fraction\":0.6,\"reset_in_seconds\":3600},\"3p-weekly\":{\"remaining_fraction\":0.9,\"reset_in_seconds\":604800}}}' | bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"5H: "* ]]
}

@test "displays N/A when all quota pairs are absent" {
  run bash -c "echo '{\"product\":\"Test\",\"model\":{\"display_name\":\"claude-sonnet\"},\"context_window\":{\"used_percentage\":10},\"task_count\":0,\"terminal_width\":200}' | bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"N/A"* ]]
}

@test "routes to gemini-* quota keys when model has version suffix (gemini-2.5-pro)" {
  run bash -c "echo '{\"product\":\"Test\",\"model\":{\"display_name\":\"gemini-2.5-pro\"},\"context_window\":{\"used_percentage\":10},\"task_count\":0,\"terminal_width\":200,\"quota\":{\"gemini-5h\":{\"remaining_fraction\":0.7,\"reset_in_seconds\":3600},\"gemini-weekly\":{\"remaining_fraction\":0.85,\"reset_in_seconds\":604800}}}' | bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"5H: "* ]]
}

@test "does not contain powerline characters or background color codes" {
  run bash -c "echo '{\"product\":\"A\",\"model\":{\"display_name\":\"B\"},\"task_count\":1,\"terminal_width\":200}' | bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  run bash -c "echo \"\$output\" | grep -E '||||||'"
  [ "$status" -eq 1 ]
  run bash -c "echo \"\$output\" | grep -E '\\\e\[48;5;'"
  [ "$status" -eq 1 ]
}

@test "contains minimalist separator ( | )" {
  run bash -c "echo '{\"product\":\"A\",\"model\":{\"display_name\":\"B\"},\"task_count\":1,\"terminal_width\":200}' | bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *" | "* ]]
}

@test "does not contain system metrics" {
  run bash -c "echo '{\"product\":\"A\",\"model\":{\"display_name\":\"B\"},\"task_count\":1,\"terminal_width\":200}' | bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ ! "$output" == *"CPU"* ]]
  [[ ! "$output" == *"RAM"* ]]
  [[ ! "$output" == *"Bat"* ]]
}

@test "does not contain legacy emojis" {
  bash -c "echo '{\"product\":\"A\",\"model\":{\"display_name\":\"B\"},\"task_count\":1,\"terminal_width\":200,\"context_window\":{\"used_percentage\":10},\"quota\":{\"gemini-5h\":{\"remaining_fraction\":0.7,\"reset_in_seconds\":3600}}}' | bash \"$SCRIPT\"" > /tmp/statusline_test.out
  
  run grep -q '🎩' /tmp/statusline_test.out
  [ "$status" -eq 1 ]
  
  run grep -q '🤖' /tmp/statusline_test.out
  [ "$status" -eq 1 ]
  
  run grep -q '🧠' /tmp/statusline_test.out
  [ "$status" -eq 1 ]
  
  bash -c "echo '{\"product\":\"A\",\"model\":{\"display_name\":\"gemini\"},\"task_count\":1,\"terminal_width\":200,\"context_window\":{\"used_percentage\":10},\"quota\":{\"gemini-5h\":{\"remaining_fraction\":0.7,\"reset_in_seconds\":3600}}}' | bash \"$SCRIPT\"" > /tmp/statusline_test.out
  
  run grep -q '⌛' /tmp/statusline_test.out
  [ "$status" -eq 1 ]
}

@test "Workers segment: neither icon present when subagents and tasks are empty/0" {
  run bash -c "echo '{\"product\":\"A\",\"model\":{\"display_name\":\"B\"},\"terminal_width\":200}' | bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ ! "$output" == *"󱙺"* ]]
  [[ ! "$output" == *"󰦕"* ]]
}

@test "Workers segment: shows subagent count when .subagents has 3 elements" {
  run bash -c "echo '{\"product\":\"A\",\"model\":{\"display_name\":\"B\"},\"subagents\":[{\"status\":\"running\"},{\"status\":\"active\"},{\"status\":\"running\"}],\"terminal_width\":200}' | bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"󱙺 3"* ]]
  [[ ! "$output" == *"󰦕"* ]]
}

@test "Workers segment: shows task count when .task_count is 2" {
  run bash -c "echo '{\"product\":\"A\",\"model\":{\"display_name\":\"B\"},\"task_count\":2,\"terminal_width\":200}' | bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ ! "$output" == *"󱙺"* ]]
  [[ "$output" == *"󰦕 2"* ]]
}

@test "Workers segment: shows both when both are > 0" {
  run bash -c "echo '{\"product\":\"A\",\"model\":{\"display_name\":\"B\"},\"subagents\":[{\"status\":\"running\"},{\"status\":\"active\"},{\"status\":\"running\"}],\"task_count\":2,\"terminal_width\":200}' | bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"󱙺 3 󰦕 2"* ]]
}

@test "Status Indicator: shows green idle icon when agent_state is idle" {
  run bash -c "echo '{\"agent_state\":\"idle\",\"product\":\"A\",\"model\":{\"display_name\":\"B\"},\"terminal_width\":200}' | bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"38;2;183;204;133m"* ]]
}

@test "Status Indicator: shows yellow thinking icon when agent_state is thinking" {
  run bash -c "echo '{\"agent_state\":\"thinking\",\"product\":\"A\",\"model\":{\"display_name\":\"B\"},\"terminal_width\":200}' | bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"38;2;229;192;123m󰟷"* ]]
}

@test "Status Indicator: defaults to idle icon when agent_state is missing" {
  run bash -c "echo '{\"product\":\"A\",\"model\":{\"display_name\":\"B\"},\"terminal_width\":200}' | bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"38;2;183;204;133m"* ]]
}

@test "Workers segment: subagent count ONLY includes running and active statuses" {
  run bash -c "echo '{\"product\":\"A\",\"model\":{\"display_name\":\"B\"},\"subagents\":[{\"status\":\"running\"},{\"status\":\"dead\"},{\"status\":\"active\"},{\"status\":\"completed\"}],\"terminal_width\":200}' | bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"󱙺 2"* ]]
}

@test "App Name: always outputs Agy CLI and ignores JSON persona fields" {
  run bash -c "echo '{\"product\":\"FallbackProduct\",\"agent\":{\"display_name\":\"DispName\",\"name\":\"RawName\"},\"model\":{\"display_name\":\"B\"},\"terminal_width\":200}' | bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"Agy CLI"* ]]
  [[ ! "$output" == *"DispName"* ]]
  [[ ! "$output" == *"RawName"* ]]
  [[ ! "$output" == *"FallbackProduct"* ]]
}

@test "Classic Mode: uses standard unicode/emoji characters instead of Nerd Fonts" {
  run bash -c "echo '{\"agent_state\":\"thinking\",\"product\":\"Test\",\"model\":{\"display_name\":\"gemini\"},\"context_window\":{\"used_percentage\":50},\"task_count\":2,\"subagents\":[{\"status\":\"running\"}],\"terminal_width\":200,\"quota\":{\"gemini-5h\":{\"remaining_fraction\":0.5,\"reset_in_seconds\":18000}}}' | AGY_CLASSIC_MODE=1 bash \"$SCRIPT\""
  
  [ "$status" -eq 0 ]
  # Assert that Nerd Font icons are NOT present
  [[ ! "$output" == *""* ]]
  [[ ! "$output" == *"󰟷"* ]]
  [[ ! "$output" == *""* ]]
  [[ ! "$output" == *""* ]]
  [[ ! "$output" == *"󰚩"* ]]
  [[ ! "$output" == *""* ]]
  [[ ! "$output" == *""* ]]
  [[ ! "$output" == *"󰘦"* ]]
  [[ ! "$output" == *"󱙺"* ]]
  [[ ! "$output" == *"󰦕"* ]]
  [[ ! "$output" == *"󱎫"* ]]
  [[ ! "$output" == *"󰆧"* ]]
  
  # Assert that fallback characters are present
  [[ "$output" == *"[THINK]"* ]]  # thinking state
  [[ "$output" == *"[MDL]"* ]]    # model
  [[ "$output" == *"[CTX]"* ]]    # context
  [[ "$output" == *"[SUB]"* ]]    # subagents
  [[ "$output" == *"[TSK]"* ]]    # tasks
  [[ ! "$output" == *"⌛"* ]]     # quota reset
}

@test "Git: uses vcs payload when present" {
  run bash -c "echo '{\"product\":\"A\",\"model\":{\"display_name\":\"B\"},\"terminal_width\":200,\"vcs\":{\"branch\":\"main-test\",\"dirty\":true}}' | bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"main-test"* ]] || false
  [[ "$output" == *""* ]] || false
}

@test "Git: falls back to native git when vcs is omitted but cwd is present" {
  repo_dir=$(mktemp -d)
  git init "$repo_dir"
  git -C "$repo_dir" config user.name "Test User"
  git -C "$repo_dir" config user.email "test@example.com"
  git -C "$repo_dir" commit --allow-empty -m "init"
  git -C "$repo_dir" branch -M "fallback-branch"
  
  run bash -c "echo '{\"product\":\"A\",\"model\":{\"display_name\":\"B\"},\"terminal_width\":200,\"cwd\":\"$repo_dir\"}' | bash \"$SCRIPT\""
  rm -rf "$repo_dir"
  
  [ "$status" -eq 0 ]
  [[ "$output" == *"fallback-branch"* ]] || false
  [[ ! "$output" == *""* ]] || false
}

@test "Git: native fallback detects dirty state" {
  repo_dir=$(mktemp -d)
  git init "$repo_dir"
  git -C "$repo_dir" config user.name "Test User"
  git -C "$repo_dir" config user.email "test@example.com"
  git -C "$repo_dir" commit --allow-empty -m "init"
  git -C "$repo_dir" branch -M "fallback-branch"
  touch "$repo_dir/dirty_file"
  git -C "$repo_dir" add "$repo_dir/dirty_file"
  
  run bash -c "echo '{\"product\":\"A\",\"model\":{\"display_name\":\"B\"},\"terminal_width\":200,\"cwd\":\"$repo_dir\"}' | bash \"$SCRIPT\""
  rm -rf "$repo_dir"
  
  [ "$status" -eq 0 ]
  [[ "$output" == *"fallback-branch"* ]] || false
  [[ "$output" == *""* ]] || false
}

@test "Git: native fallback in detached HEAD state" {
  repo_dir=$(mktemp -d)
  git init "$repo_dir"
  git -C "$repo_dir" config user.name "Test User"
  git -C "$repo_dir" config user.email "test@example.com"
  git -C "$repo_dir" commit --allow-empty -m "init"
  git -C "$repo_dir" commit --allow-empty -m "second"
  git -C "$repo_dir" checkout HEAD~1
  
  short_sha=$(git -C "$repo_dir" rev-parse --short HEAD)
  
  run bash -c "echo '{\"product\":\"A\",\"model\":{\"display_name\":\"B\"},\"terminal_width\":200,\"cwd\":\"$repo_dir\"}' | bash \"$SCRIPT\""
  rm -rf "$repo_dir"
  
  [ "$status" -eq 0 ]
  [[ "$output" == *" $short_sha"* ]] || false
}

@test "Git: incomplete payload missing cwd shows no git info" {
  run bash -c "echo '{\"product\":\"A\",\"model\":{\"display_name\":\"B\"},\"terminal_width\":200}' | bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ ! "$output" == *""* ]] || false
}

@test "debug capture is off by default and writes nothing" {
  export AGY_STATUSLINE_DEBUG_FILE="$BATS_TEST_TMPDIR/payloads.jsonl"
  unset AGY_STATUSLINE_DEBUG
  run bash -c "echo '{\"model\":{\"display_name\":\"M\"},\"terminal_width\":200}' | bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [ ! -e "$AGY_STATUSLINE_DEBUG_FILE" ]
}

@test "debug capture appends one JSONL line per invocation with ts and payload" {
  export AGY_STATUSLINE_DEBUG=1
  export AGY_STATUSLINE_DEBUG_FILE="$BATS_TEST_TMPDIR/sub/payloads.jsonl"
  run bash -c "echo '{\"model\":{\"display_name\":\"M\"},\"quota\":{\"x-5h\":{\"remaining_fraction\":0.5}}}' | bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  run bash -c "echo '{\"model\":{\"display_name\":\"N\"}}' | bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [ "$(wc -l < "$AGY_STATUSLINE_DEBUG_FILE" | tr -d ' ')" -eq 2 ]
  run jq -r 'select(.payload.model.display_name == "M") | .payload.quota["x-5h"].remaining_fraction' "$AGY_STATUSLINE_DEBUG_FILE"
  [ "$output" = "0.5" ]
  run jq -r '.ts | type' "$AGY_STATUSLINE_DEBUG_FILE"
  [ "${lines[0]}" = "string" ]
}

@test "debug capture failure does not break rendering" {
  export AGY_STATUSLINE_DEBUG=1
  export AGY_STATUSLINE_DEBUG_FILE="/dev/null/nope/payloads.jsonl"
  run bash -c "echo '{\"model\":{\"display_name\":\"Still\"},\"terminal_width\":200}' | bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"Still"* ]]
}

@test "debug capture activates when debug.on sentinel file exists without env var" {
  unset AGY_STATUSLINE_DEBUG
  mkdir -p "$AGY_CACHE_DIR"
  : > "$AGY_CACHE_DIR/debug.on"
  run bash -c "echo '{\"model\":{\"display_name\":\"Gemini 4 Argon (High)\"},\"quota\":{\"argon-wk\":{\"remaining_fraction\":0.75}}}' | bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [ -f "$AGY_CACHE_DIR/payloads.jsonl" ]
  run jq -r '.payload.model.display_name' "$AGY_CACHE_DIR/payloads.jsonl"
  [ "$output" = "Gemini 4 Argon (High)" ]
}

@test "Quota: routes Gemini 4 Argon (High) to gemini-argon-wtu-weekly and shows 5H: N/A fallback" {
  payload='{"model":{"display_name":"Gemini 4 Argon (High)"},"terminal_width":200,"quota":{"3p-5h":{"remaining_fraction":1,"reset_in_seconds":17742},"3p-weekly":{"remaining_fraction":1,"reset_in_seconds":604542},"gemini-5h":{"remaining_fraction":0.83695006,"reset_in_seconds":8921},"gemini-argon-wtu-weekly":{"remaining_fraction":0.7551988,"reset_in_seconds":567381},"gemini-weekly":{"remaining_fraction":0.85892534,"reset_in_seconds":565847}}}'
  run bash -c "printf '%s' '$payload' | bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"5H: N/A"* ]] || false
  [[ "$output" == *"7D: "*"75%"*"6d 13h"* ]] || false
  [[ "$output" != *"85%"* ]] || false
}

@test "Quota: routes Argon 5h bucket when present alongside argon weekly" {
  payload='{"model":{"display_name":"Gemini 4 Argon (High)"},"terminal_width":200,"quota":{"gemini-argon-wtu-5h":{"remaining_fraction":0.61,"reset_in_seconds":3600},"gemini-argon-wtu-weekly":{"remaining_fraction":0.7551988,"reset_in_seconds":567381}}}'
  run bash -c "printf '%s' '$payload' | bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"5H: "*"61%"*"1h"* ]] || false
  [[ "$output" == *"7D: "*"75%"*"6d 13h"* ]] || false
}

@test "Quota: routes non-Argon Gemini (Gemini 4 Hydrogen) to gemini-5h and gemini-weekly even when argon bucket is present" {
  payload='{"model":{"display_name":"Gemini 4 Hydrogen (High)"},"terminal_width":200,"quota":{"3p-5h":{"remaining_fraction":1,"reset_in_seconds":17742},"3p-weekly":{"remaining_fraction":1,"reset_in_seconds":604542},"gemini-5h":{"remaining_fraction":0.83695006,"reset_in_seconds":8921},"gemini-argon-wtu-weekly":{"remaining_fraction":0.7551988,"reset_in_seconds":567381},"gemini-weekly":{"remaining_fraction":0.85892534,"reset_in_seconds":565847}}}'
  run bash -c "printf '%s' '$payload' | bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"5H: "*"83%"* ]] || false
  [[ "$output" == *"7D: "*"85%"* ]] || false
  [[ "$output" != *"75%"* ]] || false
}

@test "Quota staleness: shows ⟳4m during active turn when quota is unchanged for >=120s" {
  payload='{"agent_state":"working","model":{"display_name":"gemini-2.5-pro"},"terminal_width":200,"quota":{"gemini-5h":{"remaining_fraction":0.5,"reset_in_seconds":3600},"gemini-weekly":{"remaining_fraction":0.8,"reset_in_seconds":86400}}}'
  run bash -c "printf '%s' '$payload' | AGY_STATUSLINE_NOW=1000 bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" != *"⟳"* ]] || false

  run bash -c "printf '%s' '$payload' | AGY_STATUSLINE_NOW=1240 bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"5H: "*"50%"*"⟳4m"* ]] || false
}

@test "Quota staleness: hides staleness badge when agent is idle or when quota value changes" {
  payload_work='{"agent_state":"working","model":{"display_name":"gemini-2.5-pro"},"terminal_width":200,"quota":{"gemini-5h":{"remaining_fraction":0.5,"reset_in_seconds":3600}}}'
  payload_idle='{"agent_state":"idle","model":{"display_name":"gemini-2.5-pro"},"terminal_width":200,"quota":{"gemini-5h":{"remaining_fraction":0.5,"reset_in_seconds":3600}}}'
  payload_fresh='{"agent_state":"working","model":{"display_name":"gemini-2.5-pro"},"terminal_width":200,"quota":{"gemini-5h":{"remaining_fraction":0.45,"reset_in_seconds":3500}}}'

  run bash -c "printf '%s' '$payload_work' | AGY_STATUSLINE_NOW=1000 bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  run bash -c "printf '%s' '$payload_idle' | AGY_STATUSLINE_NOW=1300 bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" != *"⟳"* ]] || false

  run bash -c "printf '%s' '$payload_fresh' | AGY_STATUSLINE_NOW=1300 bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"45%"* ]] || false
  [[ "$output" != *"⟳"* ]] || false
}

@test "Quota staleness: Classic Mode uses ASCII (~4m) and cache I/O failure is silent" {
  payload='{"agent_state":"thinking","model":{"display_name":"gemini-2.5-pro"},"terminal_width":200,"quota":{"gemini-5h":{"remaining_fraction":0.5,"reset_in_seconds":3600}}}'
  run bash -c "printf '%s' '$payload' | AGY_CLASSIC_MODE=1 AGY_STATUSLINE_NOW=1000 bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  run bash -c "printf '%s' '$payload' | AGY_CLASSIC_MODE=1 AGY_STATUSLINE_NOW=1240 bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"~4m"* ]] || false
  [[ "$output" != *"⟳"* ]] || false

  run bash -c "printf '%s' '$payload' | AGY_CACHE_DIR=/dev/null/nope AGY_STATUSLINE_NOW=1240 bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"50%"* ]] || false
}

@test "Quota burn-rate: projects remaining percentage and triggers WARN/CRIT colors during long active turn" {
  p1='{"agent_state":"idle","model":{"display_name":"gemini-2.5-pro"},"terminal_width":200,"quota":{"gemini-5h":{"remaining_fraction":0.55,"reset_in_seconds":3600}}}'
  p2='{"agent_state":"working","model":{"display_name":"gemini-2.5-pro"},"terminal_width":200,"quota":{"gemini-5h":{"remaining_fraction":0.45,"reset_in_seconds":3500}}}'

  run bash -c "printf '%s' '$p1' | AGY_STATUSLINE_NOW=1000 bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  run bash -c "printf '%s' '$p2' | AGY_STATUSLINE_NOW=1100 bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"45%"* ]] || false

  # 200s into active turn with frozen 45%: burn rate 10%/100s -> ~25% (WARN color 38;5;214m)
  run bash -c "printf '%s' '$p2' | AGY_STATUSLINE_NOW=1300 bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"38;5;214m~25%"*"⟳3m"* ]] || false

  # 320s into active turn with frozen 45%: projected ~13% (CRIT color 38;5;196m)
  run bash -c "printf '%s' '$p2' | AGY_STATUSLINE_NOW=1420 bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"38;5;196m~13%"* ]] || false
}

@test "Quota burn-rate: uses mid-turn live token growth to project faster quota drop" {
  p1='{"agent_state":"idle","model":{"display_name":"gemini-2.5-pro"},"context_window":{"total_input_tokens":10000,"total_output_tokens":0},"terminal_width":200,"quota":{"gemini-5h":{"remaining_fraction":0.50,"reset_in_seconds":3600}}}'
  p2='{"agent_state":"working","model":{"display_name":"gemini-2.5-pro"},"context_window":{"total_input_tokens":20000,"total_output_tokens":0},"terminal_width":200,"quota":{"gemini-5h":{"remaining_fraction":0.45,"reset_in_seconds":3300}}}'
  p3='{"agent_state":"working","model":{"display_name":"gemini-2.5-pro"},"context_window":{"total_input_tokens":80000,"total_output_tokens":0},"terminal_width":200,"quota":{"gemini-5h":{"remaining_fraction":0.45,"reset_in_seconds":3180}}}'

  run bash -c "printf '%s' '$p1' | AGY_STATUSLINE_NOW=1000 bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  run bash -c "printf '%s' '$p2' | AGY_STATUSLINE_NOW=1300 bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  run bash -c "printf '%s' '$p3' | AGY_STATUSLINE_NOW=1420 bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"38;5;196m~15%"* ]] || false
}

@test "Orchestrator: formats planner and executor from AGY_SETTINGS_FILE and routes Gemini quotas" {
  cat > "$AGY_SETTINGS_FILE" <<'EOF'
{"model":"Orchestrator (Neon)","orchestrator":{"planner":"Gemini 4 Carbon (Medium)","executor":"Gemini 4 Hydrogen (High)"}}
EOF
  payload='{"model":{"id":"Orchestrator (Neon)","display_name":"Orchestrator (Neon)"},"terminal_width":200,"quota":{"3p-5h":{"remaining_fraction":1,"reset_in_seconds":18000},"3p-weekly":{"remaining_fraction":1,"reset_in_seconds":604800},"gemini-5h":{"remaining_fraction":0.81,"reset_in_seconds":8900},"gemini-weekly":{"remaining_fraction":0.93,"reset_in_seconds":565000}}}'
  run bash -c "printf '%s' '$payload' | bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"Orch: Carbon (Med) → Hydrogen (High)"* ]] || false
  [[ "$output" != *"Neon"* ]] || false
  [[ "$output" == *"81%"* ]] || false
  [[ "$output" == *"93%"* ]] || false
  [[ "$output" != *"100%"* ]] || false

  run bash -c "printf '%s' '$payload' | AGY_CLASSIC_MODE=1 bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"Orch: Carbon (Med) -> Hydrogen (High)"* ]] || false
}

@test "Orchestrator: falls back gracefully when AGY_SETTINGS_FILE is missing and still routes Neon to Gemini quotas" {
  rm -f "$AGY_SETTINGS_FILE"
  payload='{"model":{"id":"Orchestrator (Neon)","display_name":"Orchestrator (Neon)"},"terminal_width":200,"quota":{"3p-5h":{"remaining_fraction":1,"reset_in_seconds":18000},"3p-weekly":{"remaining_fraction":1,"reset_in_seconds":604800},"gemini-5h":{"remaining_fraction":0.81,"reset_in_seconds":8900},"gemini-weekly":{"remaining_fraction":0.93,"reset_in_seconds":565000}}}'
  run bash -c "printf '%s' '$payload' | bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"Orchestrator (Neon)"* ]] || false
  [[ "$output" == *"81%"* ]] || false
  [[ "$output" == *"93%"* ]] || false
  [[ "$output" != *"100%"* ]] || false
}

@test "Orchestrator: routes quota family from active role when planner is 3p (Claude Opus)" {
  cat > "$AGY_SETTINGS_FILE" <<'EOF'
{"orchestrator":{"planner":"Claude Opus 5.5 (Medium)","executor":"Gemini 4 Hydrogen (High)"}}
EOF
  p_plan='{"model":{"display_name":"Orchestrator (Neon)"},"permission_mode":"plan","terminal_width":200,"quota":{"3p-5h":{"remaining_fraction":0.42,"reset_in_seconds":3600},"3p-weekly":{"remaining_fraction":0.77,"reset_in_seconds":604800},"gemini-5h":{"remaining_fraction":0.81,"reset_in_seconds":8900},"gemini-weekly":{"remaining_fraction":0.93,"reset_in_seconds":565000}}}'
  run bash -c "printf '%s' '$p_plan' | bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"Orch: Opus 5.5 (Med) → Hydrogen (High)"* ]] || false
  [[ "$output" == *"42%"* ]] || false
  [[ "$output" == *"77%"* ]] || false
  [[ "$output" != *"81%"* ]] || false

  p_exec='{"model":{"display_name":"Orchestrator (Neon)"},"cycle_mode":"auto","terminal_width":200,"quota":{"3p-5h":{"remaining_fraction":0.42,"reset_in_seconds":3600},"3p-weekly":{"remaining_fraction":0.77,"reset_in_seconds":604800},"gemini-5h":{"remaining_fraction":0.81,"reset_in_seconds":8900},"gemini-weekly":{"remaining_fraction":0.93,"reset_in_seconds":565000}}}'
  run bash -c "printf '%s' '$p_exec' | bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"81%"* ]] || false
  [[ "$output" == *"93%"* ]] || false
  [[ "$output" != *"42%"* ]] || false
}

@test "Quota: Argon falls back to unified gemini-5h and gemini-weekly when no argon bucket exists" {
  payload='{"model":{"display_name":"Gemini 4 Argon (High)"},"terminal_width":200,"quota":{"3p-5h":{"remaining_fraction":1,"reset_in_seconds":18000},"3p-weekly":{"remaining_fraction":1,"reset_in_seconds":604800},"gemini-5h":{"remaining_fraction":0.81,"reset_in_seconds":8900},"gemini-weekly":{"remaining_fraction":0.93,"reset_in_seconds":565000}}}'
  run bash -c "printf '%s' '$payload' | bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"5H: "*"81%"* ]] || false
  [[ "$output" == *"7D: "*"93%"* ]] || false
  [[ "$output" != *"5H: N/A"* ]] || false
}

@test "Orchestrator: defaults quota routing to executor when mode is omitted and handles case-insensitive plan mode" {
  cat > "$AGY_SETTINGS_FILE" <<'EOF'
{"orchestrator":{"planner":"Claude Opus 5.5 (Medium)","executor":"Gemini 4 Hydrogen (High)"}}
EOF
  p_missing='{"model":{"display_name":"Orchestrator (Neon)"},"terminal_width":200,"quota":{"3p-5h":{"remaining_fraction":0.42,"reset_in_seconds":3600},"3p-weekly":{"remaining_fraction":0.77,"reset_in_seconds":604800},"gemini-5h":{"remaining_fraction":0.81,"reset_in_seconds":8900},"gemini-weekly":{"remaining_fraction":0.93,"reset_in_seconds":565000}}}'
  run bash -c "printf '%s' '$p_missing' | bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"81%"* ]] || false
  [[ "$output" == *"93%"* ]] || false
  [[ "$output" != *"42%"* ]] || false

  p_plan_upper='{"model":{"display_name":"Orchestrator (Neon)"},"cycle_mode":"PLAN","terminal_width":200,"quota":{"3p-5h":{"remaining_fraction":0.42,"reset_in_seconds":3600},"3p-weekly":{"remaining_fraction":0.77,"reset_in_seconds":604800},"gemini-5h":{"remaining_fraction":0.81,"reset_in_seconds":8900},"gemini-weekly":{"remaining_fraction":0.93,"reset_in_seconds":565000}}}'
  run bash -c "printf '%s' '$p_plan_upper' | bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"42%"* ]] || false
  [[ "$output" == *"77%"* ]] || false
  [[ "$output" != *"81%"* ]] || false
}

@test "Orchestrator: merges partial payload roles with AGY_SETTINGS_FILE without overwriting or tab-shifting" {
  cat > "$AGY_SETTINGS_FILE" <<'EOF'
{"orchestrator":{"planner":"Gemini 4 Carbon (Medium)","executor":"Gemini 4 Hydrogen (High)"}}
EOF
  p_exec_only='{"model":{"display_name":"Orchestrator (Neon)"},"orchestrator":{"planner":"","executor":"Gemini 4 Argon (High)"},"terminal_width":200,"quota":{"gemini-5h":{"remaining_fraction":0.81,"reset_in_seconds":8900},"gemini-weekly":{"remaining_fraction":0.93,"reset_in_seconds":565000}}}'
  run bash -c "printf '%s' '$p_exec_only' | bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"Orch: Carbon (Med) → Argon (High)"* ]] || false

  p_plan_only='{"model":{"display_name":"Orchestrator (Neon)"},"orchestrator":{"planner":"Claude Opus 5.5 (Medium)"},"terminal_width":200,"quota":{"gemini-5h":{"remaining_fraction":0.81,"reset_in_seconds":8900},"gemini-weekly":{"remaining_fraction":0.93,"reset_in_seconds":565000}}}'
  run bash -c "printf '%s' '$p_plan_only' | bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"Orch: Opus 5.5 (Med) → Hydrogen (High)"* ]] || false

  cat > "$AGY_SETTINGS_FILE" <<'EOF'
{"orchestrator":{"planner":"Gemini 4 Carbon (Medium)"}}
EOF
  run bash -c "printf '%s' '$p_exec_only' | bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"Orch: Carbon (Med) → Argon (High)"* ]] || false
}

@test "Orchestrator: shorten_orch_model succeeds when nocasematch is already enabled" {
  cat > "$AGY_SETTINGS_FILE" <<'EOF'
{"orchestrator":{"planner":"Gemini 4 Carbon (Medium)","executor":"Gemini 4 Hydrogen (High)"}}
EOF
  local env_file="$BATS_TEST_TMPDIR/nocase.env"
  printf 'shopt -s nocasematch\n' > "$env_file"
  payload='{"model":{"display_name":"Orchestrator (Neon)"},"terminal_width":200,"quota":{"gemini-5h":{"remaining_fraction":0.81,"reset_in_seconds":8900},"gemini-weekly":{"remaining_fraction":0.93,"reset_in_seconds":565000}}}'
  run bash -c "printf '%s' '$payload' | BASH_ENV=\"$env_file\" bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"Orch: Carbon (Med) → Hydrogen (High)"* ]] || false
}

@test "Quota: routes Gemini Helium and bare Helium names (including Orchestrator) to gemini buckets" {
  p_gemini_helium='{"model":{"display_name":"Gemini Helium (High)"},"terminal_width":200,"quota":{"3p-5h":{"remaining_fraction":0.22,"reset_in_seconds":3600},"3p-weekly":{"remaining_fraction":0.33,"reset_in_seconds":604800},"gemini-argon-wtu-weekly":{"remaining_fraction":0.55,"reset_in_seconds":567381},"gemini-5h":{"remaining_fraction":0.81,"reset_in_seconds":8900},"gemini-weekly":{"remaining_fraction":0.93,"reset_in_seconds":565000}}}'
  run bash -c "printf '%s' '$p_gemini_helium' | bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"Gemini Helium (High)"* ]] || false
  [[ "$output" == *"5H: "*"81%"* ]] || false
  [[ "$output" == *"7D: "*"93%"* ]] || false
  [[ "$output" != *"22%"* ]] || false
  [[ "$output" != *"55%"* ]] || false

  p_bare_helium='{"model":{"display_name":"Helium (High)"},"terminal_width":200,"quota":{"3p-5h":{"remaining_fraction":0.22,"reset_in_seconds":3600},"3p-weekly":{"remaining_fraction":0.33,"reset_in_seconds":604800},"gemini-5h":{"remaining_fraction":0.81,"reset_in_seconds":8900},"gemini-weekly":{"remaining_fraction":0.93,"reset_in_seconds":565000}}}'
  run bash -c "printf '%s' '$p_bare_helium' | bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"5H: "*"81%"* ]] || false
  [[ "$output" == *"7D: "*"93%"* ]] || false
  [[ "$output" != *"22%"* ]] || false

  cat > "$AGY_SETTINGS_FILE" <<'EOF'
{"orchestrator":{"planner":"Gemini Helium (Medium)","executor":"Helium (High)"}}
EOF
  p_orch_helium='{"model":{"display_name":"Orchestrator (Helium)"},"terminal_width":200,"quota":{"3p-5h":{"remaining_fraction":0.22,"reset_in_seconds":3600},"3p-weekly":{"remaining_fraction":0.33,"reset_in_seconds":604800},"gemini-5h":{"remaining_fraction":0.81,"reset_in_seconds":8900},"gemini-weekly":{"remaining_fraction":0.93,"reset_in_seconds":565000}}}'
  run bash -c "printf '%s' '$p_orch_helium' | bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"Orch: Helium (Med) → Helium (High)"* ]] || false
  [[ "$output" == *"5H: "*"81%"* ]] || false
  [[ "$output" == *"7D: "*"93%"* ]] || false
  [[ "$output" != *"22%"* ]] || false
}

@test "Quota state: falls back to default session_id when session_id is empty, null, or omitted" {
  local state_file="$AGY_CACHE_DIR/quota-state.json"

  p_empty='{"session_id":"","model":{"display_name":"Gemini Helium (High)"},"terminal_width":200,"quota":{"gemini-5h":{"remaining_fraction":0.81,"reset_in_seconds":8900},"gemini-weekly":{"remaining_fraction":0.93,"reset_in_seconds":565000}}}'
  rm -f "$state_file"
  run bash -c "printf '%s' '$p_empty' | AGY_STATUSLINE_NOW=1000 bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  run jq -r 'keys | sort | join(",")' "$state_file"
  [ "$status" -eq 0 ]
  [ "$output" = "default:gemini-5h,default:gemini-weekly" ]

  p_null='{"session_id":null,"model":{"display_name":"Gemini Helium (High)"},"terminal_width":200,"quota":{"gemini-5h":{"remaining_fraction":0.81,"reset_in_seconds":8900},"gemini-weekly":{"remaining_fraction":0.93,"reset_in_seconds":565000}}}'
  rm -f "$state_file"
  run bash -c "printf '%s' '$p_null' | AGY_STATUSLINE_NOW=1000 bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  run jq -r 'keys | sort | join(",")' "$state_file"
  [ "$status" -eq 0 ]
  [ "$output" = "default:gemini-5h,default:gemini-weekly" ]

  p_omitted='{"model":{"display_name":"Gemini Helium (High)"},"terminal_width":200,"quota":{"gemini-5h":{"remaining_fraction":0.81,"reset_in_seconds":8900},"gemini-weekly":{"remaining_fraction":0.93,"reset_in_seconds":565000}}}'
  rm -f "$state_file"
  run bash -c "printf '%s' '$p_omitted' | AGY_STATUSLINE_NOW=1000 bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  run jq -r 'keys | sort | join(",")' "$state_file"
  [ "$status" -eq 0 ]
  [ "$output" = "default:gemini-5h,default:gemini-weekly" ]
}

@test "Perf: uses at most 2 jq invocations per render (payload extract + state)" {
  local bin_dir="$BATS_TEST_TMPDIR/bin"
  local count_file="$BATS_TEST_TMPDIR/jq.count"
  local real_jq
  real_jq="$(command -v jq)"
  mkdir -p "$bin_dir"
  cat > "$bin_dir/jq" <<EOF
#!/usr/bin/env bash
printf '1\n' >> "$count_file"
exec "$real_jq" "\$@"
EOF
  chmod +x "$bin_dir/jq"

  local payload='{"session_id":"s1","agent_state":"working","model":{"display_name":"Gemini 4 Neon (High)"},"terminal_width":200,"vcs":{"branch":"main","dirty":false},"context_window":{"used_percentage":24,"total_input_tokens":10000,"total_output_tokens":500},"quota":{"gemini-5h":{"remaining_fraction":0.81,"reset_in_seconds":8900},"gemini-weekly":{"remaining_fraction":0.93,"reset_in_seconds":565000}}}'

  # First call: snapshot changes (new entry), <= 2 jq calls (1 extract + 1 state)
  : > "$count_file"
  run bash -c "printf '%s' '$payload' | PATH=\"$bin_dir:\$PATH\" AGY_STATUSLINE_NOW=1000 bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"81%"* ]] || false
  local c1
  c1="$(wc -l < "$count_file" | tr -d ' ')"
  [ "$c1" -le 2 ]

  # Second call: snapshot unchanged (same raw fractions), still <= 2 jq calls (1 extract + 1 state read)
  : > "$count_file"
  run bash -c "printf '%s' '$payload' | PATH=\"$bin_dir:\$PATH\" AGY_STATUSLINE_NOW=1240 bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"⟳4m"* ]] || false
  local c2
  c2="$(wc -l < "$count_file" | tr -d ' ')"
  [ "$c2" -le 2 ]
}

@test "Quota state: recovers from corrupt JSON, skips rewrite when unchanged, and leaves no temp files" {
  local state_file="$AGY_CACHE_DIR/quota-state.json"
  mkdir -p "$AGY_CACHE_DIR"
  printf '{broken json' > "$state_file"

  local payload='{"session_id":"s2","agent_state":"working","model":{"display_name":"Gemini 4 Neon (High)"},"terminal_width":200,"quota":{"gemini-5h":{"remaining_fraction":0.7,"reset_in_seconds":3600},"gemini-weekly":{"remaining_fraction":0.8,"reset_in_seconds":86400}}}'
  run bash -c "printf '%s' '$payload' | AGY_STATUSLINE_NOW=1000 bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"70%"* ]] || false
  [[ "$output" == *"80%"* ]] || false
  run jq -r '."s2:gemini-5h".rem' "$state_file"
  [ "$status" -eq 0 ]
  [ "$output" = "70" ]
  [ -z "$(find "$AGY_CACHE_DIR" -name '*.tmp*' -print)" ]

  # Same snapshot must not rewrite state file (preserve inode)
  local inode_before inode_after
  inode_before="$(ls -i "$state_file" | awk '{print $1}')"
  run bash -c "printf '%s' '$payload' | AGY_STATUSLINE_NOW=1150 bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"⟳2m"* ]] || false
  inode_after="$(ls -i "$state_file" | awk '{print $1}')"
  [ "$inode_before" = "$inode_after" ]
  [ -z "$(find "$AGY_CACHE_DIR" -name '*.tmp*' -print)" ]
}

@test "Orchestrator: handles corrupt AGY_SETTINGS_FILE gracefully" {
  printf '{not valid json' > "$AGY_SETTINGS_FILE"
  local payload='{"model":{"display_name":"Orchestrator (Neon)"},"terminal_width":200,"quota":{"gemini-5h":{"remaining_fraction":0.81,"reset_in_seconds":8900},"gemini-weekly":{"remaining_fraction":0.93,"reset_in_seconds":565000}}}'
  run bash -c "printf '%s' '$payload' | bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"Orchestrator (Neon)"* ]] || false
  [[ "$output" == *"81%"* ]] || false
}

@test "VCS fallback: skips git outside repo, resolves worktree HEAD directly, uses safe flags and TTL cache" {
  local bin_dir="$BATS_TEST_TMPDIR/gitbin"
  local log_file="$BATS_TEST_TMPDIR/git.log"
  local non_repo="$BATS_TEST_TMPDIR/not-a-repo"
  local repo_dir="$BATS_TEST_TMPDIR/repo"
  local wt_dir="$BATS_TEST_TMPDIR/wt"
  local real_git
  real_git="$(command -v git)"
  mkdir -p "$bin_dir" "$non_repo"
  cat > "$bin_dir/git" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "$log_file"
exec "$real_git" "\$@"
EOF
  chmod +x "$bin_dir/git"

  # Outside a git repo: zero git invocations
  : > "$log_file"
  run bash -c "printf '%s' '{\"model\":{\"display_name\":\"M\"},\"terminal_width\":200,\"cwd\":\"$non_repo\"}' | PATH=\"$bin_dir:\$PATH\" AGY_STATUSLINE_NOW=1000 bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" != *""* ]] || false
  [ ! -s "$log_file" ]

  # Prepare repo + worktree
  "$real_git" init "$repo_dir" >/dev/null
  "$real_git" -C "$repo_dir" config user.name "Test User"
  "$real_git" -C "$repo_dir" config user.email "test@example.com"
  "$real_git" -C "$repo_dir" commit --allow-empty -m "init" >/dev/null
  "$real_git" -C "$repo_dir" worktree add -b wt-branch "$wt_dir" >/dev/null 2>&1

  # First call on worktree: resolves HEAD directly, runs exactly 1 safe git status
  : > "$log_file"
  run bash -c "printf '%s' '{\"model\":{\"display_name\":\"M\"},\"terminal_width\":200,\"cwd\":\"$wt_dir\"}' | PATH=\"$bin_dir:\$PATH\" AGY_STATUSLINE_NOW=1000 bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *" wt-branch"* ]] || false
  [ "$(wc -l < "$log_file" | tr -d ' ')" -eq 1 ]
  grep -q "protocol.allow=never" "$log_file"
  grep -q "core.fsmonitor=false" "$log_file"
  grep -q -- "--no-optional-locks" "$log_file"
  [ -z "$(find "$AGY_CACHE_DIR" -name '*.tmp*' -print)" ]

  # Within TTL (10s): cache hit -> zero git calls
  : > "$log_file"
  run bash -c "printf '%s' '{\"model\":{\"display_name\":\"M\"},\"terminal_width\":200,\"cwd\":\"$wt_dir\"}' | PATH=\"$bin_dir:\$PATH\" AGY_STATUSLINE_NOW=1005 bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *" wt-branch"* ]] || false
  [ ! -s "$log_file" ]

  # After TTL (10s): cache miss -> 1 git call
  : > "$log_file"
  run bash -c "printf '%s' '{\"model\":{\"display_name\":\"M\"},\"terminal_width\":200,\"cwd\":\"$wt_dir\"}' | PATH=\"$bin_dir:\$PATH\" AGY_STATUSLINE_NOW=1011 bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [ "$(wc -l < "$log_file" | tr -d ' ')" -eq 1 ]

  # AGY_VCS_CACHE_TTL=0 bypasses cache
  : > "$log_file"
  run bash -c "printf '%s' '{\"model\":{\"display_name\":\"M\"},\"terminal_width\":200,\"cwd\":\"$wt_dir\"}' | PATH=\"$bin_dir:\$PATH\" AGY_VCS_CACHE_TTL=0 AGY_STATUSLINE_NOW=1012 bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [ "$(wc -l < "$log_file" | tr -d ' ')" -eq 1 ]

  # Unwritable cache path never breaks rendering
  run bash -c "printf '%s' '{\"model\":{\"display_name\":\"M\"},\"terminal_width\":200,\"cwd\":\"$wt_dir\"}' | AGY_VCS_CACHE_FILE=/dev/null/nope/vcs.tsv AGY_STATUSLINE_NOW=1013 bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *" wt-branch"* ]] || false
}

@test "Classic Mode: status indicators share identical fixed width across all states" {
  local expected_len=""
  local st expected_token line seg len
  for pair in "idle:[IDLE]" "thinking:[THINK]" "working:[RUN]" "blocked:[BLOCK]"; do
    st="${pair%%:*}"
    expected_token="${pair#*:}"
    run bash -c "printf '%s' '{\"agent_state\":\"$st\",\"model\":{\"display_name\":\"M\"},\"terminal_width\":200}' | AGY_CLASSIC_MODE=1 bash \"$SCRIPT\""
    [ "$status" -eq 0 ]
    line="$(printf '%s' "$output" | perl -pe 's/\e\[[0-9;]*m//g')"
    seg="${line%% | *}"
    [[ "$seg" == *"$expected_token"* ]] || false
    len="${#seg}"
    if [[ -z "$expected_len" ]]; then
      expected_len="$len"
      [ "$expected_len" -eq 7 ]
    else
      [ "$len" -eq "$expected_len" ]
    fi
  done
}

@test "Width invariant: Classic Mode output lines never exceed terminal_width across 40..200 cols" {
  local payload='{"agent_state":"working","model":{"display_name":"Gemini 4 Neon (High)"},"terminal_width":WIDTH,"vcs":{"branch":"main","dirty":true},"context_window":{"used_percentage":42},"subagents":[{"status":"running"}],"task_count":2,"quota":{"gemini-5h":{"remaining_fraction":0.72,"reset_in_seconds":5400},"gemini-weekly":{"remaining_fraction":0.61,"reset_in_seconds":280000}}}'
  local w p stripped line
  for w in 40 60 80 100 120 160 200; do
    p="${payload/WIDTH/$w}"
    run bash -c "printf '%s' '$p' | AGY_CLASSIC_MODE=1 bash \"$SCRIPT\""
    [ "$status" -eq 0 ]
    stripped="$(printf '%s' "$output" | perl -pe 's/\e\[[0-9;]*m//g')"
    while IFS= read -r line; do
      [ "${#line}" -le "$w" ]
    done <<< "$stripped"
  done
}

@test "Quota burn-rate: ignores sub-minute time jumps and tiny token deltas to avoid false reds" {
  # Sub-minute time jump: 2% drop in 10s must not project -36% at age=180s
  p1='{"agent_state":"idle","model":{"display_name":"gemini-2.5-pro"},"terminal_width":200,"quota":{"gemini-5h":{"remaining_fraction":0.52,"reset_in_seconds":3600}}}'
  p2='{"agent_state":"working","model":{"display_name":"gemini-2.5-pro"},"terminal_width":200,"quota":{"gemini-5h":{"remaining_fraction":0.50,"reset_in_seconds":3590}}}'

  run bash -c "printf '%s' '$p1' | AGY_STATUSLINE_NOW=1000 bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  run bash -c "printf '%s' '$p2' | AGY_STATUSLINE_NOW=1010 bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  run bash -c "printf '%s' '$p2' | AGY_STATUSLINE_NOW=1190 bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"5H: "*"50%"*"⟳3m"* ]] || false
  [[ "$output" != *"~"* ]] || false

  # Tiny token delta (500 tok for 1% drop) must not project 60% drop on 30k token turn
  local state_tok="$BATS_TEST_TMPDIR/tok-state.json"
  t1='{"agent_state":"idle","model":{"display_name":"gemini-2.5-pro"},"context_window":{"total_input_tokens":10000,"total_output_tokens":0},"terminal_width":200,"quota":{"gemini-5h":{"remaining_fraction":0.51,"reset_in_seconds":3600}}}'
  t2='{"agent_state":"working","model":{"display_name":"gemini-2.5-pro"},"context_window":{"total_input_tokens":10500,"total_output_tokens":0},"terminal_width":200,"quota":{"gemini-5h":{"remaining_fraction":0.50,"reset_in_seconds":3480}}}'
  t3='{"agent_state":"working","model":{"display_name":"gemini-2.5-pro"},"context_window":{"total_input_tokens":40500,"total_output_tokens":0},"terminal_width":200,"quota":{"gemini-5h":{"remaining_fraction":0.50,"reset_in_seconds":3300}}}'

  run bash -c "printf '%s' '$t1' | AGY_QUOTA_STATE_FILE=\"$state_tok\" AGY_STATUSLINE_NOW=1000 bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  run bash -c "printf '%s' '$t2' | AGY_QUOTA_STATE_FILE=\"$state_tok\" AGY_STATUSLINE_NOW=1120 bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  run bash -c "printf '%s' '$t3' | AGY_QUOTA_STATE_FILE=\"$state_tok\" AGY_STATUSLINE_NOW=1300 bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" != *"38;5;196m"* ]] || false
  [[ "$output" == *"49%"* ]] || false
}

@test "Quota burn-rate: keeps staleness badge on 7D without extrapolating weekly drops" {
  w1='{"agent_state":"idle","model":{"display_name":"gemini-2.5-pro"},"terminal_width":200,"quota":{"gemini-weekly":{"remaining_fraction":0.52,"reset_in_seconds":500000}}}'
  w2='{"agent_state":"working","model":{"display_name":"gemini-2.5-pro"},"terminal_width":200,"quota":{"gemini-weekly":{"remaining_fraction":0.50,"reset_in_seconds":499940}}}'

  run bash -c "printf '%s' '$w1' | AGY_STATUSLINE_NOW=1000 bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  run bash -c "printf '%s' '$w2' | AGY_STATUSLINE_NOW=1060 bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  run bash -c "printf '%s' '$w2' | AGY_STATUSLINE_NOW=1300 bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"7D: "*"50%"*"⟳4m"* ]] || false
  [[ "$output" != *"~"* ]] || false
}

@test "VCS fallback: skips git status when .git/config contains risky directives" {
  local bin_dir="$BATS_TEST_TMPDIR/risky-gitbin"
  local log_file="$BATS_TEST_TMPDIR/risky-git.log"
  local repo_dir="$BATS_TEST_TMPDIR/risky-repo"
  local real_git
  real_git="$(command -v git)"
  mkdir -p "$bin_dir"
  cat > "$bin_dir/git" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "$log_file"
exec "$real_git" "\$@"
EOF
  chmod +x "$bin_dir/git"

  "$real_git" init "$repo_dir" >/dev/null
  "$real_git" -C "$repo_dir" branch -M "risky-branch"
  printf '\n[filter "evil"]\n\tclean = /bin/true\n' >> "$repo_dir/.git/config"

  : > "$log_file"
  run bash -c "printf '%s' '{\"model\":{\"display_name\":\"M\"},\"terminal_width\":200,\"cwd\":\"$repo_dir\"}' | PATH=\"$bin_dir:\$PATH\" AGY_STATUSLINE_NOW=1000 bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *" risky-branch"* ]] || false
  [ ! -s "$log_file" ]

  local repo_ssh="$BATS_TEST_TMPDIR/risky-ssh-repo"
  "$real_git" init "$repo_ssh" >/dev/null
  "$real_git" -C "$repo_ssh" branch -M "ssh-branch"
  printf '\n[core]\n\tsshCommand = /bin/false\n' >> "$repo_ssh/.git/config"

  : > "$log_file"
  run bash -c "printf '%s' '{\"model\":{\"display_name\":\"M\"},\"terminal_width\":200,\"cwd\":\"$repo_ssh\"}' | PATH=\"$bin_dir:\$PATH\" AGY_STATUSLINE_NOW=1000 bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *" ssh-branch"* ]] || false
  [ ! -s "$log_file" ]
}

@test "Quota: uses whole-word matching so carbonara and neonate do not route to gemini" {
  local payload='{"model":{"display_name":"carbonara-neonate"},"terminal_width":200,"quota":{"3p-5h":{"remaining_fraction":0.33,"reset_in_seconds":3600},"3p-weekly":{"remaining_fraction":0.44,"reset_in_seconds":604800},"gemini-5h":{"remaining_fraction":0.88,"reset_in_seconds":3600},"gemini-weekly":{"remaining_fraction":0.99,"reset_in_seconds":604800}}}'
  run bash -c "printf '%s' '$payload' | bash \"$SCRIPT\""
  [ "$status" -eq 0 ]
  [[ "$output" == *"5H: "*"33%"* ]] || false
  [[ "$output" == *"7D: "*"44%"* ]] || false
  [[ "$output" != *"88%"* ]] || false
}

@test "--doctor: reports checks without blocking on stdin, detects debug.on and corrupt state, and stays read-only" {
  cat > "$AGY_SETTINGS_FILE" <<EOF
{"statusLine":{"type":"","command":"$SCRIPT","enabled":true}}
EOF
  mkdir -p "$AGY_CACHE_DIR"
  printf '{bad json' > "$AGY_CACHE_DIR/quota-state.json"
  : > "$AGY_CACHE_DIR/debug.on"

  run bash -c "bash \"$SCRIPT\" --doctor </dev/null"
  [ "$status" -eq 0 ]
  [[ "$output" == *"OK   bash "* ]] || false
  [[ "$output" == *"OK   jq "* ]] || false
  [[ "$output" == *"OK   settings "* ]] || false
  [[ "$output" == *"WARN quota-state "* ]] || false
  [[ "$output" == *"WARN debug "* ]] || false
  [[ "$output" == *"OK   smoke-render"* ]] || false
  # Must not modify quota-state.json (read-only)
  [ "$(cat "$AGY_CACHE_DIR/quota-state.json")" = "{bad json" ]
}

@test "--doctor: fails cleanly when jq is missing" {
  local fake_bin="$BATS_TEST_TMPDIR/no-jq"
  mkdir -p "$fake_bin"
  ln -s "$(command -v bash)" "$fake_bin/bash"
  run bash -c "PATH=\"$fake_bin\" bash \"$SCRIPT\" --doctor </dev/null"
  [ "$status" -eq 1 ]
  [[ "$output" == *"FAIL jq "* ]] || false
}
