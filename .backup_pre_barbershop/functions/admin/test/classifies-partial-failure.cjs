'use strict';
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { describeFailure } = require('../owner-claim-logic.cjs');

test('failure after claims are written is classified as partial', () => {
  assert.match(
    describeFailure('written', 'refresh-token invalidation', 'service unavailable'),
    /^PARTIALLY COMPLETED: claims were written/,
  );
});
