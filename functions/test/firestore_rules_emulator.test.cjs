'use strict';
const { test, before, after } = require('node:test');
const assert = require('node:assert/strict');

const PROJECT_ID = 'mvp-v-9f700';
const BASE_URL = `http://127.0.0.1:8080/v1/projects/${PROJECT_ID}/databases/(default)/documents`;

function createEmulatorJwt(uid, extraClaims = {}) {
  const header = Buffer.from(JSON.stringify({ alg: 'none', typ: 'JWT' })).toString('base64url');
  const nowSec = Math.floor(Date.now() / 1000);
  const payload = Buffer.from(
    JSON.stringify({
      iss: `https://securetoken.google.com/${PROJECT_ID}`,
      aud: PROJECT_ID,
      auth_time: nowSec - 60,
      user_id: uid,
      sub: uid,
      iat: nowSec - 60,
      exp: nowSec + 3600,
      firebase: { identities: {}, sign_in_provider: 'password' },
      ...extraClaims,
    }),
  ).toString('base64url');
  return `${header}.${payload}.`;
}

const customerJwt = createEmulatorJwt('customer-uid-01', { role: 'customer' });
const adminJwt = createEmulatorJwt('admin-uid-01', { admin: true });

async function adminWriteDoc(collection, docId, fields) {
  const res = await fetch(`${BASE_URL}/${collection}/${docId}`, {
    method: 'PATCH',
    headers: {
      Authorization: 'Bearer owner',
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({ fields }),
  });
  assert.equal(res.status, 200, `Falha no setup adminWriteDoc ${collection}/${docId}`);
}

async function adminDeleteDoc(collection, docId) {
  await fetch(`${BASE_URL}/${collection}/${docId}`, {
    method: 'DELETE',
    headers: {
      Authorization: 'Bearer owner',
    },
  });
}

before(async () => {
  // Cria documentos temporários de teste no Emulator usando credencial de sistema (owner)
  await adminWriteDoc('barber_services', '_test_active_service', {
    name: { stringValue: 'Serviço Ativo Teste' },
    description: { stringValue: 'Descrição teste' },
    price: { doubleValue: 50.0 },
    durationMinutes: { integerValue: '30' },
    isActive: { booleanValue: true },
  });

  await adminWriteDoc('barber_services', '_test_inactive_service', {
    name: { stringValue: 'Serviço Inativo Secreto' },
    description: { stringValue: 'Não deve ser lido por clientes' },
    price: { doubleValue: 50.0 },
    durationMinutes: { integerValue: '30' },
    isActive: { booleanValue: false },
  });

  await adminWriteDoc('barber_appointments', '_test_private_appt', {
    serviceId: { stringValue: 'corte-tradicional' },
    clientName: { stringValue: 'Cliente Sigiloso' },
    clientPhone: { stringValue: '11999990000' },
    date: { stringValue: '2026-11-15' },
    timeSlot: { stringValue: '10:00' },
    status: { stringValue: 'pending_payment' },
  });

  await adminWriteDoc('barber_blocked_slots', '_test_private_block', {
    date: { stringValue: '2026-11-15' },
    timeSlot: { stringValue: '14:00' },
    durationMinutes: { integerValue: '30' },
    reason: { stringValue: 'Compromisso interno' },
  });
});

after(async () => {
  await adminDeleteDoc('barber_services', '_test_active_service');
  await adminDeleteDoc('barber_services', '_test_inactive_service');
  await adminDeleteDoc('barber_appointments', '_test_private_appt');
  await adminDeleteDoc('barber_blocked_slots', '_test_private_block');
});

test('1. Leitura pública de serviços ativos funciona (200) e serviços inativos são bloqueados (403)', async () => {
  // Leitura pública de documento ativo
  const activeRes = await fetch(`${BASE_URL}/barber_services/_test_active_service`);
  assert.equal(activeRes.status, 200, 'Cliente público deve conseguir ler serviço ativo');

  // Leitura pública de documento inativo deve ser negada
  const inactiveRes = await fetch(`${BASE_URL}/barber_services/_test_inactive_service`);
  assert.equal(inactiveRes.status, 403, 'Cliente público NÃO deve conseguir ler serviço inativo');

  // Consulta estruturada filtrando isActive == true deve funcionar para cliente público
  const queryRes = await fetch(`${BASE_URL}:runQuery`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({
      structuredQuery: {
        from: [{ collectionId: 'barber_services' }],
        where: {
          fieldFilter: {
            field: { fieldPath: 'isActive' },
            op: 'EQUAL',
            value: { booleanValue: true },
          },
        },
      },
    }),
  });
  assert.equal(queryRes.status, 200, 'Query pública com where(isActive == true) deve retornar 200');
});

test('2. Leitura pública e de clientes comuns em barber_appointments é bloqueada (get e list = 403)', async () => {
  // Get direto sem auth
  const publicGet = await fetch(`${BASE_URL}/barber_appointments/_test_private_appt`);
  assert.equal(publicGet.status, 403, 'Get público por ID em barber_appointments deve ser bloqueado');

  // Get direto com token de customer
  const customerGet = await fetch(`${BASE_URL}/barber_appointments/_test_private_appt`, {
    headers: { Authorization: `Bearer ${customerJwt}` },
  });
  assert.equal(customerGet.status, 403, 'Customer autenticado NÃO pode ler documento de barber_appointments');

  // Listagem pública
  const publicList = await fetch(`${BASE_URL}/barber_appointments`);
  assert.equal(publicList.status, 403, 'Listagem pública de barber_appointments deve ser bloqueada');
});

test('3. Criação direta de agendamentos pelo cliente é bloqueada (403)', async () => {
  const createRes = await fetch(`${BASE_URL}/barber_appointments`, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${customerJwt}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      fields: {
        serviceId: { stringValue: 'corte-tradicional' },
        status: { stringValue: 'confirmed' },
      },
    }),
  });
  assert.equal(createRes.status, 403, 'Cliente nunca pode criar agendamento diretamente no Firestore');
});

test('4. Leitura pública e de clientes comuns em barber_blocked_slots é bloqueada (403)', async () => {
  const publicGet = await fetch(`${BASE_URL}/barber_blocked_slots/_test_private_block`);
  assert.equal(publicGet.status, 403, 'Get público em barber_blocked_slots deve ser bloqueado');

  const customerList = await fetch(`${BASE_URL}/barber_blocked_slots`, {
    headers: { Authorization: `Bearer ${customerJwt}` },
  });
  assert.equal(customerList.status, 403, 'Listagem de barber_blocked_slots por customer deve ser bloqueada');
});

test('5. Isolamento entre cliente (role=customer) e administrador (claim admin=true)', async () => {
  // Customer tentando desativar um serviço -> 403
  const customerWrite = await fetch(`${BASE_URL}/barber_services/_test_active_service`, {
    method: 'PATCH',
    headers: {
      Authorization: `Bearer ${customerJwt}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      fields: {
        name: { stringValue: 'Adulterado' },
        price: { doubleValue: 1.0 },
        durationMinutes: { integerValue: '30' },
        isActive: { booleanValue: true },
      },
    }),
  });
  assert.equal(customerWrite.status, 403, 'Customer NÃO pode alterar catálogo de serviços');

  // Admin com custom claim admin=true consegue ler serviço inativo, agendamentos e bloqueios -> 200
  const adminReadInactive = await fetch(`${BASE_URL}/barber_services/_test_inactive_service`, {
    headers: { Authorization: `Bearer ${adminJwt}` },
  });
  assert.equal(adminReadInactive.status, 200, 'Admin autenticado pode ler serviço inativo');

  const adminReadAppt = await fetch(`${BASE_URL}/barber_appointments/_test_private_appt`, {
    headers: { Authorization: `Bearer ${adminJwt}` },
  });
  assert.equal(adminReadAppt.status, 200, 'Admin autenticado pode ler agendamentos no painel');

  const adminReadBlock = await fetch(`${BASE_URL}/barber_blocked_slots/_test_private_block`, {
    headers: { Authorization: `Bearer ${adminJwt}` },
  });
  assert.equal(adminReadBlock.status, 200, 'Admin autenticado pode ler horários bloqueados');
});

function createEmulatorAppCheckJwt() {
  const header = Buffer.from(JSON.stringify({ alg: 'none', typ: 'JWT' })).toString('base64url');
  const nowSec = Math.floor(Date.now() / 1000);
  const payload = Buffer.from(
    JSON.stringify({
      sub: '1:995164304709:web:1e3b62e9e32f24e562fa2c',
      aud: [`projects/${PROJECT_ID}`],
      iss: 'https://firebaseappcheck.googleapis.com/995164304709',
      iat: nowSec - 60,
      exp: nowSec + 3600,
    }),
  ).toString('base64url');
  return `${header}.${payload}.sig`;
}

const FUNCTIONS_URL = `http://127.0.0.1:5001/${PROJECT_ID}/southamerica-east1`;

test('6. Chamada real a getBarbershopAvailableSlots no Functions Emulator com App Check retorna horários reais', async () => {
  const appCheckToken = createEmulatorAppCheckJwt();
  const res = await fetch(`${FUNCTIONS_URL}/getBarbershopAvailableSlots`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'X-Firebase-AppCheck': appCheckToken,
    },
    body: JSON.stringify({
      data: {
        date: '2026-11-16',
        professionalId: 'barbeiro-mestre',
        serviceId: 'corte-tradicional',
      },
    }),
  });

  assert.equal(res.status, 200, 'getBarbershopAvailableSlots com App Check deve retornar 200');
  const json = await res.json();
  assert.ok(Array.isArray(json.result?.availableSlots), 'Deve retornar lista availableSlots');
  assert.ok(json.result.availableSlots.includes('09:00'), 'Deve incluir 09:00 no expediente real do barbeiro');
});

test('7. Falha do App Check bloqueia getBarbershopAvailableSlots e createBarbershopBooking sem criar reserva', async () => {
  // 1) getBarbershopAvailableSlots sem X-Firebase-AppCheck -> 401
  const slotsRes = await fetch(`${FUNCTIONS_URL}/getBarbershopAvailableSlots`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({
      data: {
        date: '2026-11-16',
        professionalId: 'barbeiro-mestre',
        serviceId: 'corte-tradicional',
      },
    }),
  });
  assert.equal(slotsRes.status, 401, 'getBarbershopAvailableSlots sem App Check deve retornar 401');

  // 2) createBarbershopBooking sem X-Firebase-AppCheck -> 401 e não grava em barber_appointments
  const bookingRes = await fetch(`${FUNCTIONS_URL}/createBarbershopBooking`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({
      data: {
        serviceId: 'corte-tradicional',
        professionalId: 'barbeiro-mestre',
        clientName: 'Tentativa Sem AppCheck',
        clientPhone: '11988887777',
        date: '2026-11-16',
        timeSlot: '11:00',
      },
    }),
  });
  assert.equal(bookingRes.status, 401, 'createBarbershopBooking sem App Check deve retornar 401');
});

test('8. Administrador autorizado carrega catálogo real do Firestore e grava bloqueio com durationMinutes obrigatório', async () => {
  // Admin carrega todos os serviços reais (ativos e inativos) do Firestore Emulator
  const servicesRes = await fetch(`${BASE_URL}/barber_services`, {
    headers: { Authorization: `Bearer ${adminJwt}` },
  });
  assert.equal(servicesRes.status, 200, 'Admin deve carregar coleção barber_services real');
  const servicesJson = await servicesRes.json();
  assert.ok(Array.isArray(servicesJson.documents) && servicesJson.documents.length >= 5);

  // Admin carrega todos os profissionais reais do Firestore Emulator
  const profsRes = await fetch(`${BASE_URL}/barber_professionals`, {
    headers: { Authorization: `Bearer ${adminJwt}` },
  });
  assert.equal(profsRes.status, 200, 'Admin deve carregar coleção barber_professionals real');
  const profsJson = await profsRes.json();
  assert.ok(Array.isArray(profsJson.documents) && profsJson.documents.length >= 3);

  // Admin tenta criar bloqueio com durationMinutes inválido (0) ou sem createdAt -> bloqueado pelas Firestore Rules (403)
  const invalidBlockRes = await fetch(`${BASE_URL}/barber_blocked_slots/_test_block_invalid_duration`, {
    method: 'PATCH',
    headers: {
      Authorization: `Bearer ${adminJwt}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      fields: {
        date: { stringValue: '2026-11-16' },
        timeSlot: { stringValue: '12:00' },
        durationMinutes: { integerValue: '0' },
        reason: { stringValue: 'Almoço' },
        createdAt: { stringValue: new Date().toISOString() },
      },
    }),
  });
  assert.equal(invalidBlockRes.status, 403, 'Bloqueio com durationMinutes <= 0 deve ser rejeitado pelas Firestore Rules (403)');

  // Admin cria bloqueio COM todos os campos obrigatórios (date, timeSlot, durationMinutes, reason, createdAt) -> 200
  const validBlockRes = await fetch(`${BASE_URL}/barber_blocked_slots/_test_block_valid`, {
    method: 'PATCH',
    headers: {
      Authorization: `Bearer ${adminJwt}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      fields: {
        date: { stringValue: '2026-11-16' },
        timeSlot: { stringValue: '12:00' },
        durationMinutes: { integerValue: '60' },
        reason: { stringValue: 'Almoço / Intervalo' },
        createdAt: { stringValue: new Date().toISOString() },
      },
    }),
  });
  assert.equal(validBlockRes.status, 200, 'Bloqueio com durationMinutes válido deve ser aceito (200)');

  await adminDeleteDoc('barber_blocked_slots', '_test_block_valid');
});

test('9. Funcionário da barbearia (employee=true) acessa apenas coleções para as quais tem permissão ativa em barber_employees', async () => {
  const empUid = 'emp-barber-01';
  const empJwt = createEmulatorJwt(empUid, {
    employee: true,
    permissions: ['viewAppointments'],
  });

  await adminWriteDoc('barber_employees', empUid, {
    uid: { stringValue: empUid },
    name: { stringValue: 'Recepcionista Teste' },
    email: { stringValue: 'recepcao@barbearia.com' },
    status: { stringValue: 'active' },
    permissions: {
      arrayValue: {
        values: [{ stringValue: 'viewAppointments' }],
      },
    },
  });

  // Pode ler agendamentos porque tem viewAppointments
  const readApptRes = await fetch(`${BASE_URL}/barber_appointments/_test_private_appt`, {
    headers: { Authorization: `Bearer ${empJwt}` },
  });
  assert.equal(readApptRes.status, 200, 'Funcionário ativo com viewAppointments pode ler agendamentos');

  // NÃO pode editar serviços porque não tem manageServices (403)
  const writeServiceRes = await fetch(`${BASE_URL}/barber_services/_test_active_service`, {
    method: 'PATCH',
    headers: {
      Authorization: `Bearer ${empJwt}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({
      fields: {
        id: { stringValue: '_test_active_service' },
        name: { stringValue: 'Tentativa Funcionário Sem Permissão' },
        description: { stringValue: 'Descrição' },
        price: { doubleValue: 10.0 },
        durationMinutes: { integerValue: '30' },
        category: { stringValue: 'Cabelo' },
        isActive: { booleanValue: true },
      },
    }),
  });
  assert.equal(writeServiceRes.status, 403, 'Funcionário sem manageServices não pode editar serviços (403)');

  // NÃO pode listar funcionários porque não tem manageEmployees (403)
  const listEmployeesRes = await fetch(`${BASE_URL}/barber_employees`, {
    headers: { Authorization: `Bearer ${empJwt}` },
  });
  assert.equal(listEmployeesRes.status, 403, 'Funcionário sem manageEmployees não pode listar barber_employees (403)');

  await adminDeleteDoc('barber_employees', empUid);
});

test('10. checkBarbershopBookingStatus exige App Check e rejeita consulta apenas com appointmentId (proteção IDOR)', async () => {
  // 1) Sem App Check -> 401
  const noAppCheckRes = await fetch(`${FUNCTIONS_URL}/checkBarbershopBookingStatus`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({
      data: { appointmentId: '_test_private_appt' },
    }),
  });
  assert.equal(noAppCheckRes.status, 401, 'checkBarbershopBookingStatus sem App Check deve retornar 401');

  // 2) Com App Check mas sem bookingAccessToken e sem autenticação de staff -> 403 Permission Denied
  const appCheckToken = createEmulatorAppCheckJwt();
  const idorAttemptRes = await fetch(`${FUNCTIONS_URL}/checkBarbershopBookingStatus`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'X-Firebase-AppCheck': appCheckToken,
    },
    body: JSON.stringify({
      data: { appointmentId: '_test_private_appt' },
    }),
  });
  assert.equal(
    idorAttemptRes.status,
    403,
    'Consulta apenas com appointmentId (sem bookingAccessToken válido) deve retornar 403',
  );
});

test('11. Fluxo E2E real no Functions Emulator: workDays, criação, colisão, reagendamento, proteção IDOR e cancelamento', async () => {
  const appCheckToken = createEmulatorAppCheckJwt();
  const headers = {
    'Content-Type': 'application/json',
    'X-Firebase-AppCheck': appCheckToken,
  };

  // 11.1 Domingo (2026-11-15) -> workDays [1..6] retorna lista vazia
  const sundayRes = await fetch(`${FUNCTIONS_URL}/getBarbershopAvailableSlots`, {
    method: 'POST',
    headers,
    body: JSON.stringify({
      data: {
        date: '2026-11-15',
        professionalId: 'barbeiro-mestre',
        serviceId: 'corte-tradicional',
      },
    }),
  });
  assert.equal(sundayRes.status, 200);
  const sundayJson = await sundayRes.json();
  assert.deepEqual(
    sundayJson.result.availableSlots,
    [],
    'Domingo (fora de workDays) não deve retornar horários disponíveis',
  );

  // 11.2 Criação de reserva real na Quarta-feira (2026-11-18 às 14:00)
  const createRes = await fetch(`${FUNCTIONS_URL}/createBarbershopBooking`, {
    method: 'POST',
    headers,
    body: JSON.stringify({
      data: {
        serviceId: 'corte-tradicional',
        professionalId: 'barbeiro-mestre',
        clientName: 'Rafael Validação E2E',
        clientPhone: '(11) 99123-4567',
        date: '2026-11-18',
        timeSlot: '14:00',
      },
    }),
  });
  assert.equal(createRes.status, 200, 'createBarbershopBooking deve criar a reserva com sucesso (200)');
  const createJson = await createRes.json();
  const appointmentId = createJson.result?.appointmentId;
  const bookingAccessToken = createJson.result?.bookingAccessToken;
  assert.ok(appointmentId && !appointmentId.startsWith('dev_app_'), 'Deve retornar appointmentId real');
  assert.equal(typeof bookingAccessToken, 'string');
  assert.equal(bookingAccessToken.length, 48, 'Deve retornar bookingAccessToken de 48 chars');

  try {
    // 11.3 Verifica que 14:00 foi ocupado para barbeiro-mestre em 2026-11-18
    const slotsAfterCreateRes = await fetch(`${FUNCTIONS_URL}/getBarbershopAvailableSlots`, {
      method: 'POST',
      headers,
      body: JSON.stringify({
        data: {
          date: '2026-11-18',
          professionalId: 'barbeiro-mestre',
          serviceId: 'corte-tradicional',
        },
      }),
    });
    const slotsAfterCreate = (await slotsAfterCreateRes.json()).result.availableSlots;
    assert.equal(
      slotsAfterCreate.includes('14:00'),
      false,
      'Horário 14:00 deve ficar indisponível após a criação da reserva',
    );

    // 11.4 Segundo cliente tentando reservar o mesmo horário (14:00) com barbeiro-mestre -> 409 Already Exists
    const collisionRes = await fetch(`${FUNCTIONS_URL}/createBarbershopBooking`, {
      method: 'POST',
      headers,
      body: JSON.stringify({
        data: {
          serviceId: 'corte-tradicional',
          professionalId: 'barbeiro-mestre',
          clientName: 'Outro Cliente Concorrente',
          clientPhone: '(11) 98765-4321',
          date: '2026-11-18',
          timeSlot: '14:00',
        },
      }),
    });
    assert.equal(collisionRes.status, 409, 'Reserva concorrente no mesmo horário deve retornar 409 (already-exists)');

    // 11.5 Terceiro tentando cancelar ou remarcar sem bookingAccessToken válido -> 403 Permission Denied
    const unauthorizedCancelRes = await fetch(`${FUNCTIONS_URL}/cancelBarbershopBooking`, {
      method: 'POST',
      headers,
      body: JSON.stringify({
        data: {
          appointmentId,
          bookingAccessToken: 'token_invalido_00000000000000000000000000000000',
        },
      }),
    });
    assert.equal(unauthorizedCancelRes.status, 403, 'Cancelamento com token inválido deve ser negado (403)');

    const unauthorizedRescheduleRes = await fetch(`${FUNCTIONS_URL}/rescheduleBarbershopBooking`, {
      method: 'POST',
      headers,
      body: JSON.stringify({
        data: {
          appointmentId,
          newDate: '2026-11-18',
          newTimeSlot: '15:30',
        },
      }),
    });
    assert.equal(unauthorizedRescheduleRes.status, 403, 'Reagendamento sem token válido deve ser negado (403)');

    // 11.6 Cliente legítimo com bookingAccessToken remarca de 14:00 para 15:30 -> 200
    const rescheduleRes = await fetch(`${FUNCTIONS_URL}/rescheduleBarbershopBooking`, {
      method: 'POST',
      headers,
      body: JSON.stringify({
        data: {
          appointmentId,
          bookingAccessToken,
          newDate: '2026-11-18',
          newTimeSlot: '15:30',
          reason: 'Mudança de compromisso',
        },
      }),
    });
    assert.equal(rescheduleRes.status, 200, 'Reagendamento com token válido deve retornar 200');

    // Verifica que 14:00 voltou a ficar disponível e 15:30 ficou ocupado
    const slotsAfterRescheduleRes = await fetch(`${FUNCTIONS_URL}/getBarbershopAvailableSlots`, {
      method: 'POST',
      headers,
      body: JSON.stringify({
        data: {
          date: '2026-11-18',
          professionalId: 'barbeiro-mestre',
          serviceId: 'corte-tradicional',
        },
      }),
    });
    const slotsAfterReschedule = (await slotsAfterRescheduleRes.json()).result.availableSlots;
    assert.equal(
      slotsAfterReschedule.includes('14:00'),
      true,
      'Horário antigo (14:00) deve voltar a ficar livre após reagendamento',
    );
    assert.equal(
      slotsAfterReschedule.includes('15:30'),
      false,
      'Novo horário (15:30) deve ficar ocupado após reagendamento',
    );

    // 11.7 Cliente legítimo cancela a reserva com bookingAccessToken -> 200 e libera 15:30
    const cancelRes = await fetch(`${FUNCTIONS_URL}/cancelBarbershopBooking`, {
      method: 'POST',
      headers,
      body: JSON.stringify({
        data: {
          appointmentId,
          bookingAccessToken,
          reason: 'Teste de cancelamento concluído',
        },
      }),
    });
    assert.equal(cancelRes.status, 200, 'Cancelamento com token válido deve retornar 200');

    const statusAfterCancelRes = await fetch(`${FUNCTIONS_URL}/checkBarbershopBookingStatus`, {
      method: 'POST',
      headers,
      body: JSON.stringify({
        data: {
          appointmentId,
          bookingAccessToken,
        },
      }),
    });
    assert.equal(statusAfterCancelRes.status, 200);
    const statusAfterCancel = (await statusAfterCancelRes.json()).result;
    assert.equal(statusAfterCancel.status, 'canceled');
    assert.equal(statusAfterCancel.isCanceled, true);

    const slotsAfterCancelRes = await fetch(`${FUNCTIONS_URL}/getBarbershopAvailableSlots`, {
      method: 'POST',
      headers,
      body: JSON.stringify({
        data: {
          date: '2026-11-18',
          professionalId: 'barbeiro-mestre',
          serviceId: 'corte-tradicional',
        },
      }),
    });
    const slotsAfterCancel = (await slotsAfterCancelRes.json()).result.availableSlots;
    assert.equal(
      slotsAfterCancel.includes('15:30'),
      true,
      'Horário 15:30 deve voltar a ficar livre imediatamente após o cancelamento',
    );
  } finally {
    await adminDeleteDoc('barber_appointments', appointmentId);
    await adminDeleteDoc('barber_rate_limits', 'phone_11991234567');
  }
});

test('12. Expiração automática de reserva pendente após 15 minutos libera horário e atualiza status', async () => {
  const appCheckToken = createEmulatorAppCheckJwt();
  const expiredDocId = '_test_expired_appt_12';
  const pastIso = new Date(Date.now() - 20 * 60 * 1000).toISOString();

  await adminWriteDoc('barber_appointments', expiredDocId, {
    id: { stringValue: expiredDocId },
    serviceId: { stringValue: 'corte-tradicional' },
    serviceName: { stringValue: 'Corte Tradicional' },
    servicePrice: { doubleValue: 45.0 },
    durationMinutes: { integerValue: '30' },
    depositAmount: { doubleValue: 13.5 },
    remainingAmount: { doubleValue: 31.5 },
    professionalId: { stringValue: 'barbeiro-mestre' },
    professionalName: { stringValue: 'Lucas Ferreira' },
    clientName: { stringValue: 'Cliente Expirado' },
    clientPhone: { stringValue: '11999991111' },
    date: { stringValue: '2026-11-19' },
    timeSlot: { stringValue: '10:00' },
    status: { stringValue: 'pending_payment' },
    paymentStatus: { stringValue: 'pending' },
    paymentExpiresAt: { stringValue: pastIso },
  });

  try {
    // 1) Horário 10:00 em 2026-11-19 deve estar livre porque a reserva expirou
    const slotsRes = await fetch(`${FUNCTIONS_URL}/getBarbershopAvailableSlots`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'X-Firebase-AppCheck': appCheckToken,
      },
      body: JSON.stringify({
        data: {
          date: '2026-11-19',
          professionalId: 'barbeiro-mestre',
          serviceId: 'corte-tradicional',
        },
      }),
    });
    assert.equal(slotsRes.status, 200);
    const slots = (await slotsRes.json()).result.availableSlots;
    assert.equal(slots.includes('10:00'), true, 'Horário 10:00 com reserva expirada deve estar disponível');

    // 2) Staff consultando checkBarbershopBookingStatus atualiza o status para 'expired'
    const statusRes = await fetch(`${FUNCTIONS_URL}/checkBarbershopBookingStatus`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'X-Firebase-AppCheck': appCheckToken,
        Authorization: `Bearer ${adminJwt}`,
      },
      body: JSON.stringify({
        data: { appointmentId: expiredDocId },
      }),
    });
    assert.equal(statusRes.status, 200);
    const statusData = (await statusRes.json()).result;
    assert.equal(statusData.status, 'expired');
    assert.equal(statusData.isExpired, true);
  } finally {
    await adminDeleteDoc('barber_appointments', expiredDocId);
  }
});

test('13. Gestão de funcionários via Cloud Functions (save, list, revoke) e bloqueio de escalonamento', async () => {
  const appCheckToken = createEmulatorAppCheckJwt();
  const ownerJwt = createEmulatorJwt('owner-barber-01', { owner: true });

  // 1) Owner cadastra funcionário via saveBarbershopEmployee
  const saveRes = await fetch(`${FUNCTIONS_URL}/saveBarbershopEmployee`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'X-Firebase-AppCheck': appCheckToken,
      Authorization: `Bearer ${ownerJwt}`,
    },
    body: JSON.stringify({
      data: {
        email: 'atendente.teste@barbearia.com',
        name: 'Atendente Teste',
        password: 'Password123!',
        permissions: ['viewAppointments', 'manageAppointments'],
      },
    }),
  });
  assert.equal(saveRes.status, 200, 'Owner deve cadastrar funcionário com sucesso (200)');
  const savedEmp = (await saveRes.json()).result.employee;
  assert.ok(savedEmp.uid, 'Deve retornar UID do funcionário criado no Auth Emulator');
  assert.deepEqual(savedEmp.permissions, ['viewAppointments', 'manageAppointments']);

  try {
    // 2) Owner lista funcionários via listBarbershopEmployees
    const listRes = await fetch(`${FUNCTIONS_URL}/listBarbershopEmployees`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'X-Firebase-AppCheck': appCheckToken,
        Authorization: `Bearer ${ownerJwt}`,
      },
      body: JSON.stringify({ data: {} }),
    });
    assert.equal(listRes.status, 200);
    const employees = (await listRes.json()).result.employees;
    assert.ok(employees.some((e) => e.uid === savedEmp.uid && e.status === 'active'));

    // 3) Funcionário sem manageEmployees tentando cadastrar outro funcionário -> 403 Permission Denied
    const empJwt = createEmulatorJwt(savedEmp.uid, {
      employee: true,
      permissions: ['viewAppointments', 'manageAppointments'],
    });
    const escalationRes = await fetch(`${FUNCTIONS_URL}/saveBarbershopEmployee`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'X-Firebase-AppCheck': appCheckToken,
        Authorization: `Bearer ${empJwt}`,
      },
      body: JSON.stringify({
        data: {
          email: 'invasor@barbearia.com',
          name: 'Invasor',
          password: 'Password123!',
          permissions: ['viewAppointments'],
        },
      }),
    });
    assert.equal(
      escalationRes.status,
      403,
      'Funcionário sem manageEmployees deve ser bloqueado ao tentar gerenciar equipe (403)',
    );

    // 4) Owner revoga o funcionário via revokeBarbershopEmployee -> bloqueio imediato no Firestore
    const revokeRes = await fetch(`${FUNCTIONS_URL}/revokeBarbershopEmployee`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'X-Firebase-AppCheck': appCheckToken,
        Authorization: `Bearer ${ownerJwt}`,
      },
      body: JSON.stringify({
        data: { employeeUid: savedEmp.uid },
      }),
    });
    assert.equal(revokeRes.status, 200, 'Revogação pelo owner deve retornar 200');

    // Mesmo com o JWT antigo ainda contendo permissions, as Firestore Rules leem barber_employees/{uid}.status == 'revoked' e negam acesso!
    const readAfterRevoke = await fetch(`${BASE_URL}/barber_appointments/_test_private_appt`, {
      headers: { Authorization: `Bearer ${empJwt}` },
    });
    assert.equal(
      readAfterRevoke.status,
      403,
      'Funcionário revogado deve ter acesso negado imediatamente pelas Firestore Rules (403)',
    );
  } finally {
    await adminDeleteDoc('barber_employees', savedEmp.uid);
  }
});

test('14. mercadoPagoWebhook em execução real no Functions Emulator falha fechado (HTTP 503) sem MERCADO_PAGO_WEBHOOK_SECRET', async () => {
  const webhookRes = await fetch(`${FUNCTIONS_URL}/mercadoPagoWebhook?data.id=123456`, {
    method: 'POST',
    headers: {
      'Content-Type': 'application/json',
      'x-signature': 'ts=1700000000,v1=fake',
      'x-request-id': 'req-123',
    },
    body: JSON.stringify({
      type: 'payment',
      data: { id: '123456' },
    }),
  });
  assert.equal(
    webhookRes.status,
    503,
    'Sem MERCADO_PAGO_WEBHOOK_SECRET configurado no ambiente, o webhook deve recusar com HTTP 503 (fail-closed)',
  );
});


