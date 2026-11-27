'use strict';
const { test } = require('node:test');
const assert = require('node:assert/strict');
const {
  SEED_SERVICES,
  SEED_PROFESSIONALS,
  assertLocalEmulatorOnly,
} = require('../admin/seed-barber-emulator.cjs');

const EXPECTED_SERVICE_KEYS = [
  'id',
  'name',
  'description',
  'price',
  'durationMinutes',
  'category',
  'imageUrl',
  'isActive',
].sort();

const EXPECTED_PROFESSIONAL_KEYS = [
  'id',
  'name',
  'nickname',
  'photoUrl',
  'phone',
  'bio',
  'specialties',
  'isActive',
  'workDays',
  'workStartHour',
  'workEndHour',
  'lunchStartHour',
  'lunchEndHour',
].sort();

test('SEED_SERVICES possui exatamente os campos de BarberService.toMap() e isActive booleano true', () => {
  assert.ok(SEED_SERVICES.length >= 5);
  for (const service of SEED_SERVICES) {
    assert.deepEqual(Object.keys(service).sort(), EXPECTED_SERVICE_KEYS);
    assert.equal(typeof service.id, 'string');
    assert.ok(service.id.length > 0);
    assert.equal(typeof service.name, 'string');
    assert.equal(typeof service.description, 'string');
    assert.equal(typeof service.price, 'number');
    assert.ok(service.price > 0);
    assert.equal(typeof service.durationMinutes, 'number');
    assert.ok(service.durationMinutes > 0);
    assert.equal(typeof service.category, 'string');
    assert.strictEqual(service.isActive, true);
  }
});

test('SEED_PROFESSIONALS possui exatamente os campos de BarberProfessional.toMap() e isActive booleano true', () => {
  assert.ok(SEED_PROFESSIONALS.length >= 3);
  for (const prof of SEED_PROFESSIONALS) {
    assert.deepEqual(Object.keys(prof).sort(), EXPECTED_PROFESSIONAL_KEYS);
    assert.equal(typeof prof.id, 'string');
    assert.ok(prof.id.length > 0);
    assert.equal(typeof prof.name, 'string');
    assert.ok(Array.isArray(prof.specialties));
    assert.ok(Array.isArray(prof.workDays));
    assert.strictEqual(prof.isActive, true);
    assert.match(prof.workStartHour, /^\d{2}:\d{2}$/);
    assert.match(prof.workEndHour, /^\d{2}:\d{2}$/);
  }
});

test('assertLocalEmulatorOnly bloqueia execução quando GOOGLE_APPLICATION_CREDENTIALS está presente', () => {
  assert.throws(
    () =>
      assertLocalEmulatorOnly({
        GOOGLE_APPLICATION_CREDENTIALS: '/path/to/service-account.json',
        FIRESTORE_EMULATOR_HOST: '127.0.0.1:8080',
      }),
    /GOOGLE_APPLICATION_CREDENTIALS/,
  );
});

test('assertLocalEmulatorOnly bloqueia hosts remotos e aceita apenas localhost ou 127.0.0.1', () => {
  assert.throws(
    () =>
      assertLocalEmulatorOnly({
        FIRESTORE_EMULATOR_HOST: 'firestore.googleapis.com:443',
      }),
    /FIRESTORE_EMULATOR_HOST inválido/,
  );

  assert.equal(assertLocalEmulatorOnly({}), '127.0.0.1:8080');
  assert.equal(
    assertLocalEmulatorOnly({ FIRESTORE_EMULATOR_HOST: 'localhost:8080' }),
    'localhost:8080',
  );
});
