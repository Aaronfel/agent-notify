#!/bin/bash
INPUT=$(cat)

CWD=$(echo "$INPUT" | python3 -c "import sys,json; print(json.load(sys.stdin).get('cwd',''))" 2>/dev/null)
FOLDER=$(echo "$INPUT" | python3 -c "import sys,json,os; print(os.path.basename(json.load(sys.stdin).get('cwd','')))" 2>/dev/null)
SID=$(echo "$INPUT" | python3 -c "import sys,json; print(json.load(sys.stdin).get('session_id','agent'))" 2>/dev/null)
LAST_MSG=$(echo "$INPUT" | python3 -c "
import sys,json
msg = json.load(sys.stdin).get('last_assistant_message','')
msg = ' '.join(msg.split())
print(msg[:200] + '...' if len(msg) > 200 else msg)
" 2>/dev/null)

INSTALL_DIR="$HOME/.agent-notify"
APP="$INSTALL_DIR/AgentNotifier.app/Contents/MacOS/AgentNotifier"

# Find tab position from Warp's database (try exact match, then parent dirs)
DB="$HOME/Library/Group Containers/2BBY89MBSN.dev.warp/Library/Application Support/dev.warp.Warp-Stable/warp.sqlite"
TAB_POS=""
if [ -f "$DB" ] && [ -n "$CWD" ]; then
    SEARCH="$CWD"
    while [ -n "$SEARCH" ] && [ "$SEARCH" != "/" ]; do
        TAB_POS=$(sqlite3 "$DB" "
            SELECT pos FROM (
                SELECT tp.cwd, ROW_NUMBER() OVER (ORDER BY t.id) - 1 AS pos
                FROM tabs t
                JOIN terminal_panes tp ON tp.id = t.id
                WHERE t.window_id = (SELECT id FROM windows ORDER BY id LIMIT 1)
            ) WHERE cwd = '$SEARCH' LIMIT 1;
        " 2>/dev/null)
        [ -n "$TAB_POS" ] && break
        SEARCH=$(dirname "$SEARCH")
    done
fi

SHORT_CWD=$(echo "$CWD" | sed "s|^$HOME|~|")
BODY="${LAST_MSG:-Done}
${SHORT_CWD}"

"$APP" "Claude Code" "${FOLDER:-Claude}" "$BODY" "Glass" "${SID:-agent}-stop" "${CWD}" "${TAB_POS}" &
