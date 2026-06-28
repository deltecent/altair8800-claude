#!/bin/sh
# PostToolUse hook: regenerate the sibling PDF whenever a .md file is written.
#
# Receives the tool-call JSON on stdin; if the edited file ends in .md, runs
# make_pdfs.sh on just that file. Always exits 0 (never blocks the edit).
repo="${CLAUDE_PROJECT_DIR:-$(cd "$(dirname "$0")/../.." && pwd)}"

f=$(python3 -c "import json,sys
try:
    d=json.load(sys.stdin)
    print(d.get('tool_input',{}).get('file_path',''))
except Exception:
    pass" 2>/dev/null)

case "$f" in
    *.md) [ -f "$f" ] && "$repo/make_pdfs.sh" "$f" >/dev/null 2>&1 ;;
esac
exit 0
