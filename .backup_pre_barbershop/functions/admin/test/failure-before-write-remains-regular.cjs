'use strict';
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { describeFailure } = require('../owner-claim-logic.cjs');

test('failure before claim update remains a regular failure', () => {
  assert.equal(
    describeFailure('not-started', 'account lookup', 'user not found'),
    'user not found',
  );
});
