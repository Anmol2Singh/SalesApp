// supabase/functions/process-notification-outbox/index.ts
// Processes durable WhatsApp quotation approval jobs from notification_outbox.

import { serve } from "https://deno.land/std@0.177.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";
import {
  formatIndianDate,
  formatInrAmount,
  getWhatsAppConfig,
  maskPhone,
  sendWhatsAppTemplate,
  uploadPdfToMetaMedia,
  WhatsAppApiError,
} from "../_shared/whatsapp.ts";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL")!;
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
    const supabase = createClient(supabaseUrl, serviceKey);
    const waCfg = getWhatsAppConfig();

    let quotationIdFilter: string | null = null;
    let outboxIdFilter: string | null = null;
    try {
      const body = await req.json();
      quotationIdFilter = body?.quotation_id || null;
      outboxIdFilter = body?.outbox_id || null;
    } catch (_) {}

    let query = supabase
      .from("notification_outbox")
      .select("*")
      .in("status", ["queued", "failed"])
      .lte("next_retry_at", new Date().toISOString())
      .order("created_at", { ascending: true })
      .limit(25);

    if (quotationIdFilter) {
      query = supabase
        .from("notification_outbox")
        .select("*")
        .eq("quotation_id", quotationIdFilter)
        .in("status", ["queued", "failed"])
        .limit(25);
    } else if (outboxIdFilter) {
      query = supabase
        .from("notification_outbox")
        .select("*")
        .eq("id", outboxIdFilter)
        .limit(1);
    }

    const { data: jobs, error: fetchErr } = await query;
    if (fetchErr) throw fetchErr;
    if (!jobs || jobs.length === 0) {
      return new Response(
        JSON.stringify({ processed: 0, message: "No pending notification jobs" }),
        { status: 200, headers: { ...corsHeaders, "Content-Type": "application/json" } }
      );
    }

    let sentCount = 0;
    let failedCount = 0;
    const mediaCache = new Map<string, string>();

    for (const job of jobs) {
      // Atomic lease claim
      const { data: claimed } = await supabase
        .from("notification_outbox")
        .update({
          status: "processing",
          locked_at: new Date().toISOString(),
          attempt_count: (job.attempt_count || 0) + 1,
          updated_at: new Date().toISOString(),
        })
        .eq("id", job.id)
        .in("status", ["queued", "failed"])
        .select("*")
        .maybeSingle();

      if (!claimed) continue;

      const payload = (claimed.payload || {}) as Record<string, any>;
      const qtNo = String(payload.quotation_number || "Quotation");
      const masked = maskPhone(claimed.recipient_phone);

      try {
        // Revalidate quotation status before sending
        if (claimed.quotation_id) {
          const { data: qtRow } = await supabase
            .from("quotations")
            .select("status")
            .eq("id", claimed.quotation_id)
            .maybeSingle();

          if (!qtRow || qtRow.status !== "pending_approval") {
            await supabase
              .from("notification_outbox")
              .update({ status: "cancelled", updated_at: new Date().toISOString() })
              .eq("id", claimed.id);
            continue;
          }
        }

        // Revalidate recipient is still an active admin/super_admin & not opted out
        const [{ data: prof }, { data: pref }] = await Promise.all([
          supabase
            .from("profiles")
            .select("phone, role, roles, is_active, full_name")
            .eq("id", claimed.recipient_user_id)
            .maybeSingle(),
          supabase
            .from("notification_preferences")
            .select("whatsapp_quotation_consent, whatsapp_phone")
            .eq("user_id", claimed.recipient_user_id)
            .maybeSingle(),
        ]);

        const rolesList: string[] = Array.isArray(prof?.roles)
          ? prof.roles.map((r: any) => String(r).toLowerCase())
          : [];
        const primaryRole = String(prof?.role || "").toLowerCase();
        const isAdminRecipient =
          prof?.is_active === true &&
          (primaryRole === "admin" ||
            primaryRole === "super_admin" ||
            rolesList.includes("admin") ||
            rolesList.includes("super_admin"));

        if (!isAdminRecipient) {
          await supabase
            .from("notification_outbox")
            .update({
              status: "cancelled",
              last_error: "Recipient is not an active admin",
              updated_at: new Date().toISOString(),
            })
            .eq("id", claimed.id);
          continue;
        }

        if (pref?.whatsapp_quotation_consent === false) {
          await supabase
            .from("notification_outbox")
            .update({ status: "cancelled", last_error: "Recipient opted out", updated_at: new Date().toISOString() })
            .eq("id", claimed.id);
          continue;
        }

        const resolvedAdminPhone =
          String(pref?.whatsapp_phone || "").trim() ||
          String(prof?.phone || "").trim() ||
          String(claimed.recipient_phone || "").trim();

        if (!resolvedAdminPhone) {
          await supabase
            .from("notification_outbox")
            .update({
              status: "cancelled",
              last_error: "Admin has no phone number configured",
              updated_at: new Date().toISOString(),
            })
            .eq("id", claimed.id);
          continue;
        }

        // Resolve PDF & Meta media ID (re-upload if missing or > 25 days old)
        let mediaId = mediaCache.get(`${claimed.quotation_id}:${claimed.revision}`) || "";
        if (!mediaId && claimed.quotation_id) {
          const { data: pdfVer } = await supabase
            .from("quotation_pdf_versions")
            .select("*")
            .eq("quotation_id", claimed.quotation_id)
            .order("revision", { ascending: false })
            .limit(1)
            .maybeSingle();

          if (!pdfVer?.storage_path) {
            throw new Error("Quotation PDF not uploaded yet; will retry.");
          }

          const mediaFresh =
            pdfVer.meta_media_id &&
            pdfVer.meta_media_uploaded_at &&
            Date.now() - new Date(pdfVer.meta_media_uploaded_at).getTime() < 25 * 24 * 3600 * 1000;

          if (mediaFresh) {
            mediaId = pdfVer.meta_media_id;
          } else {
            const { data: fileBlob, error: dlErr } = await supabase.storage
              .from("quotation-pdfs")
              .download(pdfVer.storage_path);
            if (dlErr || !fileBlob) {
              throw new Error(`Unable to download PDF from private storage: ${dlErr?.message}`);
            }
            const bytes = new Uint8Array(await fileBlob.arrayBuffer());
            const safeName = `${qtNo.replace(/[^a-zA-Z0-9_-]/g, "-")}.pdf`;
            mediaId = await uploadPdfToMetaMedia(waCfg, bytes, safeName);

            await supabase
              .from("quotation_pdf_versions")
              .update({
                meta_media_id: mediaId,
                meta_media_uploaded_at: new Date().toISOString(),
              })
              .eq("id", pdfVer.id);
          }

          mediaCache.set(`${claimed.quotation_id}:${claimed.revision}`, mediaId);
        }

        const safeFileName = `${qtNo.replace(/[^a-zA-Z0-9_-]/g, "-")}.pdf`;
        const components: unknown[] = [
          {
            type: "header",
            parameters: [
              {
                type: "document",
                document: {
                  id: mediaId,
                  filename: safeFileName,
                },
              },
            ],
          },
          {
            type: "body",
            parameters: [
              { type: "text", text: qtNo },
              { type: "text", text: String(payload.customer_name || "Customer") },
              { type: "text", text: formatIndianDate(payload.order_date) },
              { type: "text", text: String(payload.submitted_by || "Sales Executive") },
              { type: "text", text: formatInrAmount(payload.grand_total || 0) },
            ],
          },
        ];

        const baseLink = Deno.env.get("APP_DEEP_LINK_BASE_URL") || "";
        if (baseLink && claimed.pipeline_id) {
          components.push({
            type: "button",
            sub_type: "url",
            index: "0",
            parameters: [{ type: "text", text: String(claimed.pipeline_id) }],
          });
        }

        const sendRes = await sendWhatsAppTemplate(waCfg, {
          to: resolvedAdminPhone,
          templateName: waCfg.quotationTemplate,
          components,
        });

        await supabase
          .from("notification_outbox")
          .update({
            status: "sent",
            last_error: null,
            updated_at: new Date().toISOString(),
          })
          .eq("id", claimed.id);

        await supabase.from("whatsapp_message_logs").insert({
          outbox_id: claimed.id,
          quotation_id: claimed.quotation_id,
          quotation_number: qtNo,
          pipeline_id: claimed.pipeline_id,
          recipient_user_id: claimed.recipient_user_id,
          recipient_name: String(payload.recipient_name || "Administrator"),
          masked_phone: masked,
          template_name: waCfg.quotationTemplate,
          message_category: "UTILITY",
          provider_message_id: sendRes.messageId,
          delivery_status: "sent",
          attempt_count: claimed.attempt_count,
          sent_at: new Date().toISOString(),
        });

        sentCount++;
      } catch (err: any) {
        const isPerm = err instanceof WhatsAppApiError ? err.isPermanent : false;
        const errCode = err instanceof WhatsAppApiError ? err.code : "ERROR";
        const errMsg = String(err?.message || err).slice(0, 500);
        const attempts = claimed.attempt_count || 1;
        const exhausted = isPerm || attempts >= (claimed.max_attempts || 5);
        const backoffSec = Math.min(3600, Math.pow(2, attempts) * 30 + Math.floor(Math.random() * 15));
        const nextRetry = new Date(Date.now() + backoffSec * 1000).toISOString();

        await supabase
          .from("notification_outbox")
          .update({
            status: exhausted ? "dead_letter" : "failed",
            is_permanent_error: isPerm,
            last_error: errMsg,
            next_retry_at: nextRetry,
            updated_at: new Date().toISOString(),
          })
          .eq("id", claimed.id);

        await supabase.from("whatsapp_message_logs").insert({
          outbox_id: claimed.id,
          quotation_id: claimed.quotation_id,
          quotation_number: qtNo,
          pipeline_id: claimed.pipeline_id,
          recipient_user_id: claimed.recipient_user_id,
          recipient_name: String(payload.recipient_name || "Administrator"),
          masked_phone: masked,
          template_name: waCfg.quotationTemplate,
          message_category: "UTILITY",
          delivery_status: "failed",
          attempt_count: attempts,
          error_code: errCode,
          error_message: errMsg,
          failed_at: new Date().toISOString(),
        });

        failedCount++;
      }
    }

    return new Response(
      JSON.stringify({ processed: jobs.length, sent: sentCount, failed: failedCount }),
      { status: 200, headers: { ...corsHeaders, "Content-Type": "application/json" } }
    );
  } catch (err: any) {
    return new Response(
      JSON.stringify({ error: err?.message || "Internal server error" }),
      { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } }
    );
  }
});
