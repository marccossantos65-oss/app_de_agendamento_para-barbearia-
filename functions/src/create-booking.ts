import * as logger from "firebase-functions/logger";
import { FieldValue } from "firebase-admin/firestore";
import { HttpsError, onCall } from "firebase-functions/v2/https";
import {
  calculateDeposit,
  checkRateLimit,
  evaluateRateLimitBucket,
  extractTrustedClientIp,
  generateBookingAccessToken,
  getBelemDateTimeParts,
  getDateIsoWeekday,
  hasDuplicateClientAppointment,
  isProfessionalWorkingOnDate,
  isSlotAvailable,
  normalizePhoneDigits,
  validateRealCatalogForBooking,
  type BarberProfessionalData,
  type RateLimitBucketState,
} from "./barber-booking-logic";
import {
  db,
  fetchActiveProfessionals,
  mapAppointmentDoc,
  mapBlockedSlotDoc,
  PUBLIC_BOOKING_OPTIONS,
} from "./booking-shared";
import {
  createMercadoPagoCharge,
  isMercadoPagoConfigured,
  MERCADO_PAGO_ACCESS_TOKEN,
  PIX_EXPIRATION_MINUTES,
} from "./mercado-pago";

interface BookingInput {
  serviceId: string;
  requestedProfId: string;
  date: string;
  timeSlot: string;
  clientName: string;
  clientPhone: string;
  clientEmail: string;
  notes: string | null;
}

function str(v: unknown, max = 200): string {
  return typeof v === "string" ? v.trim().slice(0, max) : "";
}

/** Etapa 1: valida e normaliza o payload enviado pelo Flutter. */
function parseBookingInput(raw: unknown): BookingInput {
  const p = (raw ?? {}) as Record<string, unknown>;
  const input: BookingInput = {
    serviceId: str(p.serviceId),
    requestedProfId: str(p.professionalId),
    date: str(p.date, 10),
    timeSlot: str(p.timeSlot, 5),
    clientName: str(p.clientName, 120),
    clientPhone: normalizePhoneDigits(p.clientPhone),
    clientEmail: str(p.clientEmail, 200),
    notes: str(p.notes, 500) || null,
  };

  const missing = (["serviceId", "date", "timeSlot", "clientName", "clientPhone"] as const)
    .filter((k) => !input[k]);
  if (missing.length > 0) {
    throw new HttpsError("invalid-argument", `Dados de agendamento incompletos: ${missing.join(", ")}.`);
  }
  if (getDateIsoWeekday(input.date) === 0) {
    throw new HttpsError("invalid-argument", "Data de agendamento inválida (use AAAA-MM-DD).");
  }
  if (!/^\d{2}:\d{2}$/.test(input.timeSlot)) {
    throw new HttpsError("invalid-argument", "Horário inválido (use HH:mm).");
  }
  if (input.clientPhone.length < 10 || input.clientPhone.length > 15) {
    throw new HttpsError("invalid-argument", "Informe um telefone válido com DDD (somente números).");
  }
  if (input.date < getBelemDateTimeParts(Date.now()).dateStr) {
    throw new HttpsError("failed-precondition", "Não é permitido criar agendamentos em datas passadas.");
  }
  return input;
}

/** Converte qualquer erro inesperado em HttpsError, registrando o stack completo no log. */
function toHttpsError(stage: string, err: unknown, context: Record<string, unknown>): HttpsError {
  if (err instanceof HttpsError) {
    logger.warn(`[createBarbershopBooking] ${stage}: ${err.code} - ${err.message}`, context);
    return err;
  }
  const e = err as { code?: unknown; message?: unknown; stack?: unknown; details?: unknown };
  logger.error(`[createBarbershopBooking] Falha inesperada na etapa "${stage}".`, {
    ...context,
    errorCode: e?.code ?? null,
    errorMessage: e?.message ?? String(err),
    errorDetails: e?.details ?? null,
    stack: e?.stack ?? null,
  });
  // FAILED_PRECONDITION (código 9) do Firestore costuma indicar índice composto ausente.
  if (e?.code === 9 || String(e?.message ?? "").includes("index")) {
    return new HttpsError(
      "failed-precondition",
      "Índice do Firestore ausente para a consulta de agendamentos. Veja o link no log da função.",
    );
  }
  return new HttpsError("internal", `Erro interno ao ${stage}. Tente novamente.`);
}

/**
 * Criação pública (sem login e sem App Check) de agendamento + cobrança do sinal no Mercado Pago.
 *
 * Fluxo:
 *  1. Valida payload e catálogo real (preço/duração vêm do Firestore, nunca do cliente).
 *  2. Transação atômica: rate limit, colisão de horário e gravação em `barber_appointments`.
 *  3. Gera PIX (ou link do Checkout Pro como fallback) e salva os dados no documento.
 *  4. Retorna ao Flutter: appointmentId, bookingAccessToken, paymentId, PIX copia-e-cola, QR e link.
 */
export const createBarbershopBooking = onCall(
  {
    ...PUBLIC_BOOKING_OPTIONS,
    secrets: [MERCADO_PAGO_ACCESS_TOKEN],
    timeoutSeconds: 60,
    memory: "256MiB",
  },
  async (request) => {
    // ---------- 1. Validação ----------
    const input = parseBookingInput(request.data);
    const logCtx: Record<string, unknown> = {
      serviceId: input.serviceId,
      professionalId: input.requestedProfId || "any",
      date: input.date,
      timeSlot: input.timeSlot,
      phoneSuffix: input.clientPhone.slice(-4),
      anonymous: !request.auth,
    };
    logger.info("[createBarbershopBooking] Requisição recebida.", logCtx);

    let professionals: BarberProfessionalData[];
    let serviceData: FirebaseFirestore.DocumentData | null;
    try {
      const [serviceDoc, profs] = await Promise.all([
        db.collection("barber_services").doc(input.serviceId).get(),
        fetchActiveProfessionals(),
      ]);
      serviceData = serviceDoc.exists ? serviceDoc.data() ?? null : null;
      professionals = profs;
    } catch (err) {
      throw toHttpsError("carregar o catálogo", err, logCtx);
    }

    const catalog = validateRealCatalogForBooking(serviceData, professionals, input.requestedProfId);
    if (!catalog.valid) {
      logger.warn("[createBarbershopBooking] Catálogo inválido.", { ...logCtx, reason: catalog.reason });
      throw new HttpsError(catalog.code, catalog.reason);
    }

    const { depositAmount, remainingAmount } = calculateDeposit(catalog.servicePrice);
    const now = Date.now();
    const expiresAt = new Date(now + PIX_EXPIRATION_MINUTES * 60 * 1000);
    const expiresAtIso = expiresAt.toISOString();
    const { token: bookingAccessToken, tokenHash: bookingAccessTokenHash } = generateBookingAccessToken();
    const clientIp = extractTrustedClientIp(
      request.rawRequest?.ip,
      request.rawRequest?.headers?.["x-forwarded-for"],
    );

    const appointmentRef = db.collection("barber_appointments").doc();
    const phoneRateRef = db.collection("barber_rate_limits").doc(`phone_${input.clientPhone}`);
    const ipRateRef = clientIp && !["unknown", "127.0.0.1", "::1"].includes(clientIp)
      ? db.collection("barber_rate_limits").doc(`ip_${clientIp.replace(/[^0-9a-fA-F]/g, "_")}`)
      : null;
    logCtx.appointmentId = appointmentRef.id;

    // ---------- 2. Transação: reserva + gravação no Firestore ----------
    let selectedProf: BarberProfessionalData | null = null;
    try {
      await db.runTransaction(async (tx) => {
        const txNow = Date.now();

        // Todas as leituras ANTES de qualquer escrita (regra das transações do Firestore).
        const [phoneRateSnap, ipRateSnap, existingSnap, blocksSnap] = await Promise.all([
          tx.get(phoneRateRef),
          ipRateRef ? tx.get(ipRateRef) : Promise.resolve(null),
          tx.get(db.collection("barber_appointments").where("date", "==", input.date)),
          tx.get(db.collection("barber_blocked_slots").where("date", "==", input.date)),
        ]);

        const existing = existingSnap.docs.map((d) => mapAppointmentDoc(d.id, d.data()));
        const blocked = blocksSnap.docs.map((d) => mapBlockedSlotDoc(d.data()));

        // Rate limit: pendências do mesmo telefone (filtradas em memória -> sem índice composto).
        const phonePending = existing
          .filter((a) => a.clientPhone === input.clientPhone && a.status === "pending_payment")
          .map((a) => ({ status: a.status, paymentExpiresAt: a.paymentExpiresAt ?? null }));
        if (!checkRateLimit(phonePending, txNow, 3)) {
          throw new HttpsError("resource-exhausted", "Limite de reservas pendentes atingido. Conclua o pagamento ou aguarde.");
        }

        const phoneEval = evaluateRateLimitBucket(
          phoneRateSnap.exists ? (phoneRateSnap.data() as RateLimitBucketState) : null,
          txNow, expiresAtIso,
          { maxActivePending: 3, maxRequestsInWindow: 5, windowMs: 15 * 60 * 1000 },
        );
        if (!phoneEval.allowed) throw new HttpsError("resource-exhausted", phoneEval.reason!);

        let ipEval: ReturnType<typeof evaluateRateLimitBucket> | null = null;
        if (ipRateRef && ipRateSnap) {
          ipEval = evaluateRateLimitBucket(
            ipRateSnap.exists ? (ipRateSnap.data() as RateLimitBucketState) : null,
            txNow, expiresAtIso,
            { maxActivePending: 12, maxRequestsInWindow: 15, windowMs: 15 * 60 * 1000 },
          );
          if (!ipEval.allowed) throw new HttpsError("resource-exhausted", ipEval.reason!);
        }

        if (hasDuplicateClientAppointment(input.clientPhone, input.timeSlot, catalog.durationMinutes, existing, txNow)) {
          throw new HttpsError("already-exists", "Este telefone já possui um agendamento ativo para este horário.");
        }

        // Seleção do profissional
        const candidates = input.requestedProfId && input.requestedProfId !== "any"
          ? professionals.filter((p) => p.id === input.requestedProfId)
          : professionals;
        const working = candidates.filter((p) => isProfessionalWorkingOnDate(p, input.date));
        if (working.length === 0) {
          throw new HttpsError("failed-precondition", "Nenhum profissional selecionado atende neste dia da semana.");
        }
        selectedProf = working.find((p) =>
          isSlotAvailable(input.timeSlot, catalog.durationMinutes, p, existing, blocked, txNow, input.date),
        ) ?? null;
        if (!selectedProf) {
          throw new HttpsError("already-exists", "Este horário acabou de ser ocupado. Escolha outro horário.");
        }

        // Escritas
        tx.set(phoneRateRef, { ...phoneEval.nextState, updatedAt: FieldValue.serverTimestamp() });
        if (ipRateRef && ipEval) {
          tx.set(ipRateRef, { ...ipEval.nextState, updatedAt: FieldValue.serverTimestamp() });
        }
        tx.create(appointmentRef, {
          id: appointmentRef.id,
          serviceId: input.serviceId,
          serviceName: catalog.serviceName,
          servicePrice: catalog.servicePrice,
          durationMinutes: catalog.durationMinutes,
          depositAmount,
          remainingAmount,
          professionalId: selectedProf.id,
          professionalName: selectedProf.name,
          clientName: input.clientName,
          clientPhone: input.clientPhone,
          clientEmail: input.clientEmail || null,
          clientUid: request.auth?.uid ?? null,
          clientIp,
          date: input.date,
          timeSlot: input.timeSlot,
          status: "pending_payment",
          paymentStatus: "pending",
          paymentProvider: null,
          remainingPaymentStatus: "pending_presential",
          paymentExpiresAt: expiresAtIso,
          bookingAccessTokenHash,
          notes: input.notes,
          history: [{ action: "created", by: "client", timestamp: new Date(txNow).toISOString() }],
          createdAt: FieldValue.serverTimestamp(),
          updatedAt: FieldValue.serverTimestamp(),
        });
      });
      logger.info("[createBarbershopBooking] Documento gravado em barber_appointments.", {
        ...logCtx,
        professionalId: (selectedProf as BarberProfessionalData | null)?.id,
      });
    } catch (err) {
      throw toHttpsError("gravar o agendamento", err, logCtx);
    }

    const prof = selectedProf as unknown as BarberProfessionalData;

    // ---------- 3. Cobrança do sinal no Mercado Pago ----------
    const paymentProviderConfigured = isMercadoPagoConfigured();
    const charge = await createMercadoPagoCharge({
      appointmentId: appointmentRef.id,
      amount: depositAmount,
      description: `Sinal 30% - ${catalog.serviceName}`,
      clientName: input.clientName,
      clientEmail: input.clientEmail,
      expiresAt,
    });

    try {
      await appointmentRef.update({
        paymentProvider: charge.provider,
        mercadoPagoPaymentId: charge.paymentId,
        mercadoPagoPreferenceId: charge.preferenceId,
        pixCopyPaste: charge.pixCopyPaste,
        pixQrCodeBase64: charge.pixQrCodeBase64,
        paymentTicketUrl: charge.ticketUrl,
        paymentCheckoutUrl: charge.checkoutUrl,
        paymentError: charge.error,
        updatedAt: FieldValue.serverTimestamp(),
      });
    } catch (err) {
      // A reserva já existe; apenas registra a falha ao anexar os dados de pagamento.
      logger.error("[createBarbershopBooking] Falha ao salvar dados do pagamento no documento.", {
        ...logCtx,
        errorMessage: err instanceof Error ? err.message : String(err),
        stack: err instanceof Error ? err.stack : null,
      });
    }

    // ---------- 4. Resposta para o Flutter ----------
    return {
      appointmentId: appointmentRef.id,
      bookingAccessToken,
      serviceName: catalog.serviceName,
      servicePrice: catalog.servicePrice,
      durationMinutes: catalog.durationMinutes,
      depositAmount,
      remainingAmount,
      professionalId: prof.id,
      professionalName: prof.name,
      date: input.date,
      timeSlot: input.timeSlot,
      status: "pending_payment",
      paymentStatus: "pending",
      expiresAt: expiresAtIso,
      paymentProviderConfigured,
      paymentProvider: charge.provider,
      paymentId: charge.paymentId,
      preferenceId: charge.preferenceId,
      pixCopyPaste: charge.pixCopyPaste,
      pixQrCodeBase64: charge.pixQrCodeBase64,
      ticketUrl: charge.ticketUrl,
      checkoutUrl: charge.checkoutUrl,
      paymentError: charge.error,
    };
  },
);
