// supabase/functions/send-customer-otp/index.ts
// Module C: Customer WhatsApp OTP delivery & verification.
// Supports:
//   1. Supabase Send SMS Auth Hook (standardwebhooks signature verification)
//   2. Direct backend OTP challenge ('send' / 'verify') for registered customers

import { serve } from "https://deno.land/std@0.177.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import {
  getWhatsAppConfig,
  normalizeE164,
  sendWhatsAppTemplate,
} from "../_shared/whatsapp.ts";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type, webhook-id, webhook-timestamp, webhook-signature",
};

async function sha256Hex(input: string): Promise<string> {
  const buf = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(input));
  return Array.from(new Uint8Array(buf))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

function generateOtp6(): string {
  const arr = new Uint32Array(1);
  crypto.getRandomValues(arr);
  return String(100000 + (arr[0] % 900000));
}

function generateSalt(): string {
  const arr = new Uint8Array(24);
  crypto.getRandomValues(arr);
  return Array.from(arr)
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

async function verifyAuthHookSignature(
  rawBody: string,
  headers: Headers,
  secret: string
): Promise<boolean> {
  if (!secret) return false;
  const msgId = headers.get("webhook-id") || "";
  const msgTs = headers.get("webhook-timestamp") || "";
  const msgSig = headers.get("webhook-signature") || "";
  if (!msgId || !msgTs || !msgSig) return false;

  const cleanSecret = secret.startsWith("v1,whsec_")
    ? secret.slice("v1,whsec_".length)
    : (secret.startsWith("whsec_") ? secret.slice("whsec_".length) : secret);

  let keyBytes: Uint8Array;
  try {
    const bin = atob(cleanSecret);
    keyBytes = new Uint8Array(bin.length);
    for (let i = 0; i < bin.length; i++) keyBytes[i] = bin.charCodeAt(i);
  } catch (_) {
    keyBytes = new TextEncoder().encode(cleanSecret);
  }

  const key = await crypto.subtle.importKey(
    "raw",
    keyBytes,
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"]
  );
  const signedPayload = `${msgId}.${msgTs}.${rawBody}`;
  const sigBuf = await crypto.subtle.sign(
    "HMAC",
    key,
    new TextEncoder().encode(signedPayload)
  );
  const expectedB64 = btoa(String.fromCharCode(...new Uint8Array(sigBuf)));

  const candidates = msgSig.split(" ").map((s) => s.replace(/^v1,/, "").trim());
  return candidates.includes(expectedB64);
}

async function sendWhatsAppOtpTemplate(phoneE164: string, otpCode: string) {
  const cfg = getWhatsAppConfig();
  await sendWhatsAppTemplate(cfg, {
    to: phoneE164,
    templateName: cfg.otpTemplate,
    components: [
      {
        type: "body",
        parameters: [{ type: "text", text: otpCode }],
      },
      {
        type: "button",
        sub_type: "url",
        index: "0",
        parameters: [{ type: "text", text: otpCode }],
      },
    ],
  });
}

async function sendFast2SmsOtp(phoneE164: string, otpCode: string) {
  const apiKey = Deno.env.get("FAST2SMS_API_KEY") || "";
  if (!apiKey) {
    throw new Error("SMS provider is not configured on server.");
  }
  const tenDigits = phoneE164.replace(/\D/g, "").slice(-10);
  const res = await fetch("https://www.fast2sms.com/dev/bulkV2", {
    method: "POST",
    headers: {
      authorization: apiKey,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      route: "otp",
      variables_values: otpCode,
      numbers: tenDigits,
    }),
  });
  if (!res.ok) {
    throw new Error(`SMS gateway error (${res.status})`);
  }
}

serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    const rawBody = await req.text();
    const body = JSON.parse(rawBody || "{}");

    // Mode 1: Supabase Send SMS Auth Hook
    if (body?.user && body?.sms?.otp) {
      const hookSecret = Deno.env.get("SEND_SMS_HOOK_SECRET") || "";
      if (hookSecret) {
        const valid = await verifyAuthHookSignature(rawBody, req.headers, hookSecret);
        if (!valid) {
          return new Response(JSON.stringify({ error: "Invalid hook signature" }), {
            status: 401,
            headers: { ...corsHeaders, "Content-Type": "application/json" },
          });
        }
      }

      const phone = normalizeE164(String(body.user.phone || ""));
      const otp = String(body.sms.otp);
      const channel = String(
        body.user?.user_metadata?.otp_channel || "whatsapp"
      ).toLowerCase();

      if (!phone || !otp) {
        return new Response(JSON.stringify({ error: "Missing phone or otp" }), {
          status: 400,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        });
      }

      if (channel === "sms") {
        await sendFast2SmsOtp(phone, otp);
      } else {
        await sendWhatsAppOtpTemplate(phone, otp);
      }

      return new Response(JSON.stringify({}), {
        status: 200,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    // Mode 2: Direct Registered-Customer OTP Backend Service
    const supabase = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!
    );

    const action = String(body?.action || "send").toLowerCase();
    const phoneE164 = normalizeE164(String(body?.phone || ""));
    const channel = String(body?.channel || "whatsapp").toLowerCase() === "sms"
      ? "sms"
      : "whatsapp";

    if (!phoneE164 || phoneE164.length < 10) {
      return new Response(JSON.stringify({ error: "Enter a valid mobile number." }), {
        status: 400,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    const last10 = phoneE164.replace(/\D/g, "").slice(-10);

    if (action === "send") {
      // Verify registered customer exists (no automatic account creation)
      const { data: custRows } = await supabase
        .from("customers")
        .select("id")
        .is("deleted_at", null)
        .or(`phone.ilike.%${last10}%,phone.eq.${phoneE164}`)
        .limit(1);

      if (!custRows || custRows.length === 0) {
        // Generic error to avoid leaking registration details
        return new Response(
          JSON.stringify({
            error: "Unable to send verification code. Please check your registered mobile number.",
          }),
          { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } }
        );
      }

      const now = Date.now();
      const oneHourAgo = new Date(now - 3600 * 1000).toISOString();
      const { data: recentChallenges } = await supabase
        .from("customer_otp_challenges")
        .select("created_at")
        .eq("phone_e164", phoneE164)
        .gte("created_at", oneHourAgo)
        .order("created_at", { ascending: false });

      if (recentChallenges && recentChallenges.length > 0) {
        const lastSentMs = new Date(recentChallenges[0].created_at).getTime();
        const elapsedSec = Math.floor((now - lastSentMs) / 1000);
        if (elapsedSec < 60) {
          return new Response(
            JSON.stringify({
              error: `Please wait ${60 - elapsedSec}s before requesting another OTP.`,
            }),
            { status: 429, headers: { ...corsHeaders, "Content-Type": "application/json" } }
          );
        }
        if (recentChallenges.length >= 5) {
          return new Response(
            JSON.stringify({
              error: "Maximum OTP requests (5/hour) reached. Please try again later.",
            }),
            { status: 429, headers: { ...corsHeaders, "Content-Type": "application/json" } }
          );
        }
      }

      const otpCode = generateOtp6();
      const salt = generateSalt();
      const hash = await sha256Hex(`${salt}:${otpCode}`);
      const expiresAt = new Date(now + 5 * 60 * 1000).toISOString();

      await supabase.from("customer_otp_challenges").insert({
        phone_e164: phoneE164,
        channel,
        otp_hash: hash,
        otp_salt: salt,
        attempts: 0,
        max_attempts: 5,
        expires_at: expiresAt,
      });

      if (channel === "sms") {
        await sendFast2SmsOtp(phoneE164, otpCode);
      } else {
        await sendWhatsAppOtpTemplate(phoneE164, otpCode);
      }

      return new Response(
        JSON.stringify({ sent: true, channel, expires_in_seconds: 300 }),
        { status: 200, headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }

    if (action === "verify") {
      const otpInput = String(body?.otp || "").trim();
      if (!/^\d{6}$/.test(otpInput)) {
        return new Response(JSON.stringify({ error: "Enter a valid 6-digit code." }), {
          status: 400,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        });
      }

      const { data: challenge } = await supabase
        .from("customer_otp_challenges")
        .select("*")
        .eq("phone_e164", phoneE164)
        .is("consumed_at", null)
        .order("created_at", { ascending: false })
        .limit(1)
        .maybeSingle();

      if (!challenge) {
        return new Response(
          JSON.stringify({ error: "No active verification code found. Request a new OTP." }),
          { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } }
        );
      }

      if (new Date(challenge.expires_at).getTime() < Date.now()) {
        return new Response(
          JSON.stringify({ error: "OTP has expired. Please request a new code." }),
          { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } }
        );
      }

      if ((challenge.attempts || 0) >= (challenge.max_attempts || 5)) {
        return new Response(
          JSON.stringify({ error: "Too many failed attempts. Please request a new OTP." }),
          { status: 429, headers: { ...corsHeaders, "Content-Type": "application/json" } }
        );
      }

      const expectedHash = await sha256Hex(`${challenge.otp_salt}:${otpInput}`);
      if (expectedHash !== challenge.otp_hash) {
        await supabase
          .from("customer_otp_challenges")
          .update({ attempts: (challenge.attempts || 0) + 1 })
          .eq("id", challenge.id);
        return new Response(
          JSON.stringify({ error: "Invalid OTP entered. Please try again." }),
          { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } }
        );
      }

      await supabase
        .from("customer_otp_challenges")
        .update({ consumed_at: new Date().toISOString() })
        .eq("id", challenge.id);

      return new Response(
        JSON.stringify({ verified: true, phone: phoneE164 }),
        { status: 200, headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }

    return new Response(JSON.stringify({ error: "Unsupported action" }), {
      status: 400,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  } catch (err: any) {
    return new Response(
      JSON.stringify({ error: err?.message || "OTP processing failed" }),
      { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } }
    );
  }
});
