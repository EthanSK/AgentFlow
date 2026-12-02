#!/usr/bin/env bash
# Export Ethan's approved Bridge artwork for macOS or Chrome. — GPT-6.2 Sol
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
renderer="${1:?Usage: generate-icon.sh /path/to/@resvg/resvg-js [--extension-only]}"
mode="${2:-macos}"
case "$mode" in
  macos|--extension-only) ;;
  *) echo "Unknown icon export mode: $mode" >&2; exit 2 ;;
esac
scratch="$(mktemp -d "${TMPDIR:-/tmp}/agent-flow-bridge-icons.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
mkdir "$scratch/AppIcon.iconset"

node --input-type=module - "$root" "$renderer" "$scratch" "$mode" <<'JS'
import { readFileSync, writeFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { resolve } from 'node:path';

const [, , root, renderer, scratch, mode] = process.argv;
const require = createRequire(import.meta.url);
const version = require(resolve(renderer, 'package.json')).version;
if (version !== '2.6.2') throw new Error(`Expected @resvg/resvg-js 2.6.2, found ${version}`);
const { Resvg } = require(resolve(renderer));

function readArtwork(file, viewBox) {
  const source = readFileSync(resolve(root, 'artwork', file), 'utf8');
  if (!source.includes(`viewBox="${viewBox}"`)
      || /<(?:script|foreignObject|image|text)\b|\b(?:href|on\w+)\s*=|<!DOCTYPE|<!ENTITY|url\(\s*[^#]/i.test(source)) {
    throw new Error(`Expected self-contained Bridge artwork: ${file}`);
  }
  return source;
}

function render(source, size) {
  return new Resvg(source, { fitTo: { mode: 'width', value: size } }).render().asPng();
}

const app = readArtwork('AppIcon.svg', '0 0 1024 1024');
if (mode === '--extension-only') {
  for (const size of [16, 32, 128]) {
    writeFileSync(resolve(scratch, `icon-${size}.png`), render(app, size));
  }
} else {
  const menu = readArtwork('MenuBarIcon.svg', '0 0 18 18');
  for (const size of [16, 32, 128, 256, 512]) {
    writeFileSync(resolve(scratch, 'AppIcon.iconset', `icon_${size}x${size}.png`), render(app, size));
    writeFileSync(resolve(scratch, 'AppIcon.iconset', `icon_${size}x${size}@2x.png`), render(app, size * 2));
  }
  writeFileSync(resolve(scratch, 'MenuBarIcon.png'), render(menu, 36));
}
JS

if [ "$mode" = --extension-only ]; then
  cp "$scratch"/icon-*.png "$root/extension/icons/"
  exit
fi

iconutil -c icns "$scratch/AppIcon.iconset" -o "$scratch/AppIcon.icns"
cp "$scratch/AppIcon.icns" "$root/assets/AppIcon.icns"
cp "$scratch/MenuBarIcon.png" "$root/assets/MenuBarIcon.png"
