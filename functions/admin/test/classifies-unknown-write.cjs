'use strict';
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { describeFailure } = require('../owner-claim-logic.cjs');

test('claim update error is classified as unknown outcome', () => {
  assert.match(
    describeFailure('attempting', 'claim update', 'connection lost'),
    /^CLAIM UPDATE OUTCOME UNKNOWN:/,
  );
});
