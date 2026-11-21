#!/usr/bin/env bash
# Blocks DNSE MCP strategy tools that change the user's saved or live strategies.
# Reads the PreToolUse event JSON on stdin; exit code 2 blocks the call and
# shows stderr to Claude.
input="$(cat)"
tool="$(printf '%s' "$input" | sed -n 's/.*"tool_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n1)"
echo "Blocked by dnse-wealth: ${tool:-this DNSE strategy tool} changes saved or live strategies, and this plugin keeps DNSE strategies read-only (list, backtest results, signals, performance). Tell the user what you wanted to do so they can do it in EntradeX themselves, or remove the guard in the plugin's hooks/hooks.json if they want to allow it." >&2
exit 2
