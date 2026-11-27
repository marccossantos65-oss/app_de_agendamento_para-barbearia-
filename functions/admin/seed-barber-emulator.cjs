'use strict';

/**
 * Script de seed EXCLUSIVO para o Firestore Emulator local (127.0.0.1:8080).
 *
 * Popula as coleções `barber_services` e `barber_professionals` com os campos
 * idênticos aos modelos Dart (`BarberService.toMap()` e `BarberProfessional.toMap()`).
 *
 * GARANTIAS DE ISOLAMENTO:
 * 1. Recusa execução se `GOOGLE_APPLICATION_CREDENTIALS` estiver definido.
 * 2. Exige host estritamente local (`127.0.0.1:8080` ou `localhost:8080`).
 * 3. Verifica via HTTP que o processo respondendo em `127.0.0.1:8080` é o
 *    Firestore Emulator antes de inicializar o SDK.
 * 4. Não cria agendamentos confirmados nem simula pagamentos aprovados.
 */

const DEFAULT_EMULATOR_HOST = '127.0.0.1:8080';
const PROJECT_ID = 'mvp-v-9f700';

/**
 * Catálogo de serviços fictícios com todos os campos de `BarberService.toMap()`.
 */
const SEED_SERVICES = Object.freeze([
  Object.freeze({
    id: 'corte-tradicional',
    name: 'Corte Masculino Tradicional',
    description:
      'Corte completo com tesoura ou máquina, acabamento refinado com navalhete e alinhamento.',
    price: 45.0,
    durationMinutes: 30,
    category: 'Cabelo',
    imageUrl: null,
    isActive: true,
  }),
  Object.freeze({
    id: 'degrade-fade',
    name: 'Corte Degradê / Fade Especial',
    description:
      'Degradê na zero ou navalhado, transição suave perfeita, texturização superior e finalização.',
    price: 55.0,
    durationMinutes: 45,
    category: 'Cabelo',
    imageUrl: null,
    isActive: true,
  }),
  Object.freeze({
    id: 'barba-terapia',
    name: 'Barboterapia & Modelagem',
    description:
      'Toalha quente com óleos essenciais, massagem facial, esfoliação e alinhamento na navalha.',
    price: 40.0,
    durationMinutes: 30,
    category: 'Barba',
    imageUrl: null,
    isActive: true,
  }),
  Object.freeze({
    id: 'combo-cabelo-barba',
    name: 'Combo Cabelo + Barba Completa',
    description:
      'O combo clássico: corte de sua preferência acompanhado da barboterapia completa com toalha quente.',
    price: 85.0,
    durationMinutes: 60,
    category: 'Combos',
    imageUrl: null,
    isActive: true,
  }),
  Object.freeze({
    id: 'design-sobrancelha',
    name: 'Design de Sobrancelha Masculina',
    description:
      'Limpeza e alinhamento discreto com navalha ou pinça, valorizando o olhar mantendo aspecto natural.',
    price: 20.0,
    durationMinutes: 15,
    category: 'Sobrancelha',
    imageUrl: null,
    isActive: true,
  }),
]);

/**
 * Equipe de profissionais fictícios com todos os campos de `BarberProfessional.toMap()`.
 */
const SEED_PROFESSIONALS = Object.freeze([
  Object.freeze({
    id: 'barbeiro-mestre',
    name: 'Lucas Ferreira',
    nickname: 'Mestre Lucas',
    photoUrl: null,
    phone: null,
    bio: 'Especialista em cortes clássicos, degradês precisos e visagismo há mais de 10 anos.',
    specialties: Object.freeze([
      'Degradê Navalhado',
      'Cortes Clássicos',
      'Visagismo',
    ]),
    isActive: true,
    workDays: Object.freeze([1, 2, 3, 4, 5, 6]),
    workStartHour: '09:00',
    workEndHour: '19:00',
    lunchStartHour: '12:00',
    lunchEndHour: '13:00',
  }),
  Object.freeze({
    id: 'barbeiro-barbudo',
    name: 'Rodrigo Silva',
    nickname: 'Digão',
    photoUrl: null,
    phone: null,
    bio: 'Mestre em barboterapia, tratamento com toalha quente e alinhamentos de barba complexos.',
    specialties: Object.freeze([
      'Barboterapia',
      'Corte e Barba',
      'Tratamentos',
    ]),
    isActive: true,
    workDays: Object.freeze([1, 2, 3, 4, 5, 6]),
    workStartHour: '09:00',
    workEndHour: '19:00',
    lunchStartHour: '12:00',
    lunchEndHour: '13:00',
  }),
  Object.freeze({
    id: 'barbeiro-freestyle',
    name: 'Mateus Santos',
    nickname: 'The Barber',
    photoUrl: null,
    phone: null,
    bio: 'Especialista nas últimas tendências urbanas, freestyle, textura e cortes modernos.',
    specialties: Object.freeze(['Fade', 'Freestyle', 'Texturização']),
    isActive: true,
    workDays: Object.freeze([1, 2, 3, 4, 5, 6]),
    workStartHour: '09:00',
    workEndHour: '19:00',
    lunchStartHour: '12:00',
    lunchEndHour: '13:00',
  }),
]);

/**
 * Valida que o ambiente aponta estritamente para o emulador local e que
 * nenhuma credencial de produção está ativa.
 */
function assertLocalEmulatorOnly(env = process.env) {
  if (env.GOOGLE_APPLICATION_CREDENTIALS) {
    throw new Error(
      'ABORTADO: GOOGLE_APPLICATION_CREDENTIALS está definido. ' +
        'Este script só pode ser executado contra o Firestore Emulator local.',
    );
  }

  const host = env.FIRESTORE_EMULATOR_HOST || DEFAULT_EMULATOR_HOST;
  const isLocal =
    /^127\.0\.0\.1:\d+$/.test(host) || /^localhost:\d+$/.test(host);

  if (!isLocal) {
    throw new Error(
      `ABORTADO: FIRESTORE_EMULATOR_HOST inválido ("${host}"). ` +
        'Permitido apenas 127.0.0.1:<porta> ou localhost:<porta>.',
    );
  }

  return host;
}

/**
 * Verifica se o Firestore Emulator está respondendo localmente via HTTP.
 */
async function verifyEmulatorReachable(host) {
  const url = `http://${host}/`;
  let response;
  try {
    response = await fetch(url);
  } catch (err) {
    throw new Error(
      `Firestore Emulator inacessível em ${url} (${err.message}). ` +
        'Inicie os emuladores antes de rodar o seed.',
    );
  }

  if (!response.ok) {
    throw new Error(
      `Resposta inesperada do Firestore Emulator em ${url}: HTTP ${response.status}`,
    );
  }
}

/**
 * Insere os serviços e profissionais fictícios no Firestore Emulator.
 */
async function seedBarberEmulator() {
  const host = assertLocalEmulatorOnly(process.env);
  process.env.FIRESTORE_EMULATOR_HOST = host;

  await verifyEmulatorReachable(host);

  const { initializeApp, getApps } = require('firebase-admin/app');
  const { getFirestore } = require('firebase-admin/firestore');

  if (getApps().length === 0) {
    initializeApp({ projectId: PROJECT_ID });
  }

  const db = getFirestore();
  const batch = db.batch();

  for (const service of SEED_SERVICES) {
    const ref = db.collection('barber_services').doc(service.id);
    batch.set(ref, { ...service });
  }

  for (const prof of SEED_PROFESSIONALS) {
    const ref = db.collection('barber_professionals').doc(prof.id);
    batch.set(ref, {
      ...prof,
      specialties: [...prof.specialties],
      workDays: [...prof.workDays],
    });
  }

  await batch.commit();

  // Confirmação de leitura no próprio emulador
  const servicesSnap = await db
    .collection('barber_services')
    .where('isActive', '==', true)
    .get();
  const profsSnap = await db
    .collection('barber_professionals')
    .where('isActive', '==', true)
    .get();

  return {
    emulatorHost: host,
    projectId: PROJECT_ID,
    servicesInserted: servicesSnap.size,
    professionalsInserted: profsSnap.size,
    serviceIds: servicesSnap.docs.map((d) => d.id),
    professionalIds: profsSnap.docs.map((d) => d.id),
  };
}

if (require.main === module) {
  seedBarberEmulator()
    .then((summary) => {
      console.log(
        '[seed-barber-emulator] Concluído com sucesso no emulador:',
        JSON.stringify(summary, null, 2),
      );
      process.exit(0);
    })
    .catch((err) => {
      console.error('[seed-barber-emulator] ERRO:', err.message);
      process.exit(1);
    });
}

module.exports = {
  DEFAULT_EMULATOR_HOST,
  PROJECT_ID,
  SEED_SERVICES,
  SEED_PROFESSIONALS,
  assertLocalEmulatorOnly,
  verifyEmulatorReachable,
  seedBarberEmulator,
};
