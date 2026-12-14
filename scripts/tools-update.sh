#!/usr/bin/env bash
# Bump every tool the Makefile pins (`<TOOL>_VERSION ?= ...`) to its latest
# upstream release, rewriting the Makefile line and the same pin in
# .github/workflows so the two never disagree. CHECK=1 reports without writing.
# Copied verbatim from the 10x makefile skill; extend the table, not the logic.
set -euo pipefail

check=${CHECK:-0}

# var|source|package|perl regex matching what precedes the version in CI
pins='GOLANGCI_VERSION|go|github.com/golangci/golangci-lint/v2|(?:golangci-lint[^\s@]*@|version: *"?)
GOVULNCHECK_VERSION|go|golang.org/x/vuln|govulncheck@
SEMGREP_VERSION|pypi|semgrep|semgrep==
ZIZMOR_VERSION|pypi|zizmor|zizmor=='

latest() {
  case $1 in
    go) GOFLAGS=-mod=mod GOWORK=off go list -m -f '{{.Version}}' "$2@latest" ;;
    pypi) curl -fsSL "https://pypi.org/pypi/$2/json" |
      python3 -c 'import json,sys; print(json.load(sys.stdin)["info"]["version"])' ;;
  esac
}

[ -f Makefile ] || { echo "tools-update: no Makefile here" >&2; exit 2; }
workflows=$(find .github/workflows -name '*.y*ml' 2>/dev/null || true)
known=" "

while IFS='|' read -r var src pkg ci; do
  known="$known$var "
  old=$(sed -nE "s/^${var}[[:space:]]*\?=[[:space:]]*([^[:space:]]+).*/\1/p" Makefile)
  [ -n "$old" ] || continue
  new=$(latest "$src" "$pkg") || { echo "$var: lookup failed for $pkg" >&2; exit 1; }
  if [ "$old" = "$new" ]; then echo "$var $old (latest)"; continue; fi
  echo "$var $old -> $new"
  [ "$check" = 1 ] && continue
  VAR=$var OLD=$old NEW=$new perl -pi -e \
    's/^(\Q$ENV{VAR}\E\s*\?=\s*)\Q$ENV{OLD}\E(?=\s|$)/$1$ENV{NEW}/' Makefile
  for f in $workflows; do
    PAT=$ci OLD=$old NEW=$new perl -pi -e \
      's/($ENV{PAT})\Q$ENV{OLD}\E(?![\w.])/$1$ENV{NEW}/g' "$f"
  done
done <<EOF
$pins
EOF

sed -nE 's/^([A-Z0-9_]+_VERSION)[[:space:]]*\?=[[:space:]]*v?[0-9].*/\1/p' Makefile |
  while read -r var; do
    case $known in *" $var "*) ;; *) echo "$var: no upstream source in tools-update.sh, bump by hand" ;; esac
  done
[ "$check" = 1 ] || echo "Review with jj diff, then run make audit: it reinstalls each tool whose pin moved."
