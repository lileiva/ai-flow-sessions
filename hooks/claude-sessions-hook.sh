#!/bin/bash
# Claude Code hook: appends one JSON line per event to ~/.claude-sessions/events.jsonl.
# Must be fast and must never break Claude, so every failure path exits 0.

# Summaries are generated with `claude -p`; ignore those sessions or we'd track ourselves.
[ -n "$CLAUDE_SESSIONS_SKIP" ] && exit 0

dir="$HOME/.claude-sessions"
mkdir -p "$dir" 2>/dev/null || exit 0

# Claude runs hooks detached from the terminal, so walk up to the first ancestor
# (the claude process) that owns a tty. That tty is how we find the tab later.
tty=""
pid=$$
for _ in 1 2 3 4 5 6; do
  t=$(ps -o tty= -p "$pid" 2>/dev/null | tr -d ' ')
  if [ -n "$t" ] && [ "$t" != "??" ]; then tty="$t"; break; fi
  pid=$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ')
  [ -z "$pid" ] || [ "$pid" -le 1 ] && break
done

# macOS 15+ ships /usr/bin/jq; on macOS 14 fall back to Homebrew's.
jq=/usr/bin/jq
[ -x "$jq" ] || jq=$(command -v jq || ls /opt/homebrew/bin/jq /usr/local/bin/jq 2>/dev/null | head -1)
[ -n "$jq" ] || exit 0

"$jq" -c --arg tty "$tty" --argjson ts "$(date +%s)" '{
  event: .hook_event_name,
  session_id: .session_id,
  cwd: .cwd,
  transcript_path: .transcript_path,
  notification_type: .notification_type,
  message: .message,
  tty: $tty,
  ts: $ts
}' >> "$dir/events.jsonl" 2>/dev/null

exit 0
