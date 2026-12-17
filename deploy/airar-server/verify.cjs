const fs = require('node:fs');
const crypto = require('node:crypto');

function readKey(path, size) {
  const text = fs.readFileSync(path, 'utf8').trim();
  const bytes = Buffer.from(text, 'base64');
  if (bytes.length !== size || bytes.toString('base64') !== text) {
    throw new Error('Invalid RustDesk key format');
  }
  return bytes;
}

const secret = readKey('data/id_ed25519', 64);
const expected = readKey('config/airar_ed25519_public_key', 32);
// PKCS#8 Ed25519 header followed by the 32-byte seed.
const key = crypto.createPrivateKey({
  key: Buffer.concat([Buffer.from('302e020100300506032b657004220420', 'hex'), secret.subarray(0, 32)]),
  format: 'der',
  type: 'pkcs8',
});
const derived = crypto.createPublicKey(key).export({ format: 'der', type: 'spki' }).subarray(-32);
if (!derived.equals(expected) || !derived.equals(secret.subarray(32))) {
  throw new Error('Server key does not match the AIRAR client key');
}
console.log('OK: Server key matches the AIRAR client public key.');
