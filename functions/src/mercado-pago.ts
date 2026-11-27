import * as logger from "firebase-functions/logger";
import { defineSecret } from "firebase-functions/params";

/**
 * Access Token do Mercado Pago armazenado no Secret Manager.
 * Configure com: firebase functions:secrets:set MERCADO_PAGO_ACCESS_TOKEN
 * Toda função que usar este segredo PRECISA declará-lo em `secrets: [MERCADO_PAGO_ACCESS_TOKEN]`.
 */
export const MERCADO_PAGO_ACCESS_TOKEN = defineSecret("MERCADO_PAGO_ACCESS_TOKEN");

/** O Mercado Pago exige que o PIX expire entre 30 minutos e 30 dias após a criação. */
export const PIX_EXPIRATION_MINUTES = 31;

const MP_API = "https://api.mercadopago.com";

export interface MercadoPagoChargeInput {
  appointmentId: string;
  amount: number;
  description: string;
  clientName: string;
  clientEmail?: string | null;
  expiresAt: Date;
}

export interface MercadoPagoChargeResult {
  provider: "pix" | "preference" | "none";
  paymentId: string | null;
  preferenceId: string | null;
  pixCopyPaste: string | null;
  pixQrCodeBase64: string | null;
  ticketUrl: string | null;
  checkoutUrl: string | null;
  error: string | null;
}

function readAccessToken(): string {
  try {
    return (MERCADO_PAGO_ACCESS_TOKEN.value() || "").trim();
  } catch {
    return (process.env.MERCADO_PAGO_ACCESS_TOKEN || "").trim();
  }
}

export function isMercadoPagoConfigured(): boolean {
  return readAccessToken().length > 0;
}

function buildNotificationUrl(): string | undefined {
  const projectId = process.env.GCLOUD_PROJECT || process.env.GCP_PROJECT;
  if (!projectId || process.env.FUNCTIONS_EMULATOR === "true") return undefined;
  return `https://southamerica-east1-${projectId}.cloudfunctions.net/mercadoPagoWebhook`;
}

function splitName(fullName: string): { first: string; last: string } {
  const parts = fullName.trim().split(/\s+/);
  return { first: parts[0] || "Cliente", last: parts.slice(1).join(" ") || "Barbearia" };
}

async function postJson(
  path: string,
  token: string,
  idempotencyKey: string,
  body: unknown,
): Promise<{ ok: boolean; status: number; json: Record<string, unknown> }> {
  const res = await fetch(`${MP_API}${path}`, {
    method: "POST",
    headers: {
      "Authorization": `Bearer ${token}`,
      "Content-Type": "application/json",
      "X-Idempotency-Key": idempotencyKey,
    },
    body: JSON.stringify(body),
  });
  const text = await res.text();
  let json: Record<string, unknown> = {};
  try {
    json = text ? JSON.parse(text) : {};
  } catch {
    json = { raw: text };
  }
  return { ok: res.ok, status: res.status, json };
}

/**
 * Gera a cobrança do sinal: tenta PIX direto (/v1/payments) e, se falhar,
 * cria uma preferência do Checkout Pro (/checkout/preferences) como fallback.
 * Nunca lança exceção: erros são registrados no log e retornados em `error`.
 */
export async function createMercadoPagoCharge(
  input: MercadoPagoChargeInput,
): Promise<MercadoPagoChargeResult> {
  const result: MercadoPagoChargeResult = {
    provider: "none",
    paymentId: null,
    preferenceId: null,
    pixCopyPaste: null,
    pixQrCodeBase64: null,
    ticketUrl: null,
    checkoutUrl: null,
    error: null,
  };

  const token = readAccessToken();
  if (!token) {
    result.error = "MERCADO_PAGO_ACCESS_TOKEN não está disponível na função.";
    logger.error("[MercadoPago] Access Token ausente. Verifique o Secret Manager e o binding `secrets`.", {
      appointmentId: input.appointmentId,
    });
    return result;
  }

  const { first, last } = splitName(input.clientName);
  const payerEmail = input.clientEmail && /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(input.clientEmail)
    ? input.clientEmail
    : "cliente@barbearia.com";
  const notificationUrl = buildNotificationUrl();

  // 1) PIX direto
  try {
    const pix = await postJson("/v1/payments", token, `pix-${input.appointmentId}`, {
      transaction_amount: Number(input.amount.toFixed(2)),
      description: input.description,
      payment_method_id: "pix",
      external_reference: input.appointmentId,
      date_of_expiration: input.expiresAt.toISOString(),
      ...(notificationUrl ? { notification_url: notificationUrl } : {}),
      payer: { email: payerEmail, first_name: first, last_name: last },
    });

    if (pix.ok) {
      const tx = (pix.json.point_of_interaction as { transaction_data?: Record<string, unknown> } | undefined)
        ?.transaction_data;
      result.provider = "pix";
      result.paymentId = pix.json.id != null ? String(pix.json.id) : null;
      result.pixCopyPaste = typeof tx?.qr_code === "string" ? tx.qr_code : null;
      result.pixQrCodeBase64 = typeof tx?.qr_code_base64 === "string" ? tx.qr_code_base64 : null;
      result.ticketUrl = typeof tx?.ticket_url === "string" ? tx.ticket_url : null;
      logger.info("[MercadoPago] PIX gerado.", { appointmentId: input.appointmentId, paymentId: result.paymentId });
      return result;
    }

    logger.error("[MercadoPago] Falha ao gerar PIX (/v1/payments).", {
      appointmentId: input.appointmentId,
      status: pix.status,
      response: pix.json,
    });
    result.error = `PIX recusado pelo Mercado Pago (HTTP ${pix.status}): ${String(pix.json.message ?? "")}`;
  } catch (err) {
    logger.error("[MercadoPago] Exceção de rede ao gerar PIX.", {
      appointmentId: input.appointmentId,
      error: err instanceof Error ? err.stack ?? err.message : String(err),
    });
    result.error = "Falha de comunicação com o Mercado Pago ao gerar PIX.";
  }

  // 2) Fallback: preferência do Checkout Pro (link de pagamento)
  try {
    const pref = await postJson("/checkout/preferences", token, `pref-${input.appointmentId}`, {
      external_reference: input.appointmentId,
      items: [{
        id: input.appointmentId,
        title: input.description,
        quantity: 1,
        currency_id: "BRL",
        unit_price: Number(input.amount.toFixed(2)),
      }],
      payer: { email: payerEmail, name: first, surname: last },
      expires: true,
      expiration_date_to: input.expiresAt.toISOString(),
      ...(notificationUrl ? { notification_url: notificationUrl } : {}),
    });

    if (pref.ok) {
      result.provider = "preference";
      result.preferenceId = pref.json.id != null ? String(pref.json.id) : null;
      result.checkoutUrl = typeof pref.json.init_point === "string" ? pref.json.init_point : null;
      result.error = null;
      logger.info("[MercadoPago] Preferência gerada (fallback).", {
        appointmentId: input.appointmentId,
        preferenceId: result.preferenceId,
      });
      return result;
    }

    logger.error("[MercadoPago] Falha ao criar preferência (/checkout/preferences).", {
      appointmentId: input.appointmentId,
      status: pref.status,
      response: pref.json,
    });
  } catch (err) {
    logger.error("[MercadoPago] Exceção de rede ao criar preferência.", {
      appointmentId: input.appointmentId,
      error: err instanceof Error ? err.stack ?? err.message : String(err),
    });
  }

  return result;
}
