#!/bin/bash
set -e

INSTALL_DIR="$HOME/.agent-notify"
CLAUDE_SETTINGS="$HOME/.claude/settings.json"

echo "=== agent-notify uninstaller ==="
echo ""

# 1. Remove hook from Claude Code settings
if [ -f "$CLAUDE_SETTINGS" ]; then
    if grep -q "agent-notify" "$CLAUDE_SETTINGS" 2>/dev/null; then
        echo "Removing hook from Claude Code settings..."
        python3 -c "
import json
with open('$CLAUDE_SETTINGS', 'r') as f:
    settings = json.load(f)
stop = settings.get('hooks', {}).get('Stop', [])
settings['hooks']['Stop'] = [
    entry for entry in stop
    if not any('agent-notify' in h.get('command', '') for h in entry.get('hooks', []))
]
if not settings['hooks']['Stop']:
    del settings['hooks']['Stop']
with open('$CLAUDE_SETTINGS', 'w') as f:
    json.dump(settings, f, indent=2)
" 2>/dev/null
        echo "Hook removed."
    else
        echo "No hook found in Claude Code settings."
    fi
fi

# 2. Remove install directory
if [ -d "$INSTALL_DIR" ]; then
    rm -rf "$INSTALL_DIR"
    echo "Removed $INSTALL_DIR"
else
    echo "$INSTALL_DIR not found."
fi

echo ""
echo "=== Uninstall complete! ==="
echo ""
echo "Manual cleanup:"
echo "  System Settings > Privacy & Security > Accessibility"
echo "  Remove 'AgentNotifier' from the list."
echo ""
