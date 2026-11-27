import { FieldValue } from "firebase-admin/firestore";
import { HttpsError, onCall } from "firebase-functions/v2/https";
import {
  findAvailableSlots,
  getBelemDateTimeParts,
  getDateIsoWeekday,
  hasBarbershopPermission,
  isProfessionalWorkingOnDate,
  isSlotAvailable,
  verifyBookingAccessAuthorization,
} from "./barber-booking-logic";
import {
  db,
  fetchActiveProfessionals,
  mapAppointmentDoc,
  mapBlockedSlotDoc,
  PUBLIC_BOOKING_OPTIONS,
  resolveRequestStaffAccess,
} from "./booking-shared";

export { createBarbershopBooking } from "./create-booking";
export { resolveRequestStaffAccess } from "./booking-shared";

/**
 * 1. Busca de horários disponíveis (100% pública, anônima e sem App Check).
 */
export const getBarbershopAvailableSlots = onCall(PUBLIC_BOOKING_OPTIONS, async (request) => {
  const payload = (request.data ?? {}) as Record<string, unknown>;
  const date = typeof payload.date === "string" ? payload.date.trim() : "";
  const serviceId = typeof payload.serviceId === "string" ? payload.serviceId.trim() : "";
  const requestedProfId = typeof payload.professionalId === "string" ? payload.professionalId.trim() : "";

  if (!date || getDateIsoWeekday(date) === 0) {
    throw new HttpsError("invalid-argument", "Data válida (AAAA-MM-DD) é obrigatória.");
  }

  const nowEpoch = Date.now();
  const belemNow = getBelemDateTimeParts(nowEpoch);
  if (date < belemNow.dateStr) return { availableSlots: [] };

  let duration = typeof payload.durationMinutes === "number" ? payload.durationMinutes : 30;
  if (serviceId) {
    const sDoc = await db.collection("barber_services").doc(serviceId).get();
    if (!sDoc.exists || sDoc.data()?.isActive !== true) return { availableSlots: [] };
    duration = Number(sDoc.data()!.durationMinutes) || duration;
  }

  const [apptsSnap, blocksSnap, professionals] = await Promise.all([
    db.collection("barber_appointments").where("date", "==", date).get(),
    db.collection("barber_blocked_slots").where("date", "==", date).get(),
    fetchActiveProfessionals(),
  ]);
  if (professionals.length === 0) return { availableSlots: [] };

  const existingAppointments = apptsSnap.docs.map((d) => mapAppointmentDoc(d.id, d.data()));
  const blockedSlots = blocksSnap.docs.map((d) => mapBlockedSlotDoc(d.data()));
  const targetProfs = requestedProfId && requestedProfId !== "any"
    ? professionals.filter((p) => p.id === requestedProfId)
    : professionals;

  const availableSet = new Set<string>();
  for (const prof of targetProfs) {
    const slots = findAvailableSlots(duration, prof, existingAppointments, blockedSlots, nowEpoch, date);
    for (const s of slots) availableSet.add(s);
  }

  return { availableSlots: [...availableSet].sort() };
});

/**
 * 3. Consulta de status do agendamento e PIX (100% pública, anônima e sem App Check).
 */
export const checkBarbershopBookingStatus = onCall(PUBLIC_BOOKING_OPTIONS, async (request) => {
  const payload = (request.data ?? {}) as Record<string, unknown>;
  const appointmentId = typeof payload.appointmentId === "string" ? payload.appointmentId.trim() : "";

  if (!appointmentId) {
    throw new HttpsError("invalid-argument", "Identificador do agendamento é obrigatório.");
  }

  const doc = await db.collection("barber_appointments").doc(appointmentId).get();
  if (!doc.exists) {
    throw new HttpsError("not-found", "Agendamento não encontrado.");
  }

  const data = doc.data()!;
  const status = String(data.status || "pending_payment");
  const paymentStatus = String(data.paymentStatus || "pending");
  const expiresAtStr = data.paymentExpiresAt ? String(data.paymentExpiresAt) : null;
  const isExpired = status === "pending_payment" && expiresAtStr
    ? new Date(expiresAtStr).getTime() <= Date.now()
    : false;

  return {
    appointmentId: doc.id,
    serviceId: String(data.serviceId || ""),
    serviceName: String(data.serviceName || "Serviço"),
    servicePrice: Number(data.servicePrice) || 0,
    durationMinutes: Number(data.durationMinutes) || 30,
    depositAmount: Number(data.depositAmount) || 0,
    remainingAmount: Number(data.remainingAmount) || 0,
    professionalId: String(data.professionalId || ""),
    professionalName: String(data.professionalName || ""),
    clientName: String(data.clientName || ""),
    date: String(data.date || ""),
    timeSlot: String(data.timeSlot || ""),
    status: isExpired ? "expired" : status,
    paymentStatus,
    isConfirmed: status === "confirmed",
    isExpired,
    isCanceled: status === "canceled" || isExpired,
    expiresAt: expiresAtStr,
    pixCopyPaste: data.pixCopyPaste ? String(data.pixCopyPaste) : null,
    pixQrCodeBase64: data.pixQrCodeBase64 ? String(data.pixQrCodeBase64) : null,
    paymentId: data.mercadoPagoPaymentId ? String(data.mercadoPagoPaymentId) : null,
    ticketUrl: data.paymentTicketUrl ? String(data.paymentTicketUrl) : null,
    checkoutUrl: data.paymentCheckoutUrl ? String(data.paymentCheckoutUrl) : null,
  };
});

/**
 * 4. Cancelamento de agendamento (público/anônimo e sem App Check).
 */
export const cancelBarbershopBooking = onCall(PUBLIC_BOOKING_OPTIONS, async (request) => {
  const payload = (request.data ?? {}) as Record<string, unknown>;
  const appointmentId = typeof payload.appointmentId === "string" ? payload.appointmentId.trim() : "";
  const reason = typeof payload.reason === "string" ? payload.reason.trim().slice(0, 300) : "";

  if (!appointmentId) {
    throw new HttpsError("invalid-argument", "Identificador do agendamento é obrigatório.");
  }

  const staffAccess = await resolveRequestStaffAccess(request);
  const isStaffAuthorized = hasBarbershopPermission(staffAccess, "manageAppointments");
  const apptRef = db.collection("barber_appointments").doc(appointmentId);

  await db.runTransaction(async (transaction) => {
    const snap = await transaction.get(apptRef);
    if (!snap.exists) throw new HttpsError("not-found", "Agendamento não encontrado.");

    const data = snap.data()!;
    const hasTokenProvided = typeof payload.bookingAccessToken === "string" &&
      payload.bookingAccessToken.trim().length > 0;

    if (hasTokenProvided && data.bookingAccessTokenHash) {
      const authorized = verifyBookingAccessAuthorization({
        providedToken: payload.bookingAccessToken,
        storedTokenHash: data.bookingAccessTokenHash,
        isStaffAuthorized,
      });
      if (!authorized) {
        throw new HttpsError("permission-denied", "Chave de acesso inválida para cancelar este agendamento.");
      }
    }

    const currentStatus = String(data.status || "");
    if (currentStatus === "canceled") return;
    if (currentStatus === "completed") {
      throw new HttpsError("failed-precondition", "Não é possível cancelar um atendimento concluído.");
    }

    const actor = isStaffAuthorized ? "staff" : "client";
    const nowIso = new Date().toISOString();
    const prevHistory = Array.isArray(data.history) ? data.history : [];

    transaction.update(apptRef, {
      status: "canceled",
      canceledAt: nowIso,
      canceledBy: actor,
      cancelReason: reason || null,
      notes: reason ? `Cancelado (${actor}): ${reason}` : data.notes ?? null,
      history: [
        ...prevHistory,
        { action: "canceled", previousStatus: currentStatus, by: actor, reason: reason || null, timestamp: nowIso },
      ],
      updatedAt: FieldValue.serverTimestamp(),
    });
  });

  return { appointmentId, status: "canceled" };
});

/**
 * 5. Reagendamento transacional no servidor (público/anônimo e sem App Check).
 */
export const rescheduleBarbershopBooking = onCall(PUBLIC_BOOKING_OPTIONS, async (request) => {
  const payload = (request.data ?? {}) as Record<string, unknown>;
  const appointmentId = typeof payload.appointmentId === "string" ? payload.appointmentId.trim() : "";
  const newDate = typeof payload.newDate === "string" ? payload.newDate.trim() : "";
  const newTimeSlot = typeof payload.newTimeSlot === "string" ? payload.newTimeSlot.trim() : "";
  const requestedProfId = typeof payload.newProfessionalId === "string" ? payload.newProfessionalId.trim() : "";

  if (!appointmentId || !newDate || !newTimeSlot) {
    throw new HttpsError("invalid-argument", "Informe o agendamento, a nova data e o novo horário.");
  }
  if (getDateIsoWeekday(newDate) === 0 || !/^\d{2}:\d{2}$/.test(newTimeSlot)) {
    throw new HttpsError("invalid-argument", "Formato de data (AAAA-MM-DD) ou horário (HH:mm) inválido.");
  }

  const now = Date.now();
  const belemNow = getBelemDateTimeParts(now);
  if (newDate < belemNow.dateStr) {
    throw new HttpsError("failed-precondition", "Não é possível remarcar para uma data passada.");
  }

  const [staffAccess, professionals] = await Promise.all([
    resolveRequestStaffAccess(request),
    fetchActiveProfessionals(),
  ]);
  const isStaffAuthorized = hasBarbershopPermission(staffAccess, "manageAppointments");
  const apptRef = db.collection("barber_appointments").doc(appointmentId);
  let assignedProfId = "";
  let assignedProfName = "";

  await db.runTransaction(async (transaction) => {
    const txNow = Date.now();
    const snap = await transaction.get(apptRef);
    if (!snap.exists) throw new HttpsError("not-found", "Agendamento não encontrado.");

    const data = snap.data()!;
    const hasTokenProvided = typeof payload.bookingAccessToken === "string" &&
      payload.bookingAccessToken.trim().length > 0;

    if (hasTokenProvided && data.bookingAccessTokenHash) {
      const authorized = verifyBookingAccessAuthorization({
        providedToken: payload.bookingAccessToken,
        storedTokenHash: data.bookingAccessTokenHash,
        isStaffAuthorized,
      });
      if (!authorized) {
        throw new HttpsError("permission-denied", "Chave de acesso inválida para remarcar este agendamento.");
      }
    }

    const currentStatus = String(data.status || "");
    if (["canceled", "completed", "expired"].includes(currentStatus)) {
      throw new HttpsError("failed-precondition", `Agendamentos '${currentStatus}' não podem ser remarcados.`);
    }

    const durationMinutes = Number(data.durationMinutes) || 30;
    const targetProfId = requestedProfId || String(data.professionalId || "");
    const targetProf = professionals.find((p) => p.id === targetProfId);
    if (!targetProf) {
      throw new HttpsError("failed-precondition", "O profissional selecionado não está ativo.");
    }
    if (!isProfessionalWorkingOnDate(targetProf, newDate)) {
      throw new HttpsError("failed-precondition", "O profissional não trabalha no dia da semana selecionado.");
    }

    const existingSnap = await transaction.get(
      db.collection("barber_appointments").where("date", "==", newDate),
    );
    const otherAppointments = existingSnap.docs
      .filter((d) => d.id !== appointmentId)
      .map((d) => mapAppointmentDoc(d.id, d.data()));

    const blocksSnap = await transaction.get(
      db.collection("barber_blocked_slots").where("date", "==", newDate),
    );
    const blockedSlots = blocksSnap.docs.map((d) => mapBlockedSlotDoc(d.data()));

    if (!isSlotAvailable(newTimeSlot, durationMinutes, targetProf, otherAppointments, blockedSlots, txNow, newDate)) {
      throw new HttpsError("already-exists", "O novo horário solicitado não está disponível.");
    }

    assignedProfId = targetProf.id;
    assignedProfName = targetProf.name;
    const actor = isStaffAuthorized ? "staff" : "client";
    const nowIso = new Date(txNow).toISOString();
    const prevHistory = Array.isArray(data.history) ? data.history : [];

    transaction.update(apptRef, {
      date: newDate,
      timeSlot: newTimeSlot,
      professionalId: assignedProfId,
      professionalName: assignedProfName,
      history: [
        ...prevHistory,
        {
          action: "rescheduled",
          previousDate: String(data.date || ""),
          previousTimeSlot: String(data.timeSlot || ""),
          newDate,
          newTimeSlot,
          by: actor,
          timestamp: nowIso,
        },
      ],
      updatedAt: FieldValue.serverTimestamp(),
    });
  });

  return {
    appointmentId,
    date: newDate,
    timeSlot: newTimeSlot,
    professionalId: assignedProfId,
    professionalName: assignedProfName,
  };
});
