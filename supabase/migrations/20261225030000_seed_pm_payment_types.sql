-- ==============================================================================
-- Migration: Seed dynamic Payment Type options in pm_dropdown_options
-- Adds all 11 options shown in the Add Ledger Entry dropdown, ordered cleanly.
-- All entries remain fully dynamic (editable/deletable via "Edit List").
-- ==============================================================================

INSERT INTO public.pm_dropdown_options (category, label, sort_order) VALUES
  ('payment_type', 'Cash', 1),
  ('payment_type', 'Bank Transfer / NEFT', 2),
  ('payment_type', 'RTGS', 3),
  ('payment_type', 'Cheque', 4),
  ('payment_type', 'Online', 5),
  ('payment_type', 'Advance', 6),
  ('payment_type', 'Final Settlement', 7),
  ('payment_type', 'RTGS / NEFT', 8),
  ('payment_type', 'UPI', 9),
  ('payment_type', 'Order Value', 10),
  ('payment_type', 'Bill', 11)
ON CONFLICT (category, label) DO UPDATE
  SET sort_order = EXCLUDED.sort_order;
