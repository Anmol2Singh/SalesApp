// supabase/functions/retry-quotation-notification/index.ts
// Allows authorized admins/super_admins to retry failed WhatsApp quotation notifications.

import { serve } from "https://deno.land/std@0.177.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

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

    const authHeader = req.headers.get("Authorization");
    if (!authHeader?.startsWith("Bearer ")) {
      return new Response(JSON.stringify({ error: "Unauthorized" }), {
        status: 401,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    const jwt = authHeader.replace("Bearer ", "").trim();
    const { data: userData, error: userErr } = await supabase.auth.getUser(jwt);
    if (userErr || !userData?.user) {
      return new Response(JSON.stringify({ error: "Invalid token" }), {
        status: 401,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    const { data: profile } = await supabase
      .from("profiles")
      .select("role, roles, is_active")
      .eq("id", userData.user.id)
      .maybeSingle();

    const isAdmin =
      profile?.is_active !== false &&
      (profile?.role === "admin" ||
        profile?.role === "super_admin" ||
        (Array.isArray(profile?.roles) &&
          (profile.roles.includes("admin") || profile.roles.includes("super_admin"))));

    if (!isAdmin) {
      return new Response(JSON.stringify({ error: "Admin role required" }), {
        status: 403,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    const body = await req.json();
    const outboxId = body?.outbox_id ? String(body.outbox_id) : "";
    if (!outboxId) {
      return new Response(JSON.stringify({ error: "outbox_id is required" }), {
        status: 400,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    await supabase
      .from("notification_outbox")
      .update({
        status: "queued",
        next_retry_at: new Date().toISOString(),
        is_permanent_error: false,
        updated_at: new Date().toISOString(),
      })
      .eq("id", outboxId);

    const processRes = await fetch(
      `${supabaseUrl}/functions/v1/process-notification-outbox`,
      {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          Authorization: `Bearer ${serviceKey}`,
        },
        body: JSON.stringify({ outbox_id: outboxId }),
      }
    );

    const result = await processRes.json();
    return new Response(JSON.stringify(result), {
      status: processRes.status,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  } catch (err: any) {
    return new Response(
      JSON.stringify({ error: err?.message || "Internal server error" }),
      { status: 500, headers: { ...corsHeaders, "Content-Type": "application/json" } }
    );
  }
});
