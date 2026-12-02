#!/usr/bin/env node
// Mechanical exports of Opus's editable artwork. Keep the source SVG as the
// design authority; changing output sizes must not redesign the website icon.
import { readFile, writeFile } from 'node:fs/promises';
import { createRequire } from 'node:module';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const rendererPath = process.argv[2];
if (!rendererPath) {
  throw new Error('Pass the installed @resvg/resvg-js package path; run exports on the Mini.');
}
const require = createRequire(import.meta.url);
const rendererVersion = require(resolve(rendererPath, 'package.json')).version;
if (rendererVersion !== '2.6.2') {
  throw new Error(`Expected @resvg/resvg-js 2.6.2, found ${rendererVersion}; audit before changing the renderer.`);
}
const { Resvg } = require(resolve(rendererPath));
const svg = await readFile(resolve(root, 'design/agentflow-surfer.svg'), 'utf8');
// App assets must remain inert, self-contained and text-free. resvg never
// executes scripts, but reject dependencies that could make exports drift.
if (!/viewBox="0 0 1024 1024"/.test(svg)
    || /<(?:script|foreignObject|image|text)\b|\b(?:href|on\w+)\s*=|<!DOCTYPE|<!ENTITY|url\(\s*[^#]/i.test(svg)) {
  throw new Error('Expected a self-contained 1024-square vector icon without external resources.');
}

// Ethan asked for a menu-bar version of the Agent Flow icon. Reuse the original
// rider and board, removing the tile and scenery so macOS can tint the silhouette.
// The crop leaves breathing room at the button's 18-point size. — GPT-6.2 Sol
const statusIDs = ['menu-board', 'menu-rider-strokes', 'menu-rider-shapes'];
for (const id of statusIDs) {
  if (svg.split(`id="${id}"`).length !== 2) {
    throw new Error(`Expected one marked status-icon shape: ${id}`);
  }
}
const statusArtwork = svg.replace('viewBox="0 0 1024 1024"', 'viewBox="106 98 808 808"')
  .replace('<title>', `<style>
    g > * { visibility: hidden }
    #menu-board, #menu-rider-strokes > *, #menu-rider-shapes > * { visibility: visible }
    #menu-board, #menu-rider-shapes { fill: #000 }
    #menu-rider-strokes { stroke: #000 }
  </style><title>`);
const statusPNG = new Resvg(statusArtwork, { fitTo: { mode: 'width', value: 36 } }).render().asPng();
await writeFile(resolve(root, 'companions/youtube-bridge/assets/MenuBarIcon.png'), statusPNG);
console.log('Exported 36 x 36 menu-bar template');

if (!process.argv.includes('--bridge-status-only')) {
  for (const size of [16, 32, 64, 128, 256, 512, 1024]) {
    const png = new Resvg(svg, { fitTo: { mode: 'width', value: size } }).render().asPng();
    await writeFile(resolve(root, `VoiceInk/Assets.xcassets/AppIcon.appiconset/${size}-mac.png`), png);
    if (size === 128) await writeFile(resolve(root, 'docs/assets/agentflow-icon.png'), png);
    if (size === 512) await writeFile(resolve(root, 'docs/assets/agentflow-icon-512.png'), png);
    console.log(`Exported ${size} x ${size}`);
  }
}
