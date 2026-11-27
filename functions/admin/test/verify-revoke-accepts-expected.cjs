'use strict';
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { verifyFinalClaims } = require('../owner-claim-logic.cjs');

test('final revoke verification accepts removed owner claims and preserved unrelated claims', () => {
  assert.equal(
    verifyFinalClaims(
      'revoke',
      { owner: true, seller: true, tenant: 'store-a' },
      { tenant: 'store-a' },
    ),
    true,
  );
});
