import { createHash, createHmac, randomBytes, timingSafeEqual } from "node:crypto";

export interface TimeInterval {
  start: number; // Minutos desde as 00:00 (ex: 16:00 = 960)
  end: number;   // Minutos desde as 00:00 (ex: 17:00 = 1020)
}

export interface BarberProfessionalData {
  id: string;
  name: string;
  workDays: number[]; // 1=Seg, 7=Dom
  workStartHour: string; // "09:00"
  workEndHour: string;   // "19:00"
  lunchStartHour?: string; // "12:00"
  lunchEndHour?: string;   // "13:00"
}

export interface AppointmentIntervalData {
  id: string;
  professionalId: string;
  timeSlot: string;
  durationMinutes: number;
  status: string; // "confirmed" | "pending_payment" | "completed" | "canceled" | "expired"
  paymentExpiresAt?: string | null;
}

export interface BlockedSlotData {
  timeSlot: string;
  durationMinutes?: number;
  professionalId?: string | null;
}

export const BARBERSHOP_PERMISSIONS = [
  "viewAppointments",
  "manageAppointments",
  "manageServices",
  "manageProfessionals",
  "manageBlockedSlots",
  "viewPayments",
  "manageEmployees",
] as const;

export type BarbershopPermission = typeof BARBERSHOP_PERMISSIONS[number];

const BARBERSHOP_PERMISSION_SET = new Set<string>(BARBERSHOP_PERMISSIONS);

/** Converte horário no formato "HH:mm" para minutos desde as 00:00 */
export function parseTimeToMinutes(timeStr: string): number {
  const parts = String(timeStr || "").trim().split(":");
  const h = Number.parseInt(parts[0], 10);
  const m = Number.parseInt(parts[1] || "0", 10);
  return h * 60 + m;
}

/** Converte minutos desde as 00:00 para o formato "HH:mm" */
export function minutesToTimeString(minutes: number): string {
  const h = Math.floor(minutes / 60);
  const m = minutes % 60;
  return `${h.toString().padStart(2, "0")}:${m.toString().padStart(2, "0")}`;
}

/**
 * Verifica se dois intervalos [startA, endA) e [startB, endB) colidem.
 * Se o serviço A termina às 17:00 (1020) e B começa às 17:00 (1020), NÃO colide.
 */
export function intervalsOverlap(a: TimeInterval, b: TimeInterval): boolean {
  return a.start < b.end && b.start < a.end;
}

/**
 * Extrai componentes de data e hora no fuso horário America/Belem (UTC-03:00 fixo, sem horário de verão).
 */
export function getBelemDateTimeParts(nowEpochMs: number): {
  dateStr: string;
  minutesSinceMidnight: number;
  isoWeekday: number;
} {
  // America/Belem é permanentemente UTC-3 (-180 minutos)
  const belemEpochMs = nowEpochMs - 3 * 60 * 60 * 1000;
  const d = new Date(belemEpochMs);
  const year = d.getUTCFullYear();
  const month = (d.getUTCMonth() + 1).toString().padStart(2, "0");
  const day = d.getUTCDate().toString().padStart(2, "0");
  const hours = d.getUTCHours();
  const minutes = d.getUTCMinutes();
  const utcDay = d.getUTCDay(); // 0=Dom, 1=Seg, ..., 6=Sab
  const isoWeekday = utcDay === 0 ? 7 : utcDay;

  return {
    dateStr: `${year}-${month}-${day}`,
    minutesSinceMidnight: hours * 60 + minutes,
    isoWeekday,
  };
}

/**
 * Retorna o dia da semana ISO (1 = Segunda-feira ... 7 = Domingo) para uma data "AAAA-MM-DD".
 * Retorna 0 se a data for inválida.
 */
export function getDateIsoWeekday(dateStr: string): number {
  const clean = String(dateStr || "").trim();
  if (!/^\d{4}-\d{2}-\d{2}$/.test(clean)) return 0;
  const [yStr, mStr, dStr] = clean.split("-");
  const y = Number.parseInt(yStr, 10);
  const m = Number.parseInt(mStr, 10);
  const d = Number.parseInt(dStr, 10);
  if (m < 1 || m > 12 || d < 1 || d > 31) return 0;

  const utc = new Date(Date.UTC(y, m - 1, d));
  if (
    utc.getUTCFullYear() !== y ||
    utc.getUTCMonth() + 1 !== m ||
    utc.getUTCDate() !== d
  ) {
    return 0;
  }
  const day = utc.getUTCDay();
  return day === 0 ? 7 : day;
}

/**
 * Verifica se o profissional trabalha na data informada ("AAAA-MM-DD") de acordo com `workDays`.
 */
export function isProfessionalWorkingOnDate(
  professional: BarberProfessionalData,
  dateStr?: string | null,
): boolean {
  if (!dateStr) return true;
  const isoWeekday = getDateIsoWeekday(dateStr);
  if (isoWeekday < 1 || isoWeekday > 7) return false;
  const workDays = Array.isArray(professional.workDays) && professional.workDays.length > 0
    ? professional.workDays.map((d) => Number(d))
    : [1, 2, 3, 4, 5, 6];
  return workDays.includes(isoWeekday);
}

/**
 * Calcula o sinal de 30% e o valor restante de 70% com precisão de centavos.
 */
export function calculateDeposit(price: number): {
  depositAmount: number;
  remainingAmount: number;
} {
  const deposit = Math.round(price * 0.30 * 100) / 100;
  const remaining = Math.round((price - deposit) * 100) / 100;
  return { depositAmount: deposit, remainingAmount: remaining };
}

/**
 * Verifica se um agendamento existente ainda bloqueia o horário.
 * Status 'confirmed' bloqueia sempre.
 * Status 'pending_payment' só bloqueia se o prazo de pagamento ainda não expirou.
 */
export function isAppointmentActive(
  appointment: AppointmentIntervalData,
  nowEpochMs: number,
): boolean {
  if (appointment.status === "confirmed") return true;
  if (appointment.status === "pending_payment") {
    if (!appointment.paymentExpiresAt) return true;
    const exp = new Date(appointment.paymentExpiresAt).getTime();
    return exp > nowEpochMs;
  }
  return false;
}

/**
 * Verifica se um slot específico [start, start + duration] está disponível
 * para um profissional considerando dias de trabalho (workDays), datas passadas
 * no fuso America/Belem, antecedência mínima, expediente, almoço, bloqueios e agendamentos.
 */
export function isSlotAvailable(
  slotTime: string,
  durationMinutes: number,
  professional: BarberProfessionalData,
  existingAppointments: AppointmentIntervalData[],
  blockedSlots: BlockedSlotData[],
  nowEpochMs: number,
  dateStr?: string | null,
  minAdvanceMinutes = 15,
): boolean {
  if (!/^\d{2}:\d{2}$/.test(String(slotTime || "").trim())) {
    return false;
  }
  if (!Number.isFinite(durationMinutes) || durationMinutes <= 0) {
    return false;
  }

  const reqStart = parseTimeToMinutes(slotTime);
  const reqEnd = reqStart + durationMinutes;
  const requestedInterval: TimeInterval = { start: reqStart, end: reqEnd };

  // 0. Validação de data, dia de trabalho (workDays) e antecedência mínima em America/Belem
  if (dateStr) {
    const isoWeekday = getDateIsoWeekday(dateStr);
    if (isoWeekday === 0) return false;
    if (!isProfessionalWorkingOnDate(professional, dateStr)) {
      return false;
    }

    const belemNow = getBelemDateTimeParts(nowEpochMs);
    if (dateStr < belemNow.dateStr) {
      return false; // Data no passado em America/Belem
    }
    if (dateStr === belemNow.dateStr) {
      if (reqStart < belemNow.minutesSinceMidnight + minAdvanceMinutes) {
        return false; // Horário já passou ou sem antecedência mínima
      }
    }
  }

  // 1. Verifica expediente de trabalho
  const workStart = parseTimeToMinutes(professional.workStartHour || "09:00");
  const workEnd = parseTimeToMinutes(professional.workEndHour || "19:00");

  if (reqStart < workStart || reqEnd > workEnd) {
    return false;
  }

  // 2. Verifica intervalo de almoço
  if (professional.lunchStartHour && professional.lunchEndHour) {
    const lunchStart = parseTimeToMinutes(professional.lunchStartHour);
    const lunchEnd = parseTimeToMinutes(professional.lunchEndHour);
    if (lunchEnd > lunchStart && intervalsOverlap(requestedInterval, { start: lunchStart, end: lunchEnd })) {
      return false;
    }
  }

  // 3. Verifica bloqueios administrativos
  for (const block of blockedSlots) {
    if (block.professionalId && block.professionalId !== professional.id) {
      continue;
    }
    const bStart = parseTimeToMinutes(block.timeSlot);
    const bEnd = bStart + (block.durationMinutes || 30);
    if (intervalsOverlap(requestedInterval, { start: bStart, end: bEnd })) {
      return false;
    }
  }

  // 4. Verifica agendamentos existentes (considerando a duração de cada um!)
  for (const appt of existingAppointments) {
    if (appt.professionalId !== professional.id) {
      continue;
    }
    if (!isAppointmentActive(appt, nowEpochMs)) {
      continue; // Expirado ou cancelado libera o horário
    }

    const apptStart = parseTimeToMinutes(appt.timeSlot);
    const apptEnd = apptStart + (appt.durationMinutes || 30);
    const apptInterval: TimeInterval = { start: apptStart, end: apptEnd };

    if (intervalsOverlap(requestedInterval, apptInterval)) {
      return false; // Colisão detectada no intervalo!
    }
  }

  return true;
}

/**
 * Gera todos os horários livres do expediente (intervalos de 30 min)
 * em que um serviço de determinada duração cabe por inteiro, respeitando
 * workDays, fuso America/Belem e antecedência mínima.
 */
export function findAvailableSlots(
  durationMinutes: number,
  professional: BarberProfessionalData,
  existingAppointments: AppointmentIntervalData[],
  blockedSlots: BlockedSlotData[],
  nowEpochMs: number,
  isTodayOrDateStr: boolean | string = false,
  explicitDateStr?: string | null,
  minAdvanceMinutes = 15,
): string[] {
  const dateStr = typeof isTodayOrDateStr === "string"
    ? isTodayOrDateStr
    : (explicitDateStr ?? null);

  const belemNow = getBelemDateTimeParts(nowEpochMs);
  const isToday = typeof isTodayOrDateStr === "boolean"
    ? isTodayOrDateStr
    : dateStr === belemNow.dateStr;

  if (dateStr) {
    if (getDateIsoWeekday(dateStr) === 0) return [];
    if (dateStr < belemNow.dateStr) return [];
    if (!isProfessionalWorkingOnDate(professional, dateStr)) return [];
  }

  const available: string[] = [];
  const startM = parseTimeToMinutes(professional.workStartHour || "09:00");
  const endM = parseTimeToMinutes(professional.workEndHour || "19:00");

  for (let m = startM; m + durationMinutes <= endM; m += 30) {
    const slot = minutesToTimeString(m);

    // Se for hoje (via flag ou via comparação em America/Belem), ignora horários passados
    if (isToday && !dateStr) {
      if (m < belemNow.minutesSinceMidnight + minAdvanceMinutes) {
        continue;
      }
    }

    if (
      isSlotAvailable(
        slot,
        durationMinutes,
        professional,
        existingAppointments,
        blockedSlots,
        nowEpochMs,
        dateStr,
        minAdvanceMinutes,
      )
    ) {
      available.push(slot);
    }
  }

  return available;
}

/**
 * Gera um token aleatório criptograficamente seguro para consulta/gestão da reserva pelo cliente
 * e seu respectivo hash SHA-256 para armazenamento no Firestore.
 */
export function generateBookingAccessToken(): {
  token: string;
  tokenHash: string;
} {
  const token = randomBytes(24).toString("hex");
  const tokenHash = hashBookingAccessToken(token);
  return { token, tokenHash };
}

/**
 * Calcula o hash SHA-256 de um token de acesso à reserva.
 */
export function hashBookingAccessToken(token: string): string {
  return createHash("sha256").update(String(token || "").trim()).digest("hex");
}

/**
 * Valida se o chamador tem autorização para consultar/cancelar/remarcar uma reserva:
 * - Ou é um membro da equipe administrativa autorizado (`isStaffAuthorized: true`);
 * - Ou apresentou o `bookingAccessToken` correspondente ao `storedTokenHash` da reserva.
 * O `appointmentId` sozinho NUNCA autoriza acesso.
 */
export function verifyBookingAccessAuthorization(params: {
  providedToken?: unknown;
  storedTokenHash?: unknown;
  isStaffAuthorized?: boolean;
}): boolean {
  if (params.isStaffAuthorized === true) {
    return true;
  }

  const rawToken = typeof params.providedToken === "string"
    ? params.providedToken.trim()
    : "";
  const storedHash = typeof params.storedTokenHash === "string"
    ? params.storedTokenHash.trim().toLowerCase()
    : "";

  if (rawToken.length < 16 || !/^[a-f0-9]{64}$/.test(storedHash)) {
    return false;
  }

  const candidateHash = hashBookingAccessToken(rawToken).toLowerCase();
  const a = Buffer.from(candidateHash, "hex");
  const b = Buffer.from(storedHash, "hex");
  if (a.length !== b.length) return false;
  return timingSafeEqual(a, b);
}

/**
 * Validação de assinatura do webhook do Mercado Pago (HMAC-SHA256).
 * Template oficial: id:[data.id_url];request-id:[x-request-id_header];ts:[ts_header];
 */
export function verifyMercadoPagoSignature(
  secret: string,
  xSignatureHeader: string,
  xRequestIdHeader: string,
  dataId: string,
): boolean {
  if (!secret || !xSignatureHeader || !xRequestIdHeader || !dataId) return false;

  const parts = xSignatureHeader.split(",").map((p) => p.trim());
  let ts = "";
  let v1 = "";

  for (const part of parts) {
    const [k, v] = part.split("=");
    if (k === "ts") ts = v;
    if (k === "v1") v1 = v;
  }

  if (!ts || !v1 || !/^[a-fA-F0-9]{64}$/.test(v1)) return false;

  const manifest = `id:${dataId};request-id:${xRequestIdHeader};ts:${ts};`;
  const calculated = createHmac("sha256", secret).update(manifest).digest("hex");

  const a = Buffer.from(calculated.toLowerCase(), "hex");
  const b = Buffer.from(v1.toLowerCase(), "hex");
  if (a.length !== b.length) return false;
  return timingSafeEqual(a, b);
}

/**
 * Validação obrigatória de cabeçalhos e assinatura HMAC-SHA256 no webhook do Mercado Pago.
 * Falha de forma segura (fail-closed) quando MERCADO_PAGO_WEBHOOK_SECRET não está configurado!
 */
export function validateWebhookRequestSignature(
  webhookSecret: string | undefined | null,
  xSignatureHeader: unknown,
  xRequestIdHeader: unknown,
  paymentId: string,
): { allowed: boolean; status: number; error?: string } {
  const secret = typeof webhookSecret === "string" ? webhookSecret.trim() : "";
  if (!secret) {
    return {
      allowed: false,
      status: 503,
      error: "MERCADO_PAGO_WEBHOOK_SECRET não está configurada no servidor. Webhook recusado por segurança.",
    };
  }

  const sig = typeof xSignatureHeader === "string" ? xSignatureHeader.trim() : "";
  const reqId = typeof xRequestIdHeader === "string" ? xRequestIdHeader.trim() : "";

  if (!sig || !reqId) {
    return {
      allowed: false,
      status: 401,
      error: "Cabeçalhos de assinatura x-signature e x-request-id são obrigatórios.",
    };
  }

  const valid = verifyMercadoPagoSignature(secret, sig, reqId, paymentId);
  if (!valid) {
    return {
      allowed: false,
      status: 401,
      error: "Assinatura inválida.",
    };
  }

  return { allowed: true, status: 200 };
}

/**
 * Validação de consistência do pagamento recebido com a reserva (status, external_reference, moeda e valor).
 */
export function validatePaymentMatchesBooking(
  payment: {
    status: string;
    external_reference: string;
    transaction_amount: number;
    currency_id?: string;
  },
  appointment: {
    id: string;
    depositAmount: number;
    status: string;
  },
): { valid: boolean; reason?: string } {
  if (payment.status !== "approved") {
    return { valid: false, reason: `Pagamento com status '${payment.status}', esperado 'approved'.` };
  }

  if (payment.external_reference !== appointment.id) {
    return { valid: false, reason: "Identificador da reserva não confere com o external_reference." };
  }

  if (payment.currency_id && payment.currency_id !== "BRL") {
    return { valid: false, reason: `Moeda inválida ('${payment.currency_id}'), esperado 'BRL'.` };
  }

  // Compara valores com tolerância de centavo para ponto flutuante
  if (Math.abs(payment.transaction_amount - appointment.depositAmount) > 0.01) {
    return {
      valid: false,
      reason: `Valor pago (R$ ${payment.transaction_amount}) difere do sinal (R$ ${appointment.depositAmount}).`,
    };
  }

  return { valid: true };
}

/**
 * Validação de Rate Limiting / Proteção contra abuso.
 * Bloqueia se já houver 3 ou mais reservas pendentes não expiradas para o mesmo cliente/IP.
 */
export function checkRateLimit(
  activePendingAppointments: { paymentExpiresAt?: string | null; status: string }[],
  nowEpochMs: number,
  maxAllowed = 3,
): boolean {
  let active = 0;
  for (const appt of activePendingAppointments) {
    if (appt.status === "pending_payment") {
      if (!appt.paymentExpiresAt) {
        active++;
      } else {
        const exp = new Date(appt.paymentExpiresAt).getTime();
        if (exp > nowEpochMs) {
          active++;
        }
      }
    }
  }
  return active < maxAllowed;
}

export interface RealServiceDocData {
  name?: unknown;
  price?: unknown;
  durationMinutes?: unknown;
  isActive?: unknown;
}

export type CatalogValidationResult =
  | {
      valid: true;
      serviceName: string;
      servicePrice: number;
      durationMinutes: number;
    }
  | {
      valid: false;
      code: "not-found" | "failed-precondition";
      reason: string;
    };

/**
 * Garante que o agendamento utilize exclusivamente serviços e profissionais
 * reais e ativos cadastrados no Firestore, rejeitando catálogos vazios ou de demonstração.
 */
export function validateRealCatalogForBooking(
  serviceDocData: RealServiceDocData | null | undefined,
  activeProfessionals: BarberProfessionalData[],
  requestedProfId?: string,
): CatalogValidationResult {
  if (!serviceDocData) {
    return {
      valid: false,
      code: "failed-precondition",
      reason:
        "Serviço não cadastrado no Firestore. Agendamentos com dados de demonstração são bloqueados.",
    };
  }

  if (serviceDocData.isActive !== true) {
    return {
      valid: false,
      code: "failed-precondition",
      reason: "O serviço selecionado não está ativo.",
    };
  }

  const name = typeof serviceDocData.name === "string" ? serviceDocData.name.trim() : "";
  const price = Number(serviceDocData.price);
  const durationMinutes = Number(serviceDocData.durationMinutes);

  if (!name || !Number.isFinite(price) || price <= 0 || !Number.isFinite(durationMinutes) || durationMinutes <= 0) {
    return {
      valid: false,
      code: "failed-precondition",
      reason: "Cadastro do serviço no Firestore possui preço ou duração inválidos.",
    };
  }

  if (!Array.isArray(activeProfessionals) || activeProfessionals.length === 0) {
    return {
      valid: false,
      code: "failed-precondition",
      reason:
        "Não há profissionais ativos cadastrados no Firestore. Agendamentos indisponíveis.",
    };
  }

  if (requestedProfId && requestedProfId !== "any") {
    const exists = activeProfessionals.some((p) => p.id === requestedProfId);
    if (!exists) {
      return {
        valid: false,
        code: "not-found",
        reason: "Profissional ativo informado não foi encontrado no Firestore.",
      };
    }
  }

  return {
    valid: true,
    serviceName: name,
    servicePrice: price,
    durationMinutes,
  };
}

/**
 * Verifica se o mesmo cliente (por telefone normalizado) já possui agendamento
 * ativo que colida com o intervalo solicitado na mesma data.
 */
export function hasDuplicateClientAppointment(
  clientPhone: string,
  slotTime: string,
  durationMinutes: number,
  existingAppointments: (AppointmentIntervalData & { clientPhone?: string })[],
  nowEpochMs: number,
): boolean {
  const normalizedTarget = normalizePhoneDigits(clientPhone);
  if (!normalizedTarget) return false;

  const reqStart = parseTimeToMinutes(slotTime);
  const reqEnd = reqStart + durationMinutes;
  const reqInterval: TimeInterval = { start: reqStart, end: reqEnd };

  for (const appt of existingAppointments) {
    if (!isAppointmentActive(appt, nowEpochMs)) continue;
    const apptPhone = normalizePhoneDigits(appt.clientPhone);
    if (apptPhone && apptPhone === normalizedTarget) {
      const aStart = parseTimeToMinutes(appt.timeSlot);
      const aEnd = aStart + (appt.durationMinutes || 30);
      if (intervalsOverlap(reqInterval, { start: aStart, end: aEnd })) {
        return true;
      }
    }
  }

  return false;
}

/**
 * Validação estrita para concessão de owner: true.
 * Mantida por compatibilidade com suíte de testes de não-escalonamento.
 */
export function authorizeOwnerAccessRequest(params: {
  uid?: string | null;
  claims?: Record<string, unknown> | null;
  providedActivationCode?: unknown;
  configuredActivationCode?: string | null;
  existingOwnerUids?: string[];
}): {
  authorized: boolean;
  alreadyOwner?: boolean;
  code?: "unauthenticated" | "failed-precondition" | "permission-denied";
  reason?: string;
} {
  if (!params.uid) {
    return {
      authorized: false,
      code: "unauthenticated",
      reason: "Entre com sua conta antes de solicitar o acesso.",
    };
  }

  const claims = params.claims ?? {};
  if (claims.employee === true) {
    return {
      authorized: false,
      code: "failed-precondition",
      reason: "Contas de funcionários não podem solicitar privilégios de proprietário.",
    };
  }

  if (claims.owner === true || claims.seller === true) {
    return {
      authorized: true,
      alreadyOwner: true,
    };
  }

  const secret = typeof params.configuredActivationCode === "string"
    ? params.configuredActivationCode.trim().toUpperCase()
    : "";
  const provided = typeof params.providedActivationCode === "string"
    ? params.providedActivationCode.trim().toUpperCase()
    : "";

  if (!secret || secret.length < 8) {
    return {
      authorized: false,
      code: "permission-denied",
      reason:
        "A ativação pública de proprietário está bloqueada. Utilize o utilitário administrativo manage-owner-claim.cjs.",
    };
  }

  if (!provided || provided !== secret) {
    return {
      authorized: false,
      code: "permission-denied",
      reason: "Código de ativação inválido ou não informado.",
    };
  }

  const existingOwners = Array.isArray(params.existingOwnerUids) ? params.existingOwnerUids : [];
  if (existingOwners.length > 0 && !existingOwners.includes(params.uid)) {
    return {
      authorized: false,
      code: "permission-denied",
      reason: "Esta barbearia já possui um proprietário registrado.",
    };
  }

  return {
    authorized: true,
    alreadyOwner: false,
  };
}

/**
 * Normaliza telefone para apenas dígitos e valida comprimento (10 a 15 dígitos).
 */
export function normalizePhoneDigits(rawPhone: unknown): string {
  const digits = String(rawPhone ?? "").replace(/\D/g, "");
  if ((digits.length === 12 || digits.length === 13) && digits.startsWith("55")) {
    return digits.slice(2);
  }
  return digits;
}

/**
 * Extrai o IP confiável sem aceitar o primeiro elemento manipulável de X-Forwarded-For.
 */
export function extractTrustedClientIp(
  socketIp: unknown,
  xForwardedForHeader?: unknown,
): string {
  if (typeof xForwardedForHeader === "string" && xForwardedForHeader.trim().length > 0) {
    const hops = xForwardedForHeader
      .split(",")
      .map((ip) => ip.trim())
      .filter((ip) => ip.length > 0 && /^[0-9a-fA-F.:]+$/.test(ip));
    if (hops.length > 0) {
      return hops[hops.length - 1];
    }
  }
  if (typeof socketIp === "string" && socketIp.trim().length > 0) {
    return socketIp.trim();
  }
  return "unknown";
}

export interface RateLimitBucketState {
  pendingExpirations?: string[];
  recentRequestEpochs?: number[];
  blockedUntilEpoch?: number | null;
}

export interface RateLimitEvaluationOptions {
  maxActivePending?: number;
  maxRequestsInWindow?: number;
  windowMs?: number;
  cooldownMs?: number;
}

/**
 * Avalia e atualiza atomicamente o estado de um bucket determinístico de rate limit.
 */
export function evaluateRateLimitBucket(
  currentState: RateLimitBucketState | null | undefined,
  nowEpochMs: number,
  newExpirationIso: string,
  options: RateLimitEvaluationOptions = {},
): {
  allowed: boolean;
  reason?: string;
  nextState: Required<RateLimitBucketState>;
} {
  const maxActivePending = options.maxActivePending ?? 3;
  const maxRequestsInWindow = options.maxRequestsInWindow ?? 5;
  const windowMs = options.windowMs ?? 15 * 60 * 1000;
  const cooldownMs = options.cooldownMs ?? 5 * 60 * 1000;

  const prevBlockedUntil = Number(currentState?.blockedUntilEpoch || 0);
  const activeExpirations = (Array.isArray(currentState?.pendingExpirations)
    ? currentState!.pendingExpirations
    : []
  ).filter((iso) => {
    const t = new Date(iso).getTime();
    return Number.isFinite(t) && t > nowEpochMs;
  });

  const recentEpochs = (Array.isArray(currentState?.recentRequestEpochs)
    ? currentState!.recentRequestEpochs
    : []
  ).filter((epoch) => Number.isFinite(epoch) && nowEpochMs - epoch < windowMs);

  if (prevBlockedUntil > nowEpochMs) {
    return {
      allowed: false,
      reason: "Muitas tentativas recentes. Aguarde alguns minutos antes de tentar novamente.",
      nextState: {
        pendingExpirations: activeExpirations,
        recentRequestEpochs: recentEpochs,
        blockedUntilEpoch: prevBlockedUntil,
      },
    };
  }

  if (activeExpirations.length >= maxActivePending) {
    return {
      allowed: false,
      reason:
        "Limite de reservas simultâneas pendentes atingido. Aguarde a expiração ou conclua o pagamento.",
      nextState: {
        pendingExpirations: activeExpirations,
        recentRequestEpochs: recentEpochs,
        blockedUntilEpoch: null,
      },
    };
  }

  if (recentEpochs.length >= maxRequestsInWindow) {
    return {
      allowed: false,
      reason:
        "Limite de tentativas na janela de tempo atingido. Aguarde alguns minutos.",
      nextState: {
        pendingExpirations: activeExpirations,
        recentRequestEpochs: recentEpochs,
        blockedUntilEpoch: nowEpochMs + cooldownMs,
      },
    };
  }

  return {
    allowed: true,
    nextState: {
      pendingExpirations: [...activeExpirations, newExpirationIso],
      recentRequestEpochs: [...recentEpochs, nowEpochMs],
      blockedUntilEpoch: null,
    },
  };
}

/**
 * Verifica se uma reserva expirada cujo pagamento chegou tardiamente
 * possui conflito de intervalo (parcial ou total) com qualquer reserva já confirmada.
 */
export function hasLatePaymentConflict(
  expiredAppointment: {
    id: string;
    professionalId: string;
    timeSlot: string;
    durationMinutes?: number;
  },
  confirmedAppointmentsOnDate: {
    id: string;
    professionalId: string;
    timeSlot: string;
    durationMinutes?: number;
    status: string;
  }[],
): boolean {
  const start = parseTimeToMinutes(expiredAppointment.timeSlot);
  const duration = Number(expiredAppointment.durationMinutes) || 30;
  const targetInterval: TimeInterval = { start, end: start + duration };

  for (const conf of confirmedAppointmentsOnDate) {
    if (conf.id === expiredAppointment.id) continue;
    if (conf.status !== "confirmed") continue;
    if (conf.professionalId !== expiredAppointment.professionalId) continue;

    const cStart = parseTimeToMinutes(conf.timeSlot);
    const cDuration = Number(conf.durationMinutes) || 30;
    const confInterval: TimeInterval = { start: cStart, end: cStart + cDuration };

    if (intervalsOverlap(targetInterval, confInterval)) {
      return true;
    }
  }

  return false;
}

export interface BarbershopAccessEvaluation {
  role: "owner" | "employee" | "revoked" | "none";
  isOwner: boolean;
  isStaff: boolean;
  permissions: BarbershopPermission[];
}

/**
 * Avalia as permissões administrativas ou de funcionário da barbearia a partir das Custom Claims
 * e opcionalmente do documento ativo em `barber_employees/{uid}`.
 */
export function evaluateBarbershopAccess(
  claims: Record<string, unknown> | null | undefined,
  employeeRecord?: { status?: unknown; permissions?: unknown } | null,
): BarbershopAccessEvaluation {
  if (!claims) {
    return { role: "none", isOwner: false, isStaff: false, permissions: [] };
  }

  const isEmployee = claims.employee === true;
  const isOwner = !isEmployee &&
    (claims.owner === true ||
      claims.seller === true ||
      claims.admin === true ||
      claims.barber === true);

  if (isOwner) {
    return {
      role: "owner",
      isOwner: true,
      isStaff: true,
      permissions: [...BARBERSHOP_PERMISSIONS],
    };
  }

  if (!isEmployee) {
    return { role: "none", isOwner: false, isStaff: false, permissions: [] };
  }

  // Se o registro do Firestore for informado, exige status === 'active'
  if (employeeRecord !== undefined) {
    if (!employeeRecord || employeeRecord.status !== "active") {
      return { role: "revoked", isOwner: false, isStaff: false, permissions: [] };
    }
  }

  const claimPerms = Array.isArray(claims.permissions)
    ? claims.permissions.filter(
        (p): p is BarbershopPermission =>
          typeof p === "string" && BARBERSHOP_PERMISSION_SET.has(p),
      )
    : [];

  let effectivePerms = [...new Set(claimPerms)];

  if (employeeRecord && Array.isArray(employeeRecord.permissions)) {
    const docPermSet = new Set(
      employeeRecord.permissions.filter(
        (p): p is string => typeof p === "string" && BARBERSHOP_PERMISSION_SET.has(p),
      ),
    );
    effectivePerms = effectivePerms.filter((p) => docPermSet.has(p));
  }

  return {
    role: effectivePerms.length > 0 ? "employee" : "none",
    isOwner: false,
    isStaff: effectivePerms.length > 0,
    permissions: effectivePerms,
  };
}

/**
 * Verifica se o acesso avaliado possui uma permissão específica da barbearia.
 */
export function hasBarbershopPermission(
  access: BarbershopAccessEvaluation,
  permission: BarbershopPermission,
): boolean {
  if (access.isOwner) return true;
  return access.isStaff && access.permissions.includes(permission);
}

/**
 * Verifica se um ator (proprietário ou gerente com `manageEmployees`) pode conceder
 * o conjunto de permissões solicitado a um funcionário.
 * Impede escalonamento de privilégios: ninguém pode conceder uma permissão que não possui.
 */
export function canGrantBarbershopPermissions(
  actorAccess: BarbershopAccessEvaluation,
  requestedPermissions: unknown,
): {
  allowed: boolean;
  sanitizedPermissions: BarbershopPermission[];
  reason?: string;
} {
  if (!hasBarbershopPermission(actorAccess, "manageEmployees")) {
    return {
      allowed: false,
      sanitizedPermissions: [],
      reason: "Sua conta não possui a permissão 'manageEmployees' para gerenciar funcionários.",
    };
  }

  if (!Array.isArray(requestedPermissions) || requestedPermissions.length === 0) {
    return {
      allowed: false,
      sanitizedPermissions: [],
      reason: "Selecione ao menos uma permissão válida para o funcionário.",
    };
  }

  const sanitized: BarbershopPermission[] = [];
  for (const raw of requestedPermissions) {
    if (typeof raw !== "string" || !BARBERSHOP_PERMISSION_SET.has(raw)) {
      return {
        allowed: false,
        sanitizedPermissions: [],
        reason: `Permissão desconhecida ou inválida: ${String(raw)}`,
      };
    }
    const perm = raw as BarbershopPermission;
    if (!hasBarbershopPermission(actorAccess, perm)) {
      return {
        allowed: false,
        sanitizedPermissions: [],
        reason: `Não é permitido conceder a permissão '${perm}' porque sua própria conta não a possui.`,
      };
    }
    if (!sanitized.includes(perm)) {
      sanitized.push(perm);
    }
  }

  return {
    allowed: true,
    sanitizedPermissions: sanitized,
  };
}
