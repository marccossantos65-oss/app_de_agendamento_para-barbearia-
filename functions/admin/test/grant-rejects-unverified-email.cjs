'use strict';
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { prepareClaims } = require('../owner-claim-logic.cjs');

test('grant rejects an account without verified email', () => {
  assert.throws(
    () => prepareClaims('grant', { disabled: false, emailVerified: false }, {}),
    /verified email/,
  );
});
