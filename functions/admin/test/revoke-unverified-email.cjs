'use strict';
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { prepareClaims } = require('../owner-claim-logic.cjs');

test('revoke works when the account email is unverified', () => {
  assert.deepEqual(
    prepareClaims('revoke', { disabled: false, emailVerified: false }, {
      owner: true, seller: true, other: 'preserved',
    }),
    { other: 'preserved' },
  );
});
