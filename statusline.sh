#!/bin/bash
# Claude Code status line.
#   Line 1: model · effort | context | cost | plan limits | cache
#   Line 2: repo ⎇ worktree @branch (+a -d ?u) | ticket | PR | face, pups, caption
# Settings: ~/.config/kaoline/config.sh (see config.example.sh).
# Targets bash 3.2, which is what macOS ships: no ${x^^}, no associative arrays.

set -f

input=$(cat)
[ -n "$input" ] || { printf "Claude"; exit 0; }
command -v jq >/dev/null 2>&1 || { printf "kaoline needs jq: https://jqlang.org/download"; exit 0; }

# ===== Defaults; the config file is sourced after them =====
FACES=1
PUPS=1
CAPTIONS=1
LINEAR_WORKSPACE=""
PEOPLE=""
ACCOUNT_USAGE=0
CTX_WARN=200000 CTX_HIGH=300000 CTX_MAX=400000

RX_RELAY='(coderabbit|greptile|copilot|the bots?|the reviewer|other claude) (found|said|says|thinks?|saw|wrote|flagged|caught|recommends?|suggests?)|(shared|sent|forwarded) (this|me this|it) (with|to) me'
RX_FRICTION='(^|[.!?] )wait\b|\bwait[,!]|\bwait (what|no|hold)|(is|that.s|it.s|looks|seems|was|went|got) wrong|wrong (with|number|file|branch|one|answer)|not what (i|we) (meant|wanted|asked|expected)|\bugh\b|confus|(it|that|this) broke|(doesn.t|didn.t|does not|did not|isn.t) work(ing)?\b|still (broken|fail|see|seeing|getting)|\bhmm\b|seems (odd|off|weird)|that.s (odd|weird|strange)|\bsurpris|unexpected|not (so |totally |entirely )?sure (that |if |about |why )?.{0,50}(makes? sense|is right|is correct|we need|we should|is necessary|is needed)|don.t (think|know that) (we (need|should|want)|this (is|makes)|that.s|that (is|makes)|it.s|it (is|makes))|wonder(ing)? if (this|that|it).{0,30}(right|correct|best|wrong|too )'
RX_MEASURE='\b(run|launch|kick off|start) (an? |the |two |both )?(evals?|bench|benchmark|trials?|experiment|sweep)\b|(let.s|should we|can you|we should|please|to|and) re-?run\b'
RX_OUTWARD='\b(push|open|submit) (the |a )?pr\b|pr body|commit message|slack (draft|message|post)|draft (a |the )?(reply|message|slack|email|post)|\bpublish\b'
RX_LETGO='\b(hand(ing|ed)? (it |this |that )?(off|over)|giv(e|ing) (it |this |that )?away|offload|delegate)\b'
RX_DELIGHT='\blove\b|amazing|beautiful|\bfun\b|\bwow\b|\blol\b|haha|incredible|awesome|slick'
RX_HANDOFF='^(ok )?done\b|is yours|all yours|your turn|go ahead|go for it'
RX_APPROVAL='\bsolid\b|ok (great|cool)|makes sense|yes please|\bagree|\bnice\b|thank|perfect|\bgreat\b'
RX_PONDER='i think|should we|we should|do you think|what about|what if|curious|wonder'

SAY_RELAY=("content, not costume" "trust, but verify")
SAY_FRICTION=("the gap is the clue" "you are the easiest person to fool")
SAY_MEASURE=("predict first" "say it before you see it" "what would surprise us?")
SAY_OUTWARD=("write for the cold reader")
SAY_LETGO=("give away your legos" "context, then get out of the way")
SAY_COLD=("flowers are blooming" "the wind is blowing" "pay attention. be astonished." "it is always now"
          "look back for a minute, and listen carefully" "nothing stands still in one place" "an unending journey")

config="${KAOLINE_CONFIG:-$HOME/.config/kaoline/config.sh}"
[ -f "$config" ] && . "$config"

if [ -n "$PEOPLE" ]; then
    RX_RELAY+="|($PEOPLE) (said|says|thinks|mentioned|wrote|found|shared|added|left|asked)"
    RX_LETGO+="|\\b(send|ask|tell|hand|pass) (it |this |that )?(to |off to )?($PEOPLE)\\b"
fi

cache_dir="${KAOLINE_CACHE:-$HOME/.cache/kaoline}"
[ -d "$cache_dir" ] || (umask 077; mkdir -p "$cache_dir")

blue='\033[38;2;0;153;255m'
orange='\033[38;2;255;176;85m'
green='\033[38;2;0;160;0m'
cyan='\033[38;2;46;149;153m'
red='\033[38;2;255;85;85m'
yellow='\033[38;2;230;200;0m'
purple='\033[38;2;170;120;255m'
white='\033[38;2;220;220;220m'
alarm='\033[1;7;38;2;255;85;85m'
dim='\033[2m'
reset='\033[0m'
sep=" ${dim}|${reset} "

now_s=$(date +%s)

format_tokens() {
    awk -v n="$1" 'BEGIN {
        if (n >= 1000000) { s = sprintf("%.1f", n / 1000000); sub(/\.0$/, "", s); print s "m" }
        else if (n >= 1000) printf "%.0fk", n / 1000
        else printf "%d", n
    }'
}
commas() { printf '%s' "$1" | awk '{s = $1; r = ""; while (length(s) > 3) { r = "," substr(s, length(s) - 2) r; s = substr(s, 1, length(s) - 3) } printf "%s%s", s, r}'; }
link() { printf '\\033]8;;%s\\a%s\\033]8;;\\a' "$1" "$2"; }   # url text; expanded by the final printf %b
hash() { printf '%s' "$1" | cksum | tr -d ' '; }
min() { [ "$1" -lt "$2" ] && echo "$1" || echo "$2"; }
# GNU form first: on Linux `stat -f` succeeds and means something else.
file_age() {
    local m
    m=$(stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null) || { echo 999999; return; }
    echo $(( now_s - m ))
}
clock() { { date -r "$1" +"$2" 2>/dev/null || date -d "@$1" +"$2" 2>/dev/null; } | sed 's/^ //; s/  / /g' | tr '[:upper:]' '[:lower:]'; }
usage_color() {
    if   [ "$1" -ge 90 ]; then echo "$red"
    elif [ "$1" -ge 70 ]; then echo "$orange"
    elif [ "$1" -ge 50 ]; then echo "$yellow"
    else echo "$green"
    fi
}

eval "$(printf '%s' "$input" | jq -r '
  @sh "model_name=\(.model.display_name // "Claude")",
  @sh "effort_level=\(.effort.level // "")",
  @sh "cwd=\(.workspace.current_dir // .cwd // "")",
  @sh "cost_usd=\(.cost.total_cost_usd // 0)",
  @sh "ctx_size=\(.context_window.context_window_size // 200000)",
  @sh "ctx_tokens=\(.context_window.current_usage
        | if . == null then 0 else ((.input_tokens // 0) + (.cache_creation_input_tokens // 0) + (.cache_read_input_tokens // 0)) end)",
  @sh "cache_warm=\(.prompt_cache.warm | if . == null then "" else tostring end)",
  @sh "cache_rebuild=\(.prompt_cache.recache_tokens_if_cold // "")",
  @sh "cache_expires=\(.prompt_cache.expires_at // "")",
  @sh "u5=\(.rate_limits.five_hour.used_percentage // 0 | round)",
  @sh "u5_reset=\(.rate_limits.five_hour.resets_at // "")",
  @sh "u7=\(.rate_limits.seven_day.used_percentage // 0 | round)",
  @sh "u7_reset=\(.rate_limits.seven_day.resets_at // "")",
  @sh "transcript=\(.transcript_path // "")",
  @sh "wt_name=\(.worktree.name // .workspace.git_worktree // "")"
' 2>/dev/null)"

# ===== Line 1 =====
l1="${blue}${model_name:-Claude}${reset}"
case "$effort_level" in
    "")      ;;
    low)     l1+=" ${dim}low${reset}" ;;
    medium)  l1+=" ${orange}med${reset}" ;;
    high)    l1+=" ${green}high${reset}" ;;
    *)       l1+=" ${purple}${effort_level}${reset}" ;;
esac

# Absolute limits, because a 1m window is worth compacting long before it is full; a share of the
# window caps them so they still mean something at 200k.
[[ "$ctx_size" =~ ^[0-9]+$ ]] && [ "$ctx_size" -gt 0 ] || ctx_size=200000
ctx_tokens=${ctx_tokens:-0}
ctx_warn=$(min "$CTX_WARN" $((ctx_size * 50 / 100)))
ctx_high=$(min "$CTX_HIGH" $((ctx_size * 75 / 100)))
ctx_max=$(min "$CTX_MAX" $((ctx_size * 90 / 100)))
if   [ "$ctx_tokens" -ge "$ctx_max" ];  then ctx_color="$alarm"
elif [ "$ctx_tokens" -ge "$ctx_high" ]; then ctx_color="$red"
elif [ "$ctx_tokens" -ge "$ctx_warn" ]; then ctx_color="$yellow"
else ctx_color="$green"
fi
l1+="${sep}${ctx_color}$(format_tokens "$ctx_tokens")${reset}${dim} / $(format_tokens "$ctx_size") tokens${reset}"
l1+="${sep}${white}\$$(LC_NUMERIC=C awk -v c="${cost_usd:-0}" 'BEGIN {printf "%.2f", c}')${reset}"

usage=""
if [ "${u5:-0}" -gt 0 ]; then
    usage+="5h $(usage_color "$u5")${u5}%${reset}"
    [ "$u5" -ge 50 ] && [ -n "$u5_reset" ] && usage+="${dim}@$(clock "$u5_reset" "%l:%M%p")${reset}"
fi
if [ "${u7:-0}" -gt 0 ]; then
    usage+="${usage:+ }7d $(usage_color "$u7")${u7}%${reset}"
    [ "$u7" -ge 50 ] && [ -n "$u7_reset" ] && usage+="${dim}@$(clock "$u7_reset" "%a %l%p")${reset}"
fi

# Opt-in: monthly extra-usage dollars. Claude Code does not pass these to a status line, so this
# reads your Claude Code login and asks the undocumented endpoint behind /usage.
if [ "$ACCOUNT_USAGE" = 1 ]; then
    usage_cache="$cache_dir/usage.json"
    usage_next="$cache_dir/usage-next"   # epoch before which no session may ask again
    usage_every=300
    next_try=$(cat "$usage_next" 2>/dev/null)
    [[ "$next_try" =~ ^[0-9]+$ ]] || next_try=0
    if [ "$now_s" -ge "$next_try" ]; then
        # Claimed before asking: the endpoint is rate limited and every open session renders often.
        echo $(( now_s + usage_every )) > "$usage_next"
        (
            token="$CLAUDE_CODE_OAUTH_TOKEN"
            if [ -z "$token" ] && command -v security >/dev/null 2>&1; then
                token=$(security find-generic-password -s "Claude Code-credentials" -w | jq -r '.claudeAiOauth.accessToken // empty')
            elif [ -z "$token" ]; then
                token=$(jq -r '.claudeAiOauth.accessToken // empty' "$HOME/.claude/.credentials.json")
            fi
            [ -n "$token" ] || exit
            tmp=$(mktemp "$cache_dir/fetch.XXXXXX") || exit
            # The token goes in on stdin so it never shows in the process list.
            code=$(printf 'header = "Authorization: Bearer %s"\n' "$token" | curl -s --max-time 10 -K - \
                -D "$tmp.h" -o "$tmp" -w '%{http_code}' \
                -H "Accept: application/json" -H "anthropic-beta: oauth-2025-04-20" \
                "https://api.anthropic.com/api/oauth/usage")
            if [ "$code" = 200 ] && jq -e '.extra_usage' "$tmp"; then
                mv "$tmp" "$usage_cache"
            else
                wait_s=$(tr -d '\r' < "$tmp.h" | awk 'tolower($1) == "retry-after:" {print $2}' | tail -1)
                [[ "$wait_s" =~ ^[0-9]+$ ]] && [ "$wait_s" -gt "$usage_every" ] && echo $(( $(date +%s) + wait_s + 15 )) > "$usage_next"
            fi
            rm -f "$tmp" "$tmp.h"
        ) </dev/null >/dev/null 2>&1 &
        disown 2>/dev/null
    fi
    eval "$(jq -r '.extra_usage | select(.is_enabled == true and (.monthly_limit // 0) > 0) |
      @sh "ux_pct=\(.utilization // 0 | round)", @sh "ux_used=\((.used_credits // 0) / 100 | round)", @sh "ux_limit=\(.monthly_limit / 100 | round)"
    ' "$usage_cache" 2>/dev/null)"
    if [ -n "$ux_limit" ]; then
        usage+="${usage:+ }$(usage_color "$ux_pct")\$$(commas "$ux_used")${reset}${dim} / \$$(commas "$ux_limit")${reset}"
        age=$(( $(file_age "$usage_cache") / 60 ))
        if   [ "$age" -ge 120 ]; then usage+=" ${yellow}($(( age / 60 ))h old)${reset}"
        elif [ "$age" -ge 20 ];  then usage+=" ${yellow}(${age}m old)${reset}"
        fi
    fi
fi
[ -n "$usage" ] && l1+="${sep}${usage}"

# Tokens the next message re-caches once cold; shown only when that is near, else it repeats the context count.
rebuild=""
[[ "$cache_rebuild" =~ ^[0-9]+$ ]] && [ "$cache_rebuild" -gt 0 ] && rebuild="${dim} · ${reset}$(format_tokens "$cache_rebuild")${dim} to rebuild${reset}"
[[ "$cache_expires" =~ ^[0-9]+$ ]] && [ "$cache_expires" -le "$now_s" ] && cache_warm=false
if [ "$cache_warm" = "false" ]; then
    l1+="${sep}${cyan}cache cold${reset}${rebuild}"
elif [[ "$cache_expires" =~ ^[0-9]+$ ]]; then
    cache_min=$(( (cache_expires - now_s) / 60 ))
    if   [ "$cache_min" -le 3 ];  then cache_color="$orange"
    elif [ "$cache_min" -le 10 ]; then cache_color="$yellow"
    else cache_color="$dim"
    fi
    l1+="${sep}${cache_color}cache ${cache_min}m${reset}"
    [ "$cache_min" -le 10 ] && l1+="$rebuild"
fi

# ===== Line 2: where am I =====
l2="" pr_num="" pr_state="" pr_ci="" merged_at=0
if [ -n "$cwd" ] && toplevel=$(git -C "$cwd" rev-parse --show-toplevel 2>/dev/null); then
    common=$(cd "$cwd" && cd "$(git rev-parse --git-common-dir)" 2>/dev/null && pwd -P)
    repo_root="${common%/.git}"
    repo_name="${repo_root##*/}"
    top_real=$(cd "$toplevel" && pwd -P)

    l2+="${cyan}${repo_name}${reset}"
    if [ -z "$wt_name" ] && [ "$top_real" != "$repo_root" ]; then
        wt_name="${top_real##*/}"
        wt_name="${wt_name#"${repo_name}"-}"
    fi
    [ -n "$wt_name" ] && l2+=" ${purple}⎇ ${wt_name}${reset}"

    cwd_real=$(cd "$cwd" && pwd -P)
    [ "$cwd_real" != "$top_real" ] && l2+="${dim}/${cwd_real#"$top_real"/}${reset}"

    branch=$(git -C "$cwd" symbolic-ref --short -q HEAD 2>/dev/null || git -C "$cwd" rev-parse --short HEAD 2>/dev/null)
    l2+="${dim}@${reset}${green}${branch}${reset}"

    # Staged + unstaged against HEAD; submodule pointer bumps excluded (their 1/1 is noise).
    stat=$(git -C "$cwd" diff HEAD --numstat --ignore-submodules=all 2>/dev/null \
        | awk '{a+=$1; d+=$2} END {if (a+d>0) printf "%d %d", a, d}')
    untracked=$(git -C "$cwd" ls-files --others --exclude-standard 2>/dev/null | wc -l | tr -d ' ')
    if [ -n "$stat" ] || [ "$untracked" -gt 0 ]; then
        l2+=" ${dim}(${reset}"
        [ -n "$stat" ] && l2+="${green}+${stat%% *}${reset} ${red}-${stat##* }${reset}"
        [ -n "$stat" ] && [ "$untracked" -gt 0 ] && l2+=" "
        [ "$untracked" -gt 0 ] && l2+="${yellow}?${untracked}${reset}"
        l2+="${dim})${reset}"
    fi

    # The PR lookup hits the network, so it refreshes in the background and the bar reads the cache.
    pr_json=""
    case "$branch" in
        dev|main|master|HEAD|"") ;;
        *)
            pr_cache="$cache_dir/pr-$(hash "$repo_root|$branch").json"
            pr_json=$(cat "$pr_cache" 2>/dev/null)
            if command -v gh >/dev/null 2>&1 && [ "$(file_age "$pr_cache")" -ge 180 ]; then
                [ -f "$pr_cache" ] || echo '{}' > "$pr_cache"
                touch "$pr_cache"
                (
                    cd "$toplevel" || exit
                    out=$(gh pr view --json url,number,state,isDraft,title,reviewDecision,statusCheckRollup,mergedAt) || out='{}'
                    printf '%s' "$out" > "$pr_cache.tmp" && mv "$pr_cache.tmp" "$pr_cache"
                ) </dev/null >/dev/null 2>&1 &
                disown 2>/dev/null
            fi
            ;;
    esac

    if [ -n "$pr_json" ] && [ "$pr_json" != "{}" ]; then
        eval "$(printf '%s' "$pr_json" | jq -r '
          @sh "pr_num=\(.number // "")",
          @sh "pr_url=\(.url // "" | if test("^https://[A-Za-z0-9./_-]+$") then . else "" end)",
          @sh "pr_state=\(if .isDraft then "DRAFT" else (.state // "") end)",
          @sh "pr_title=\(.title // "")",
          @sh "pr_review=\(.reviewDecision // "")",
          @sh "merged_at=\(.mergedAt // "" | (try fromdateiso8601 catch 0))",
          @sh "pr_ci=\([.statusCheckRollup[]?
                | if (.conclusion // "") != "" then .conclusion
                  elif (.status // "COMPLETED") != "COMPLETED" then "PENDING"
                  else (.state // "") end]
              | if any(.[]; . == "FAILURE" or . == "ERROR" or . == "TIMED_OUT" or . == "CANCELLED" or . == "ACTION_REQUIRED") then "fail"
                elif any(.[]; . == "PENDING" or . == "EXPECTED" or . == "QUEUED") then "pending"
                elif length > 0 then "pass" else "" end)"
        ' 2>/dev/null)"
    fi

    if [ -n "$LINEAR_WORKSPACE" ]; then
        ticket=$(printf '%s' "$branch" | grep -oiE '(^|[^a-z])[a-z]{2,5}-[0-9]+' | head -1 | sed 's/^[^a-zA-Z]//' | tr '[:lower:]' '[:upper:]')
        [ -z "$ticket" ] && ticket=$(printf '%s' "$pr_title" | grep -oE '[A-Z]{2,5}-[0-9]+' | head -1)
        [ -n "$ticket" ] && l2+="${sep}${orange}$(link "https://linear.app/${LINEAR_WORKSPACE}/issue/${ticket}" "$ticket")${reset}"
    fi

    if [ -n "$pr_num" ]; then
        pr_label="#${pr_num}"
        [ -n "$pr_url" ] && pr_label=$(link "$pr_url" "$pr_label")
        case "$pr_state" in
            OPEN)   l2+="${sep}${green}${pr_label}${reset}" ;;
            DRAFT)  l2+="${sep}${dim}${pr_label} draft${reset}" ;;
            MERGED) l2+="${sep}${purple}${pr_label} merged${reset}" ;;
            *)      l2+="${sep}${dim}${pr_label} closed${reset}" ;;
        esac
        if [ "$pr_state" = "OPEN" ] || [ "$pr_state" = "DRAFT" ]; then
            case "$pr_ci" in
                pass)    l2+=" ${green}✓${reset}" ;;
                fail)    l2+=" ${red}✗${reset}" ;;
                pending) l2+=" ${yellow}…${reset}" ;;
            esac
            case "$pr_review" in
                APPROVED)          l2+=" ${green}approved${reset}" ;;
                CHANGES_REQUESTED) l2+=" ${red}changes${reset}" ;;
            esac
        fi
    fi
fi

# ===== Face: first match wins. A caption fires on a new message and fades after CAPTION_TTL;
# the same mood won't speak twice in a row within CAPTION_COOLDOWN. Faces carry the steady state. =====
CAPTION_TTL=600
CAPTION_COOLDOWN=1800
tail_parts=""

# The transcript is not a documented interface; when its shape changes the face just stays neutral.
msg="" msg_id="" msg_ts=0 msg_pasted=false
if [ "$FACES" = 1 ] && [ -f "$transcript" ]; then
    # Only prompts a person typed or queued: agents and task notices arrive as user turns too.
    entry=$(tail -n 300 "$transcript" 2>/dev/null | grep '"type":"user"' | grep -v '"tool_result"' | grep -E '"promptSource":"(typed|queued)"' | tail -1)
    if [ -n "$entry" ]; then
        eval "$(printf '%s' "$entry" | jq -r '
          (.message.content | if type == "string" then . else ([.[]? | select(.type == "text") | .text] | join(" ")) end) as $c |
          @sh "msg_raw=\($c[0:4000])",
          @sh "msg_id=\(.uuid // "")",
          @sh "msg_ts=\(.timestamp // "" | sub("\\.[0-9]+Z$"; "Z") | (try fromdateiso8601 catch 0))"
        ' 2>/dev/null)"
        case "$msg_raw" in *"<pasted_content"*) msg_pasted=true ;; esac
        # Words inside a paste aren't yours; the paste itself is the relay signal.
        msg=$(printf '%s' "$msg_raw" \
            | perl -0pe 's/<pasted_content[^>]*>.*?(<\/pasted_content>|\z)/ /sg; s/<(system-reminder|command-[a-z]+|local-command-[a-z]+)[^>]*>.*?(<\/\1>|\z)/ /sg' \
            | tr '[:upper:]' '[:lower:]' | sed 's/^[[:space:]]*//')
    fi
fi
said() { [ -n "$msg" ] && [ -n "$1" ] && printf '%s' "$msg" | grep -qiE "$1"; }
# Hashes the message id, so a caption doesn't flicker between refreshes.
pick() {
    [ $# -gt 0 ] || return
    local n=$(( $(printf '%s' "${msg_id:-x}" | cksum | cut -d' ' -f1) % $# + 1 ))
    printf '%s' "${!n}"
}

if [ "$FACES" = 1 ]; then
    case $(( now_s / 5 % 3 )) in 0) sparkle="✦ ✧ ·" ;; 1) sparkle="· ✦ ✧" ;; *) sparkle="✧ · ✦" ;; esac
    mood="" face="(• ◡ •)" face_color="$white" say=""
    if   [ "$msg_pasted" = true ] || said "$RX_RELAY"; then mood=relay; face="( •_•)"; face_color="$cyan"; say=$(pick "${SAY_RELAY[@]}")
    elif said "$RX_FRICTION"; then mood=friction; face="(⊙_⊙)";       face_color="$yellow"; say=$(pick "${SAY_FRICTION[@]}")
    elif said "$RX_MEASURE";  then mood=measure;                      face_color="$blue";   say=$(pick "${SAY_MEASURE[@]}")
    elif said "$RX_OUTWARD";  then mood=outward;  face="(¬ ᴗ ¬)";     face_color="$blue";   say=$(pick "${SAY_OUTWARD[@]}")
    elif said "$RX_LETGO";    then mood=letgo;    face="╰( ° ▽ ° )╯"; face_color="$orange"; say=$(pick "${SAY_LETGO[@]}")
    elif said "$RX_DELIGHT";  then mood=delight;  face="╰( ° ▽ ° )╯"; face_color="$purple"; say="$sparkle"
    elif said "$RX_HANDOFF";  then face="(¬ ᴗ ¬)"; face_color="$blue"
    elif said "$RX_APPROVAL"; then face="(ᵔᴥᵔ)";   face_color="$green"
    elif said "$RX_PONDER";   then face="( •_•)"
    fi

    [ "${msg_ts:-0}" -gt 0 ] && [ $(( now_s - msg_ts )) -ge "$CAPTION_TTL" ] && say=""
    if [ -n "$say" ] && [ -n "$msg_id" ] && [ "$mood" != "delight" ]; then
        state="$cache_dir/face-$(hash "$transcript")"
        read -r prev_id prev_mood prev_at prev_shown 2>/dev/null < "$state"
        if [ "$msg_id" = "$prev_id" ]; then
            [ "$prev_shown" = 1 ] || say=""
        else
            shown=1
            [ "$mood" = "$prev_mood" ] && [ $(( now_s - ${prev_at:-0} )) -lt "$CAPTION_COOLDOWN" ] && { say=""; shown=0; }
            printf '%s %s %s %s\n' "$msg_id" "$mood" "$now_s" "$shown" > "$state"
        fi
    fi

    # Session state outranks the message, for as long as it is true.
    if   [ "$ctx_tokens" -ge "$ctx_max" ];  then face="(×_×)"; face_color="$red";    say="compact."
    elif [ "$ctx_tokens" -ge "$ctx_high" ]; then face="(°ロ°)"; face_color="$orange"; say="compact?"
    elif [ "$cache_warm" = "false" ]; then
        face="( ˘ ᵕ ˘ ) zᶻ"; face_color="$cyan"; say=""
        [ ${#SAY_COLD[@]} -gt 0 ] && say="${SAY_COLD[$(( now_s / 60 % ${#SAY_COLD[@]} ))]}"
    elif [ "$pr_ci" = "fail" ] && [ "$pr_state" = "OPEN" ]; then
        face="(¬_¬)"; face_color="$red"; say="check the instrument"
    elif [ "$pr_state" = "MERGED" ] && [ $(( now_s - ${merged_at:-0} )) -lt 7200 ]; then
        face="╰( ° ▽ ° )╯"; face_color="$green"; say="$sparkle the keeper believes in the ships"
    fi
    tail_parts="${face_color}${face}${reset}"
fi

# ===== Pups: one per subagent. Awake while it runs, asleep for two minutes after it finishes =====
agents_dir="${transcript%.jsonl}/subagents"
if [ "$PUPS" = 1 ] && [ -n "$transcript" ] && [ -d "$agents_dir" ]; then
    awake=0 asleep=0 pups="" naps=""
    pup_colors=("$orange" "$blue" "$green" "$purple" "$yellow" "$cyan")
    while IFS= read -r log; do
        [ -n "$log" ] || continue
        # A stopped agent is never marked finished; its log just ends on the interruption.
        if grep -q '"finished": *true' "${log%.jsonl}.meta.json" 2>/dev/null \
            || tail -n 1 "$log" | grep -q '"text":"\[Request interrupted by user'; then
            [ "$(file_age "$log")" -lt 120 ] && asleep=$((asleep + 1)) && [ "$asleep" -le 3 ] && naps+=" ${dim}˘ᴥ˘${reset}"
        else
            awake=$((awake + 1))
            [ "$awake" -gt 6 ] && continue
            [ $(( (now_s / 5 + awake) % 3 )) -eq 0 ] && pup="•ᴥ•" || pup="ᵔᴥᵔ"
            pups+=" ${pup_colors[$((awake - 1))]}${pup}${reset}"
        fi
    done <<LOGS
$(find "$agents_dir" -name 'agent-*.jsonl' -mmin -15 2>/dev/null | sort)
LOGS
    [ "$awake" -gt 6 ] && pups+=" ${dim}+$((awake - 6))${reset}"
    pups+="$naps"
    [ -n "$tail_parts" ] || pups="${pups# }"
    tail_parts+="$pups"
fi
[ "$CAPTIONS" = 1 ] && [ -n "$say" ] && tail_parts+=" ${face_color}${dim}${say}${reset}"

# The face goes last, so a narrow pane cuts it before any number.
[ -n "$tail_parts" ] && l2+="${l2:+$sep}${tail_parts}"
printf "%b" "$l1"
[ -n "$l2" ] && printf "\n%b" "$l2"
exit 0
