#!/bin/bash
# Usage: tests/test.sh [script]   Everything is synthetic: temp dirs, a fake curl and gh, no network.
SL=${1:-$(cd "$(dirname "$0")/.." && pwd)/statusline.sh}
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
export KAOLINE_CACHE=$W/cache KAOLINE_CONFIG=$W/config.sh CLAUDE_CODE_OAUTH_TOKEN=fake FW=$W
mkdir -p "$W/bin" "$W/cache" "$W/s/subagents"
cat > "$W/bin/curl" <<'F'
#!/bin/bash
echo x >> "$FW/calls"
while [ $# -gt 0 ]; do case "$1" in -D) h=$2; shift;; -o) o=$2; shift;; esac; shift; done
printf 'HTTP/2 %s\r\n%b' "$FCODE" "$FHDR" > "$h"; echo "$FBODY" > "$o"; printf '%s' "$FCODE"
F
printf '#!/bin/bash\nexit 1\n' > "$W/bin/gh"
chmod +x "$W/bin/"*; export PATH="$W/bin:$PATH"

now=$(date +%s); fails=0
at() { date -r "$1" "+$2" 2>/dev/null || date -d "@$1" "+$2"; }
iso() { TZ=UTC at "$1" %Y-%m-%dT%H:%M:%S.000Z; }
age() { touch -t "$(at $((now - $2)) %Y%m%d%H%M.%S)" "$1"; }
pass() { echo "PASS $1"; }
fail() { echo "FAIL $1: $2"; fails=$((fails + 1)); }
eq() { [ "$2" = "$3" ] && pass "$1" || fail "$1" "want [$3] got [$2]"; }
has() { printf '%s' "$2" | grep -qE -- "$3" && pass "$1" || fail "$1" "want /$3/ :: $2"; }
hasnt() { printf '%s' "$2" | grep -qE -- "$3" && fail "$1" "has /$3/ :: $2" || pass "$1"; }
plain() { sed $'s/\033\\[[0-9;]*m//g'; }

T=$W/s.jsonl
raw() {  # [jq filter]
    jq -nc --arg t "$T" --arg c "${DIR:-$W}" --argjson e $((now + ${MIN:-30} * 60 + 20)) \
        '{model:{display_name:"M"},workspace:{current_dir:$c},transcript_path:$t,context_window:{context_window_size:1000000,current_usage:{input_tokens:1000}},prompt_cache:{warm:true,expires_at:$e,recache_tokens_if_cold:310000}} | '"${1:-.}" | "$SL"
}
show() { raw "$@" | plain; }
say() {  # text [age] [source]
    n=$((n + 1))
    jq -nc --arg id "m$n" --arg ts "$(iso $((now - ${2:-5})))" --arg m "$1" --arg s "${3:-typed}" \
        '{type:"user",uuid:$id,timestamp:$ts,promptSource:$s,message:{role:"user",content:$m}}' >> "$T"
}
new() { rm -f "$W"/cache/face-*; : > "$T"; say "$@"; }
config() { printf '%s\n' "$@" > "$W/config.sh"; }

GAP='the gap is the clue|you are the easiest person to fool'
RELAY='content, not costume|trust, but verify'

echo "# faces"
new "wait, that looks wrong";                 r=$(show); has friction "$r" "\(⊙_⊙\) ($GAP)"
                                              has same-message-keeps-caption "$(show)" "$GAP"
say "hmm, that seems odd";                    hasnt cooldown "$(show)" "$GAP"
new "wait, that looks wrong" 900;             r=$(show); has old-message-keeps-face "$r" "⊙_⊙"; hasnt old-message-goes-quiet "$r" "$GAP"
new "the reviewer flagged two things, wait";  has relay-outranks-friction "$(show)" "$RELAY"
new 'is this right? <pasted_content id="1">wait this is broken</pasted_content>'; has paste-is-relay "$(show)" "$RELAY"
new "i'm not sure this makes sense";          has soft-disagreement "$(show)" "⊙_⊙"
new "i don't think we need that, thanks";     has soft-disagreement-beats-thanks "$(show)" "⊙_⊙"
new "i wonder if we should blog about it";    hasnt idle-wondering "$(show)" "⊙_⊙"
new "this is beautiful";                      has delight "$(show)" "✦"
new "ok great, thanks";                       has approval "$(show)" "\(ᵔᴥᵔ\)"
new "wait, this is wrong" 5 sdk;              hasnt agents-are-ignored "$(show)" "⊙_⊙"
new "please run the tests";                   has neutral "$(show)" "\(• ◡ •\)$"
has context-high "$(show '.context_window.current_usage.input_tokens=320000')" "\(°ロ°\) compact\?"
has context-max "$(show '.context_window.current_usage.input_tokens=420000')" "\(×_×\) compact\."
has context-scales-to-window "$(show '.context_window.context_window_size=200000 | .context_window.current_usage.input_tokens=160000')" "compact\?"
has cold "$(show '.prompt_cache.warm=false')" "zᶻ"

echo "# config"
new "sam said it looks fine";                 hasnt people-unset "$(show)" "$RELAY"
config 'PEOPLE="sam|priya"';                  has people-relay "$(show)" "$RELAY"
new "can you hand this to priya";             has people-letgo "$(show)" "legos|out of the way"
config 'CAPTIONS=0'; new "wait, wrong file";  r=$(show); has captions-off-keeps-face "$r" "⊙_⊙"; hasnt captions-off "$r" "$GAP"
config 'FACES=0';                             hasnt faces-off "$(show)" "⊙_⊙|◡"
rm "$W/config.sh"

echo "# limits and cache"
r=$(show ".rate_limits={five_hour:{used_percentage:62.4,resets_at:$((now + 3600))},seven_day:{used_percentage:12}}")
has plan-limits "$r" '5h 62%@[0-9]+:[0-9]{2}[ap]m 7d 12%'
hasnt rebuild-hidden-early "$(show)" rebuild
has rebuild-near-expiry "$(MIN=4 show)" 'cache 4m · 310k to rebuild'
has rebuild-cold "$(MIN=-5 show)" 'cache cold · 310k to rebuild'

echo "# account usage"
C=$W/cache/usage.json N=$W/cache/usage-next
body() { echo "{\"extra_usage\":{\"is_enabled\":true,\"utilization\":66,\"used_credits\":$1,\"monthly_limit\":200000}}"; }
body 120000 > "$C"; age "$C" 3000
export FCODE=429 FHDR='retry-after: 514\r\n' FBODY='{}'
hasnt off-by-default "$(show)" '\$2,000'; sleep 1; eq off-makes-no-request "$(cat "$W/calls" 2>/dev/null)" ""
config 'ACCOUNT_USAGE=1'
has stale-is-marked "$(show)" '\$1,200 / \$2,000 \((49|50|51)m old\)'; sleep 1; show >/dev/null; show >/dev/null; sleep 1
eq one-request-per-window "$(wc -l < "$W/calls" | tr -d ' ')" 1
w=$(( $(cat "$N") - now )); [ $w -ge 520 ] && [ $w -le 545 ] && pass honours-retry-after || fail honours-retry-after "$w"
echo 0 > "$N"; export FCODE=200 FHDR='' FBODY="$(body 130000)"
show >/dev/null; sleep 1; r=$(show); has recovers "$r" '\$1,300 / \$2,000'; hasnt fresh-is-unmarked "$r" old
rm "$W/config.sh"

echo "# repo, ticket, PR"
G=$W/repo; git init -q -b eng-123-x "$G"; git -C "$G" -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m x
P=$W/cache/pr-$(printf '%s' "$(cd "$G" && pwd -P)|eng-123-x" | cksum | tr -d ' ').json
pr() { echo "{\"number\":42,\"url\":\"https://github.com/o/r/pull/42\",\"state\":\"$1\",\"title\":\"t\",\"mergedAt\":$2,\"statusCheckRollup\":$3}" > "$P"; }
touch "$G/new"; pr OPEN null '[{"conclusion":"SUCCESS"}]'; r=$(DIR=$G show)
has branch-and-untracked "$r" 'repo@eng-123-x \(\?1\)'; has checks-pass "$r" '#42.* ✓'; hasnt ticket-needs-workspace "$r" ENG-123
has pr-link "$(DIR=$G raw)" $'\033]8;;https://github.com/o/r/pull/42\a#42\033]8;;\a'
config 'LINEAR_WORKSPACE=acme'; has ticket-link "$(DIR=$G raw)" $'\033]8;;https://linear.app/acme/issue/ENG-123\aENG-123'
pr OPEN null '[{"conclusion":"FAILURE"}]';    has checks-fail "$(DIR=$G show)" '✗.*\(¬_¬\) check the instrument'
pr MERGED "\"$(iso $((now - 600)) | sed 's/\.000//')\"" '[]';  has fresh-merge "$(DIR=$G show)" 'believes in the ships'
pr MERGED "\"$(iso $((now - 9000)) | sed 's/\.000//')\"" '[]'; hasnt old-merge "$(DIR=$G show)" 'ships'
rm "$W/config.sh"

echo "# pups"
A=$W/s/subagents; pups() { show | sed 's/(ᵔᴥᵔ)//' | grep -oE '(ᵔᴥᵔ|•ᴥ•)' | wc -l | tr -d ' '; }
new "please run the tests"; eq none "$(pups)" 0
for i in 1 2; do echo '{}' > "$A/agent-$i.jsonl"; echo '{}' > "$A/agent-$i.meta.json"; done
eq two-awake "$(pups)" 2
echo '{"finished":true}' > "$A/agent-2.meta.json"; eq one-finished "$(pups)" 1; has finished-naps "$(show)" '˘ᴥ˘'
echo '{"type":"user","message":{"content":[{"type":"text","text":"[Request interrupted by user for tool use]"}]}}' >> "$A/agent-1.jsonl"; eq stopped-agent-naps "$(pups)" 0
echo '{"type":"assistant"}' >> "$A/agent-1.jsonl"; eq resumed-agent-wakes "$(pups)" 1
age "$A/agent-2.jsonl" 200;  hasnt nap-ends "$(show)" '˘ᴥ˘'
age "$A/agent-1.jsonl" 1200; eq silent-agent-dropped "$(pups)" 0
for i in 1 2 3 4 5 6 7 8 9; do echo '{}' > "$A/agent-$i.jsonl"; echo '{}' > "$A/agent-$i.meta.json"; done
eq capped "$(pups)" 6; has overflow "$(show)" '\+3'
config 'PUPS=0'; eq pups-off "$(pups)" 0; rm "$W/config.sh"

eq empty-input "$(printf '' | "$SL")" Claude
mkdir "$W/nojq"; ln -s /bin/cat "$W/nojq/cat"; has missing-jq-says-so "$(echo '{}' | PATH="$W/nojq" /bin/bash "$SL")" 'needs jq'
has empty-object "$(echo '{}' | "$SL" | plain)" '^Claude'
echo "fails=$fails"; [ $fails -eq 0 ]
