// Exercise the deliverable, not just the source tree: every worker import must ship.
// The inert native-port test then loads that packaged worker. — GPT-6.1 Sol
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { execFileSync } from 'node:child_process';
const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'bridge-extension-package-'));
try {
  const packaged = path.join(scratch, 'extension');
  execFileSync('bash', [path.join(root, 'scripts/package-extension.sh'), packaged]);
  const manifest = JSON.parse(fs.readFileSync(path.join(packaged, 'manifest.json'), 'utf8'));
  const worker = manifest.background.service_worker;
  const source = fs.readFileSync(path.join(packaged, worker), 'utf8');
  const dependencies = [...source.matchAll(/importScripts\(([^)]+)\)/g)]
    .flatMap((match) => [...match[1].matchAll(/['"]([^'"]+)['"]/g)].map((item) => item[1]));
  assert.ok(dependencies.length > 0, 'the real worker dependency list must be exercised');
  for (const file of [worker, ...dependencies, ...manifest.content_scripts.flatMap((item) => item.js)]) {
    assert.ok(fs.existsSync(path.join(packaged, file)), `packaged worker dependency is missing: ${file}`);
    assert.deepEqual(fs.readFileSync(path.join(packaged, file)), fs.readFileSync(path.join(root, 'extension', file)), `packaged ${file} differs from source`);
  }
  execFileSync(process.execPath, [path.join(root, 'tests/test-tab-zoom-background.mjs')], {
    env: { ...process.env, TEST_EXTENSION_DIR: packaged }, stdio: 'pipe', timeout: 10000,
  });
  for (const file of ['test-youtube-player-volume-sync.mjs', 'test-hellochat-youtube-volume-background.mjs']) {
    execFileSync(process.execPath, [path.join(root, 'tests', file)], {
      env: { ...process.env, TEST_EXTENSION_DIR: packaged }, stdio: 'pipe', timeout: 10000,
    });
  }
  console.log(`PASS packaged worker dependency closure and native-port adapter: ${dependencies.length} imports`);
} finally {
  fs.rmSync(scratch, { recursive: true, force: true });
}
