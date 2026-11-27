'use strict';

// Administrative utility. Never expose this as an application endpoint.
// Authorization comes from ADC and the caller's IAM permissions on the project.

const { readFileSync } = require('node:fs');
const { resolve } = require('node:path');
const { isDeepStrictEqual } = require('node:util');
const { applicationDefault, initializeApp, deleteApp } = require('firebase-admin/app');
const { getAuth } = require('firebase-admin/auth');
const { createInterface } = require('node:readline/promises');
const { stdin, stdout } = require('node:process');
const {
  describeFailure,
  prepareClaims,
  verifyFinalClaims,
} = require('./owner-claim-logic.cjs');

function usage() {
  console.error('Usage: node admin/manage-owner-claim.cjs <grant|revoke> <project-id> <auth-uid>');
  process.exitCode = 2;
}

function expectedProjectId() {
  const configPath = resolve(__dirname, '../../firebase.json');
  const config = JSON.parse(readFileSync(configPath, 'utf8'));
  const dartConfig = config.flutter?.platforms?.dart;
  const projectId = dartConfig?.projectId || dartConfig?.['lib/firebase_options.dart']?.projectId;
  if (typeof projectId !== 'string' || !/^[a-z][a-z0-9-]{4,28}[a-z0-9]$/.test(projectId)) {
    throw new Error('firebase.json has no valid Flutter projectId; refusing to run without a local project reference.');
  }
  return projectId;
}

function maskEmail(email) {
  if (typeof email !== 'string' || !email.includes('@')) return '(no email)';
  const [local, domain] = email.split('@');
  const visible = local.length > 1 ? local[0] : '';
  return `${visible}***@${domain}`;
}

async function confirm(operation, projectId, uid) {
  if (!stdin.isTTY || !stdout.isTTY) {
    throw new Error('An interactive terminal is required for the confirmation step.');
  }

  const phrase = `${operation.toUpperCase()} ${projectId}/${uid}`;
  const terminal = createInterface({ input: stdin, output: stdout });
  try {
    const answer = await terminal.question(`Type exactly "${phrase}" to continue: `);
    return answer === phrase;
  } finally {
    terminal.close();
  }
}

async function main() {
  const [operation, projectId, uid, ...extra] = process.argv.slice(2);
  if (!['grant', 'revoke'].includes(operation) || !projectId || !uid || extra.length > 0) {
    usage();
    return;
  }
  if (!/^[a-z][a-z0-9-]{4,28}[a-z0-9]$/.test(projectId)) {
    throw new Error('The Firebase project ID has an invalid format.');
  }
  if (uid.length > 128 || /[\u0000-\u001f\u007f]/.test(uid)) {
    throw new Error('The Auth UID must be a non-empty value of at most 128 characters.');
  }

  const expected = expectedProjectId();
  if (projectId !== expected) {
    throw new Error(`Target project does not match firebase.json. Expected "${expected}"; no Firebase request was made.`);
  }

  const appName = `owner-claim-admin-${process.pid}`;
  const app = initializeApp({ credential: applicationDefault(), projectId }, appName);
  let claimUpdateState = 'not-started';
  let failureStage = 'account lookup';
  try {
    const auth = getAuth(app);
    const user = await auth.getUser(uid);

    const currentClaims = user.customClaims || {};
    const nextClaims = prepareClaims(operation, user, currentClaims);

    console.log('Target account review:');
    console.log(`  Operation: ${operation}`);
    console.log(`  Project: ${projectId} (matches firebase.json Flutter projectId)`);
    console.log(`  Auth UID: ${user.uid}`);
    console.log(`  Email: ${maskEmail(user.email)}`);
    console.log(`  Display name: ${user.displayName || '(not set)'}`);
    console.log(`  Account enabled: ${!user.disabled}`);
    console.log(`  Email verified: ${user.emailVerified}`);

    failureStage = 'operator confirmation';
    if (!(await confirm(operation, projectId, user.uid))) {
      console.log('No changes made: confirmation did not match.');
      return;
    }

    const claimsChanged = !isDeepStrictEqual(currentClaims, nextClaims);
    failureStage = 'claim update';
    if (claimsChanged) {
      // setCustomUserClaims replaces the whole map. Preserve the snapshot of
      // unrelated claims; concurrent writers must be serialized operationally.
      claimUpdateState = 'attempting';
      await auth.setCustomUserClaims(
        user.uid,
        Object.keys(nextClaims).length ? nextClaims : null,
      );
      claimUpdateState = 'written';
    } else {
      claimUpdateState = 'already-current';
    }

    failureStage = 'refresh-token invalidation';
    await auth.revokeRefreshTokens(user.uid);

    failureStage = 'final claim verification';
    const updatedUser = await auth.getUser(user.uid);
    const updatedClaims = updatedUser.customClaims || {};
    if (!verifyFinalClaims(operation, currentClaims, updatedClaims)) {
      throw new Error('Final claim verification failed: required claims or preservation of unrelated claims did not match.');
    }

    console.log(operation === 'grant'
      ? `Owner claim granted for Auth UID ${user.uid}. The account must sign in again to receive it.`
      : `Owner and legacy seller claims removed for Auth UID ${user.uid}. The account must sign in again; already-issued ID tokens may remain valid until expiry.`);
  } catch (error) {
    const detail = error instanceof Error ? error.message : String(error);
    throw new Error(describeFailure(claimUpdateState, failureStage, detail));
  } finally {
    try {
      await deleteApp(app);
    } catch (error) {
      const detail = error instanceof Error ? error.message : String(error);
      console.error(
        `Admin SDK cleanup failed after claim state "${claimUpdateState}": ${detail}`,
      );
      process.exitCode = 1;
    }
  }
}

main().catch((error) => {
  console.error(`Owner claim operation failed: ${error.message}`);
  process.exitCode = 1;
});
