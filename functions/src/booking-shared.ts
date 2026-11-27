import { getApps, initializeApp } from "firebase-admin/app";
import { getFirestore } from "firebase-admin/firestore";
import { setGlobalOptions } from "firebase-functions/v2";
import type { CallableRequest } from "firebase-functions/v2/https";
import {
  evaluateBarbershopAccess,
  type AppointmentIntervalData,
  type BarberProfessionalData,
  type BarbershopAccessEvaluation,
  type BlockedSlotData,
} from "./barber-booking-logic";

// Definido aqui (primeiro módulo carregado) para valer para TODAS as funções,
// garantindo a região esperada pelo Flutter (FirebaseFunctions.instanceFor(region: 'southamerica-east1')).
setGlobalOptions({ region: "southamerica-east1", maxInstances: 10 });

if (getApps().length === 0) initializeApp();
export const db = getFirestore();

/**
 * Opções padrão das Callable Functions públicas de agendamento:
 * - enforceAppCheck: false -> não exige token do Firebase App Check
 * - invoker: "public" + cors: true -> aceita chamadas anônimas do Flutter Web
 */
export const PUBLIC_BOOKING_OPTIONS = {
  cors: true,
  invoker: "public" as const,
  enforceAppCheck: false,
};

/**
 * Identifica (opcionalmente) se o chamador é da equipe. Nunca bloqueia clientes anônimos.
 */
export async function resolveRequestStaffAccess(
  request: CallableRequest<unknown>,
): Promise<BarbershopAccessEvaluation> {
  if (!request.auth) return { role: "none", isOwner: false, isStaff: false, permissions: [] };
  const claims = (request.auth.token ?? {}) as Record<string, unknown>;
  if (claims.employee === true) {
    const empSnap = await db.collection("barber_employees").doc(request.auth.uid).get();
    return evaluateBarbershopAccess(
      claims,
      empSnap.exists ? (empSnap.data() as { status?: unknown; permissions?: unknown }) : null,
    );
  }
  return evaluateBarbershopAccess(claims);
}

export async function fetchActiveProfessionals(): Promise<BarberProfessionalData[]> {
  const profsSnap = await db.collection("barber_professionals").where("isActive", "==", true).get();
  return profsSnap.docs.map((d) => {
    const data = d.data();
    return {
      id: d.id,
      name: String(data.name || "Barbeiro"),
      workDays: Array.isArray(data.workDays) ? data.workDays.map((w) => Number(w)) : [1, 2, 3, 4, 5, 6],
      workStartHour: String(data.workStartHour || "09:00"),
      workEndHour: String(data.workEndHour || "19:00"),
      lunchStartHour: data.lunchStartHour ? String(data.lunchStartHour) : undefined,
      lunchEndHour: data.lunchEndHour ? String(data.lunchEndHour) : undefined,
    };
  });
}

export function mapAppointmentDoc(
  id: string,
  data: FirebaseFirestore.DocumentData,
): AppointmentIntervalData & { clientPhone?: string } {
  return {
    id,
    professionalId: String(data.professionalId || ""),
    timeSlot: String(data.timeSlot || ""),
    durationMinutes: Number(data.durationMinutes) || 30,
    status: String(data.status || ""),
    paymentExpiresAt: data.paymentExpiresAt ? String(data.paymentExpiresAt) : null,
    clientPhone: data.clientPhone ? String(data.clientPhone) : undefined,
  };
}

export function mapBlockedSlotDoc(data: FirebaseFirestore.DocumentData): BlockedSlotData {
  return {
    timeSlot: String(data.timeSlot || ""),
    durationMinutes: Number(data.durationMinutes) || 30,
    professionalId: data.professionalId ? String(data.professionalId) : null,
  };
}
