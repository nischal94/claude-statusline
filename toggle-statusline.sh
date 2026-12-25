#!/bin/bash

SETTINGS="$HOME/.claude/settings.json"
# Next to the settings file, not in shared /tmp, where another process could plant a link.
tmp=$(mktemp "$SETTINGS.XXXXXX") || exit 1
trap 'rm -f "$tmp"' EXIT

current=$(jq -r '.statusLine.command // ""' "$SETTINGS" 2>/dev/null)

if [[ "$current" == *"statusline-command.sh"* ]]; then
    # Switch to API-driven
    jq '.statusLine.command = "bash \"$HOME/.claude/statusline.sh\""' "$SETTINGS" > "$tmp" && mv "$tmp" "$SETTINGS"
    echo "Switched to: API-driven (current/weekly rate limits)"
else
    # Switch to original
    jq '.statusLine.command = "bash \"$HOME/.claude/statusline-command.sh\""' "$SETTINGS" > "$tmp" && mv "$tmp" "$SETTINGS"
    echo "Switched to: original (project type, git details, plugins, cost)"
fi
