#!/bin/sh
# make_pdfs.sh — render Markdown files to PDF (sibling .pdf next to each .md).
#
#   ./make_pdfs.sh            # convert every *.md in the repo (excl. .venv/_work)
#   ./make_pdfs.sh A.md B.md  # convert just the named files
#
# Requires: pandoc and Google Chrome (headless print-to-PDF). No LaTeX needed.
# Run automatically by the .claude PostToolUse hook whenever a .md is modified.
set -e
here=$(cd "$(dirname "$0")" && pwd)

CHROME="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
if ! command -v pandoc >/dev/null 2>&1; then
    echo "make_pdfs: pandoc not found; skipping" >&2; exit 0
fi
if [ ! -x "$CHROME" ]; then
    echo "make_pdfs: Google Chrome not found; skipping" >&2; exit 0
fi

CSS=$(mktemp -t md_pdf_css).css
cat > "$CSS" <<'CSS'
body { font-family: -apple-system, "Helvetica Neue", Arial, sans-serif; font-size: 11pt; line-height: 1.45; color: #1a1a1a; max-width: 100%; margin: 0; }
h1 { font-size: 22pt; border-bottom: 2px solid #333; padding-bottom: 4px; }
h2 { font-size: 16pt; margin-top: 1.4em; border-bottom: 1px solid #bbb; padding-bottom: 2px; }
h3 { font-size: 13pt; margin-top: 1.1em; }
code { font-family: "SF Mono", Menlo, Consolas, monospace; font-size: 9.5pt; background: #f4f4f4; padding: 1px 3px; border-radius: 3px; }
pre { background: #f4f4f4; padding: 8px 10px; border-radius: 5px; overflow-x: auto; border: 1px solid #e0e0e0; }
pre code { background: none; padding: 0; }
table { border-collapse: collapse; font-size: 9.5pt; }
th, td { border: 1px solid #ccc; padding: 3px 8px; }
th { background: #eee; }
a { color: #0a58ca; text-decoration: none; }
hr { border: none; border-top: 1px solid #ddd; margin: 1.5em 0; }
@page { margin: 1.8cm 1.6cm; }
CSS

convert() {
    src=$1
    [ -f "$src" ] || return 0
    out="${src%.md}.pdf"
    html=$(mktemp -t md_pdf_html).html
    # The document's own "# ..." H1 is the only header (empty title metadata
    # avoids a duplicate heading).
    pandoc "$src" -f gfm -t html5 -s --metadata title="" -c "$CSS" -o "$html"
    "$CHROME" --headless --disable-gpu --no-pdf-header-footer \
        --print-to-pdf="$out" "file://$html" >/dev/null 2>&1
    rm -f "$html"
    echo "  $src -> $out"
}

if [ "$#" -gt 0 ]; then
    for f in "$@"; do convert "$f"; done
else
    # All markdown in the repo, skipping the venv and example work dirs.
    find "$here" -name '*.md' \
        -not -path '*/.venv/*' -not -path '*/_work/*' -not -path '*/.git/*' \
        | while IFS= read -r f; do convert "$f"; done
fi

rm -f "$CSS"
