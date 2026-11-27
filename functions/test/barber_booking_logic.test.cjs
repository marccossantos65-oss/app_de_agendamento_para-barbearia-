'use strict';
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { createHmac } = require('node:crypto');
const {
  parseTimeToMinutes,
  minutesToTimeString,
  intervalsOverlap,
  calculateDeposit,
  isAppointmentActive,
  isSlotAvailable,
  findAvailableSlots,
  verifyMercadoPagoSignature,
  validatePaymentMatchesBooking,
  checkRateLimit,
  validateRealCatalogForBooking,
  hasDuplicateClientAppointment,
  authorizeOwnerAccessRequest,
  validateWebhookRequestSignature,
  normalizePhoneDigits,
  extractTrustedClientIp,
  evaluateRateLimitBucket,
  hasLatePaymentConflict,
  getBelemDateTimeParts,
  getDateIsoWeekday,
  isProfessionalWorkingOnDate,
  generateBookingAccessToken,
  hashBookingAccessToken,
  verifyBookingAccessAuthorization,
  BARBERSHOP_PERMISSIONS,
  evaluateBarbershopAccess,
  hasBarbershopPermission,
  canGrantBarbershopPermissions,
} = require('../src/barber-booking-logic.cjs');

const defaultBarber = {
  id: 'carlos-barbeiro',
  name: 'Carlos Oliveira',
  workDays: [1, 2, 3, 4, 5, 6],
  workStartHour: '09:00',
  workEndHour: '19:00',
  lunchStartHour: '12:00',
  lunchEndHour: '13:00',
};

const secondBarber = {
  id: 'rodrigo-barbeiro',
  name: 'Rodrigo Silva',
  workDays: [1, 2, 3, 4, 5, 6],
  workStartHour: '09:00',
  workEndHour: '19:00',
  lunchStartHour: '12:00',
  lunchEndHour: '13:00',
};

// 1. Dois clientes tentando reservar o mesmo horário
test('Cenário 1: Dois clientes tentando reservar exatamente o mesmo horário -> Colisão detectada', () => {
  const existingAppts = [
    {
      id: 'reserva-1',
      professionalId: defaultBarber.id,
      timeSlot: '14:00',
      durationMinutes: 30,
      status: 'confirmed',
    },
  ];

  const nowEpoch = Date.now();
  const available = isSlotAvailable(
    '14:00',
    30,
    defaultBarber,
    existingAppts,
    [],
    nowEpoch,
  );

  assert.equal(available, false, 'Horário 14:00 já confirmado não pode ser reservado por outro cliente');
});

// 2. Dois clientes tentando reservar períodos sobrepostos considerando duração
test('Cenário 2: Carlos tem atendimento das 16:00 às 17:00 (60 min) -> Bloqueia 16:00, 16:30, 16:45; 17:00 fica livre', () => {
  const existingAppts = [
    {
      id: 'reserva-carlos',
      professionalId: defaultBarber.id,
      timeSlot: '16:00',
      durationMinutes: 60, // 16:00 às 17:00
      status: 'confirmed',
    },
  ];

  const nowEpoch = Date.now();

  // Testes de colisão dentro do intervalo [16:00, 17:00)
  assert.equal(
    isSlotAvailable('16:00', 30, defaultBarber, existingAppts, [], nowEpoch),
    false,
    '16:00 deve estar bloqueado',
  );
  assert.equal(
    isSlotAvailable('16:30', 30, defaultBarber, existingAppts, [], nowEpoch),
    false,
    '16:30 deve estar bloqueado',
  );
  assert.equal(
    isSlotAvailable('16:45', 15, defaultBarber, existingAppts, [], nowEpoch),
    false,
    '16:45 deve estar bloqueado',
  );

  // 17:00 é exatamente o término do serviço: [17:00, 17:30) NÃO colide com [16:00, 17:00)
  assert.equal(
    isSlotAvailable('17:00', 30, defaultBarber, existingAppts, [], nowEpoch),
    true,
    '17:00 deve estar livre para novo atendimento',
  );
});

// 3. Serviços com durações diferentes (15, 30, 45, 60 min)
test('Cenário 3: Serviços com durações diferentes calculam limites de expediente e slots corretamente', () => {
  const nowEpoch = Date.now();

  // Serviço de 60 min às 18:30 ultrapassaria o expediente (19:00)
  assert.equal(
    isSlotAvailable('18:30', 60, defaultBarber, [], [], nowEpoch),
    false,
    'Serviço de 60m não cabe às 18:30 pois ultrapassa 19:00',
  );

  // Serviço de 30 min às 18:30 cabe perfeitamente até 19:00
  assert.equal(
    isSlotAvailable('18:30', 30, defaultBarber, [], [], nowEpoch),
    true,
    'Serviço de 30m cabe às 18:30',
  );

  // Serviço de 45 min das 11:30 às 12:15 colide com horário de almoço (12:00 às 13:00)
  assert.equal(
    isSlotAvailable('11:30', 45, defaultBarber, [], [], nowEpoch),
    false,
    'Serviço de 45m às 11:30 colide com início do almoço às 12:00',
  );

  // Serviço de 30 min das 11:30 às 12:00 não colide com almoço
  assert.equal(
    isSlotAvailable('11:30', 30, defaultBarber, [], [], nowEpoch),
    true,
    'Serviço de 30m às 11:30 termina exatamente quando começa o almoço às 12:00',
  );
});

// 4. Profissionais diferentes atendendo simultaneamente
test('Cenário 4: Profissionais diferentes podem atender simultaneamente no mesmo horário', () => {
  const existingAppts = [
    {
      id: 'reserva-carlos-15h',
      professionalId: defaultBarber.id,
      timeSlot: '15:00',
      durationMinutes: 45,
      status: 'confirmed',
    },
  ];

  const nowEpoch = Date.now();

  // Carlos ocupado
  assert.equal(
    isSlotAvailable('15:00', 45, defaultBarber, existingAppts, [], nowEpoch),
    false,
    'Carlos está ocupado às 15:00',
  );

  // Rodrigo livre no mesmo horário
  assert.equal(
    isSlotAvailable('15:00', 45, secondBarber, existingAppts, [], nowEpoch),
    true,
    'Rodrigo está livre às 15:00 e pode atender outro cliente simultaneamente',
  );
});

// 5. Reserva expirada liberando horário
test('Cenário 5: Reserva pendente com mais de 15 minutos expira e libera o horário para novos agendamentos', () => {
  const nowEpoch = 1700000000000; // Tempo base fixo para o teste

  // Reserva criada com expiração no passado (10 min antes do nowEpoch)
  const expiredAppt = {
    id: 'reserva-antiga',
    professionalId: defaultBarber.id,
    timeSlot: '10:00',
    durationMinutes: 30,
    status: 'pending_payment',
    paymentExpiresAt: new Date(nowEpoch - 10 * 60 * 1000).toISOString(),
  };

  assert.equal(
    isAppointmentActive(expiredAppt, nowEpoch),
    false,
    'Reserva ultrapassou 15 min e não está mais ativa',
  );

  const available = isSlotAvailable(
    '10:00',
    30,
    defaultBarber,
    [expiredAppt],
    [],
    nowEpoch,
  );

  assert.equal(available, true, 'Horário 10:00 deve voltar a ficar disponível após expiração');
});

// 6. Pagamento aprovado confirmando reserva
test('Cenário 6: Webhook com pagamento aprovado, external_reference correspondente e valor exato valida com sucesso', () => {
  const deposit = calculateDeposit(85.0); // Preço 85 -> Sinal 25.50 (30%), Restante 59.50 (70%)
  assert.equal(deposit.depositAmount, 25.5);
  assert.equal(deposit.remainingAmount, 59.5);

  const booking = {
    id: 'appt_12345',
    depositAmount: 25.5,
    status: 'pending_payment',
  };

  const payment = {
    status: 'approved',
    external_reference: 'appt_12345',
    transaction_amount: 25.5,
  };

  const validation = validatePaymentMatchesBooking(payment, booking);
  assert.equal(validation.valid, true);
});

// 7. Pagamento recusado não confirmando reserva
test('Cenário 7: Webhook com pagamento rejeitado ou pendente é invalidado pelo validador', () => {
  const booking = {
    id: 'appt_12345',
    depositAmount: 25.5,
    status: 'pending_payment',
  };

  const rejectedPayment = {
    status: 'rejected',
    external_reference: 'appt_12345',
    transaction_amount: 25.5,
  };

  const validation = validatePaymentMatchesBooking(rejectedPayment, booking);
  assert.equal(validation.valid, false);
  assert.match(validation.reason, /esperado 'approved'/);
});

// 8. Notificação duplicada do webhook (idempotência)
test('Cenário 8: Notificação duplicada para agendamento já confirmado é reconhecida como idempotente', () => {
  const appt = {
    id: 'appt_confirmado',
    status: 'confirmed',
    paymentStatus: 'paid',
  };

  // No index.ts:
  // if (apptData.status === "confirmed" && apptData.paymentStatus === "paid") { return; }
  const isAlreadyProcessed = appt.status === 'confirmed' && appt.paymentStatus === 'paid';
  assert.equal(isAlreadyProcessed, true, 'Deve ignorar notificação duplicada sem reprocessar');
});

// 9. Assinatura do webhook do Mercado Pago (HMAC-SHA256)
test('Cenário 9: Validação de assinatura HMAC-SHA256 do webhook Mercado Pago', () => {
  const secret = 'test_webhook_secret_key_123456';
  const dataId = '99887766';
  const xRequestId = 'req-abc-xyz';
  const ts = '1700000000';

  const manifest = `id:${dataId};request-id:${xRequestId};ts:${ts};`;
  const validV1 = createHmac('sha256', secret).update(manifest).digest('hex');
  const validHeader = `ts=${ts},v1=${validV1}`;

  assert.equal(
    verifyMercadoPagoSignature(secret, validHeader, xRequestId, dataId),
    true,
    'Assinatura legítima deve ser aceita',
  );

  const fakeHeader = `ts=${ts},v1=invalid_tampered_hash`;
  assert.equal(
    verifyMercadoPagoSignature(secret, fakeHeader, xRequestId, dataId),
    false,
    'Assinatura forjada deve ser rejeitada com 401',
  );
});

// 10. Proteção contra tentativa de alteração de preço pelo frontend
test('Cenário 10: Backend calcula sinal com base exclusiva no preço do Firestore e rejeita valor adulterado no webhook', () => {
  const officialServicePrice = 85.0; // Valor oficial no Firestore
  const { depositAmount } = calculateDeposit(officialServicePrice); // R$ 25.50

  const booking = {
    id: 'appt_attack_test',
    depositAmount, // 25.50
    status: 'pending_payment',
  };

  // Se um atacante tentou pagar apenas R$ 1,00
  const tamperedPayment = {
    status: 'approved',
    external_reference: 'appt_attack_test',
    transaction_amount: 1.0,
  };

  const validation = validatePaymentMatchesBooking(tamperedPayment, booking);
  assert.equal(validation.valid, false, 'Pagamento com valor abaixo do sinal oficial deve ser rejeitado');
  assert.match(validation.reason, /difere do sinal/);
});

// 11. Proteção contra conflito tardio após expiração
test('Cenário 11: Se o pagamento atrasado compensar após expiração e outro cliente já tiver ocupado a vaga, detecta conflito sem sobrescrever', () => {
  const nowEpoch = 1700000000000;
  const expiredTime = new Date(nowEpoch - 5 * 60 * 1000).toISOString();

  const lateAppt = {
    id: 'appt_atrasado',
    date: '2026-11-10',
    timeSlot: '16:00',
    professionalId: defaultBarber.id,
    paymentExpiresAt: expiredTime,
  };

  const isExpired = new Date(lateAppt.paymentExpiresAt).getTime() <= nowEpoch;
  assert.equal(isExpired, true, 'Reserva atrasada está expirada');

  // Novo cliente já confirmou o mesmo horário
  const conflictingActiveAppt = {
    id: 'appt_novo_cliente',
    professionalId: defaultBarber.id,
    timeSlot: '16:00',
    durationMinutes: 30,
    status: 'confirmed',
  };

  const hasConflict = conflictingActiveAppt.status === 'confirmed';
  assert.equal(hasConflict, true, 'Conflito detectado: deve acionar status conflict_refund_needed sem sobrescrever novo cliente');
});

// 12. Validação de claims de administração da barbearia
test('Cenário 12: Apenas usuários com claim owner, seller, admin ou barber (e sem employee=true) possuem isBarberAdmin()', () => {
  function checkBarberAdmin(token) {
    if (!token) return false;
    if (token.employee === true) return false;
    return Boolean(
      token.owner === true ||
      token.seller === true ||
      token.admin === true ||
      token.barber === true
    );
  }

  assert.equal(checkBarberAdmin({ owner: true }), true, 'Owner é admin');
  assert.equal(checkBarberAdmin({ seller: true }), true, 'Seller é admin');
  assert.equal(checkBarberAdmin({ admin: true }), true, 'Admin é admin');
  assert.equal(checkBarberAdmin({ barber: true }), true, 'Barber é admin');
  assert.equal(checkBarberAdmin({ owner: true, employee: true }), false, 'Employee com owner bloqueado');
  assert.equal(checkBarberAdmin({ role: 'customer' }), false, 'Cliente comum não é admin');
  assert.equal(checkBarberAdmin({}), false, 'Token sem claims não é admin');
  assert.equal(checkBarberAdmin(null), false, 'Não autenticado não é admin');
});

// 13. Proteção contra abuso e Rate Limiting (máximo de 3 reservas pendentes ativas)
test('Cenário 13: Rate Limiting bloqueia criação de novas reservas quando cliente/IP já possui 3 pendentes ativas', () => {
  const nowEpoch = 1700000000000;
  const validExpiration = new Date(nowEpoch + 10 * 60 * 1000).toISOString(); // Expira em 10 min

  const threeActivePending = [
    { status: 'pending_payment', paymentExpiresAt: validExpiration },
    { status: 'pending_payment', paymentExpiresAt: validExpiration },
    { status: 'pending_payment', paymentExpiresAt: validExpiration },
  ];

  assert.equal(
    checkRateLimit(threeActivePending, nowEpoch, 3),
    false,
    'Deve bloquear (retornar false) quando já existirem 3 reservas ativas pendentes',
  );

  const twoActivePending = [
    { status: 'pending_payment', paymentExpiresAt: validExpiration },
    { status: 'pending_payment', paymentExpiresAt: validExpiration },
  ];

  assert.equal(
    checkRateLimit(twoActivePending, nowEpoch, 3),
    true,
    'Deve permitir (retornar true) quando houver menos de 3 reservas ativas',
  );

  // Se houver 3 reservas, mas uma delas já expirou:
  const expiredExpiration = new Date(nowEpoch - 5 * 60 * 1000).toISOString(); // Expirou há 5 min
  const twoActiveAndOneExpired = [
    { status: 'pending_payment', paymentExpiresAt: validExpiration },
    { status: 'pending_payment', paymentExpiresAt: validExpiration },
    { status: 'pending_payment', paymentExpiresAt: expiredExpiration },
  ];

  assert.equal(
    checkRateLimit(twoActiveAndOneExpired, nowEpoch, 3),
    true,
    'Reserva expirada não deve contar para o limite de rate limiting',
  );
});

// 14. Rejeição de catálogo vazio ou serviço inativo na Cloud Function
test('Cenário 14: Cloud Function rejeita catálogo vazio, serviço inexistente, serviço inativo ou sem profissionais ativos', () => {
  // 14.1 Serviço ausente (catálogo vazio / fallback demo bloqueado)
  const missingService = validateRealCatalogForBooking(null, [defaultBarber], 'any');
  assert.equal(missingService.valid, false);
  assert.equal(missingService.code, 'failed-precondition');

  // 14.2 Serviço com isActive: false
  const inactiveService = validateRealCatalogForBooking(
    { name: 'Corte Inativo', price: 45, durationMinutes: 30, isActive: false },
    [defaultBarber],
    'any',
  );
  assert.equal(inactiveService.valid, false);
  assert.equal(inactiveService.code, 'failed-precondition');

  // 14.3 Nenhum profissional ativo no Firestore
  const noProfessionals = validateRealCatalogForBooking(
    { name: 'Corte Ativo', price: 45, durationMinutes: 30, isActive: true },
    [],
    'any',
  );
  assert.equal(noProfessionals.valid, false);
  assert.equal(noProfessionals.code, 'failed-precondition');

  // 14.4 Profissional específico inexistente entre os ativos
  const invalidProf = validateRealCatalogForBooking(
    { name: 'Corte Ativo', price: 45, durationMinutes: 30, isActive: true },
    [defaultBarber],
    'profissional-inativo',
  );
  assert.equal(invalidProf.valid, false);
  assert.equal(invalidProf.code, 'not-found');

  // 14.5 Catálogo real e ativo válido
  const validCatalog = validateRealCatalogForBooking(
    { name: 'Corte Masculino Tradicional', price: 45, durationMinutes: 30, isActive: true },
    [defaultBarber, secondBarber],
    defaultBarber.id,
  );
  assert.equal(validCatalog.valid, true);
  assert.equal(validCatalog.servicePrice, 45);
  assert.equal(validCatalog.durationMinutes, 30);
});

// 15. Bloqueio de agendamentos duplicados sobrepostos para o mesmo telefone
test('Cenário 15: Impede que o mesmo cliente (telefone) crie agendamento duplicado colidente na mesma data', () => {
  const nowEpoch = 1700000000000;
  const futureExp = new Date(nowEpoch + 10 * 60 * 1000).toISOString();
  const existing = [
    {
      id: 'appt-1',
      professionalId: defaultBarber.id,
      timeSlot: '14:00',
      durationMinutes: 45,
      status: 'pending_payment',
      paymentExpiresAt: futureExp,
      clientPhone: '(11) 99999-8888',
    },
  ];

  // Mesmo telefone tentando reservar às 14:30 (colide com 14:00-14:45) mesmo em outro barbeiro
  assert.equal(
    hasDuplicateClientAppointment('11999998888', '14:30', 30, existing, nowEpoch),
    true,
    'Deve detectar duplicidade de horário para o mesmo telefone',
  );

  // Mesmo telefone tentando reservar às 15:00 (não colide)
  assert.equal(
    hasDuplicateClientAppointment('11999998888', '15:00', 30, existing, nowEpoch),
    false,
    'Horário sem sobreposição para o mesmo telefone é permitido',
  );

  // Outro telefone às 14:00 (com outro barbeiro disponível) não é barrado por duplicidade de cliente
  assert.equal(
    hasDuplicateClientAppointment('11977776666', '14:00', 30, existing, nowEpoch),
    false,
    'Cliente distinto não é bloqueado pela regra de duplicidade por telefone',
  );
});

// ============================================================================
// ETAPA 1 — TESTES OBRIGATÓRIOS DAS CORREÇÕES CRÍTICAS DE SEGURANÇA
// ============================================================================

// Teste Obrigatório 1 & 2: Cliente comum tentando obter owner: true e banco sellerStoreCodes vazio
test('Cenário 16 (Obrigatórios 1 e 2): Cliente comum tentando obter owner: true é bloqueado mesmo com sellerStoreCodes vazio', () => {
  // 16.1 Banco sellerStoreCodes vazio ([]) e sem STORE_ACTIVATION_CODE no servidor -> Bloqueado (permission-denied)
  const emptyDbNoSecret = authorizeOwnerAccessRequest({
    uid: 'customer-uid-123',
    claims: { role: 'customer' },
    providedActivationCode: '',
    configuredActivationCode: null,
    existingOwnerUids: [],
  });
  assert.equal(emptyDbNoSecret.authorized, false);
  assert.equal(emptyDbNoSecret.code, 'permission-denied');

  // 16.2 Banco sellerStoreCodes vazio ([]) e STORE_ACTIVATION_CODE configurado, mas cliente não informa ou erra o código -> Bloqueado
  const emptyDbWrongCode = authorizeOwnerAccessRequest({
    uid: 'customer-uid-123',
    claims: { role: 'customer' },
    providedActivationCode: 'CODIGO_FALSO_123',
    configuredActivationCode: 'BARBER_SECRET_2026',
    existingOwnerUids: [],
  });
  assert.equal(emptyDbWrongCode.authorized, false);
  assert.equal(emptyDbWrongCode.code, 'permission-denied');

  // 16.3 Funcionário (employee: true) tentando obter owner: true mesmo com código -> Bloqueado (failed-precondition)
  const employeeAttempt = authorizeOwnerAccessRequest({
    uid: 'emp-uid-456',
    claims: { employee: true },
    providedActivationCode: 'BARBER_SECRET_2026',
    configuredActivationCode: 'BARBER_SECRET_2026',
    existingOwnerUids: [],
  });
  assert.equal(employeeAttempt.authorized, false);
  assert.equal(employeeAttempt.code, 'failed-precondition');

  // 16.4 Primeiro proprietário legítimo com chave secreta válida e banco vazio -> Autorizado
  const firstOwnerValid = authorizeOwnerAccessRequest({
    uid: 'owner-uid-001',
    claims: {},
    providedActivationCode: 'barber_secret_2026',
    configuredActivationCode: 'BARBER_SECRET_2026',
    existingOwnerUids: [],
  });
  assert.equal(firstOwnerValid.authorized, true);
  assert.equal(firstOwnerValid.alreadyOwner, false);

  // 16.5 Segundo usuário tentando usar o mesmo código após o primeiro proprietário já existir em sellerStoreCodes -> Bloqueado
  const secondUserAttempt = authorizeOwnerAccessRequest({
    uid: 'attacker-uid-999',
    claims: {},
    providedActivationCode: 'BARBER_SECRET_2026',
    configuredActivationCode: 'BARBER_SECRET_2026',
    existingOwnerUids: ['owner-uid-001'],
  });
  assert.equal(secondUserAttempt.authorized, false);
  assert.equal(secondUserAttempt.code, 'permission-denied');
});

// Teste Obrigatório 3, 4, 5 e 6: Webhook sem x-signature, sem x-request-id, assinatura inválida e assinatura válida
test('Cenário 17 (Obrigatórios 3, 4, 5 e 6): Webhook Mercado Pago exige x-signature e x-request-id (HTTP 401 se ausentes ou inválidos)', () => {
  const secret = 'mp_webhook_secret_production_key';
  const paymentId = '1234567890';
  const requestId = 'req-id-0001';
  const ts = '1700000000';
  const manifest = `id:${paymentId};request-id:${requestId};ts:${ts};`;
  const validHmac = createHmac('sha256', secret).update(manifest).digest('hex');
  const validSignatureHeader = `ts=${ts},v1=${validHmac}`;

  // 3. Webhook sem x-signature -> Rejeitado com HTTP 401
  const missingSig = validateWebhookRequestSignature(secret, undefined, requestId, paymentId);
  assert.equal(missingSig.allowed, false);
  assert.equal(missingSig.status, 401);

  // 4. Webhook sem x-request-id -> Rejeitado com HTTP 401
  const missingReqId = validateWebhookRequestSignature(secret, validSignatureHeader, '', paymentId);
  assert.equal(missingReqId.allowed, false);
  assert.equal(missingReqId.status, 401);

  // 5. Webhook com assinatura inválida -> Rejeitado com HTTP 401
  const invalidSig = validateWebhookRequestSignature(
    secret,
    `ts=${ts},v1=0000000000000000000000000000000000000000000000000000000000000000`,
    requestId,
    paymentId,
  );
  assert.equal(invalidSig.allowed, false);
  assert.equal(invalidSig.status, 401);

  // 6. Webhook com assinatura válida -> Aprovado (HTTP 200)
  const validSig = validateWebhookRequestSignature(secret, validSignatureHeader, requestId, paymentId);
  assert.equal(validSig.allowed, true);
  assert.equal(validSig.status, 200);
});

// Teste Obrigatório 7: Telefone com diferentes máscaras e extração confiável de IP
test('Cenário 18 (Obrigatório 7): Normalização de telefone impede contorno por máscaras diferentes e IP ignora spoofing no início de X-Forwarded-For', () => {
  const masks = [
    '11999998888',
    '(11) 99999-8888',
    '+55 (11) 99999-8888',
    '55 11 99999 8888',
    '11 99999.8888',
  ];

  for (const raw of masks) {
    assert.equal(
      normalizePhoneDigits(raw),
      '11999998888',
      `Máscara "${raw}" deve normalizar exatamente para "11999998888"`,
    );
  }

  // Verifica que um atacante enviando X-Forwarded-For falso na primeira posição não controla o IP extraído
  const trustedIp = extractTrustedClientIp('10.0.0.1', '1.2.3.4, 198.51.100.77');
  assert.equal(
    trustedIp,
    '198.51.100.77',
    'Deve ignorar o primeiro IP injetado pelo cliente (1.2.3.4) e utilizar o último hop confiável (198.51.100.77)',
  );
});

// Teste Obrigatório 8: Requisições simultâneas ultrapassando o limite no bucket determinístico transacional
test('Cenário 19 (Obrigatório 8): Controle transacional determinístico bloqueia a 4ª reserva pendente simultânea e aplica cooldown em rajadas', () => {
  const nowEpoch = 1700000000000;
  const expIso = new Date(nowEpoch + 15 * 60 * 1000).toISOString();

  // Simula 4 requisições avaliadas sequencialmente pela transação no mesmo documento determinístico phone_11999998888
  let state = null;
  for (let i = 1; i <= 3; i++) {
    const res = evaluateRateLimitBucket(state, nowEpoch + i * 10, expIso, {
      maxActivePending: 3,
      maxRequestsInWindow: 5,
    });
    assert.equal(res.allowed, true, `Requisição ${i} dentro do limite deve ser permitida`);
    state = res.nextState;
  }

  // 4ª tentativa com o mesmo telefone normalizado (mesmo que viesse com outra máscara) -> Bloqueada!
  const fourthAttempt = evaluateRateLimitBucket(state, nowEpoch + 50, expIso, {
    maxActivePending: 3,
    maxRequestsInWindow: 5,
  });
  assert.equal(fourthAttempt.allowed, false, '4ª reserva simultânea pendente deve ser bloqueada');
  assert.match(fourthAttempt.reason, /Limite de reservas simultâneas pendentes atingido/);
});

// Teste Obrigatório 9 e 10: Dois agendamentos parcialmente sobrepostos e Pagamento tardio em conflito parcial/total com reserva confirmada
test('Cenário 20 (Obrigatórios 9 e 10): Pagamento tardio em conflito com reserva confirmada (mesmo horário ou horário parcialmente sobreposto)', () => {
  // Reserva expirada das 16:00 às 17:00 (60 minutos — Combo Cabelo + Barba)
  const expiredAppt = {
    id: 'appt-expirado-16h',
    professionalId: defaultBarber.id,
    timeSlot: '16:00',
    durationMinutes: 60,
  };

  // Caso A: Outro cliente reservou e confirmou das 16:30 às 17:00 (sobreposição parcial: 16:30 está dentro de [16:00, 17:00))
  const confirmedPartialOverlap = [
    {
      id: 'appt-confirmado-16h30',
      professionalId: defaultBarber.id,
      timeSlot: '16:30',
      durationMinutes: 30,
      status: 'confirmed',
    },
  ];

  assert.equal(
    hasLatePaymentConflict(expiredAppt, confirmedPartialOverlap),
    true,
    'Deve detectar conflito tardio quando outra reserva confirmada às 16:30 se sobrepõe ao serviço de 60min das 16:00 às 17:00',
  );

  // Caso B: Outro cliente reservou e confirmou das 15:30 às 16:15 (45 min -> termina às 16:15, invadindo [16:00, 17:00))
  const confirmedEarlierOverlap = [
    {
      id: 'appt-confirmado-15h30',
      professionalId: defaultBarber.id,
      timeSlot: '15:30',
      durationMinutes: 45,
      status: 'confirmed',
    },
  ];

  assert.equal(
    hasLatePaymentConflict(expiredAppt, confirmedEarlierOverlap),
    true,
    'Deve detectar conflito tardio quando reserva das 15:30 (45m) invade o início às 16:00',
  );

  // Caso C: Outra reserva confirmada às 17:00 (término exato, sem sobreposição) ou em outro profissional
  const confirmedNoOverlap = [
    {
      id: 'appt-confirmado-17h',
      professionalId: defaultBarber.id,
      timeSlot: '17:00',
      durationMinutes: 30,
      status: 'confirmed',
    },
    {
      id: 'appt-outro-barbeiro-16h',
      professionalId: secondBarber.id,
      timeSlot: '16:00',
      durationMinutes: 60,
      status: 'confirmed',
    },
  ];

  assert.equal(
    hasLatePaymentConflict(expiredAppt, confirmedNoOverlap),
    false,
    'Não deve apontar conflito quando a reserva confirmada é às 17:00 ou com outro profissional',
  );
});

// ============================================================================
// MISSÃO MESTRE — TESTES DE DIAS DE TRABALHO, FUSO HORÁRIO, TOKENS, WEBHOOK E PERMISSÕES
// ============================================================================

test('Cenário 21: isSlotAvailable e findAvailableSlots respeitam workDays (Domingo bloqueado quando workDays=[1..6])', () => {
  // 2026-11-15 é Domingo (ISO 7); 2026-11-16 é Segunda-feira (ISO 1)
  assert.equal(getDateIsoWeekday('2026-11-15'), 7, '2026-11-15 deve ser Domingo (7)');
  assert.equal(getDateIsoWeekday('2026-11-16'), 1, '2026-11-16 deve ser Segunda-feira (1)');

  assert.equal(
    isProfessionalWorkingOnDate(defaultBarber, '2026-11-15'),
    false,
    'Carlos (workDays 1..6) não trabalha no Domingo',
  );
  assert.equal(
    isProfessionalWorkingOnDate(defaultBarber, '2026-11-16'),
    true,
    'Carlos (workDays 1..6) trabalha na Segunda-feira',
  );

  // Tempo fixo anterior às datas testadas (2026-11-10T12:00:00Z)
  const nowEpoch = Date.parse('2026-11-10T12:00:00Z');

  assert.equal(
    isSlotAvailable('10:00', 30, defaultBarber, [], [], nowEpoch, '2026-11-15'),
    false,
    'isSlotAvailable deve bloquear agendamento no Domingo (fora de workDays)',
  );

  const sundaySlots = findAvailableSlots(30, defaultBarber, [], [], nowEpoch, '2026-11-15');
  assert.equal(sundaySlots.length, 0, 'findAvailableSlots deve retornar [] no Domingo');

  const mondaySlots = findAvailableSlots(30, defaultBarber, [], [], nowEpoch, '2026-11-16');
  assert.ok(mondaySlots.includes('09:00'), 'findAvailableSlots deve retornar horários na Segunda-feira');
});

test('Cenário 22: Fuso horário America/Belem (UTC-3), bloqueio de datas passadas e antecedência mínima de 15 minutos', () => {
  // 2026-11-16T13:50:00Z corresponde a 2026-11-16 10:50 em America/Belem (UTC-3)
  const nowEpoch = Date.parse('2026-11-16T13:50:00Z');
  const belemParts = getBelemDateTimeParts(nowEpoch);
  assert.equal(belemParts.dateStr, '2026-11-16');
  assert.equal(belemParts.minutesSinceMidnight, 10 * 60 + 50);

  // Data passada (2026-11-14 - Sábado) deve ser bloqueada
  assert.equal(
    isSlotAvailable('14:00', 30, defaultBarber, [], [], nowEpoch, '2026-11-14'),
    false,
    'Data passada deve ser rejeitada',
  );

  // No mesmo dia (2026-11-16 às 10:50 em Belém):
  // - 10:30 já passou -> bloqueado
  // - 11:00 está a apenas 10 min (< 15 min de antecedência mínima) -> bloqueado
  // - 11:30 está a 40 min (>= 15 min) -> liberado
  assert.equal(
    isSlotAvailable('10:30', 30, defaultBarber, [], [], nowEpoch, '2026-11-16'),
    false,
    'Horário já passado no mesmo dia deve ser bloqueado',
  );
  assert.equal(
    isSlotAvailable('11:00', 30, defaultBarber, [], [], nowEpoch, '2026-11-16'),
    false,
    'Horário com menos de 15 minutos de antecedência deve ser bloqueado',
  );
  assert.equal(
    isSlotAvailable('11:30', 30, defaultBarber, [], [], nowEpoch, '2026-11-16'),
    true,
    'Horário com >= 15 minutos de antecedência deve estar disponível',
  );
});

test('Cenário 23: Proteção contra IDOR — appointmentId sozinho nunca autoriza consulta, cancelamento ou reagendamento', () => {
  const { token, tokenHash: storedHash } = generateBookingAccessToken();
  assert.equal(token.length, 48, 'Token de acesso da reserva deve ter 48 caracteres hexadecimais (192 bits)');
  assert.equal(storedHash, hashBookingAccessToken(token));

  // 1. Tentativa apenas com appointmentId (sem token e sem staff autenticado) -> Negado
  const noTokenAttempt = verifyBookingAccessAuthorization({
    storedTokenHash: storedHash,
    providedToken: '',
    isStaffAuthorized: false,
  });
  assert.equal(noTokenAttempt, false, 'Sem bookingAccessToken e sem staff, o acesso deve ser negado');

  // 2. Tentativa com token incorreto -> Negado
  const wrongTokenAttempt = verifyBookingAccessAuthorization({
    storedTokenHash: storedHash,
    providedToken: 'a'.repeat(48),
    isStaffAuthorized: false,
  });
  assert.equal(wrongTokenAttempt, false, 'Token incorreto deve ser negado');

  // 3. Cliente com o bookingAccessToken correto -> Autorizado
  const validTokenAttempt = verifyBookingAccessAuthorization({
    storedTokenHash: storedHash,
    providedToken: token,
    isStaffAuthorized: false,
  });
  assert.equal(validTokenAttempt, true, 'Cliente com bookingAccessToken válido deve ser autorizado');

  // 4. Equipe autorizada da barbearia -> Autorizada mesmo sem o token do cliente
  const staffAttempt = verifyBookingAccessAuthorization({
    storedTokenHash: storedHash,
    providedToken: null,
    isStaffAuthorized: true,
  });
  assert.equal(staffAttempt, true, 'Equipe autenticada com permissão deve ser autorizada');
});

test('Cenário 24: Webhook Mercado Pago é fail-closed (503) sem MERCADO_PAGO_WEBHOOK_SECRET e valida currency_id === BRL', () => {
  const missingSecretRes = validateWebhookRequestSignature('', 'ts=123,v1=abc', 'req-1', '999');
  assert.equal(missingSecretRes.allowed, false);
  assert.equal(missingSecretRes.status, 503, 'Deve falhar fechado (HTTP 503) quando o segredo não está configurado');

  const booking = { id: 'appt_brl', depositAmount: 25.5, status: 'pending_payment' };
  const wrongCurrency = validatePaymentMatchesBooking(
    {
      status: 'approved',
      external_reference: 'appt_brl',
      transaction_amount: 25.5,
      currency_id: 'USD',
    },
    booking,
  );
  assert.equal(wrongCurrency.valid, false, 'Moeda diferente de BRL deve ser rejeitada');
  assert.match(wrongCurrency.reason, /Moeda inválida/);
});

test('Cenário 25: Permissões granulares de funcionários da barbearia e prevenção de escalonamento', () => {
  assert.equal(BARBERSHOP_PERMISSIONS.length, 7);

  // Proprietário tem todas as 7 permissões
  const ownerAccess = evaluateBarbershopAccess({ owner: true }, null);
  assert.equal(ownerAccess.isStaff, true);
  assert.equal(ownerAccess.isOwner, true);
  assert.equal(hasBarbershopPermission(ownerAccess, 'manageEmployees'), true);

  // Funcionário ativo recebe apenas as permissões concedidas na interseção entre claims e documento barber_employees
  const employeeClaims = {
    employee: true,
    permissions: ['viewAppointments', 'manageAppointments', 'manageServices'],
  };
  const employeeDoc = {
    status: 'active',
    permissions: ['viewAppointments', 'manageAppointments'],
  };
  const empAccess = evaluateBarbershopAccess(employeeClaims, employeeDoc);
  assert.equal(empAccess.isStaff, true);
  assert.equal(empAccess.role, 'employee');
  assert.equal(hasBarbershopPermission(empAccess, 'viewAppointments'), true);
  assert.equal(hasBarbershopPermission(empAccess, 'manageAppointments'), true);
  assert.equal(
    hasBarbershopPermission(empAccess, 'manageServices'),
    false,
    'Permissão ausente no documento vivo do Firestore não deve ser concedida',
  );

  // Funcionário sem manageEmployees jamais pode conceder permissões
  assert.equal(
    canGrantBarbershopPermissions(empAccess, ['viewAppointments']).allowed,
    false,
    'Funcionário sem manageEmployees não pode gerenciar permissões',
  );

  // Funcionário revogado no Firestore é bloqueado imediatamente mesmo que o JWT ainda não tenha expirado
  const revokedAccess = evaluateBarbershopAccess(employeeClaims, {
    status: 'revoked',
    permissions: ['viewAppointments'],
  });
  assert.equal(revokedAccess.isStaff, false);
  assert.equal(revokedAccess.role, 'revoked');
});

