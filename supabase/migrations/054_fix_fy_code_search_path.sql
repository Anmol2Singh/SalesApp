-- 054_fix_fy_code_search_path.sql
-- Fix 42883 error: function get_current_fy_code(timestamp with time zone) does not exist
-- Trigger functions called from SECURITY DEFINER RPCs with empty search_path (e.g. save_factory_store_balance)
-- need explicit search_path = public so unqualified calls to get_current_fy_code() resolve properly.

ALTER FUNCTION public.get_current_fy_code(timestamptz) SET search_path = public;
ALTER FUNCTION public.generate_quotation_number() SET search_path = public;
ALTER FUNCTION public.generate_factory_order_number() SET search_path = public;
ALTER FUNCTION public.generate_po_number() SET search_path = public;
ALTER FUNCTION public.generate_amc_number() SET search_path = public;
ALTER FUNCTION public.generate_boq_number() SET search_path = public;
