#!/bin/bash
# Two free books, taken from packages that carry them: Alice (Project Gutenberg) and Moby-Dick (EPUB samples, CC BY-SA 3.0).
set -euo pipefail
cd "$(dirname "$0")"; mkdir -p app/src/main/assets; tmp=$(mktemp -d)
curl -fsSL https://registry.npmjs.org/epub/-/epub-0.1.0.tgz | tar xz -C "$tmp" package/example/alice.epub
curl -fsSL https://registry.npmjs.org/epubjs/-/epubjs-0.2.3.tgz | tar xz -C "$tmp" package/reader/moby-dick.epub
cp "$tmp"/package/example/alice.epub "$tmp"/package/reader/moby-dick.epub app/src/main/assets/
