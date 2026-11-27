'use strict';
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { prepareClaims } = require('../owner-claim-logic.cjs');

test('grant sets owner, removes seller, preserves unrelated claims', () => {
  const previous = {
    seller: true, employee: false, storeCode: 'SHOP1234',
    permissions: ['viewOrders'], nested: { feature: true },
  };
  assert.deepEqual(
    prepareClaims('grant', { disabled: false, emailVerified: true }, previous),
    {
      employee: false, storeCode: 'SHOP1234', permissions: ['viewOrders'],
      nested: { feature: true }, owner: true,
    },
  );
  assert.equal(previous.seller, true);
});
