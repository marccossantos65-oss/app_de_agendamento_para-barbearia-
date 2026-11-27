'use strict';
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { verifyFinalClaims } = require('../owner-claim-logic.cjs');

test('final revoke verification rejects a remaining owner or seller claim', () => {
  assert.equal(
    verifyFinalClaims('revoke', { owner: true, tenant: 'store-a' }, {
      owner: true, tenant: 'store-a',
    }),
    false,
  );
  assert.equal(
    verifyFinalClaims('revoke', { seller: true, tenant: 'store-a' }, {
      seller: true, tenant: 'store-a',
    }),
    false,
  );
  assert.equal(
    verifyFinalClaims('revoke', { owner: true, tenant: 'store-a' }, {
      tenant: 'store-b',
    }),
    false,
  );
});
