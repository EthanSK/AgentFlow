// Verify the canonical portable identity vectors, independently of app/player state. — GPT-6.1 Sol
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';

const bytes = readFileSync(new URL('./spotify-identity-v1.json', import.meta.url));
const spec = JSON.parse(bytes);
assert.equal(spec.identityVersion, 1);
assert.equal(spec.fixturesAreSynthetic, true);
assert.equal(spec.goldenVectors.length, 4);
assert.equal(spec.encoding.domainTerminatedByZeroByte, true);
assert.deepEqual(spec.encoding.fieldsInOrder.map(field => field.name),
  ['bundleIdentifier', 'pid', 'launchUnixMicroseconds', 'trackIdentifier']);

const stringBytes = (value) => {
  const body = Buffer.from(value, 'utf8');
  const length = Buffer.alloc(4);
  length.writeUInt32BE(body.length);
  return Buffer.concat([length, body]);
};

for (const vector of spec.goldenVectors) {
  const facts = vector.facts;
  assert.equal(facts.bundleIdentifier, 'com.spotify.client');
  assert.ok(Number.isInteger(facts.pid) && facts.pid > 0 && facts.pid <= 0x7fffffff);
  assert.ok(Number.isSafeInteger(facts.launchUnixMicroseconds) && facts.launchUnixMicroseconds > 0);
  const integers = Buffer.alloc(12);
  integers.writeUInt32BE(facts.pid);
  integers.writeBigUInt64BE(BigInt(facts.launchUnixMicroseconds), 4);
  const encoded = Buffer.concat([
    Buffer.from(spec.encoding.domainASCII + '\0', 'ascii'),
    stringBytes(facts.bundleIdentifier), integers, stringBytes(facts.trackIdentifier),
  ]);
  assert.equal(encoded.toString('hex'), vector.encodedHex, vector.name);
  assert.equal(createHash('sha256').update(encoded).digest('hex'), vector.fingerprint, vector.name);
}
assert.equal(new Set(spec.goldenVectors.map(vector => vector.fingerprint)).size, 4);
console.log(JSON.stringify({ identityVersion: 1, syntheticVectorsPassed: 4,
  canonicalSpecSHA256: createHash('sha256').update(bytes).digest('hex') }));
