'use strict';
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { prepareClaims } = require('../owner-claim-logic.cjs');

test('grant rejects a disabled account', () => {
  assert.throws(
    () => prepareClaims('grant', { disabled: true, emailVerified: true }, {}),
    /disabled/,
  );
});
