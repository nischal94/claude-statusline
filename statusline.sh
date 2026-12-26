#!/bin/bash
set -f

input=$(cat)

if [ -z "$input" ]; then
    printf "Claude"
    exit 0
fi

# ── Colors ──────────────────────────────────────────────
blue='\033[38;2;0;153;255m'
orange='\033[38;2;255;176;85m'
green='\033[38;2;0;175;80m'
cyan='\033[38;2;86;182;194m'
red='\033[38;2;255;85;85m'
yellow='\033[38;2;230;200;0m'
white='\033[38;2;220;220;220m'
magenta='\033[38;2;180;140;255m'
dim='\033[2m'
reset='\033[0m'

sep=" ${dim}│${reset} "

# ── Helpers ─────────────────────────────────────────────
format_tokens() {
    local num=$1
    if [ "$num" -ge 1000000 ]; then
        awk "BEGIN {printf \"%.1fm\", $num / 1000000}"
    elif [ "$num" -ge 1000 ]; then
        awk "BEGIN {printf \"%.0fk\", $num / 1000}"
    else
        printf "%d" "$num"
    fi
}

color_for_pct() {
    local pct=$1
    if [ "$pct" -ge 90 ]; then printf "$red"
    elif [ "$pct" -ge 70 ]; then printf "$yellow"
    elif [ "$pct" -ge 50 ]; then printf "$orange"
    else printf "$green"
    fi
}

color_for_current() {
    local pct=$1
    if [ "$pct" -ge 90 ]; then printf "$red"
    elif [ "$pct" -ge 80 ]; then printf "$yellow"
    else printf "$green"
    fi
}

color_for_weekly() {
    local pct=$1
    if [ "$pct" -ge 90 ]; then printf "$red"
    elif [ "$pct" -ge 50 ]; then printf "$yellow"
    else printf "$green"
    fi
}

build_bar() {
    local pct=$1
    local width=$2
    local color_fn=${3:-color_for_pct}
    [ "$pct" -lt 0 ] 2>/dev/null && pct=0
    [ "$pct" -gt 100 ] 2>/dev/null && pct=100

    local filled=$(( pct * width / 100 ))
    local empty=$(( width - filled ))
    local bar_color
    bar_color=$($color_fn "$pct")

    local filled_str="" empty_str=""
    for ((i=0; i<filled; i++)); do filled_str+="●"; done
    for ((i=0; i<empty; i++)); do empty_str+="○"; done

    printf "${bar_color}${filled_str}${dim}${empty_str}${reset}"
}

iso_to_epoch() {
    local iso_str="$1"

    local epoch
    epoch=$(date -d "${iso_str}" +%s 2>/dev/null)
    if [ -n "$epoch" ]; then
        echo "$epoch"
        return 0
    fi

    local stripped="${iso_str%%.*}"
    stripped="${stripped%%Z}"
    stripped="${stripped%%+*}"
    stripped="${stripped%%-[0-9][0-9]:[0-9][0-9]}"

    if [[ "$iso_str" == *"Z"* ]] || [[ "$iso_str" == *"+00:00"* ]] || [[ "$iso_str" == *"-00:00"* ]]; then
        epoch=$(env TZ=UTC date -j -f "%Y-%m-%dT%H:%M:%S" "$stripped" +%s 2>/dev/null)
    else
        epoch=$(date -j -f "%Y-%m-%dT%H:%M:%S" "$stripped" +%s 2>/dev/null)
    fi

    if [ -n "$epoch" ]; then
        echo "$epoch"
        return 0
    fi

    return 1
}

format_reset_time() {
    local iso_str="$1"
    local style="$2"
    [ -z "$iso_str" ] || [ "$iso_str" = "null" ] && return

    local epoch
    epoch=$(iso_to_epoch "$iso_str")
    [ -z "$epoch" ] && return

    local result=""
    case "$style" in
        time)
            result=$(date -j -r "$epoch" +"%l:%M%p" 2>/dev/null | sed 's/^ //; s/\.//g' | tr '[:upper:]' '[:lower:]')
            [ -z "$result" ] && result=$(date -d "@$epoch" +"%l:%M%P" 2>/dev/null | sed 's/^ //; s/\.//g')
            ;;
        datetime)
            result=$(date -j -r "$epoch" +"%b %-d, %l:%M%p" 2>/dev/null | sed 's/  / /g; s/^ //; s/\.//g' | tr '[:upper:]' '[:lower:]')
            [ -z "$result" ] && result=$(date -d "@$epoch" +"%b %-d, %l:%M%P" 2>/dev/null | sed 's/  / /g; s/^ //; s/\.//g')
            ;;
        *)
            result=$(date -j -r "$epoch" +"%b %-d" 2>/dev/null | tr '[:upper:]' '[:lower:]')
            [ -z "$result" ] && result=$(date -d "@$epoch" +"%b %-d" 2>/dev/null)
            ;;
    esac
    printf "%s" "$result"
}

format_countdown() {
    local iso_str="$1"
    [ -z "$iso_str" ] || [ "$iso_str" = "null" ] && return

    local epoch
    epoch=$(iso_to_epoch "$iso_str")
    [ -z "$epoch" ] && return

    local now remaining
    now=$(date +%s)
    remaining=$(( epoch - now ))

    [ "$remaining" -le 0 ] && printf "now" && return

    if [ "$remaining" -ge 86400 ]; then
        printf "%dd%dh" $(( remaining / 86400 )) $(( (remaining % 86400) / 3600 ))
    elif [ "$remaining" -ge 3600 ]; then
        printf "%dh%dm" $(( remaining / 3600 )) $(( (remaining % 3600) / 60 ))
    elif [ "$remaining" -ge 60 ]; then
        printf "%dm" $(( remaining / 60 ))
    else
        printf "%ds" "$remaining"
    fi
}

# ── Project type detection ────────────────────────────────
detect_project_type() {
    local dir="$1"
    if [ -f "$dir/package.json" ]; then
        if grep -q '"next"' "$dir/package.json" 2>/dev/null; then echo "⚡Next.js"
        elif grep -q '"react"' "$dir/package.json" 2>/dev/null; then echo "⚛ React"
        elif grep -q '"vue"' "$dir/package.json" 2>/dev/null; then echo "💚Vue"
        else echo "📦Node"
        fi
    elif [ -f "$dir/pyproject.toml" ] || [ -f "$dir/requirements.txt" ] || [ -f "$dir/setup.py" ]; then echo "🐍Python"
    elif [ -f "$dir/Cargo.toml" ]; then echo "🦀Rust"
    elif [ -f "$dir/go.mod" ]; then echo "🐹Go"
    elif [ -f "$dir/Gemfile" ]; then echo "💎Ruby"
    elif [ -f "$dir/pom.xml" ] || [ -f "$dir/build.gradle" ]; then echo "☕Java"
    elif [ -f "$dir/composer.json" ]; then echo "🐘PHP"
    fi
}

# ── Extract JSON data ───────────────────────────────────
model_name=$(echo "$input" | jq -r '.model.display_name // "Claude"')
model_id=$(echo "$input" | jq -r '.model.id // ""')
output_style=$(echo "$input" | jq -r '.output_style.name // ""')

size=$(echo "$input" | jq -r '.context_window.context_window_size // 200000')
[ "$size" -eq 0 ] 2>/dev/null && size=200000

input_tokens=$(echo "$input" | jq -r '.context_window.current_usage.input_tokens // 0')
output_tokens=$(echo "$input" | jq -r '.context_window.current_usage.output_tokens // 0')
cache_create=$(echo "$input" | jq -r '.context_window.current_usage.cache_creation_input_tokens // 0')
cache_read=$(echo "$input" | jq -r '.context_window.current_usage.cache_read_input_tokens // 0')
current=$(( input_tokens + cache_create + cache_read ))

used_tokens=$(format_tokens $current)
total_tokens=$(format_tokens $size)

if [ "$size" -gt 0 ]; then
    pct_used=$(( current * 100 / size ))
else
    pct_used=0
fi

effort="default"
settings_path="$HOME/.claude/settings.json"
if [ -f "$settings_path" ]; then
    effort=$(jq -r '.effortLevel // "default"' "$settings_path" 2>/dev/null)
fi

# ── LINE 1: Model │ Context % │ Directory (branch) │ Session │ Thinking ──
pct_color=$(color_for_current "$pct_used")
cwd=$(echo "$input" | jq -r '.cwd // ""')
[ -z "$cwd" ] || [ "$cwd" = "null" ] && cwd=$(pwd)
dirname=$(basename "$cwd")

git_branch=""
git_dirty=""
git_ahead_behind=""
git_changes=""
project_type=""
if git -C "$cwd" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    git_branch=$(git -C "$cwd" symbolic-ref --short HEAD 2>/dev/null)
    if [ -n "$(git -C "$cwd" status --porcelain 2>/dev/null)" ]; then
        git_dirty="*"
    fi

    # Ahead/behind remote
    upstream=$(timeout 1 git -C "$cwd" rev-parse --abbrev-ref --symbolic-full-name @{u} 2>/dev/null)
    if [ -n "$upstream" ]; then
        ahead=$(timeout 1 git -C "$cwd" rev-list --count @{u}..HEAD 2>/dev/null || echo "0")
        behind=$(timeout 1 git -C "$cwd" rev-list --count HEAD..@{u} 2>/dev/null || echo "0")
        [ "$ahead" -gt 0 ] 2>/dev/null && git_ahead_behind+="↑${ahead}"
        [ "$behind" -gt 0 ] 2>/dev/null && git_ahead_behind+="↓${behind}"
    fi

    # File change counts
    untracked=$(git -C "$cwd" ls-files --others --exclude-standard 2>/dev/null | wc -l | tr -d ' ')
    staged=$(git -C "$cwd" diff --cached --name-only 2>/dev/null | wc -l | tr -d ' ')
    modified=$(git -C "$cwd" diff --name-only 2>/dev/null | wc -l | tr -d ' ')
    [ "$untracked" -gt 0 ] 2>/dev/null && git_changes+="${red}+${untracked}${reset} "
    [ "$staged" -gt 0 ] 2>/dev/null && git_changes+="${green}✓${staged}${reset} "
    [ "$modified" -gt 0 ] 2>/dev/null && git_changes+="${yellow}~${modified}${reset}"
    git_changes="${git_changes% }"
fi

project_type=$(detect_project_type "$cwd")

session_duration=""
session_start=$(echo "$input" | jq -r '.session.start_time // empty')
if [ -n "$session_start" ] && [ "$session_start" != "null" ]; then
    start_epoch=$(iso_to_epoch "$session_start")
    if [ -n "$start_epoch" ]; then
        now_epoch=$(date +%s)
        elapsed=$(( now_epoch - start_epoch ))
        if [ "$elapsed" -ge 3600 ]; then
            session_duration="$(( elapsed / 3600 ))h$(( (elapsed % 3600) / 60 ))m"
        elif [ "$elapsed" -ge 60 ]; then
            session_duration="$(( elapsed / 60 ))m"
        else
            session_duration="${elapsed}s"
        fi
    fi
fi

line1="${yellow}${model_name}${reset}"
if [ -n "$output_style" ] && [ "$output_style" != "null" ] && [ "$output_style" != "default" ]; then
    line1+=" ${yellow}[${output_style}]${reset}"
fi
ctx_filled=$(( pct_used * 10 / 100 ))
ctx_empty=$(( 10 - ctx_filled ))
ctx_bar=""
for ((i=0; i<ctx_filled; i++)); do ctx_bar+="█"; done
for ((i=0; i<ctx_empty; i++)); do ctx_bar+="░"; done

line1+="${sep}"
line1+="[${pct_color}${ctx_bar}${reset} ${pct_color}${pct_used}%${reset}${dim} / ${reset}${white}${total_tokens}${reset}]"
line1+="${sep}"
line1+="${yellow}${dirname}${reset}"
if [ -n "$project_type" ]; then
    line1+=" ${dim}${project_type}${reset}"
fi
if [ -n "$git_branch" ]; then
    line1+=" ${green}(${git_branch}${red}${git_dirty}${green})${reset}"
    if [ -n "$git_ahead_behind" ]; then
        line1+=" ${white}${git_ahead_behind}${reset}"
    fi
fi
if [ -n "$git_changes" ]; then
    line1+=" $(printf "%b" "$git_changes")"
fi
if [ -n "$session_duration" ]; then
    line1+="${sep}"
    line1+="${dim}⏱ ${reset}${yellow}${session_duration}${reset}"
fi
line1+="${sep}"
case "$effort" in
    high)   line1+="${dim}● ${effort}${reset}" ;;
    medium) line1+="${dim}◑ ${effort}${reset}" ;;
    low)    line1+="${dim}◔ ${effort}${reset}" ;;
    *)      line1+="${dim}◑ ${effort}${reset}" ;;
esac

# Cost estimate
case "$model_id" in
    *"claude-opus-4"*)    ip=15.00; op=75.00;  cp=18.75; rp=1.50 ;;
    *"claude-sonnet-4"*|*"claude-3-7-sonnet"*|*"claude-3-5-sonnet"*)
                          ip=3.00;  op=15.00;  cp=3.75;  rp=0.30 ;;
    *"claude-haiku"*|*"claude-3-5-haiku"*)
                          ip=0.80;  op=4.00;   cp=1.00;  rp=0.08 ;;
    *)                    ip=3.00;  op=15.00;  cp=3.75;  rp=0.30 ;;
esac
cost=$(awk -v it="$input_tokens" -v ot="$output_tokens" -v cc="$cache_create" -v cr="$cache_read" \
           -v ip="$ip" -v op="$op" -v cp="$cp" -v rp="$rp" \
           'BEGIN {
               t = (it*ip + ot*op + cc*cp + cr*rp) / 1000000
               if (t >= 0.01) printf "%.2f", t
               else if (t >= 0.001) printf "%.3f", t
               else printf "%.4f", t
           }')
[ -n "$cost" ] && [ "$cost" != "0.0000" ] && line1+="${sep}${dim}\$${cost}${reset}"

# Plugins and hooks counts
if [ -f "$settings_path" ]; then
    plugin_count=$(jq '[.enabledPlugins // {} | to_entries[] | select(.value == true)] | length' "$settings_path" 2>/dev/null)
    hooks_count=$(jq '[.hooks // {} | to_entries[] | .value[]] | length' "$settings_path" 2>/dev/null)
    [ -n "$plugin_count" ] && [ "$plugin_count" -gt 0 ] 2>/dev/null && line1+="${sep}${yellow}${plugin_count} plugins${reset}"
    [ -n "$hooks_count" ] && [ "$hooks_count" -gt 0 ] 2>/dev/null && line1+="${sep}${yellow}${hooks_count} hooks${reset}"
fi

# ── Cache folder ────────────────────────────────────────
# Per-user, never a shared temp folder: there another process could plant a
# link and make this script overwrite the linked file.
if [ -d "$HOME/Library/Caches" ]; then
    cache_dir="$HOME/Library/Caches/claude-statusline"
else
    cache_dir="${XDG_CACHE_HOME:-$HOME/.cache}/claude-statusline"
fi
mkdir -p "$cache_dir"

# Write a new file and rename it: a rename replaces a link instead of following it.
write_cache() {
    local tmp
    tmp=$(mktemp "$cache_dir/tmp.XXXXXX") || return 1
    printf '%s\n' "$2" > "$tmp" && mv -f "$tmp" "$1" && return 0
    rm -f "$tmp"
    return 1
}

# MCP server count (cached for 5 minutes — claude mcp list checks health)
mcp_cache_file="$cache_dir/mcp-count.txt"
mcp_count=""
needs_mcp_refresh=true
if [ -f "$mcp_cache_file" ]; then
    mcp_mtime=$(stat -f %m "$mcp_cache_file" 2>/dev/null || stat -c %Y "$mcp_cache_file" 2>/dev/null)
    mcp_age=$(( $(date +%s) - mcp_mtime ))
    [ "$mcp_age" -lt 300 ] && needs_mcp_refresh=false && mcp_count=$(cat "$mcp_cache_file" 2>/dev/null)
fi
if $needs_mcp_refresh; then
    mcp_count=$(claude mcp list 2>/dev/null | grep -c "✓\|✗\|!" || echo "0")
    write_cache "$mcp_cache_file" "$mcp_count"
fi
[ -n "$mcp_count" ] && [ "$mcp_count" -gt 0 ] 2>/dev/null && line1+="${sep}${yellow}${mcp_count} mcp${reset}"

# ── OAuth token resolution ──────────────────────────────
get_oauth_token() {
    local token=""

    if [ -n "$CLAUDE_CODE_OAUTH_TOKEN" ]; then
        echo "$CLAUDE_CODE_OAUTH_TOKEN"
        return 0
    fi

    if command -v security >/dev/null 2>&1; then
        local blob
        blob=$(security find-generic-password -s "Claude Code-credentials" -w 2>/dev/null)
        if [ -n "$blob" ]; then
            token=$(echo "$blob" | jq -r '.claudeAiOauth.accessToken // empty' 2>/dev/null)
            if [ -n "$token" ] && [ "$token" != "null" ]; then
                echo "$token"
                return 0
            fi
        fi
    fi

    local creds_file="${HOME}/.claude/.credentials.json"
    if [ -f "$creds_file" ]; then
        token=$(jq -r '.claudeAiOauth.accessToken // empty' "$creds_file" 2>/dev/null)
        if [ -n "$token" ] && [ "$token" != "null" ]; then
            echo "$token"
            return 0
        fi
    fi

    if command -v secret-tool >/dev/null 2>&1; then
        local blob
        blob=$(timeout 2 secret-tool lookup service "Claude Code-credentials" 2>/dev/null)
        if [ -n "$blob" ]; then
            token=$(echo "$blob" | jq -r '.claudeAiOauth.accessToken // empty' 2>/dev/null)
            if [ -n "$token" ] && [ "$token" != "null" ]; then
                echo "$token"
                return 0
            fi
        fi
    fi

    echo ""
}

# ── Fetch usage data (cached) ──────────────────────────
cache_file="$cache_dir/usage.json"
cache_max_age=60

needs_refresh=true
usage_data=""

if [ -f "$cache_file" ]; then
    cache_mtime=$(stat -c %Y "$cache_file" 2>/dev/null || stat -f %m "$cache_file" 2>/dev/null)
    now=$(date +%s)
    cache_age=$(( now - cache_mtime ))
    if [ "$cache_age" -lt "$cache_max_age" ]; then
        needs_refresh=false
        usage_data=$(cat "$cache_file" 2>/dev/null)
    fi
fi

if $needs_refresh; then
    token=$(get_oauth_token)
    if [ -n "$token" ] && [ "$token" != "null" ]; then
        # Pass the token on stdin (-K -) so other processes can't read it from curl's arguments.
        response=$(printf 'header = "Authorization: Bearer %s"\n' "$token" | curl -K - -s --max-time 5 \
            -H "Accept: application/json" \
            -H "Content-Type: application/json" \
            -H "anthropic-beta: oauth-2025-04-20" \
            -H "User-Agent: claude-code/2.1.34" \
            "https://api.anthropic.com/api/oauth/usage" 2>/dev/null)
        if [ -n "$response" ] && echo "$response" | jq -e '.five_hour' >/dev/null 2>&1; then
            usage_data="$response"
            write_cache "$cache_file" "$response"
        fi
    fi
    if [ -z "$usage_data" ] && [ -f "$cache_file" ]; then
        usage_data=$(cat "$cache_file" 2>/dev/null)
    fi
fi

# ── Rate limit lines ────────────────────────────────────
rate_lines=""

if [ -n "$usage_data" ] && echo "$usage_data" | jq -e . >/dev/null 2>&1; then
    bar_width=10

    five_hour_pct=$(echo "$usage_data" | jq -r '.five_hour.utilization // 0' | awk '{printf "%.0f", $1}')
    five_hour_reset_iso=$(echo "$usage_data" | jq -r '.five_hour.resets_at // empty')
    five_hour_reset=$(format_countdown "$five_hour_reset_iso")
    five_hour_bar=$(build_bar "$five_hour_pct" "$bar_width" "color_for_current")
    five_hour_pct_color=$(color_for_current "$five_hour_pct")
    five_hour_pct_fmt=$(printf "%3d" "$five_hour_pct")

    rate_lines+="${white}current${reset} ${five_hour_bar} ${five_hour_pct_color}${five_hour_pct_fmt}%${reset} ${dim}⟳${reset} ${white}${five_hour_reset}${reset}"

    seven_day_pct=$(echo "$usage_data" | jq -r '.seven_day.utilization // 0' | awk '{printf "%.0f", $1}')
    seven_day_reset_iso=$(echo "$usage_data" | jq -r '.seven_day.resets_at // empty')
    seven_day_reset=$(format_countdown "$seven_day_reset_iso")
    seven_day_bar=$(build_bar "$seven_day_pct" "$bar_width" "color_for_weekly")
    seven_day_pct_color=$(color_for_weekly "$seven_day_pct")
    seven_day_pct_fmt=$(printf "%3d" "$seven_day_pct")

    rate_lines+="\n${white}weekly${reset}  ${seven_day_bar} ${seven_day_pct_color}${seven_day_pct_fmt}%${reset} ${dim}⟳${reset} ${white}${seven_day_reset}${reset}"

    extra_enabled=$(echo "$usage_data" | jq -r '.extra_usage.is_enabled // false')
    if [ "$extra_enabled" = "true" ]; then
        extra_pct=$(echo "$usage_data" | jq -r '.extra_usage.utilization // 0' | awk '{printf "%.0f", $1}')
        extra_used=$(echo "$usage_data" | jq -r '.extra_usage.used_credits // 0' | awk '{printf "%.2f", $1/100}')
        extra_limit=$(echo "$usage_data" | jq -r '.extra_usage.monthly_limit // 0' | awk '{printf "%.2f", $1/100}')
        extra_bar=$(build_bar "$extra_pct" "$bar_width" "color_for_current")
        extra_pct_color=$(color_for_current "$extra_pct")

        extra_reset=$(date -v+1m -v1d +"%b %-d" 2>/dev/null | tr '[:upper:]' '[:lower:]')
        if [ -z "$extra_reset" ]; then
            extra_reset=$(date -d "$(date +%Y-%m-01) +1 month" +"%b %-d" 2>/dev/null | tr '[:upper:]' '[:lower:]')
        fi

        extra_col="${white}extra${reset}   ${extra_bar} ${extra_pct_color}\$${extra_used}${dim}/${reset}${white}\$${extra_limit}${reset} ${dim}⟳${reset} ${white}${extra_reset}${reset}"
        rate_lines+="\n${extra_col}"
    fi
fi

# ── Output ──────────────────────────────────────────────
printf "%b" "$line1"
[ -n "$rate_lines" ] && printf "\n\n%b" "$rate_lines"

exit 0
