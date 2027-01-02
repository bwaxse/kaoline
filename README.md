# kaoline

**A kaomoji status line for [Claude Code](https://code.claude.com/docs/en/statusline).**

Two lines that tell you when to compact, what a cold cache will cost you, and how many subagents are still running. There's also a face, and the face listens.

![Four example status bars: a normal session, a cache about to go cold, a session with nine subagents running, and one that needs compacting](assets/examples.png)

## What it shows

**Line 1:** model and effort, context used, session cost, plan limits, and prompt cache.

- Context changes color at 200k, 300k and 400k tokens, not at a percentage. On a 1m window I want to compact long before it's full. On smaller windows those limits scale down.
- Claude Code caches your conversation so each new message doesn't pay full price for all of it. That cache expires if you step away. In the last 10 minutes, you also see what you'd have to rebuild: `cache 4m · 268k to rebuild` means you have 4 minutes before your next message has to cache all 268k tokens again. That's a lot, so send a reply to keep the cache warm, or compact before you walk away. (If your cache lasts 5 minutes instead of an hour, you'll see this all the time.)

**Line 2:** repo, worktree, branch, uncommitted changes, ticket, PR with its checks and review, and then the face.

- PR and ticket numbers are links in terminals that support them (iTerm2, Kitty, WezTerm). macOS Terminal doesn't.

**The face** reacts to the last thing you typed. Say "wait, that looks wrong" and you get `(⊙_⊙) the gap is the clue`. Start a benchmark and it says `predict first`. Captions fade after 10 minutes, and the same kind won't show twice in a row within 30. When your cache goes cold, it falls asleep.

**The pups** are your subagents. Each one gets an `ᵔᴥᵔ` that blinks while it works, naps for two minutes when it finishes, `˘ᴥ˘`, and then wanders off. After six, you get a `+3`.

## Install

You need Claude Code 2.1.251 or later for the cache countdown, plus `bash`, `jq`, `git` and `perl`. The [GitHub CLI](https://cli.github.com) (`gh`) is optional, for PR status.

```bash
git clone https://github.com/bwaxse/kaoline.git ~/.claude/kaoline
```

Then add this to `~/.claude/settings.json`:

```json
"statusLine": {
  "type": "command",
  "command": "~/.claude/kaoline/statusline.sh",
  "refreshInterval": 5
}
```

The refresh interval is what makes the pups blink and the cache count down.

## Make it yours

```bash
mkdir -p ~/.config/kaoline
cp ~/.claude/kaoline/config.example.sh ~/.config/kaoline/config.sh
```

You can turn off the face, the pups or the captions, link Linear tickets, and add the names of people you work with. The words the face listens for came from how I talk to Claude, so they probably won't all fit you. Change those first.

Claude can do this for you, since your past sessions are already on your machine. Paste this into Claude Code:

```text
Tune my kaoline status line to how I talk.

1. Read ~/.claude/kaoline/statusline.sh to see what each RX_ pattern listens for and the order they're checked.
2. Go through the last month of my sessions in ~/.claude/projects. Use only messages I typed: "type":"user" with
   "promptSource":"typed" or "queued". Skip anything I pasted.
3. Find the phrases I use when I'm happy, confused, politely disagreeing, approving, or handing something off,
   and any default patterns that misread me.
4. Show me the changes you'd make, with how often each one matches and a few real examples, including wrong matches.
5. Once I agree, save them to ~/.config/kaoline/config.sh. Don't edit statusline.sh, and don't put anything
   private from my sessions in the config.
```

Check the quiet phrases most carefully. Mine was "I'm not sure this makes sense", which means I disagree, and the face was smiling at it.

## What it reads

- **Your session transcript**, locally, to find your last message. It isn't sent anywhere.
- **GitHub**, through `gh`, for the PR on your current branch, at most every 3 minutes.
- **Your Claude Code login, only if you turn on `ACCOUNT_USAGE`.** Claude Code already passes Pro and Max limits to the status line, but not the monthly dollar amount some enterprise plans use. This setting reads your login token (from the Keychain on macOS) and asks Anthropic's usage endpoint every 5 minutes. That endpoint isn't documented and could change or stop working. It's off by default.

The faces and pups depend on how Claude Code stores transcripts, which also isn't documented. If that changes, they'll go quiet, but the rest should keep working.

## Tests

```bash
tests/test.sh
```

They use made-up sessions, never touch the network, and run on macOS and Linux. I only use it on macOS, so let me know if something breaks!

## Credits

The captions borrow from Richard Feynman (the easiest person to fool), Mary Oliver (pay attention, be astonished), Michio Hoshino, translated by Karen Colligan-Taylor (the flowers, the wind, and the other lines about standing still and looking back), Sam Harris (it is always now) and Molly Graham (give away your Legos). Claude wrote most of the code with me, and one of the captions is its own.

MIT licensed.
