'use strict';

const { isDeepStrictEqual } = require('node:util');

function prepareClaims(operation, user, currentClaims = {}) {
  if (operation !== 'grant' && operation !== 'revoke') {
    throw new Error('Unsupported owner claim operation.');
  }

  if (operation === 'grant') {
    if (user.disabled) {
      throw new Error('The target Auth account is disabled. No changes made.');
    }
    if (!user.emailVerified) {
      throw new Error('The target Auth account does not have a verified email. No changes made.');
    }
    if (currentClaims.employee === true) {
      throw new Error('The target account is an employee. Resolve its existing store access before granting owner status.');
    }
  }

  const nextClaims = { ...currentClaims };
  if (operation === 'grant') {
    nextClaims.owner = true;
  } else {
    delete nextClaims.owner;
  }
  delete nextClaims.seller;
  return nextClaims;
}

function unrelatedClaims(claims) {
  return Object.fromEntries(
    Object.entries(claims).filter(([key]) => key !== 'owner' && key !== 'seller'),
  );
}

function verifyFinalClaims(operation, previousClaims, actualClaims) {
  const preservesUnrelated = isDeepStrictEqual(
    unrelatedClaims(actualClaims),
    unrelatedClaims(previousClaims),
  );
  if (operation === 'grant') {
    return actualClaims.owner === true
      && !Object.hasOwn(actualClaims, 'seller')
      && preservesUnrelated;
  }
  if (operation === 'revoke') {
    return !Object.hasOwn(actualClaims, 'owner')
      && !Object.hasOwn(actualClaims, 'seller')
      && preservesUnrelated;
  }
  return false;
}

function describeFailure(claimUpdateState, failureStage, detail) {
  if (claimUpdateState === 'written' || claimUpdateState === 'already-current') {
    const status = claimUpdateState === 'written'
      ? 'claims were written'
      : 'claims were already in the requested state';
    return `PARTIALLY COMPLETED: ${status}, but ${failureStage} failed. Do not assume token invalidation or final verification succeeded. Inspect Firebase Authentication before retrying. Cause: ${detail}`;
  }
  if (claimUpdateState === 'attempting') {
    return `CLAIM UPDATE OUTCOME UNKNOWN: the claim update request failed during ${failureStage}; the server-side result could not be confirmed. Inspect Firebase Authentication before retrying. Cause: ${detail}`;
  }
  return detail;
}

module.exports = {
  describeFailure,
  prepareClaims,
  verifyFinalClaims,
};
