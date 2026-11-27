import { getAuth } from "firebase-admin/auth";
import { FieldValue, getFirestore } from "firebase-admin/firestore";
import { defineSecret } from "firebase-functions/params";
import {
  HttpsError,
  onCall,
  onRequest,
  type CallableRequest,
} from "firebase-functions/v2/https";
import {
  validatePaymentMatchesBooking,
  validateWebhookRequestSignature,
  hasLatePaymentConflict,
  hasBarbershopPermission,
  canGrantBarbershopPermissions,
  type BarbershopAccessEvaluation,
  type BarbershopPermission,
} from "./barber-booking-logic";
import {
  getBarbershopAvailableSlots,
  createBarbershopBooking,
  checkBarbershopBookingStatus,
  cancelBarbershopBooking,
  rescheduleBarbershopBooking,
  resolveRequestStaffAccess,
} from "./booking-functions";
import { MERCADO_PAGO_ACCESS_TOKEN } from "./mercado-pago";

const MERCADO_PAGO_WEBHOOK_SECRET = defineSecret("MERCADO_PAGO_WEBHOOK_SECRET");

// Região, maxInstances e initializeApp() são configurados em ./booking-shared (carregado primeiro).
const db = getFirestore();
const auth = getAuth();

// Re-exporta todas as rotas públicas de agendamento para que o Firebase reconheça os endpoints:
export {
  getBarbershopAvailableSlots,
  createBarbershopBooking,
  checkBarbershopBookingStatus,
  cancelBarbershopBooking,
  rescheduleBarbershopBooking,
};

/**
 * Lê um segredo do Secret Manager (Firebase Functions v2) com fallback seguro para process.env.
 */
function readSecretValue(
  secret: ReturnType<typeof defineSecret>,
  envName: string,
): string {
  try {
    return (secret.value() || "").trim();
  } catch {
    return (process.env[envName] || "").trim();
  }
}

/**
 * Exige que o chamador possua a permissão administrativa especificada (usado apenas na gestão interna de equipe).
 */
async function requireBarbershopPermission(
  request: CallableRequest<unknown>,
  permission: BarbershopPermission,
): Promise<{ uid: string; access: BarbershopAccessEvaluation }> {
  if (!request.auth) {
    throw new HttpsError(
      "unauthenticated",
      "Faça login com uma conta administrativa da barbearia.",
    );
  }
  const access = await resolveRequestStaffAccess(request);
  if (!hasBarbershopPermission(access, permission)) {
    throw new HttpsError(
      "permission-denied",
      `Sua conta não possui a permissão '${permission}' necessária para esta operação.`,
    );
  }
  return { uid: request.auth.uid, access };
}

/**
 * Lista os funcionários cadastrados na barbearia (requer permissão `manageEmployees`).
 */
export const listBarbershopEmployees = onCall(
  { enforceAppCheck: false },
  async (request) => {
    await requireBarbershopPermission(request, "manageEmployees");
    const snap = await db.collection("barber_employees").get();
    return {
      employees: snap.docs.map((doc) => {
        const d = doc.data();
        return {
          uid: doc.id,
          email: String(d.email || ""),
          name: String(d.name || ""),
          permissions: Array.isArray(d.permissions) ? d.permissions : [],
          status: String(d.status || "active"),
        };
      }),
    };
  },
);

/**
 * Cadastra ou atualiza as permissões específicas de um funcionário da barbearia.
 * Impede escalonamento de privilégios: nenhum usuário pode conceder permissões superiores às próprias.
 */
export const saveBarbershopEmployee = onCall(
  { enforceAppCheck: false },
  async (request) => {
    const { uid: actorUid, access: actorAccess } = await requireBarbershopPermission(
      request,
      "manageEmployees",
    );

    const payload = request.data as {
      email?: unknown;
      employeeUid?: unknown;
      name?: unknown;
      password?: unknown;
      phone?: unknown;
      permissions?: unknown;
    };

    const grantDecision = canGrantBarbershopPermissions(actorAccess, payload?.permissions);
    if (!grantDecision.allowed) {
      throw new HttpsError("permission-denied", grantDecision.reason!);
    }

    let targetUser: Awaited<ReturnType<typeof auth.getUser>>;
    const rawUid = typeof payload?.employeeUid === "string" ? payload.employeeUid.trim() : "";
    const rawEmail = typeof payload?.email === "string" ? payload.email.trim().toLowerCase() : "";
    const rawPassword = typeof payload?.password === "string" ? payload.password : "";
    const nameInput = typeof payload?.name === "string" && payload.name.trim().length > 0
      ? payload.name.trim()
      : "Funcionário";

    try {
      if (rawUid) {
        targetUser = await auth.getUser(rawUid);
      } else if (rawEmail && /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(rawEmail)) {
        try {
          targetUser = await auth.getUserByEmail(rawEmail);
        } catch {
          if (rawPassword.length >= 8) {
            targetUser = await auth.createUser({
              email: rawEmail,
              password: rawPassword,
              displayName: nameInput,
              emailVerified: true,
            });
          } else {
            throw new HttpsError(
              "not-found",
              "Conta não encontrada no Firebase Auth. Informe uma senha inicial de pelo menos 8 caracteres para criar a conta do funcionário.",
            );
          }
        }
      } else {
        throw new HttpsError("invalid-argument", "Informe um e-mail ou UID válido do funcionário.");
      }
    } catch (err) {
      if (err instanceof HttpsError) throw err;
      throw new HttpsError("not-found", "Conta de usuário não encontrada no Firebase Authentication.");
    }

    if (targetUser.uid === actorUid) {
      throw new HttpsError(
        "failed-precondition",
        "Você não pode alterar suas próprias permissões de funcionário.",
      );
    }

    const existingClaims = targetUser.customClaims ?? {};
    if (
      existingClaims.owner === true ||
      existingClaims.seller === true ||
      existingClaims.admin === true ||
      existingClaims.barber === true
    ) {
      throw new HttpsError(
        "already-exists",
        "Esta conta pertence a um proprietário/administrador principal.",
      );
    }

    const name = typeof payload?.name === "string" && payload.name.trim().length > 0
      ? payload.name.trim()
      : (targetUser.displayName || targetUser.email || "Funcionário");

    const empRef = db.collection("barber_employees").doc(targetUser.uid);
    const nowIso = new Date().toISOString();

    await empRef.set(
      {
        uid: targetUser.uid,
        email: targetUser.email || rawEmail,
        name,
        permissions: grantDecision.sanitizedPermissions,
        status: "active",
        updatedBy: actorUid,
        updatedAt: FieldValue.serverTimestamp(),
      },
      { merge: true },
    );

    await auth.setCustomUserClaims(targetUser.uid, {
      ...existingClaims,
      employee: true,
      barbershopRole: "staff",
      permissions: grantDecision.sanitizedPermissions,
    });
    await auth.revokeRefreshTokens(targetUser.uid);

    await db.collection("barber_audit_logs").add({
      action: "save_employee_permissions",
      targetType: "barber_employees",
      targetId: targetUser.uid,
      actorUid,
      permissions: grantDecision.sanitizedPermissions,
      createdAt: nowIso,
    });

    const empResult = {
      uid: targetUser.uid,
      email: targetUser.email || rawEmail,
      name,
      permissions: grantDecision.sanitizedPermissions,
      status: "active",
    };

    return {
      employee: empResult,
      ...empResult,
    };
  },
);

/**
 * Revoga imediatamente o acesso de um funcionário da barbearia (em `barber_employees` e nas Custom Claims).
 */
export const revokeBarbershopEmployee = onCall(
  { enforceAppCheck: false },
  async (request) => {
    const { uid: actorUid } = await requireBarbershopPermission(request, "manageEmployees");
    const payload = request.data as { employeeUid?: unknown };
    const employeeUid = typeof payload?.employeeUid === "string" ? payload.employeeUid.trim() : "";

    if (!employeeUid) {
      throw new HttpsError("invalid-argument", "Informe o UID do funcionário a ser revogado.");
    }

    const empRef = db.collection("barber_employees").doc(employeeUid);
    const empSnap = await empRef.get();
    if (!empSnap.exists) {
      throw new HttpsError("not-found", "Funcionário não encontrado.");
    }

    await empRef.update({
      status: "revoked",
      permissions: [],
      revokedBy: actorUid,
      updatedAt: FieldValue.serverTimestamp(),
    });

    try {
      const user = await auth.getUser(employeeUid);
      const currentClaims = user.customClaims ?? {};
      const cleanedClaims = Object.fromEntries(
        Object.entries(currentClaims).filter(
          ([k]) => !["employee", "barbershopRole", "permissions", "storeCode"].includes(k),
        ),
      );
      await auth.setCustomUserClaims(
        employeeUid,
        Object.keys(cleanedClaims).length > 0 ? cleanedClaims : null,
      );
      await auth.revokeRefreshTokens(employeeUid);
    } catch (err) {
      console.warn(
        "Aviso ao limpar claims no Auth durante revogação:",
        err instanceof Error ? err.message : "erro",
      );
    }

    await db.collection("barber_audit_logs").add({
      action: "revoke_employee",
      targetType: "barber_employees",
      targetId: employeeUid,
      actorUid,
      createdAt: new Date().toISOString(),
    });

    return {
      uid: employeeUid,
      status: "revoked",
    };
  },
);

/**
 * Webhook oficial para receber notificações de pagamento do Mercado Pago
 * com validação obrigatória (fail-closed) de assinatura HMAC-SHA256, consulta à API e idempotência.
 */
export const mercadoPagoWebhook = onRequest(
  { secrets: [MERCADO_PAGO_ACCESS_TOKEN, MERCADO_PAGO_WEBHOOK_SECRET] },
  async (req, res) => {
    if (req.method !== "POST") {
      res.status(405).send("Method Not Allowed");
      return;
    }

    try {
      const xSignature = req.headers["x-signature"] as string | undefined;
      const xRequestId = req.headers["x-request-id"] as string | undefined;

      const body = req.body ?? {};
      const type = body.type || body.topic || req.query.type || req.query.topic;
      const action = typeof body.action === "string" ? body.action : "";
      const rawId = body.data?.id ?? req.query["data.id"] ?? req.query.id;

      const isPaymentEvent = type === "payment" || action.startsWith("payment");
      const paymentId = (isPaymentEvent && rawId) ? String(rawId) : null;

      if (!paymentId) {
        res.status(200).send({ received: true, ignored: "not_a_payment_event" });
        return;
      }

      const webhookSecret = readSecretValue(
        MERCADO_PAGO_WEBHOOK_SECRET,
        "MERCADO_PAGO_WEBHOOK_SECRET",
      );
      const sigCheck = validateWebhookRequestSignature(
        webhookSecret,
        xSignature,
        xRequestId,
        paymentId,
      );
      if (!sigCheck.allowed) {
        console.warn(`Webhook Mercado Pago rejeitado (${sigCheck.status}): ${sigCheck.error}`);
        res.status(sigCheck.status).send({ error: sigCheck.error });
        return;
      }

      const mpAccessToken = readSecretValue(
        MERCADO_PAGO_ACCESS_TOKEN,
        "MERCADO_PAGO_ACCESS_TOKEN",
      );
      if (!mpAccessToken) {
        console.error("MERCADO_PAGO_ACCESS_TOKEN não configurado no servidor.");
        res.status(503).send({ error: "MERCADO_PAGO_ACCESS_TOKEN não configurado." });
        return;
      }

      const mpFetch = await fetch(
        `https://api.mercadopago.com/v1/payments/${encodeURIComponent(paymentId)}`,
        {
          headers: {
            "Authorization": `Bearer ${mpAccessToken}`,
          },
        },
      );

      if (!mpFetch.ok) {
        console.error("Falha ao consultar pagamento na API do Mercado Pago (status):", mpFetch.status);
        res.status(502).send({ error: "Erro na API do Mercado Pago." });
        return;
      }

      const mpPayment = await mpFetch.json();
      const externalRef = String(mpPayment.external_reference || "");

      if (!externalRef) {
        res.status(200).send({ received: true, ignored: "no_external_reference" });
        return;
      }

      const apptRef = db.collection("barber_appointments").doc(externalRef);
      await db.runTransaction(async (transaction) => {
        const apptDoc = await transaction.get(apptRef);
        if (!apptDoc.exists) {
          console.warn(`Agendamento ${externalRef} não encontrado para pagamento ${paymentId}`);
          return;
        }

        const apptData = apptDoc.data()!;

        if (apptData.status === "confirmed" && apptData.paymentStatus === "paid") {
          return;
        }

        const validation = validatePaymentMatchesBooking(
          {
            status: String(mpPayment.status || ""),
            external_reference: externalRef,
            transaction_amount: Number(mpPayment.transaction_amount) || 0,
            currency_id: mpPayment.currency_id ? String(mpPayment.currency_id) : undefined,
          },
          {
            id: externalRef,
            depositAmount: Number(apptData.depositAmount) || 0,
            status: String(apptData.status || ""),
          },
        );

        if (!validation.valid) {
          console.warn(`Pagamento ${paymentId} inválido para reserva ${externalRef}: ${validation.reason}`);
          return;
        }

        const nowEpoch = Date.now();
        const expiresAtMs = apptData.paymentExpiresAt ? new Date(apptData.paymentExpiresAt).getTime() : 0;
        const isExpired = expiresAtMs > 0 && expiresAtMs <= nowEpoch;
        const prevHistory = Array.isArray(apptData.history) ? apptData.history : [];

        if (isExpired || apptData.status === "canceled") {
          const date = String(apptData.date);
          const timeSlot = String(apptData.timeSlot);
          const profId = String(apptData.professionalId);
          const durationMinutes = Number(apptData.durationMinutes) || 30;

          const confirmedOnDateQuery = db.collection("barber_appointments")
            .where("date", "==", date)
            .where("professionalId", "==", profId)
            .where("status", "==", "confirmed");

          const confirmedSnap = await transaction.get(confirmedOnDateQuery);
          const confirmedList = confirmedSnap.docs.map((d) => {
            const cData = d.data();
            return {
              id: d.id,
              professionalId: String(cData.professionalId || ""),
              timeSlot: String(cData.timeSlot || ""),
              durationMinutes: Number(cData.durationMinutes) || 30,
              status: String(cData.status || ""),
            };
          });

          const hasOverlapConflict =
            apptData.status === "canceled" ||
            hasLatePaymentConflict(
              {
                id: externalRef,
                professionalId: profId,
                timeSlot,
                durationMinutes,
              },
              confirmedList,
            );

          if (hasOverlapConflict) {
            transaction.update(apptRef, {
              status: "conflict_refund_needed",
              paymentStatus: "paid",
              mercadoPagoPaymentId: paymentId,
              history: [
                ...prevHistory,
                {
                  action: "late_payment_conflict",
                  paymentId,
                  timestamp: new Date(nowEpoch).toISOString(),
                },
              ],
              updatedAt: FieldValue.serverTimestamp(),
              notes: "Pagamento recebido após expiração/cancelamento com conflito de horário. Requer estorno manual.",
            });
            return;
          }
        }

        transaction.update(apptRef, {
          status: "confirmed",
          paymentStatus: "paid",
          remainingPaymentStatus: "pending_presential",
          mercadoPagoPaymentId: paymentId,
          history: [
            ...prevHistory,
            {
              action: "deposit_paid_confirmed",
              paymentId,
              timestamp: new Date(nowEpoch).toISOString(),
            },
          ],
          updatedAt: FieldValue.serverTimestamp(),
        });
      });

      res.status(200).send({ received: true, confirmed: true });
    } catch (error) {
      console.error(
        "Erro no processamento do webhook Mercado Pago:",
        error instanceof Error ? error.message : "erro",
      );
      res.status(500).send({ error: "Erro interno no webhook" });
    }
  },
);