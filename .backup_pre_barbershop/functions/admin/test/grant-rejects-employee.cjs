'use strict';
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { prepareClaims } = require('../owner-claim-logic.cjs');

test('grant rejects an employee account', () => {
  assert.throws(
    () => prepareClaims('grant', { disabled: false, emailVerified: true }, { employee: true }),
    /employee/,
  );
});
