'use strict';
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { prepareClaims } = require('../owner-claim-logic.cjs');

test('revoke removes owner claims from a disabled account and preserves other claims', () => {
  assert.deepEqual(
    prepareClaims('revoke', { disabled: true, emailVerified: true }, {
      owner: true, seller: true, employee: false,
      storeCode: 'SHOP1234', feature: { enabled: true },
    }),
    { employee: false, storeCode: 'SHOP1234', feature: { enabled: true } },
  );
});
