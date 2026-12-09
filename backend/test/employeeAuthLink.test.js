const test = require('node:test');
const assert = require('node:assert');
const { setPasswordLink, setPasswordTokenHash } = require('../../api/employee-auth');

test('set-password link carries the token hash and type', () => {
  assert.strictEqual(
    setPasswordLink('https://land.fomrahousing.in/', 'ab+c/=', 'invite'),
    'https://land.fomrahousing.in/set-password?token_hash=ab%2Bc%2F%3D&type=invite');
  assert.strictEqual(
    setPasswordLink('https://land.fomrahousing.in', 'x', 'recovery'),
    'https://land.fomrahousing.in/set-password?token_hash=x&type=recovery');
  // Anything else is an invite.
  assert.ok(setPasswordLink('https://a.b', 'x', 'weird').endsWith('type=invite'));
});

test('reads the token hash from either reply shape', () => {
  assert.strictEqual(setPasswordTokenHash({ hashed_token: 'h1' }), 'h1');
  assert.strictEqual(setPasswordTokenHash({ properties: { hashed_token: 'h2' } }), 'h2');
  assert.strictEqual(setPasswordTokenHash({}), '');
  assert.strictEqual(setPasswordTokenHash(null), '');
});
