'use strict';
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { verifyFinalClaims } = require('../owner-claim-logic.cjs');

test('final grant verification accepts expected claims', () => {
  assert.equal(
    verifyFinalClaims(
      'grant',
      { seller: true, tenant: 'store-a', permissions: ['read'] },
      { owner: true, tenant: 'store-a', permissions: ['read'] },
    ),
    true,
  );
});
