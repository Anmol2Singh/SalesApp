// supabase/functions/_shared/whatsapp.ts
// Shared Meta WhatsApp Business Cloud API client & helpers

export interface WhatsAppConfig {
  accessToken: string;
  phoneNumberId: string;
  businessAccountId?: string;
  graphVersion: string;
  quotationTemplate: string;
  otpTemplate: string;
  templateLanguage: string;
}

export function getWhatsAppConfig(): WhatsAppConfig {
  const accessToken = Deno.env.get("WHATSAPP_ACCESS_TOKEN") ?? "";
  const phoneNumberId = Deno.env.get("WHATSAPP_PHONE_NUMBER_ID") ?? "";
  const businessAccountId = Deno.env.get("WHATSAPP_BUSINESS_ACCOUNT_ID") ?? "";
  const graphVersion = Deno.env.get("WHATSAPP_GRAPH_API_VERSION") || "v25.0";
  const quotationTemplate =
    Deno.env.get("WHATSAPP_QUOTATION_TEMPLATE") || "quotation_approval_required";
  const otpTemplate = Deno.env.get("WHATSAPP_OTP_TEMPLATE") || "customer_login_otp";
  const templateLanguage = Deno.env.get("WHATSAPP_TEMPLATE_LANGUAGE") || "en";

  if (!accessToken || !phoneNumberId) {
    throw new Error("Missing WHATSAPP_ACCESS_TOKEN or WHATSAPP_PHONE_NUMBER_ID secret.");
  }

  return {
    accessToken,
    phoneNumberId,
    businessAccountId,
    graphVersion,
    quotationTemplate,
    otpTemplate,
    templateLanguage,
  };
}

export function normalizeE164(phone: string): string {
  const raw = phone.trim();
  const digits = raw.replace(/\D/g, "");
  if (!digits) return "";
  if (raw.startsWith("+")) return `+${digits}`;
  if (digits.length === 10) return `+91${digits}`;
  if (digits.startsWith("91") && digits.length === 12) return `+${digits}`;
  return `+${digits}`;
}

export function maskPhone(phone: string): string {
  const norm = normalizeE164(phone);
  if (norm.length <= 6) return "••••";
  return `${norm.slice(0, 3)}•••••${norm.slice(-4)}`;
}

export function formatInrAmount(amount: number | string): string {
  const num = typeof amount === "number" ? amount : Number(amount) || 0;
  return new Intl.NumberFormat("en-IN", {
    style: "currency",
    currency: "INR",
    minimumFractionDigits: 2,
    maximumFractionDigits: 2,
  }).format(num);
}

export function formatIndianDate(dateInput?: string | null): string {
  const d = dateInput ? new Date(dateInput) : new Date();
  if (isNaN(d.getTime())) return new Date().toLocaleDateString("en-GB");
  const dd = String(d.getDate()).padStart(2, "0");
  const mm = String(d.getMonth() + 1).padStart(2, "0");
  const yyyy = d.getFullYear();
  return `${dd}/${mm}/${yyyy}`;
}

export async function uploadPdfToMetaMedia(
  cfg: WhatsAppConfig,
  pdfBytes: Uint8Array,
  filename: string
): Promise<string> {
  const form = new FormData();
  form.append("messaging_product", "whatsapp");
  form.append(
    "file",
    new Blob([pdfBytes], { type: "application/pdf" }),
    filename
  );

  const url = `https://graph.facebook.com/${cfg.graphVersion}/${cfg.phoneNumberId}/media`;
  const res = await fetch(url, {
    method: "POST",
    headers: {
      Authorization: `Bearer ${cfg.accessToken}`,
    },
    body: form,
  });

  const data = await res.json();
  if (!res.ok || !data?.id) {
    const errMsg = data?.error?.message || `HTTP ${res.status}`;
    const errCode = data?.error?.code ? String(data.error.code) : String(res.status);
    throw new WhatsAppApiError(errMsg, errCode, res.status >= 400 && res.status < 500 && res.status !== 429);
  }
  return String(data.id);
}

export async function sendWhatsAppTemplate(
  cfg: WhatsAppConfig,
  params: {
    to: string;
    templateName: string;
    languageCode?: string;
    components: unknown[];
  }
): Promise<{ messageId: string }> {
  const toDigits = normalizeE164(params.to).replace(/^\+/, "");
  const url = `https://graph.facebook.com/${cfg.graphVersion}/${cfg.phoneNumberId}/messages`;

  const res = await fetch(url, {
    method: "POST",
    headers: {
      Authorization: `Bearer ${cfg.accessToken}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      messaging_product: "whatsapp",
      recipient_type: "individual",
      to: toDigits,
      type: "template",
      template: {
        name: params.templateName,
        language: { code: params.languageCode || cfg.templateLanguage },
        components: params.components,
      },
    }),
  });

  const data = await res.json();
  if (!res.ok || !data?.messages?.[0]?.id) {
    const errMsg = data?.error?.message || `HTTP ${res.status}`;
    const errCode = data?.error?.code ? String(data.error.code) : String(res.status);
    const permanent =
      res.status >= 400 &&
      res.status < 500 &&
      res.status !== 429 &&
      errCode !== "131048" &&
      errCode !== "130429";
    throw new WhatsAppApiError(errMsg, errCode, permanent);
  }

  return { messageId: String(data.messages[0].id) };
}

export class WhatsAppApiError extends Error {
  code: string;
  isPermanent: boolean;
  constructor(message: string, code: string, isPermanent: boolean) {
    super(message);
    this.code = code;
    this.isPermanent = isPermanent;
  }
}

export async function verifyMetaWebhookSignature(
  rawBody: string,
  signatureHeader: string | null,
  appSecret: string
): Promise<boolean> {
  if (!signatureHeader || !signatureHeader.startsWith("sha256=")) {
    return false;
  }
  const expectedHex = signatureHeader.slice("sha256=".length).trim().toLowerCase();
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(appSecret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"]
  );
  const sigBuf = await crypto.subtle.sign(
    "HMAC",
    key,
    new TextEncoder().encode(rawBody)
  );
  const actualHex = Array.from(new Uint8Array(sigBuf))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");

  if (actualHex.length !== expectedHex.length) return false;
  let diff = 0;
  for (let i = 0; i < actualHex.length; i++) {
    diff |= actualHex.charCodeAt(i) ^ expectedHex.charCodeAt(i);
  }
  return diff === 0;
}
