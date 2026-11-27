import { createHmac, randomInt, randomUUID } from "node:crypto";
import { getAuth } from "firebase-admin/auth";
import { initializeApp } from "firebase-admin/app";
import { FieldValue, getFirestore } from "firebase-admin/firestore";
import {
  HttpsError,
  onCall,
  type CallableRequest,
} from "firebase-functions/v2/https";
import { onDocumentWritten } from "firebase-functions/v2/firestore";
import { setGlobalOptions } from "firebase-functions/v2";

initializeApp();
setGlobalOptions({ region: "southamerica-east1", maxInstances: 10 });

const db = getFirestore();
const auth = getAuth();
const CODE_ALPHABET = "23456789ABCDEFGHJKLMNPQRSTUVWXYZ";
const CODE_LENGTH = 8;
const MAX_RESERVATION_ATTEMPTS = 20;
const ORDER_STATUSES = [
  "waitingPayment",
  "paid",
  "refused",
  "inTransit",
  "delivered",
  "canceled",
  "returned",
  // Status legados suportados para retrocompatibilidade
  "received",
  "preparing",
  "shipped",
  "completed",
] as const;
const ORDER_STATUS_TRANSITIONS: Record<string, string[]> = {
  waitingPayment: ["paid", "refused", "canceled"],
  paid: ["inTransit", "canceled"],
  refused: [],
  inTransit: ["delivered", "returned", "canceled"],
  delivered: ["returned"],
  canceled: [],
  returned: [],
  // Compatibilidade com transições para pedidos legados já salvos
  received: ["paid", "waitingPayment", "refused", "canceled", "preparing"],
  preparing: ["paid", "inTransit", "canceled", "shipped"],
  shipped: ["delivered", "inTransit", "returned"],
  completed: ["returned"],
};

/**
 * Requires an owner claim set by a trusted onboarding/admin process.
 * The app's users/{uid}.role field is not trusted here: client role assignment
 * and Firestore rules are not present in this repository for verification.
 */
function requireSellerUid(request: CallableRequest<unknown>) {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Entre na conta proprietária da loja.");
  }
  const claims = request.auth.token as Record<string, unknown>;
  const owner = claims.employee !== true &&
    (claims.owner === true || claims.seller === true);
  if (!owner) {
    throw new HttpsError(
      "failed-precondition",
      "A conta não possui autorização de proprietário emitida pelo servidor.",
    );
  }
  return request.auth.uid;
}

const STORE_PERMISSIONS = new Set([
  "viewProducts",
  "createProducts",
  "editProducts",
  "deleteProducts",
  "manageStock",
  "viewOrders",
  "updateOrderStatus",
  "editBusinessProfile",
]);

/** Resolve an employee's assigned store only from server-issued token claims. */
async function requireStoreUidWithPermission(
  request: CallableRequest<unknown>,
  permission: string,
) {
  const auth = request.auth;
  if (!auth) {
    throw new HttpsError("unauthenticated", "Entre na conta autorizada da loja.");
  }
  const claims = auth.token as Record<string, unknown>;
  const isOwner = claims.employee !== true &&
    (claims.owner === true || claims.seller === true);
  if (isOwner) return auth.uid;

  const rawPermissions = claims.permissions;
  const code = claims.storeCode;
  if (
    claims.employee !== true ||
    !Array.isArray(rawPermissions) ||
    !rawPermissions.includes(permission) ||
    !STORE_PERMISSIONS.has(permission) ||
    typeof code !== "string" ||
    !/^[A-Z0-9]{8}$/.test(code)
  ) {
    throw new HttpsError(
      "permission-denied",
      "A conta não possui a permissão necessária para esta ação.",
    );
  }

  const registry = await db.collection("storeCodeRegistry").doc(code).get();
  const sellerUid = registry.get("sellerUid");
  if (!registry.exists || typeof sellerUid !== "string" || sellerUid.length === 0) {
    throw new HttpsError("permission-denied", "A loja autorizada não está disponível.");
  }
  const owner = await db.collection("sellerStoreCodes").doc(sellerUid).get();
  if (!owner.exists || owner.get("code") !== code || sellerUid === auth.uid) {
    throw new HttpsError("permission-denied", "A associação da loja não é válida.");
  }
  const membership = await db.collection("storeEmployees").doc(sellerUid)
    .collection("members").doc(auth.uid).get();
  const assignment = await db.collection("employeeAssignments").doc(auth.uid).get();
  const storedPermissions = membership.get("permissions");
  if (
    !membership.exists ||
    membership.get("status") !== "active" ||
    membership.get("storeCode") !== code ||
    !assignment.exists ||
    assignment.get("ownerUid") !== sellerUid ||
    assignment.get("storeCode") !== code ||
    assignment.get("status") !== "active" ||
    !Array.isArray(storedPermissions) ||
    !storedPermissions.includes(permission)
  ) {
    throw new HttpsError(
      "permission-denied",
      "O vínculo ativo da conta não concede esta permissão.",
    );
  }
  return sellerUid;
}

async function requireOwnedStoreCode(ownerUid: string) {
  const owner = await db.collection("sellerStoreCodes").doc(ownerUid).get();
  const code = owner.get("code");
  if (!owner.exists || typeof code !== "string" || !/^[A-Z0-9]{8}$/.test(code)) {
    throw new HttpsError(
      "failed-precondition",
      "A loja ainda não possui um código público reservado.",
    );
  }
  const registry = await db.collection("storeCodeRegistry").doc(code).get();
  if (!registry.exists || registry.get("sellerUid") !== ownerUid) {
    throw new HttpsError("permission-denied", "A associação da loja não é válida.");
  }
  return code;
}

function parseEmployeePermissions(value: unknown, allowEmpty = false): string[] {
  if (!Array.isArray(value) || value.some((permission) =>
    typeof permission !== "string" || !STORE_PERMISSIONS.has(permission)
  )) {
    throw new HttpsError("invalid-argument", "A lista de permissões é inválida.");
  }
  const permissions = [...new Set(value as string[])];
  if (!allowEmpty && permissions.length === 0) {
    throw new HttpsError("invalid-argument", "Selecione ao menos uma permissão explícita.");
  }
  return permissions;
}

function employeeMemberRef(ownerUid: string, employeeUid: string) {
  return db.collection("storeEmployees").doc(ownerUid)
    .collection("members").doc(employeeUid);
}

/** Owner-only list of membership records for the owner's own store. */
export const listStoreEmployees = onCall(async (request) => {
  const ownerUid = requireSellerUid(request);
  const storeCode = await requireOwnedStoreCode(ownerUid);
  const members = await db.collection("storeEmployees").doc(ownerUid)
    .collection("members").get();
  return {
    storeCode,
    employees: members.docs.map((document) => {
      const data = document.data();
      return {
        uid: document.id,
        email: data.email,
        permissions: Array.isArray(data.permissions) ? data.permissions : [],
        status: data.status,
      };
    }),
  };
});

/**
 * Assigns an existing, verified Auth account. This does not create an account
 * or claim to send an email invitation; the owner must select every grant.
 */
export const addStoreEmployee = onCall(async (request) => {
  const ownerUid = requireSellerUid(request);
  const storeCode = await requireOwnedStoreCode(ownerUid);
  const payload = request.data as { email?: unknown; permissions?: unknown };
  const email = typeof payload?.email === "string"
    ? payload.email.trim().toLowerCase()
    : "";
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
    throw new HttpsError("invalid-argument", "Informe um e-mail válido.");
  }
  const permissions = parseEmployeePermissions(payload?.permissions);

  let employee: Awaited<ReturnType<typeof auth.getUserByEmail>>;
  try {
    employee = await auth.getUserByEmail(email);
  } catch (error) {
    if ((error as { code?: unknown })?.code === "auth/user-not-found") {
      throw new HttpsError(
        "not-found",
        "Não existe uma conta cadastrada com esse e-mail. Nenhum convite foi enviado.",
      );
    }
    throw error;
  }
  if (!employee.emailVerified) {
    throw new HttpsError(
      "failed-precondition",
      "A conta precisa confirmar o e-mail antes de receber acesso à loja.",
    );
  }
  const claims = employee.customClaims ?? {};
  const memberRef = employeeMemberRef(ownerUid, employee.uid);
  const assignmentRef = db.collection("employeeAssignments").doc(employee.uid);
  const previousMembership = await memberRef.get();
  const canResumeProvisioning = claims.employee === true &&
    claims.storeCode === storeCode &&
    previousMembership.get("status") === "provisioning_failed";
  if (
    claims.owner === true || claims.seller === true ||
    (claims.employee === true && !canResumeProvisioning)
  ) {
    throw new HttpsError(
      "already-exists",
      "Esta conta já possui acesso administrativo ou de funcionário.",
    );
  }

  await db.runTransaction(async (transaction) => {
    const [current, assignment] = await Promise.all([
      transaction.get(memberRef),
      transaction.get(assignmentRef),
    ]);
    if (["active", "provisioning", "revoking"].includes(current.get("status"))) {
      throw new HttpsError("already-exists", "Esta conta já está vinculada à loja.");
    }
    if (["active", "provisioning", "revoking"].includes(assignment.get("status"))) {
      throw new HttpsError(
        "already-exists",
        "Esta conta já está vinculada a outra loja ou possui uma operação pendente.",
      );
    }
    transaction.set(memberRef, {
      uid: employee.uid,
      email,
      storeCode,
      permissions,
      status: "provisioning",
      updatedAt: FieldValue.serverTimestamp(),
      ...(current.exists ? {} : { createdAt: FieldValue.serverTimestamp() }),
    }, { merge: true });
    transaction.set(assignmentRef, {
      ownerUid,
      storeCode,
      status: "provisioning",
      updatedAt: FieldValue.serverTimestamp(),
      ...(assignment.exists ? {} : { createdAt: FieldValue.serverTimestamp() }),
    }, { merge: true });
  });

  let claimsApplied = false;
  try {
    await auth.setCustomUserClaims(employee.uid, {
      ...claims,
      employee: true,
      storeCode,
      permissions,
    });
    claimsApplied = true;
    await db.runTransaction(async (transaction) => {
      const [current, assignment] = await Promise.all([
        transaction.get(memberRef),
        transaction.get(assignmentRef),
      ]);
      if (
        current.get("status") !== "provisioning" ||
        assignment.get("status") !== "provisioning" ||
        assignment.get("ownerUid") !== ownerUid
      ) {
        throw new HttpsError("aborted", "O vínculo foi alterado durante a operação.");
      }
      transaction.update(memberRef, {
        status: "active",
        updatedAt: FieldValue.serverTimestamp(),
      });
      transaction.update(assignmentRef, {
        status: "active",
        updatedAt: FieldValue.serverTimestamp(),
      });
    });
  } catch (error) {
    if (claimsApplied) {
      try {
        await auth.setCustomUserClaims(employee.uid, claims);
      } catch {
        // The non-active membership record still denies callable access.
      }
    }
    await db.runTransaction(async (transaction) => {
      const [current, assignment] = await Promise.all([
        transaction.get(memberRef),
        transaction.get(assignmentRef),
      ]);
      if (current.get("status") === "provisioning") {
        transaction.update(memberRef, {
          status: "provisioning_failed",
          updatedAt: FieldValue.serverTimestamp(),
        });
      }
      if (
        assignment.get("status") === "provisioning" &&
        assignment.get("ownerUid") === ownerUid
      ) {
        transaction.update(assignmentRef, {
          status: "provisioning_failed",
          updatedAt: FieldValue.serverTimestamp(),
        });
      }
    });
    throw error;
  }
  return { uid: employee.uid, email, permissions, status: "active" };
});

/** Update explicit permissions; effective server access is their intersection with claims. */
export const updateStoreEmployeePermissions = onCall(async (request) => {
  const ownerUid = requireSellerUid(request);
  const storeCode = await requireOwnedStoreCode(ownerUid);
  const payload = request.data as { employeeUid?: unknown; permissions?: unknown };
  const employeeUid = payload?.employeeUid;
  if (typeof employeeUid !== "string" || !/^[A-Za-z0-9_-]{1,1500}$/.test(employeeUid)) {
    throw new HttpsError("invalid-argument", "A conta do funcionário é inválida.");
  }
  const permissions = parseEmployeePermissions(payload?.permissions, true);
  const memberRef = employeeMemberRef(ownerUid, employeeUid);
  const assignmentRef = db.collection("employeeAssignments").doc(employeeUid);
  const [member, assignment] = await Promise.all([
    memberRef.get(),
    assignmentRef.get(),
  ]);
  if (!member.exists || member.get("status") !== "active" || member.get("storeCode") !== storeCode) {
    throw new HttpsError("not-found", "Funcionário ativo não encontrado nesta loja.");
  }
  if (
    !assignment.exists || assignment.get("ownerUid") !== ownerUid ||
    assignment.get("storeCode") !== storeCode || assignment.get("status") !== "active"
  ) {
    throw new HttpsError("permission-denied", "A associação do funcionário não é válida.");
  }
  const employee = await auth.getUser(employeeUid);
  const claims = employee.customClaims ?? {};
  if (claims.employee !== true || claims.storeCode !== storeCode) {
    throw new HttpsError("permission-denied", "As claims do funcionário não correspondem a esta loja.");
  }
  await auth.setCustomUserClaims(employeeUid, {
    ...claims,
    employee: true,
    storeCode,
    permissions,
  });
  await db.runTransaction(async (transaction) => {
    const current = await transaction.get(memberRef);
    if (current.get("status") !== "active" || current.get("storeCode") !== storeCode) {
      throw new HttpsError("aborted", "O vínculo foi revogado durante a operação.");
    }
    transaction.update(memberRef, {
      permissions,
      updatedAt: FieldValue.serverTimestamp(),
    });
  });
  return { uid: employeeUid, permissions };
});

/** Immediately blocks callable access via membership state, then removes claims. */
export const revokeStoreEmployee = onCall(async (request) => {
  const ownerUid = requireSellerUid(request);
  const storeCode = await requireOwnedStoreCode(ownerUid);
  const payload = request.data as { employeeUid?: unknown };
  const employeeUid = payload?.employeeUid;
  if (typeof employeeUid !== "string" || !/^[A-Za-z0-9_-]{1,1500}$/.test(employeeUid)) {
    throw new HttpsError("invalid-argument", "A conta do funcionário é inválida.");
  }
  const memberRef = employeeMemberRef(ownerUid, employeeUid);
  const assignmentRef = db.collection("employeeAssignments").doc(employeeUid);
  await db.runTransaction(async (transaction) => {
    const [member, assignment] = await Promise.all([
      transaction.get(memberRef),
      transaction.get(assignmentRef),
    ]);
    if (!member.exists || member.get("storeCode") !== storeCode) {
      throw new HttpsError("not-found", "Funcionário não encontrado nesta loja.");
    }
    if (member.get("status") === "revoked") return;
    if (!["active", "revoking"].includes(member.get("status"))) {
      throw new HttpsError("failed-precondition", "O vínculo está em uma operação pendente.");
    }
    if (member.get("status") === "active") {
      if (
        assignment.get("ownerUid") !== ownerUid ||
        assignment.get("storeCode") !== storeCode ||
        assignment.get("status") !== "active"
      ) {
        throw new HttpsError("permission-denied", "A associação do funcionário não é válida.");
      }
      transaction.update(memberRef, {
        status: "revoking",
        updatedAt: FieldValue.serverTimestamp(),
      });
      transaction.update(assignmentRef, {
        status: "revoking",
        updatedAt: FieldValue.serverTimestamp(),
      });
    }
  });

  const employee = await auth.getUser(employeeUid);
  const currentClaims = employee.customClaims ?? {};
  if (currentClaims.employee === true && currentClaims.storeCode === storeCode) {
    const otherClaims = Object.fromEntries(
      Object.entries(currentClaims).filter(([key]) =>
        !["employee", "storeCode", "permissions"].includes(key)
      ),
    );
    await auth.setCustomUserClaims(employeeUid, otherClaims);
    await auth.revokeRefreshTokens(employeeUid);
  }
  await memberRef.update({
    status: "revoked",
    permissions: [],
    updatedAt: FieldValue.serverTimestamp(),
  });
  const assignment = await assignmentRef.get();
  if (assignment.get("ownerUid") === ownerUid && assignment.get("storeCode") === storeCode) {
    await assignmentRef.update({
      status: "revoked",
      updatedAt: FieldValue.serverTimestamp(),
    });
  }
  return { uid: employeeUid, status: "revoked" };
});

function generateCode(): string {
  return Array.from(
    { length: CODE_LENGTH },
    () => CODE_ALPHABET[randomInt(CODE_ALPHABET.length)],
  ).join("");
}

function allowlistedStoreData(data: FirebaseFirestore.DocumentData | undefined) {
  const source = data ?? {};
  return {
    companyName:
      typeof source.companyName === "string" ? source.companyName : "",
    description:
      typeof source.description === "string" ? source.description : "",
    whatsapp: typeof source.whatsapp === "string" ? source.whatsapp : "",
    logoUrl: typeof source.logoUrl === "string" ? source.logoUrl : "",
    coverUrl: typeof source.coverUrl === "string" ? source.coverUrl : "",
    address: typeof source.address === "string" ? source.address : "",
    city: typeof source.city === "string" ? source.city : "",
    deliveryInformation:
      typeof source.deliveryInformation === "string"
        ? source.deliveryInformation
        : "",
  };
}

function allowlistedProductData(data: FirebaseFirestore.DocumentData) {
  const allowed: Record<string, unknown> = {};
  for (const field of [
    "name",
    "description",
    "price",
    "stockQuantity",
    "isAvailable",
    "deliveryInformation",
    "imageUrls",
  ]) {
    if (Object.prototype.hasOwnProperty.call(data, field)) allowed[field] = data[field];
  }
  return allowed;
}

async function syncExistingProducts(uid: string, code: string) {
  const source = db.collection("users").doc(uid).collection("products");
  const destination = db
    .collection("publicStores")
    .doc(code)
    .collection("products");
  let last: FirebaseFirestore.QueryDocumentSnapshot | undefined;
  while (true) {
    let query: FirebaseFirestore.Query = source
      .orderBy("__name__")
      .limit(400);
    if (last) query = query.startAfter(last);
    const page = await query.get();
    if (page.empty) return;
    const batch = db.batch();
    for (const product of page.docs) {
      batch.set(destination.doc(product.id), {
        ...allowlistedProductData(product.data()),
        updatedAt: FieldValue.serverTimestamp(),
      });
    }
    await batch.commit();
    last = page.docs[page.docs.length - 1];
    if (page.size < 400) return;
  }
}

/**
 * Allocates a stable random code for the authenticated owner. Registry,
 * reverse mapping and initial public projection commit atomically.
 */
export const requestStoreCode = onCall(async (request) => {
  const uid = requireSellerUid(request);
  const ownerRef = db.collection("sellerStoreCodes").doc(uid);
  const profileRef = db.collection("users").doc(uid)
    .collection("businessProfile").doc("data");

  const existing = await ownerRef.get();
  if (existing.exists) {
    const code = existing.get("code");
    if (typeof code === "string" && /^[A-Z0-9]{8}$/.test(code)) {
      if (!existing.get("productsSyncedAt")) {
        await syncExistingProducts(uid, code);
        await ownerRef.update({
          productsSyncedAt: FieldValue.serverTimestamp(),
        });
      }
      return { code };
    }
    throw new HttpsError(
      "data-loss",
      "O registro privado do código está inconsistente.",
    );
  }

  for (let attempt = 0; attempt < MAX_RESERVATION_ATTEMPTS; attempt += 1) {
    const code = generateCode();
    const registryRef = db.collection("storeCodeRegistry").doc(code);
    const publicRef = db.collection("publicStores").doc(code);
    try {
      await db.runTransaction(async (transaction) => {
        const [owner, registry, publicStore, profile] = await Promise.all([
          transaction.get(ownerRef),
          transaction.get(registryRef),
          transaction.get(publicRef),
          transaction.get(profileRef),
        ]);
        if (owner.exists) {
          const currentCode = owner.get("code");
          if (typeof currentCode !== "string") {
            throw new HttpsError("data-loss", "O registro privado do código está inconsistente.");
          }
          throw new HttpsError(
            "already-exists",
            `CODE_ALREADY_ASSIGNED:${currentCode}`,
          );
        }
        if (registry.exists || publicStore.exists) {
          throw new HttpsError("already-exists", "CODE_COLLISION");
        }
        transaction.create(registryRef, {
          sellerUid: uid,
          createdAt: FieldValue.serverTimestamp(),
        });
        transaction.create(ownerRef, {
          code,
          createdAt: FieldValue.serverTimestamp(),
        });
        transaction.create(publicRef, {
          ...allowlistedStoreData(profile.data()),
          createdAt: FieldValue.serverTimestamp(),
          updatedAt: FieldValue.serverTimestamp(),
        });
      });
      await syncExistingProducts(uid, code);
      await ownerRef.update({
        productsSyncedAt: FieldValue.serverTimestamp(),
      });
      return { code };
    } catch (error) {
      if (
        error instanceof HttpsError &&
        error.message.startsWith("CODE_ALREADY_ASSIGNED:")
      ) {
        return { code: error.message.split(":")[1] };
      }
      if (
        error instanceof HttpsError &&
        error.message === "CODE_COLLISION"
      ) {
        continue;
      }
      throw error;
    }
  }

  throw new HttpsError(
    "resource-exhausted",
    "Não foi possível reservar um código agora.",
  );
});

/** Mirror only explicitly public commercial fields; never copy users/{uid}. */
export const syncPublicStoreProfile = onDocumentWritten(
  "users/{sellerUid}/businessProfile/data",
  async (event) => {
    const uid = event.params.sellerUid;
    const owner = await db.collection("sellerStoreCodes").doc(uid).get();
    const code = owner.get("code");
    if (!owner.exists || typeof code !== "string") return;
    const projection = db.collection("publicStores").doc(code);
    const current = await db.collection("users").doc(uid)
      .collection("businessProfile").doc("data").get();
    if (!current.exists) {
      await projection.set({
        companyName: "",
        description: "",
        whatsapp: "",
        logoUrl: "",
        coverUrl: "",
      }, { merge: true });
      return;
    }
    await projection.set({
      ...allowlistedStoreData(current.data()),
      updatedAt: FieldValue.serverTimestamp(),
    }, { merge: true });
  },
);

/** Mirror product fields to the code-scoped public projection only. */
export const syncPublicStoreProduct = onDocumentWritten(
  "users/{sellerUid}/products/{productId}",
  async (event) => {
    const { sellerUid, productId } = event.params;
    const owner = await db.collection("sellerStoreCodes").doc(sellerUid).get();
    const code = owner.get("code");
    if (!owner.exists || typeof code !== "string") return;
    const publicProduct = db.collection("publicStores").doc(code)
      .collection("products").doc(productId);
    const current = await db.collection("users").doc(sellerUid)
      .collection("products").doc(productId).get();
    if (!current.exists) {
      await publicProduct.delete();
      return;
    }
    await publicProduct.set({
      ...allowlistedProductData(current.data() ?? {}),
      updatedAt: FieldValue.serverTimestamp(),
    });
  },
);

function isValidWhatsApp(value: unknown): value is string {
  if (typeof value !== "string" || !/^\+?[0-9\s().-]+$/.test(value.trim())) return false;
  const digits = value.replace(/\D/g, "");
  return /^[1-9][0-9]{7,14}$/.test(digits);
}

/**
 * Records an authenticated customer's request using authoritative private
 * product/profile data. The payload contains only a public store code, product
 * IDs, and quantities; it never accepts a UID, price, or total.
 */
export const createStoreOrder = onCall(async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Entre para registrar o pedido.");
  }
  const claims = request.auth.token as Record<string, unknown>;
  if (claims.owner === true || claims.seller === true || claims.employee === true) {
    throw new HttpsError("permission-denied", "O fluxo de pedidos é destinado a clientes.");
  }

  const payload = request.data as { storeCode?: unknown; items?: unknown };
  const code = typeof payload?.storeCode === "string"
    ? payload.storeCode.trim().toUpperCase()
    : "";
  if (!/^[A-Z0-9]{8}$/.test(code)) {
    throw new HttpsError("invalid-argument", "O código da loja é inválido.");
  }
  const rawItems = payload?.items;
  if (!Array.isArray(rawItems) || rawItems.length < 1 || rawItems.length > 30) {
    throw new HttpsError("invalid-argument", "O pedido precisa conter de 1 a 30 itens.");
  }

  const requestedItems: Array<{ productId: string; quantity: number }> = [];
  const seenProductIds = new Set<string>();
  for (const item of rawItems) {
    if (typeof item !== "object" || item === null) {
      throw new HttpsError("invalid-argument", "Um item do pedido é inválido.");
    }
    const productId = (item as { productId?: unknown }).productId;
    const quantity = (item as { quantity?: unknown }).quantity;
    if (typeof productId !== "string" || productId.length < 1 || productId.length > 1500 || productId.includes("/")) {
      throw new HttpsError("invalid-argument", "Um produto do pedido é inválido.");
    }
    if (!Number.isSafeInteger(quantity) || (quantity as number) < 1 || (quantity as number) > 1000) {
      throw new HttpsError("invalid-argument", "Uma quantidade do pedido é inválida.");
    }
    if (seenProductIds.has(productId)) {
      throw new HttpsError("invalid-argument", "O pedido contém um produto repetido.");
    }
    seenProductIds.add(productId);
    requestedItems.push({ productId, quantity: quantity as number });
  }

  const registryRef = db.collection("storeCodeRegistry").doc(code);
  const registry = await registryRef.get();
  if (!registry.exists) {
    throw new HttpsError("not-found", "O código da loja não foi encontrado.");
  }
  const sellerUid = registry.get("sellerUid");
  if (typeof sellerUid !== "string" || sellerUid.length === 0) {
    throw new HttpsError("not-found", "O código da loja não foi encontrado.");
  }
  const orderRef = db.collection("storeOrders").doc(sellerUid)
    .collection("orders").doc();
  const customerUid = request.auth.uid;
  const customerHistoryRef = db.collection("customerOrders").doc(customerUid)
    .collection("orders").doc(`${code}_${orderRef.id}`);
  const ownerRef = db.collection("sellerStoreCodes").doc(sellerUid);
  const profileRef = db.collection("users").doc(sellerUid)
    .collection("businessProfile").doc("data");
  const productRefs = requestedItems.map(({ productId }) =>
    db.collection("users").doc(sellerUid).collection("products").doc(productId),
  );

  let orderItems: Array<Record<string, unknown>> = [];
  let orderTotal = 0;
  let storeName = "";
  let whatsapp = "";
  await db.runTransaction(async (transaction) => {
    const [currentRegistry, owner, profile, ...products] = await Promise.all([
      transaction.get(registryRef),
      transaction.get(ownerRef),
      transaction.get(profileRef),
      ...productRefs.map((ref) => transaction.get(ref)),
    ]);
    if (!currentRegistry.exists || currentRegistry.get("sellerUid") !== sellerUid ||
        owner.get("code") !== code) {
      throw new HttpsError("not-found", "O código da loja não está ativo.");
    }
    const profileData = profile.data() ?? {};
    if (typeof profileData.companyName !== "string" || !profileData.companyName.trim()) {
      throw new HttpsError("failed-precondition", "A loja ainda não configurou o nome comercial.");
    }
    if (!isValidWhatsApp(profileData.whatsapp)) {
      throw new HttpsError("failed-precondition", "A loja ainda não configurou um WhatsApp válido.");
    }

    let totalCents = 0;
    orderItems = products.map((snapshot, index) => {
      const requested = requestedItems[index];
      const data = snapshot.data();
      if (!snapshot.exists || !data || data.isAvailable !== true) {
        throw new HttpsError("failed-precondition", `O produto ${requested.productId} está indisponível.`);
      }
      if (typeof data.stockQuantity !== "number" ||
          !Number.isSafeInteger(data.stockQuantity) ||
          data.stockQuantity < requested.quantity) {
        throw new HttpsError("failed-precondition", `O estoque do produto ${requested.productId} é insuficiente.`);
      }
      if (typeof data.price !== "number" || !Number.isFinite(data.price) || data.price <= 0) {
        throw new HttpsError("failed-precondition", `O preço do produto ${requested.productId} é inválido.`);
      }
      if (typeof data.name !== "string" || !data.name.trim()) {
        throw new HttpsError("failed-precondition", `O nome do produto ${requested.productId} está indisponível.`);
      }
      const unitPriceCents = Math.round(data.price * 100);
      if (!Number.isSafeInteger(unitPriceCents) || unitPriceCents < 1) {
        throw new HttpsError("failed-precondition", `O preço do produto ${requested.productId} está fora do intervalo permitido.`);
      }
      const subtotalCents = unitPriceCents * requested.quantity;
      totalCents += subtotalCents;
      if (!Number.isSafeInteger(totalCents)) {
        throw new HttpsError("failed-precondition", "O total do pedido está fora do intervalo permitido.");
      }
      return {
        productId: requested.productId,
        name: data.name.trim(),
        quantity: requested.quantity,
        unitPrice: unitPriceCents / 100,
        subtotal: subtotalCents / 100,
      };
    });
    orderTotal = totalCents / 100;
    storeName = profileData.companyName.trim();
    whatsapp = profileData.whatsapp.trim();
    const orderData = {
      orderId: orderRef.id,
      storeCode: code,
      storeName,
      customerUid,
      items: orderItems,
      currency: "BRL",
      total: orderTotal,
      status: "waitingPayment",
      createdAt: FieldValue.serverTimestamp(),
      statusUpdatedAt: FieldValue.serverTimestamp(),
    };
    transaction.create(orderRef, orderData);
    const customerHistoryData = Object.fromEntries(
      Object.entries(orderData).filter(([field]) => field !== "customerUid"),
    );
    transaction.create(customerHistoryRef, customerHistoryData);
  });

  const saved = await orderRef.get();
  const createdAt = saved.get("createdAt");
  return {
    id: orderRef.id,
    storeCode: code,
    storeName,
    whatsapp,
    items: orderItems,
    total: orderTotal,
    status: "waitingPayment",
    createdAtMillis: typeof createdAt?.toMillis === "function"
      ? createdAt.toMillis()
      : null,
  };
});

/**
 * Backfills the caller's private history projection from authoritative orders.
 * The UID always comes from the verified token; no caller-supplied identity is
 * accepted. Existing projection documents are left intact so a newer status
 * update cannot be overwritten by a delayed backfill.
 */
export const syncCustomerOrderHistory = onCall(async (request) => {
  if (!request.auth) {
    throw new HttpsError("unauthenticated", "Entre para consultar seus pedidos.");
  }
  const claims = request.auth.token as Record<string, unknown>;
  if (claims.owner === true || claims.seller === true || claims.employee === true) {
    throw new HttpsError("permission-denied", "Este histórico é destinado a clientes.");
  }
  const customerUid = request.auth.uid;

  let matchingOrders: FirebaseFirestore.QuerySnapshot;
  try {
    matchingOrders = await db.collectionGroup("orders")
      .where("customerUid", "==", customerUid)
      .orderBy("createdAt", "desc")
      .limit(100)
      .get();
  } catch (error) {
    const code = (error as { code?: unknown })?.code;
    if (code === 9 || code === "failed-precondition") {
      throw new HttpsError(
        "failed-precondition",
        "A consulta do histórico exige o índice de grupo de coleção customerUid + createdAt definido em firestore.indexes.json.",
      );
    }
    throw error;
  }

  let syncedCount = 0;
  for (const order of matchingOrders.docs) {
    const path = order.ref.path.split("/");
    // A collection-group query can match other collections also named orders.
    if (path.length !== 4 || path[0] !== "storeOrders" || path[2] !== "orders") {
      continue;
    }
    const data = order.data();
    const storeCode = data.storeCode;
    if (typeof storeCode !== "string" || !/^[A-Z0-9]{8}$/.test(storeCode)) {
      continue;
    }
    const historyRef = db.collection("customerOrders").doc(customerUid)
      .collection("orders").doc(`${storeCode}_${order.id}`);
    const historyData: Record<string, unknown> = {
      orderId: order.id,
      storeCode,
      items: Array.isArray(data.items) ? data.items : [],
      total: data.total,
      currency: data.currency,
      status: data.status,
      createdAt: data.createdAt,
      statusUpdatedAt: data.statusUpdatedAt,
    };
    if (typeof data.storeName === "string" && data.storeName.trim()) {
      historyData.storeName = data.storeName;
    }

    const created = await db.runTransaction(async (transaction) => {
      const existing = await transaction.get(historyRef);
      if (existing.exists) return false;
      transaction.create(historyRef, historyData);
      return true;
    });
    if (created) syncedCount += 1;
  }

  return { syncedCount };
});

/** Seller identity and order path are derived from the verified auth token. */
export const listSellerOrders = onCall(async (request) => {
  const sellerUid = await requireStoreUidWithPermission(request, "viewOrders");
  const orders = await db.collection("storeOrders").doc(sellerUid)
    .collection("orders").orderBy("createdAt", "desc").limit(100).get();
  return {
    orders: orders.docs.map((document) => {
      const data = document.data();
      const createdAt = data.createdAt;
      return {
        id: document.id,
        storeCode: data.storeCode,
        storeName: data.storeName,
        items: Array.isArray(data.items) ? data.items : [],
        total: data.total,
        status: data.status,
        createdAtMillis: typeof createdAt?.toMillis === "function"
          ? createdAt.toMillis()
          : null,
      };
    }),
  };
});

/** Status transitions are enforced by the server and scoped to the seller UID. */
export const updateSellerOrderStatus = onCall(async (request) => {
  const sellerUid = await requireStoreUidWithPermission(
    request,
    "updateOrderStatus",
  );
  const payload = request.data as { orderId?: unknown; status?: unknown };
  const orderId = payload?.orderId;
  const nextStatus = payload?.status;
  if (typeof orderId !== "string" || !/^[A-Za-z0-9_-]{1,1500}$/.test(orderId)) {
    throw new HttpsError("invalid-argument", "O identificador do pedido é inválido.");
  }
  if (typeof nextStatus !== "string" || !ORDER_STATUSES.includes(nextStatus as typeof ORDER_STATUSES[number])) {
    throw new HttpsError("invalid-argument", "O status solicitado é inválido.");
  }

  const orderRef = db.collection("storeOrders").doc(sellerUid)
    .collection("orders").doc(orderId);
  await db.runTransaction(async (transaction) => {
    const order = await transaction.get(orderRef);
    if (!order.exists) throw new HttpsError("not-found", "Pedido não encontrado nesta loja.");
    const orderData = order.data() ?? {};
    const customerUid = orderData.customerUid;
    const storeCode = orderData.storeCode;
    const historyRef =
      typeof customerUid === "string" && typeof storeCode === "string" &&
      /^[A-Z0-9]{8}$/.test(storeCode)
        ? db.collection("customerOrders").doc(customerUid).collection("orders")
          .doc(`${storeCode}_${orderId}`)
        : null;
    const history = historyRef ? await transaction.get(historyRef) : null;
    const currentStatus = order.get("status");
    if (typeof currentStatus !== "string" ||
        !ORDER_STATUS_TRANSITIONS[currentStatus]?.includes(nextStatus)) {
      throw new HttpsError("failed-precondition", "Esta transição de status não é permitida.");
    }
    transaction.update(orderRef, {
      status: nextStatus,
      statusUpdatedAt: FieldValue.serverTimestamp(),
    });
    if (historyRef) {
      if (history?.exists) {
        transaction.update(historyRef, {
          status: nextStatus,
          statusUpdatedAt: FieldValue.serverTimestamp(),
        });
      } else {
        transaction.create(historyRef, {
          orderId,
          storeCode,
          ...(typeof orderData.storeName === "string"
            ? { storeName: orderData.storeName }
            : {}),
          items: Array.isArray(orderData.items) ? orderData.items : [],
          total: orderData.total,
          currency: orderData.currency,
          status: nextStatus,
          createdAt: orderData.createdAt,
          statusUpdatedAt: FieldValue.serverTimestamp(),
        });
      }
    }
  });
  return { id: orderId, status: nextStatus };
});

/**
 * Solicitação e ativação segura do acesso de lojista (passos 1 a 5).
 * Valida a autenticação do usuário, confirma se a instalação comercial da loja
 * pode receber o proprietário (ou valida o código de ativação opcional),
 * reserva/vincula o código exclusivo de 8 caracteres e emite as claims
 * owner: true e seller: true no Firebase Auth.
 */
export const requestStoreOwnerAccess = onCall(async (request) => {
  if (!request.auth) {
    throw new HttpsError(
      "unauthenticated",
      "Entre com sua conta antes de solicitar o acesso.",
    );
  }
  const uid = request.auth.uid;
  const claims = (request.auth.token ?? {}) as Record<string, unknown>;

  // Se já for proprietário, verifica se o código da loja já existe e retorna
  if (claims.owner === true || claims.seller === true) {
    const ownerDoc = await db.collection("sellerStoreCodes").doc(uid).get();
    const existingCode = ownerDoc.get("code");
    return {
      success: true,
      alreadyOwner: true,
      storeCode: typeof existingCode === "string" ? existingCode : null,
      message: "Esta conta já possui autorização de proprietário da loja.",
    };
  }

  // Se a conta for um funcionário com vínculo em outra loja, não pode se autopromover
  if (claims.employee === true) {
    throw new HttpsError(
      "failed-precondition",
      "Contas de funcionários não podem solicitar privilégios de proprietário.",
    );
  }

  const payload = request.data as { activationCode?: unknown } | undefined;
  const activationCode = typeof payload?.activationCode === "string"
    ? payload.activationCode.trim().toUpperCase()
    : "";

  // Validação da instalação single-tenant da loja:
  // Se a loja já possui um proprietário registrado em sellerStoreCodes,
  // exige que o código de ativação coincida com o segredo configurado (ex: STORE_ACTIVATION_CODE)
  // para evitar invasão por clientes cadastrados publicamente.
  const existingOwners = await db.collection("sellerStoreCodes").limit(1).get();
  const configuredActivationCode = process.env.STORE_ACTIVATION_CODE?.trim().toUpperCase();

  if (!existingOwners.empty) {
    if (!configuredActivationCode || activationCode !== configuredActivationCode) {
      throw new HttpsError(
        "permission-denied",
        "Esta loja já possui um proprietário configurado. Caso tenha uma chave de ativação, informe-a.",
      );
    }
  }

  // Aloca ou recupera o código exclusivo de 8 caracteres da loja
  let assignedCode: string | null = null;
  const ownerRef = db.collection("sellerStoreCodes").doc(uid);
  const existingOwnerDoc = await ownerRef.get();

  if (existingOwnerDoc.exists && typeof existingOwnerDoc.get("code") === "string") {
    assignedCode = existingOwnerDoc.get("code");
  } else {
    for (let attempt = 0; attempt < MAX_RESERVATION_ATTEMPTS; attempt += 1) {
      const code = generateCode();
      const registryRef = db.collection("storeCodeRegistry").doc(code);
      const publicRef = db.collection("publicStores").doc(code);
      const profileRef = db.collection("users").doc(uid)
        .collection("businessProfile").doc("data");

      try {
        await db.runTransaction(async (transaction) => {
          const [owner, registry, publicStore, profile] = await Promise.all([
            transaction.get(ownerRef),
            transaction.get(registryRef),
            transaction.get(publicRef),
            transaction.get(profileRef),
          ]);
          if (owner.exists) {
            assignedCode = owner.get("code");
            return;
          }
          if (registry.exists || publicStore.exists) {
            throw new HttpsError("already-exists", "CODE_COLLISION");
          }
          transaction.create(registryRef, {
            sellerUid: uid,
            createdAt: FieldValue.serverTimestamp(),
          });
          transaction.create(ownerRef, {
            code,
            createdAt: FieldValue.serverTimestamp(),
          });
          transaction.create(publicRef, {
            ...allowlistedStoreData(profile.data()),
            createdAt: FieldValue.serverTimestamp(),
            updatedAt: FieldValue.serverTimestamp(),
          });
          assignedCode = code;
        });
        if (assignedCode) break;
      } catch (err) {
        if (err instanceof HttpsError && err.message === "CODE_COLLISION") {
          continue;
        }
        throw err;
      }
    }
  }

  if (!assignedCode) {
    throw new HttpsError(
      "resource-exhausted",
      "Não foi possível gerar um código para a loja agora.",
    );
  }

  // Emissão atômica das Custom User Claims
  const user = await auth.getUser(uid);
  const updatedClaims = {
    ...(user.customClaims ?? {}),
    owner: true,
    seller: true,
  };
  await auth.setCustomUserClaims(uid, updatedClaims);
  await auth.revokeRefreshTokens(uid);

  return {
    success: true,
    storeCode: assignedCode,
    message: "Acesso de lojista ativado com sucesso!",
  };
});

/**
 * Fornece parâmetros de assinatura HMAC-SHA1 seguros e temporários para
 * upload direto do cliente para o ImageKit sem expor a chave privada.
 */
export const getImageKitAuth = onCall(async (request) => {
  if (!request.auth) {
    throw new HttpsError(
      "unauthenticated",
      "Entre na conta autorizada da loja.",
    );
  }
  const privateKey = process.env.IMAGEKIT_PRIVATE_KEY;
  const publicKey = process.env.IMAGEKIT_PUBLIC_KEY;
  if (!privateKey || !publicKey) {
    return {
      enabled: false,
      message: "ImageKit não configurado com IMAGEKIT_PRIVATE_KEY no servidor.",
    };
  }

  const token = randomUUID();
  const expire = Math.floor(Date.now() / 1000) + 30 * 60; // 30 minutos
  const signature = createHmac("sha1", privateKey)
    .update(token + expire)
    .digest("hex");

  return {
    enabled: true,
    token,
    expire,
    signature,
    publicKey,
  };
});
