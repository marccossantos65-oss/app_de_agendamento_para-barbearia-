'use strict';
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { verifyFinalClaims } = require('../owner-claim-logic.cjs');

test('final grant verification rejects missing owner, retained seller, or unrelated changes', () => {
  const previous = { seller: true, tenant: 'store-a' };
  assert.equal(verifyFinalClaims('grant', previous, { tenant: 'store-a' }), false);
  assert.equal(verifyFinalClaims('grant', previous, {
    owner: true, seller: true, tenant: 'store-a',
  }), false);
  assert.equal(verifyFinalClaims('grant', previous, {
    owner: true, tenant: 'store-b',
  }), false);
});
