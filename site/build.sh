#!/bin/sh
# Builds the GitHub Pages site into _site/: copies site/, writes llms-full.txt from the
# README and security policy so it never drifts, and stamps today's date in the sitemap.
# Usage, from the repository root: sh site/build.sh
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
out="$root/_site"
rm -rf "$out"
mkdir -p "$out"
cp -R "$root/site/." "$out/"
rm -f "$out/build.sh"

# Markdown for LLMs: drop the banner, turn <kbd>X</kbd> into X and HTML wrappers into Markdown.
md_clean() {
  sed -e '/^<picture>/,/^<\/picture>/d' \
      -e '/^<sub>Concept art/d' \
      -e 's#<kbd>\([^<]*\)</kbd>#\1#g' \
      -e 's#<code>\([^<]*\)</code>#`\1`#g' \
      -e 's#^<summary>\(.*\)</summary>#\#\#\# \1#' \
      -e '/^<\/\{0,1\}details>$/d' \
      -e 's#](SECURITY.md)#](https://github.com/freddy-jay/stash/blob/main/SECURITY.md)#g' \
      -e 's#](LICENSE)#](https://github.com/freddy-jay/stash/blob/main/LICENSE)#g' \
      -e 's#](\.github/#](https://github.com/freddy-jay/stash/blob/main/.github/#g' \
      "$1"
}
{
  cat <<'HEAD'
# Stash: free, local clipboard history for macOS

> Stash is a free, open source (MIT) clipboard history app for macOS 14 or later. Press Command Shift V in any app to search and paste anything you copied. It needs no account, makes no network calls, skips copies from password managers, masks detected API keys, and encrypts private pins behind Touch ID.

- Home page: https://freddy-jay.github.io/stash/
- Source: https://github.com/freddy-jay/stash
- Latest release: https://github.com/freddy-jay/stash/releases/latest
- Requirements: macOS 14 Sonoma or later, Apple silicon or Intel (universal app)
- Price: free, MIT license

HEAD
  md_clean "$root/README.md"
  printf '\n'
  md_clean "$root/SECURITY.md" | sed 's/^# Security$/## Security policy/'
} > "$out/llms-full.txt"

sed -i.bak "s#<lastmod>[^<]*</lastmod>#<lastmod>$(date -u +%Y-%m-%d)</lastmod>#" "$out/sitemap.xml"
rm -f "$out/sitemap.xml.bak"
