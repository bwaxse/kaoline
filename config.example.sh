# Copy to ~/.config/kaoline/config.sh. It is sourced by the status line as shell,
# after the defaults, so anything set at the top of statusline.sh can be changed here.

# FACES=0            # hide the face
# PUPS=0             # hide the subagent pups
# CAPTIONS=0         # keep the face, drop what it says

# LINEAR_WORKSPACE="acme"     # shows and links tickets such as ENG-123 found in the branch or PR title

# Names, lowercase and separated by |. "sam said..." gets the skeptical face; "hand this to sam" the let-go one.
# PEOPLE="sam|priya"

# Context sizes, in tokens, where the count turns yellow, red, then loud.
# CTX_WARN=200000 CTX_HIGH=300000 CTX_MAX=400000

# Monthly extra-usage dollars. Off by default: it reads your Claude Code login and calls an
# undocumented endpoint. See the README before turning it on.
# ACCOUNT_USAGE=1

# Make the faces listen for how you talk. First match wins, in the order they appear in statusline.sh.
# RX_DELIGHT="$RX_DELIGHT|chef.s kiss"
# SAY_MEASURE=("predict first" "what would change your mind?")
