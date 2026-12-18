// supabase/functions/whatsapp-webhook/index.ts
// Meta WhatsApp Cloud API Webhook: challenge verification + signature-verified status updates.

import { serve } from "https://deno.land/std@0.177.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import { verifyMetaWebhookSignature } from "../_shared/whatsapp.ts";

const STATUS_RANK: Record<string, number> = {
  queued: 0,
  processing: 1,
  sent: 2,
  delivered: 3,
  read: 4,
  failed: 5,
};

serve(async (req) => {
  const url = new URL(req.url);

  // 1. Meta Webhook Verification (GET)
  if (req.method === "GET") {
    const mode = url.searchParams.get("hub.mode");
    const token = url.searchParams.get("hub.verify_token");
    const challenge = url.searchParams.get("hub.challenge");
    const expectedToken = Deno.env.get("WHATSAPP_WEBHOOK_VERIFY_TOKEN") || "";

    if (mode === "subscribe" && expectedToken && token === expectedToken) {
      return new Response(challenge || "", { status: 200 });
    }
    return new Response("Forbidden", { status: 403 });
  }

  if (req.method !== "POST") {
    return new Response("Method Not Allowed", { status: 405 });
  }

  try {
    const rawBody = await req.text();
    const appSecret = Deno.env.get("WHATSAPP_APP_SECRET") || "";
    if (appSecret) {
      const sig = req.headers.get("x-hub-signature-256");
      const valid = await verifyMetaWebhookSignature(rawBody, sig, appSecret);
      if (!valid) {
        return new Response("Invalid signature", { status: 401 });
      }
    }

    const body = JSON.parse(rawBody);
    const supabase = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!
    );

    const entries = Array.isArray(body?.entry) ? body.entry : [];
    for (const entry of entries) {
      const changes = Array.isArray(entry?.changes) ? entry.changes : [];
      for (const change of changes) {
        const statuses = Array.isArray(change?.value?.statuses)
          ? change.value.statuses
          : [];

        for (const st of statuses) {
          const wamid = st?.id ? String(st.id) : "";
          const newStatus = st?.status ? String(st.status).toLowerCase() : "";
          if (!wamid || !(newStatus in STATUS_RANK)) continue;

          const { data: existing } = await supabase
            .from("whatsapp_message_logs")
            .select("id, delivery_status")
            .eq("provider_message_id", wamid)
            .maybeSingle();

          if (!existing) continue;

          const curRank = STATUS_RANK[existing.delivery_status] ?? 0;
          const nextRank = STATUS_RANK[newStatus] ?? 0;
          // Ignore out-of-order regressions (e.g. 'sent' arriving after 'delivered')
          if (nextRank < curRank && newStatus !== "failed") continue;

          const tsIso = st?.timestamp
            ? new Date(Number(st.timestamp) * 1000).toISOString()
            : new Date().toISOString();

          const updates: Record<string, unknown> = {
            delivery_status: newStatus,
            updated_at: new Date().toISOString(),
          };
          if (newStatus === "sent") updates.sent_at = tsIso;
          if (newStatus === "delivered") updates.delivered_at = tsIso;
          if (newStatus === "read") updates.read_at = tsIso;
          if (newStatus === "failed") {
            updates.failed_at = tsIso;
            const errObj = Array.isArray(st?.errors) ? st.errors[0] : null;
            if (errObj) {
              updates.error_code = String(errObj.code || "");
              updates.error_message = String(
                errObj.title || errObj.message || "Delivery failed"
              );
            }
          }

          await supabase
            .from("whatsapp_message_logs")
            .update(updates)
            .eq("id", existing.id);
        }
      }
    }

    return new Response(JSON.stringify({ received: true }), {
      status: 200,
      headers: { "Content-Type": "application/json" },
    });
  } catch (err: any) {
    return new Response(JSON.stringify({ error: err?.message || "Webhook error" }), {
      status: 500,
      headers: { "Content-Type": "application/json" },
    });
  }
});
