#!/usr/bin/env bash

set -Eeuo pipefail

# --- 0. Env Defaults ---
AGY_CACHE_DIR="${AGY_CACHE_DIR:-$HOME/.cache/agy-statusline}"
AGY_DEBUG_FILE="${AGY_STATUSLINE_DEBUG_FILE:-$AGY_CACHE_DIR/payloads.jsonl}"
if [[ -n "${AGY_STATUSLINE_DEBUG_FLAG:-}" ]]; then
    AGY_DEBUG_FLAG="$AGY_STATUSLINE_DEBUG_FLAG"
elif [[ "$AGY_DEBUG_FILE" == */* ]]; then
    AGY_DEBUG_FLAG="${AGY_DEBUG_FILE%/*}/debug.on"
else
    AGY_DEBUG_FLAG="debug.on"
fi
AGY_SETTINGS_FILE="${AGY_SETTINGS_FILE:-$HOME/.gemini/antigravity-cli/settings.json}"

# --- 0b. Read-only self-diagnostics (--doctor) ---
run_doctor() {
    local fails=0
    local quota_state_file="${AGY_QUOTA_STATE_FILE:-$AGY_CACHE_DIR/quota-state.json}"
    local vcs_cache_file="${AGY_VCS_CACHE_FILE:-$AGY_CACHE_DIR/vcs-cache.tsv}"
    local jq_ver="" git_ver="" sl_cmd="" sl_enabled="" tmp_cache="" smoke_out="" ms="" t0="" t1=""

    printf "OK   bash %s\n" "${BASH_VERSION:-unknown}"

    if command -v jq >/dev/null 2>&1; then
        jq_ver="$(jq --version 2>/dev/null || printf 'unknown')"
        printf "OK   jq %s\n" "$jq_ver"
    else
        printf "FAIL jq not found (required)\n"
        fails=1
    fi

    if command -v git >/dev/null 2>&1; then
        git_ver="$(git --version 2>/dev/null || printf 'unknown')"
        printf "OK   %s\n" "$git_ver"
    else
        printf "WARN git not found (optional; branch still reads .git/HEAD)\n"
    fi

    if [[ -f "$AGY_SETTINGS_FILE" && "$fails" -eq 0 ]]; then
        if jq -e . "$AGY_SETTINGS_FILE" >/dev/null 2>&1; then
            sl_enabled="$(jq -r '.statusLine.enabled // false' "$AGY_SETTINGS_FILE" 2>/dev/null || printf 'false')"
            sl_cmd="$(jq -r '.statusLine.command // ""' "$AGY_SETTINGS_FILE" 2>/dev/null || true)"
            if [[ "$sl_enabled" == "true" && -n "$sl_cmd" && -x "$sl_cmd" ]]; then
                printf "OK   settings %s (%s)\n" "$AGY_SETTINGS_FILE" "$sl_cmd"
            else
                printf "WARN settings statusLine enabled=%s command=%s\n" "$sl_enabled" "${sl_cmd:-<empty>}"
            fi
        else
            printf "WARN settings invalid JSON: %s\n" "$AGY_SETTINGS_FILE"
        fi
    elif [[ ! -f "$AGY_SETTINGS_FILE" ]]; then
        printf "WARN settings missing: %s\n" "$AGY_SETTINGS_FILE"
    fi

    if [[ -f "$quota_state_file" && "$fails" -eq 0 ]]; then
        if jq -e 'type == "object"' "$quota_state_file" >/dev/null 2>&1; then
            printf "OK   quota-state %s\n" "$quota_state_file"
        else
            printf "WARN quota-state corrupt JSON (auto-recovers on next render): %s\n" "$quota_state_file"
        fi
    else
        printf "OK   quota-state not created yet (%s)\n" "$quota_state_file"
    fi

    if [[ -f "$vcs_cache_file" ]]; then
        local vcs_n=0
        while IFS= read -r _; do vcs_n=$(( vcs_n + 1 )); done < "$vcs_cache_file" 2>/dev/null || true
        printf "OK   vcs-cache %s (%d entries)\n" "$vcs_cache_file" "$vcs_n"
    else
        printf "OK   vcs-cache not created yet (%s)\n" "$vcs_cache_file"
    fi

    if [[ "${AGY_STATUSLINE_DEBUG:-0}" == "1" || -f "$AGY_DEBUG_FLAG" ]]; then
        printf "WARN debug capture active (%s)\n" "$AGY_DEBUG_FILE"
    else
        printf "OK   debug capture off\n"
    fi

    if (( fails == 0 )); then
        tmp_cache="$(mktemp -d 2>/dev/null || true)"
        if command -v perl >/dev/null 2>&1; then
            t0="$(perl -MTime::HiRes=time -e 'printf "%.0f\n", time*1000' 2>/dev/null || true)"
        fi
        smoke_out="$(printf '%s' '{"agent_state":"idle","model":{"display_name":"Gemini Helium (High)"},"terminal_width":160,"vcs":{"branch":"main","dirty":false},"context_window":{"used_percentage":20},"quota":{"gemini-5h":{"remaining_fraction":0.8,"reset_in_seconds":3600},"gemini-weekly":{"remaining_fraction":0.9,"reset_in_seconds":86400}}}' | AGY_CACHE_DIR="${tmp_cache:-/dev/null/nope}" bash "$0" 2>/dev/null || true)"
        if [[ -n "$t0" ]]; then
            t1="$(perl -MTime::HiRes=time -e 'printf "%.0f\n", time*1000' 2>/dev/null || true)"
            if [[ -n "$t1" ]]; then ms=" ($(( t1 - t0 )) ms)"; fi
        fi
        if [[ -n "$tmp_cache" ]]; then rm -rf "$tmp_cache" 2>/dev/null || true; fi
        if [[ "$smoke_out" == *"Agy CLI"* ]]; then
            printf "OK   smoke-render%s\n" "$ms"
        else
            printf "FAIL smoke-render returned empty or unexpected output\n"
            fails=1
        fi
    fi

    return "$fails"
}

if [[ "${1:-}" == "--doctor" ]]; then
    run_doctor
    exit $?
fi

# --- 1. Dependencies Check ---
if ! command -v jq >/dev/null 2>&1; then
    printf "jq not found\n"
    exit 0
fi

# --- 2. Read JSON payload ---
if ! json_payload=$(cat); then
    exit 0
fi

# Ensure it's not empty
if [[ -z "$json_payload" ]]; then
    exit 0
fi

# --- 2b. Optional payload capture (opt-in via AGY_STATUSLINE_DEBUG=1 or debug.on sentinel) ---
# Appends {ts, payload} as one JSONL line. Failures never affect rendering.

capture_payload() {
    local file="$AGY_DEBUG_FILE"
    local line
    mkdir -p "$(dirname "$file")" 2>/dev/null || return 0
    line=$(printf "%s" "$json_payload" | jq -c --arg ts "$(date -u +%Y-%m-%dT%H:%M:%SZ)" '{ts: $ts, payload: .}' 2>/dev/null) || return 0
    printf "%s\n" "$line" >> "$file" 2>/dev/null || return 0
}

if [[ "${AGY_STATUSLINE_DEBUG:-0}" == "1" || -f "$AGY_DEBUG_FLAG" ]]; then
    capture_payload || true
fi

# --- Helper for atomic file writes (temp + rename, clean up on failure) ---
atomic_write_file() {
    local target="$1"
    local content="$2"
    local dir tmp
    dir="$(dirname "$target")"
    mkdir -p "$dir" 2>/dev/null || return 0
    tmp="${target}.tmp.$$"
    if printf "%s\n" "$content" > "$tmp" 2>/dev/null; then
        mv -f "$tmp" "$target" 2>/dev/null || rm -f "$tmp" 2>/dev/null || true
    else
        rm -f "$tmp" 2>/dev/null || true
    fi
}

# --- 3. Extract JSON Fields & Resolve Quota Buckets (Single-Pass jq) ---
# shellcheck disable=SC2016
JQ_BUCKET_HELPERS='
    def clean: tostring | gsub("[\\r\\n]"; " ");
    def pick_bucket($win; $fam; $exc):
        (.quota // {}) | to_entries
        | map(select(
            (.key | test($win; "i")) and
            (.key | test($fam; "i")) and
            (($exc == "") or ((.key | test($exc; "i")) | not)) and
            (.value.remaining_fraction != null)
          ))
        | first // null;
    def resolve_pair($qmodel):
        if ($qmodel | test("\\bargon\\b"; "i")) then
            (pick_bucket("5h$"; "argon"; "")) as $b5 |
            (pick_bucket("(weekly|7d|wk)$"; "argon"; "")) as $bw |
            if ($b5 == null and $bw == null) then
                [pick_bucket("5h$"; "^gemini"; "argon"), pick_bucket("(weekly|7d|wk)$"; "^gemini"; "argon")]
            elif ($bw == null) then
                [$b5, pick_bucket("(weekly|7d|wk)$"; "^gemini"; "argon")]
            else
                [$b5, $bw]
            end
        elif ($qmodel | test("\\b(gemini|carbon|hydrogen|helium|neon)\\b"; "i")) then
            [pick_bucket("5h$"; "^gemini"; "argon"), pick_bucket("(weekly|7d|wk)$"; "^gemini"; "argon")]
        else
            [pick_bucket("5h$"; "^3p"; "argon|gemini"), pick_bucket("(weekly|7d|wk)$"; "^3p"; "argon|gemini")]
        end;
    def fmt_bucket($b):
        if $b == null then ["", "", "", ""]
        else [
            ($b.key | clean),
            ($b.value.remaining_fraction | tostring),
            (($b.value.remaining_fraction * 100 | floor) | tostring),
            (($b.value.reset_in_seconds // "") | clean)
        ] end;
'

parsed_fields=$(printf "%s" "$json_payload" | jq -r "$JQ_BUCKET_HELPERS"'
    (.agent_state // "idle" | clean) as $agent_state |
    (.model.display_name // "unknown" | clean) as $model |
    (.permission_mode // .cycle_mode // "" | clean) as $perm |
    ((.context_window.used_percentage // 0 | floor) | tostring) as $ctx_pct |
    (.vcs?.branch? // "" | clean) as $git_branch |
    (.vcs?.dirty? // false | tostring) as $git_dirty |
    (.cwd // "" | clean) as $cwd |
    ((.terminal_width // 80) | tostring) as $term_width |
    ((.task_count // 0) | tostring) as $task_count |
    (([.subagents[]? | select(.status == "running" or .status == "active")] | length) | tostring) as $subagent_count |
    (if (.orchestrator? | type) == "object" then (.orchestrator.planner // "" | clean) else "" end) as $orch_planner |
    (if (.orchestrator? | type) == "object" then (.orchestrator.executor // "" | clean) else "" end) as $orch_executor |
    (if (.session_id == null or .session_id == "") then "default" else (.session_id | clean) end) as $session_id |
    ((((.context_window.total_input_tokens // 0) + (.context_window.total_output_tokens // 0)) | floor) | tostring) as $curr_tokens |
    (
        if ($model | test("^orchestrator"; "i")) and ($orch_planner != "") and ($orch_executor != "") then
            if ($perm | ascii_downcase) == "plan" then $orch_planner else $orch_executor end
        else $model end
    ) as $qmodel |
    resolve_pair($qmodel) as $pair |
    fmt_bucket($pair[0]) as $f5 |
    fmt_bucket($pair[1]) as $fw |
    [
        $agent_state, $model, $perm, $ctx_pct, $git_branch, $git_dirty, $cwd,
        $term_width, $task_count, $subagent_count, $orch_planner, $orch_executor,
        $session_id, $curr_tokens,
        $f5[0], $f5[1], $f5[2], $f5[3],
        $fw[0], $fw[1], $fw[2], $fw[3]
    ] | .[]
')

{
    IFS= read -r agent_state || true
    IFS= read -r model || true
    IFS= read -r permission_mode || true
    IFS= read -r ctx_pct || true
    IFS= read -r git_branch || true
    IFS= read -r git_dirty || true
    IFS= read -r cwd || true
    IFS= read -r term_width || true
    IFS= read -r task_count || true
    IFS= read -r subagent_count || true
    IFS= read -r orch_planner || true
    IFS= read -r orch_executor || true
    IFS= read -r session_id || true
    IFS= read -r curr_tokens || true
    IFS= read -r quota_5h_key || true
    IFS= read -r quota_5h_raw || true
    IFS= read -r quota_5h_rem || true
    IFS= read -r quota_5h_rst || true
    IFS= read -r quota_wk_key || true
    IFS= read -r quota_wk_raw || true
    IFS= read -r quota_wk_rem || true
    IFS= read -r quota_wk_rst || true
} <<< "$parsed_fields"

now_ts="${AGY_STATUSLINE_NOW:-$(date +%s)}"

# Walk up from start dir in pure Bash to find .git (dir or worktree file) and read HEAD directly.
find_git_info() {
    local dir="$1"
    local depth=0
    local git_dir=""
    local head_line=""
    local gitdir_line=""

    # Strip trailing slashes (preserve single "/")
    while [[ "$dir" != "/" && "$dir" == */ ]]; do
        dir="${dir%/}"
    done

    while (( depth < 16 )) && [[ -n "$dir" ]]; do
        if [[ -d "$dir/.git" ]]; then
            git_dir="$dir/.git"
            break
        elif [[ -f "$dir/.git" ]]; then
            IFS= read -r gitdir_line < "$dir/.git" || gitdir_line=""
            if [[ "$gitdir_line" =~ ^gitdir:[[:space:]]*(.+)$ ]]; then
                git_dir="${BASH_REMATCH[1]}"
                git_dir="${git_dir%$'\r'}"
                if [[ "$git_dir" != /* ]]; then
                    if [[ "$dir" == "/" ]]; then
                        git_dir="/$git_dir"
                    else
                        git_dir="$dir/$git_dir"
                    fi
                fi
                break
            fi
        fi
        if [[ "$dir" == "/" ]]; then
            break
        fi
        dir="${dir%/*}"
        if [[ -z "$dir" ]]; then dir="/"; fi
        depth=$(( depth + 1 ))
    done

    if [[ -z "$git_dir" || ! -f "$git_dir/HEAD" ]]; then
        return 1
    fi

    IFS= read -r head_line < "$git_dir/HEAD" || return 1
    head_line="${head_line%$'\r'}"
    if [[ "$head_line" == "ref: refs/heads/"* ]]; then
        git_branch="${head_line#ref: refs/heads/}"
    elif [[ "$head_line" == "ref: "* ]]; then
        git_branch="${head_line#ref: }"
    elif [[ -n "$head_line" ]]; then
        git_branch="${head_line:0:7}"
    else
        return 1
    fi
    git_root="$dir"
    found_git_dir="$git_dir"
    return 0
}

# Skip invoking git status if repo config contains hooks/filters/includes/remote directives.
git_config_is_unsafe() {
    local gdir="$1"
    local common_dir commondir_rel
    local unsafe_re='^[[:space:]]*(\[[[:space:]]*(filter|include|includeif|diff)([[:space:]"]|\])|(fsmonitor|promisor|partialclone|sshcommand)[[:space:]]*=)'
    if [[ -f "$gdir/config" ]] && grep -Eiq "$unsafe_re" "$gdir/config" 2>/dev/null; then
        return 0
    fi
    if [[ -f "$gdir/commondir" ]]; then
        IFS= read -r commondir_rel < "$gdir/commondir" || commondir_rel=""
        commondir_rel="${commondir_rel%$'\r'}"
        if [[ -n "$commondir_rel" ]]; then
            if [[ "$commondir_rel" == /* ]]; then
                common_dir="$commondir_rel"
            else
                common_dir="$gdir/$commondir_rel"
            fi
            if [[ -f "$common_dir/config" ]] && grep -Eiq "$unsafe_re" "$common_dir/config" 2>/dev/null; then
                return 0
            fi
        fi
    fi
    return 1
}

get_git_dirty_cached() {
    local repo_root="$1"
    local gdir="$2"
    local cache_file="${AGY_VCS_CACHE_FILE:-$AGY_CACHE_DIR/vcs-cache.tsv}"
    local cache_ttl="${AGY_VCS_CACHE_TTL:-10}"
    local use_cache=0
    local cached_lines=""
    local c_ts c_dirty c_root age
    local kept_lines=""
    local kept_count=0
    local dirty_val="false"

    if git_config_is_unsafe "$gdir"; then
        git_dirty="false"
        return 0
    fi

    if [[ "$cache_ttl" =~ ^[0-9]+$ ]] && (( cache_ttl > 0 )) && [[ "$now_ts" =~ ^[0-9]+$ ]]; then
        use_cache=1
    fi

    if (( use_cache == 1 )) && [[ -f "$cache_file" ]]; then
        while IFS=$'\t' read -r c_ts c_dirty c_root; do
            if [[ -z "$c_root" || ! "$c_ts" =~ ^[0-9]+$ ]]; then
                continue
            fi
            if [[ "$c_root" == "$repo_root" ]]; then
                age=$(( now_ts - c_ts ))
                if (( age >= 0 && age < cache_ttl )) && [[ "$c_dirty" == "true" || "$c_dirty" == "false" ]]; then
                    git_dirty="$c_dirty"
                    return 0
                fi
                continue
            fi
            if (( kept_count < 19 )); then
                if [[ -n "$kept_lines" ]]; then
                    kept_lines+=$'\n'
                fi
                kept_lines+="${c_ts}"$'\t'"${c_dirty}"$'\t'"${c_root}"
                kept_count=$(( kept_count + 1 ))
            fi
        done < "$cache_file" 2>/dev/null || true
    fi

    if [[ -n "$(git -C "$repo_root" -c protocol.allow=never -c core.fsmonitor=false --no-optional-locks status --porcelain -uno 2>/dev/null)" ]]; then
        dirty_val="true"
    fi
    git_dirty="$dirty_val"

    if (( use_cache == 1 )); then
        cached_lines="${now_ts}"$'\t'"${dirty_val}"$'\t'"${repo_root}"
        if [[ -n "$kept_lines" ]]; then
            cached_lines+=$'\n'"$kept_lines"
        fi
        atomic_write_file "$cache_file" "$cached_lines"
    fi
}

git_root=""
found_git_dir=""
if [[ -z "$git_branch" && -n "$cwd" ]]; then
    if find_git_info "$cwd"; then
        get_git_dirty_cached "$git_root" "$found_git_dir"
    fi
fi

shorten_orch_model() {
    local m="$1"
    local nocase_set=0
    if shopt -q nocasematch; then
        nocase_set=1
    else
        shopt -s nocasematch
    fi
    if [[ "$m" =~ ^(Gemini\ 4|Gemini|Claude)[[:space:]]+(.+)$ ]]; then
        m="${BASH_REMATCH[2]}"
    fi
    if [[ "$m" =~ ^(.*)\(Medium\)(.*)$ ]]; then
        m="${BASH_REMATCH[1]}(Med)${BASH_REMATCH[2]}"
    fi
    if (( nocase_set == 0 )); then
        shopt -u nocasematch
    fi
    printf "%s" "$m"
}

quota_model="$model"
if [[ "$model" =~ ^[Oo]rchestrator ]]; then
    # Fill only missing roles from AGY_SETTINGS_FILE; tolerate missing/corrupt settings.
    if [[ ( -z "$orch_planner" || -z "$orch_executor" ) && -f "$AGY_SETTINGS_FILE" ]]; then
        settings_roles=$(jq -r '
            def clean: tostring | gsub("[\\r\\n]"; " ");
            if (.orchestrator? | type) == "object" then
                (.orchestrator.planner // "" | clean),
                (.orchestrator.executor // "" | clean)
            else empty end
        ' "$AGY_SETTINGS_FILE" 2>/dev/null || true)
        if [[ -n "$settings_roles" ]]; then
            s_planner=""
            s_executor=""
            {
                IFS= read -r s_planner || true
                IFS= read -r s_executor || true
            } <<< "$settings_roles"
            if [[ -z "$orch_planner" ]]; then orch_planner="$s_planner"; fi
            if [[ -z "$orch_executor" ]]; then orch_executor="$s_executor"; fi
        fi
    fi
    if [[ -n "$orch_planner" && -n "$orch_executor" ]]; then
        orig_model="$model"
        orch_arrow="→"
        if [[ "${AGY_CLASSIC_MODE:-0}" == "1" ]]; then
            orch_arrow="->"
        fi
        model="Orch: $(shorten_orch_model "$orch_planner") ${orch_arrow} $(shorten_orch_model "$orch_executor")"
        permission_mode_lc=$(printf "%s" "$permission_mode" | tr '[:upper:]' '[:lower:]')
        if [[ "$permission_mode_lc" == "plan" ]]; then
            quota_model="$orch_planner"
        else
            quota_model="$orch_executor"
        fi
        # Re-resolve quota buckets only when settings changed the active quota model.
        if [[ "$quota_model" != "$orig_model" && -f "$AGY_SETTINGS_FILE" ]]; then
            resolved_orch_buckets=$(printf "%s" "$json_payload" | jq -r --arg qmodel "$quota_model" "$JQ_BUCKET_HELPERS"'
                resolve_pair($qmodel) as $pair |
                (fmt_bucket($pair[0]) + fmt_bucket($pair[1])) | .[]
            ')
            {
                IFS= read -r quota_5h_key || true
                IFS= read -r quota_5h_raw || true
                IFS= read -r quota_5h_rem || true
                IFS= read -r quota_5h_rst || true
                IFS= read -r quota_wk_key || true
                IFS= read -r quota_wk_raw || true
                IFS= read -r quota_wk_rem || true
                IFS= read -r quota_wk_rst || true
            } <<< "$resolved_orch_buckets"
        fi
    fi
fi

stale_threshold="${AGY_QUOTA_STALE_SECONDS:-120}"
quota_state_file="${AGY_QUOTA_STATE_FILE:-$AGY_CACHE_DIR/quota-state.json}"

is_active_turn=0
case "$agent_state" in
    thinking|working|running) is_active_turn=1 ;;
esac

quota_5h_age=0
quota_5h_eff="$quota_5h_rem"
quota_5h_proj=0
quota_wk_age=0
quota_wk_eff="$quota_wk_rem"
quota_wk_proj=0

# Track quota snapshot age and project burn rate for both buckets in one jq pass.
if [[ ( -n "$quota_5h_key" || -n "$quota_wk_key" ) && "$now_ts" =~ ^[0-9]+$ ]]; then
    cur_state="{}"
    state_corrupt=0
    if [[ -f "$quota_state_file" ]]; then
        cur_state=$(cat "$quota_state_file" 2>/dev/null || printf "{}")
        if [[ -z "$cur_state" ]]; then
            cur_state="{}"
            state_corrupt=1
        fi
    fi

    run_quota_state_jq() {
        local input_json="$1"
        local force_write="$2"
        printf "%s" "$input_json" | jq -r \
            --arg sid "$session_id" \
            --arg k5 "$quota_5h_key" --arg r5 "$quota_5h_raw" --arg m5 "$quota_5h_rem" \
            --arg kw "$quota_wk_key" --arg rw "$quota_wk_raw" --arg mw "$quota_wk_rem" \
            --argjson now "$now_ts" \
            --argjson tok "${curr_tokens:-0}" \
            --argjson active "$is_active_turn" \
            --argjson stale "$stale_threshold" \
            --argjson force "$force_write" '
            def to_int($v):
                if ($v | type) == "number" then ($v | floor)
                elif ($v | type) == "string" and ($v | test("^[0-9]+$")) then ($v | tonumber)
                else null end;
            def step($state; $key; $raw; $rem_s; $allow_proj):
                if ($key == "" or $raw == "" or $rem_s == "") then
                    { state: $state, changed: false, age: 0, eff: $rem_s, proj: 0 }
                else
                    ($rem_s | tonumber | floor) as $brem |
                    ($sid + ":" + $key) as $skey |
                    ($state[$skey] // null) as $cur |
                    ($cur.raw // "") as $snap_raw |
                    (to_int($cur.ts)) as $snap_ts |
                    (if ($snap_raw == "" or $snap_raw != $raw or $snap_ts == null) then true else false end) as $upd |
                    (
                        if $upd then
                            {
                                raw: $raw,
                                rem: $brem,
                                ts: $now,
                                tokens: $tok,
                                prev_raw: ($cur.raw // null),
                                prev_rem: ($cur.rem // null),
                                prev_ts: ($cur.ts // null),
                                prev_tokens: ($cur.tokens // 0)
                            }
                        else $cur end
                    ) as $entry |
                    (if ($now - (to_int($entry.ts) // $now)) < 0 then 0 else ($now - (to_int($entry.ts) // $now)) end) as $age |
                    (to_int($entry.prev_rem)) as $prem |
                    (to_int($entry.prev_ts)) as $pts |
                    (to_int($entry.ts)) as $ets |
                    (to_int($entry.prev_tokens) // 0) as $ptok |
                    (to_int($entry.tokens) // 0) as $etok |
                    (
                        if ($allow_proj == 1 and $active == 1 and $age >= $stale and $prem != null and $pts != null and $ets != null and $prem > $brem and $ets > $pts) then
                            ($prem - $brem) as $drem |
                            ($ets - $pts) as $dts |
                            (if $dts >= 60 then ((($drem * $age) / $dts) | floor) else 0 end) as $dt |
                            (if (($etok - $ptok) >= 5000 and $tok > $etok) then ((($drem * ($tok - $etok)) / ($etok - $ptok)) | floor) else 0 end) as $dk |
                            (if $dk > $dt then $dk else $dt end) as $drop |
                            if $drop > 0 then
                                { eff: (if ($brem - $drop) < 0 then 0 else ($brem - $drop) end), proj: 1 }
                            else { eff: $brem, proj: 0 } end
                        else { eff: $brem, proj: 0 } end
                    ) as $p |
                    {
                        state: (if $upd then ($state + {($skey): $entry}) else $state end),
                        changed: $upd,
                        age: $age,
                        eff: ($p.eff | tostring),
                        proj: $p.proj
                    }
                end;

            (if type == "object" then . else {} end) as $base |
            step($base; $k5; $r5; $m5; 1) as $s5 |
            step($s5.state; $kw; $rw; $mw; 0) as $sw |
            ($s5.changed or $sw.changed or ($force == 1) or (type != "object")) as $dirty |
            ($s5.age | tostring),
            $s5.eff,
            ($s5.proj | tostring),
            ($sw.age | tostring),
            $sw.eff,
            ($sw.proj | tostring),
            (if $dirty then "1" else "0" end),
            (if $dirty then ($sw.state | tojson) else empty end)
        ' 2>/dev/null
    }

    if ! state_out=$(run_quota_state_jq "$cur_state" "$state_corrupt"); then
        state_out=$(run_quota_state_jq "{}" "1" || true)
    fi

    if [[ -n "$state_out" ]]; then
        state_dirty=0
        new_state_json=""
        {
            IFS= read -r quota_5h_age || true
            IFS= read -r quota_5h_eff || true
            IFS= read -r quota_5h_proj || true
            IFS= read -r quota_wk_age || true
            IFS= read -r quota_wk_eff || true
            IFS= read -r quota_wk_proj || true
            IFS= read -r state_dirty || true
            IFS= read -r new_state_json || true
        } <<< "$state_out"
        if [[ "$state_dirty" == "1" && -n "$new_state_json" ]]; then
            atomic_write_file "$quota_state_file" "$new_state_json"
        fi
    fi
fi

# --- 4. Theming & Colors ---
C_RESET="\e[0m"

# Pastel TrueColors
C_FG_READY="\e[38;2;183;204;133m"
C_FG_THINKING="\e[38;2;229;192;123m"
C_FG_WORKING="\e[38;2;97;175;239m"
C_FG_AGY="\e[38;2;198;120;221m"

# Status & Base
C_FG_GRAY="\e[38;5;245m"
C_FG_WARN="\e[38;5;214m"
C_FG_CRIT="\e[38;5;196m"

# Separator for simple whitespace design
DIV=" | "

# --- Helper to draw a small progress bar ---
draw_bar() {
    local pct="$1"
    local size="$2"
    local filled=$(( pct * size / 100 ))
    local bar=""
    for (( i=0; i<size; i++ )); do
        if (( i < filled )); then
            bar+="█"
        else
            bar+="░"
        fi
    done
    printf "%s" "$bar"
}

# --- Helper to format reset time ---
format_reset() {
    local sec="$1"
    if [[ -z "$sec" || ! "$sec" =~ ^[0-9]+$ || "$sec" -le 0 ]]; then
        return
    fi
    local d=$(( sec / 86400 ))
    local rem=$(( sec % 86400 ))
    local h=$(( rem / 3600 ))
    rem=$(( rem % 3600 ))
    local m=$(( rem / 60 ))
    if (( d > 0 )); then
        if (( h > 0 )); then
            printf "%dd %dh" "$d" "$h"
        else
            printf "%dd" "$d"
        fi
    elif (( h > 0 )); then
        if (( m > 0 )); then
            printf "%dh %dm" "$h" "$m"
        else
            printf "%dh" "$h"
        fi
    elif (( m > 0 )); then
        printf "%dm" "$m"
    else
        printf "<1m"
    fi
}

# --- 5. Icon Definitions (Classic Mode Support) ---
if [[ "${AGY_CLASSIC_MODE:-0}" == "1" ]]; then
    ICON_STATUS_IDLE="[IDLE] "
    ICON_STATUS_THINKING="[THINK]"
    ICON_STATUS_WORKING="[RUN]  "
    ICON_STATUS_BLOCKED="[BLOCK]"
    ICON_MODEL="[MDL]"
    ICON_GIT_BRANCH="[GIT]"
    ICON_GIT_DIRTY="*"
    ICON_CTX="[CTX]"
    ICON_SUBAGENTS="[SUB]"
    ICON_TASKS="[TSK]"
    ICON_QUOTA_RESET=" "
    ICON_QUOTA_STALE="~"
else
    ICON_STATUS_IDLE=""
    ICON_STATUS_THINKING="󰟷"
    ICON_STATUS_WORKING=""
    ICON_STATUS_BLOCKED=""
    ICON_MODEL="󰚩"
    ICON_GIT_BRANCH=""
    ICON_GIT_DIRTY=""
    ICON_CTX="󰘦"
    ICON_SUBAGENTS="󱙺"
    ICON_TASKS="󰦕"
    ICON_QUOTA_RESET="󱎫"
    ICON_QUOTA_STALE="⟳"
fi

# --- 6. Segment Assembly & Line Packing ---

declare -a SEG_CONTENT

# 1. Status Indicator
status_icon=""
case "$agent_state" in
  idle|ready)
    status_icon="${C_FG_READY}${ICON_STATUS_IDLE}${C_RESET}"
    ;;
  thinking)
    status_icon="${C_FG_THINKING}${ICON_STATUS_THINKING}${C_RESET}"
    ;;
  working|running)
    status_icon="${C_FG_WORKING}${ICON_STATUS_WORKING}${C_RESET}"
    ;;
  blocked)
    status_icon="${C_FG_CRIT}${ICON_STATUS_BLOCKED}${C_RESET}"
    ;;
  *)
    status_icon="${C_FG_GRAY}${ICON_STATUS_IDLE}${C_RESET}"
    ;;
esac
SEG_CONTENT+=("$status_icon")

# 2. App Name
SEG_CONTENT+=("${C_FG_AGY}Agy CLI${C_RESET}")

# 3. Model
SEG_CONTENT+=("${C_FG_WORKING}${ICON_MODEL} ${model}${C_RESET}")

# 4. Git
if [[ -n "$git_branch" && "$git_branch" != "null" ]]; then
    if [[ "$git_dirty" == "true" ]]; then
        SEG_CONTENT+=("${C_FG_GRAY}${ICON_GIT_BRANCH} ${git_branch} ${C_FG_WARN}${ICON_GIT_DIRTY}${C_RESET}")
    else
        SEG_CONTENT+=("${C_FG_GRAY}${ICON_GIT_BRANCH} ${git_branch}${C_RESET}")
    fi
fi

# 5. Context
ctx_color="${C_FG_GRAY}"
if (( ctx_pct >= 90 )); then
    ctx_color="${C_FG_CRIT}"
elif (( ctx_pct >= 75 )); then
    ctx_color="${C_FG_WARN}"
fi
ctx_bar="$(draw_bar "$ctx_pct" 5)"
SEG_CONTENT+=("${C_FG_GRAY}${ICON_CTX}: ${ctx_color}${ctx_bar} ${ctx_pct}%${C_RESET}")

# 6. Workers (Subagents & Tasks)
if (( subagent_count > 0 || task_count > 0 )); then
    workers_content=""
    if (( subagent_count > 0 )); then
        workers_content+="${ICON_SUBAGENTS} ${subagent_count}"
    fi
    if (( task_count > 0 )); then
        if [[ -n "$workers_content" ]]; then workers_content+=" "; fi
        workers_content+="${ICON_TASKS} ${task_count}"
    fi
    SEG_CONTENT+=("${C_FG_THINKING}${workers_content}${C_RESET}")
fi

# 7. Quota 5H
if [[ -n "$quota_5h_rem" ]]; then
    q5h_val="${quota_5h_eff:-$quota_5h_rem}"
    q5h_prefix=""
    if (( quota_5h_proj == 1 )); then q5h_prefix="~"; fi
    q5h_color="${C_FG_READY}"
    if (( q5h_val <= 15 )); then q5h_color="${C_FG_CRIT}"
    elif (( q5h_val <= 40 )); then q5h_color="${C_FG_WARN}"
    fi
    q5_content="${C_FG_GRAY}5H: ${q5h_color}${q5h_prefix}${q5h_val}%${C_RESET}"
    if (( is_active_turn == 1 && quota_5h_age >= stale_threshold )); then
        stale_fmt=$(format_reset "$quota_5h_age")
        if [[ -n "$stale_fmt" ]]; then q5_content+="${C_FG_WARN} ${ICON_QUOTA_STALE}${stale_fmt}${C_RESET}"; fi
    fi
    rst_fmt=$(format_reset "$quota_5h_rst")
    if [[ -n "$rst_fmt" ]]; then q5_content+="${C_FG_GRAY} ${ICON_QUOTA_RESET} ${rst_fmt}${C_RESET}"; fi
    SEG_CONTENT+=("$q5_content")
elif [[ -n "$quota_wk_rem" ]]; then
    SEG_CONTENT+=("${C_FG_GRAY}5H: N/A${C_RESET}")
fi

# 8. Quota 7D
if [[ -n "$quota_wk_rem" ]]; then
    qwk_val="${quota_wk_eff:-$quota_wk_rem}"
    qwk_prefix=""
    if (( quota_wk_proj == 1 )); then qwk_prefix="~"; fi
    qwk_color="${C_FG_READY}"
    if (( qwk_val <= 15 )); then qwk_color="${C_FG_CRIT}"
    elif (( qwk_val <= 40 )); then qwk_color="${C_FG_WARN}"
    fi
    qwk_content="${C_FG_GRAY}7D: ${qwk_color}${qwk_prefix}${qwk_val}%${C_RESET}"
    if (( is_active_turn == 1 && quota_wk_age >= stale_threshold )); then
        stale_fmt=$(format_reset "$quota_wk_age")
        if [[ -n "$stale_fmt" ]]; then qwk_content+="${C_FG_WARN} ${ICON_QUOTA_STALE}${stale_fmt}${C_RESET}"; fi
    fi
    rst_fmt=$(format_reset "$quota_wk_rst")
    if [[ -n "$rst_fmt" ]]; then qwk_content+="${C_FG_GRAY} ${ICON_QUOTA_RESET} ${rst_fmt}${C_RESET}"; fi
    SEG_CONTENT+=("$qwk_content")
fi

# 8. Quota N/A fallback
if [[ -z "$quota_5h_rem" && -z "$quota_wk_rem" ]]; then
    SEG_CONTENT+=("${C_FG_GRAY}N/A${C_RESET}")
fi

# Dynamic Line Wrapping Logic

get_visible_length() {
    local extglob_set=0
    if shopt -q extglob; then
        extglob_set=1
    else
        shopt -s extglob
    fi
    # Strip ANSI escape sequences to compute length
    local s="${1//\\e\[*([0-9;])m/}"
    if (( extglob_set == 0 )); then
        shopt -u extglob
    fi
    REPLY="${#s}"
}

OUT=""
CURRENT_LEN=0

# Plain text divider length
get_visible_length "${C_FG_GRAY}${DIV}${C_RESET}"
DIV_LEN=$REPLY

for i in "${!SEG_CONTENT[@]}"; do
    content="${SEG_CONTENT[$i]}"
    
    get_visible_length "$content"
    seg_vis_len=$REPLY
    
    if (( CURRENT_LEN == 0 )); then
        # Start of line
        OUT+="${content}"
        CURRENT_LEN=$(( seg_vis_len ))
    else
        # If adding divider + content exceeds width, wrap to new line
        if (( CURRENT_LEN + DIV_LEN + seg_vis_len > term_width )); then
            OUT+="\n${content}"
            CURRENT_LEN=$(( seg_vis_len ))
        else
            OUT+="${C_FG_GRAY}${DIV}${C_RESET}${content}"
            CURRENT_LEN=$(( CURRENT_LEN + DIV_LEN + seg_vis_len ))
        fi
    fi
done

printf "%b\n" "$OUT"
