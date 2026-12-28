BEGIN;
-- Manual payment records, not a payment processor. Original source payment fields are never modified.
CREATE TABLE fortpeck_staff_import.repair_payments (
 id uuid PRIMARY KEY,
 source_kind text NOT NULL CHECK(source_kind IN ('TRACS','Operations')),
 record_id text NOT NULL,
 amount numeric NOT NULL CHECK(amount>0 AND amount<=1000000 AND amount=round(amount,2)),
 method text NOT NULL CHECK(method IN ('Cash','Card','Check','Other')),
 paid_on date NOT NULL,
 reference text CHECK(length(reference)<=200),
 created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 created_by uuid NOT NULL REFERENCES auth.users(id),
 voided_at timestamptz,
 voided_by uuid REFERENCES auth.users(id),
 void_reason text CHECK(length(void_reason)<=200),
 CHECK((voided_at IS NULL AND voided_by IS NULL AND void_reason IS NULL) OR (voided_at IS NOT NULL AND voided_by IS NOT NULL AND nullif(btrim(void_reason),'') IS NOT NULL))
);
ALTER TABLE fortpeck_staff_import.repair_payments ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON fortpeck_staff_import.repair_payments FROM PUBLIC,anon,authenticated;
CREATE INDEX repair_payments_order_idx ON fortpeck_staff_import.repair_payments(source_kind,record_id,paid_on DESC);
CREATE TABLE fortpeck_staff_import.tracs_history_payments (
 source_id text PRIMARY KEY CHECK(length(btrim(source_id))>0),
 work_order_source_id text NOT NULL REFERENCES fortpeck_staff_import.tracs_history_orders(source_id),
 amount numeric NOT NULL CHECK(amount<>0 AND abs(amount)<=1000000 AND amount=round(amount,2)),
 method text NOT NULL CHECK(method IN ('Cash','Card','Check','Card refund')),
 original_method text NOT NULL,
 paid_on date NOT NULL,
 CHECK((method='Cash' AND original_method='Cash Payment' AND amount>0) OR
 (method='Card' AND original_method='Credit Card Payment' AND amount>0) OR
 (method='Check' AND original_method='Check Payment' AND amount>0) OR
 (method='Card refund' AND original_method='Refund Credit Card' AND amount<0))
);
ALTER TABLE fortpeck_staff_import.tracs_history_payments ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON fortpeck_staff_import.tracs_history_payments FROM PUBLIC,anon,authenticated;
CREATE INDEX tracs_history_payment_order_idx ON fortpeck_staff_import.tracs_history_payments(work_order_source_id,paid_on DESC);
CREATE FUNCTION fortpeck_staff_import.assert_repair_payment_order(p_kind text,p_record text)
RETURNS void LANGUAGE plpgsql STABLE SET search_path='' AS $$
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS(SELECT 1 FROM fortpeck_staff_import.staff_access s WHERE s.auth_user_id=auth.uid() AND s.active)
 THEN RAISE EXCEPTION 'Staff access required' USING ERRCODE='42501'; END IF;
 IF p_kind IS NULL OR p_kind NOT IN ('TRACS','Operations') OR p_record IS NULL OR btrim(p_record)='' OR length(p_record)>100
 OR (p_kind='TRACS' AND NOT EXISTS(SELECT 1 FROM fortpeck_staff_import.tracs_history_orders o WHERE o.source_id=p_record))
 OR (p_kind='Operations' AND NOT EXISTS(SELECT 1 FROM fortpeck_staff_import.repair_orders r WHERE r.id::text=p_record))
 THEN RAISE EXCEPTION 'Work order not found' USING ERRCODE='22023'; END IF;
END $$;
REVOKE ALL ON FUNCTION fortpeck_staff_import.assert_repair_payment_order(text,text) FROM PUBLIC,anon,authenticated;
CREATE FUNCTION public.fortpeck_staff_repair_payments_get(p_kind text,p_record text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' STABLE AS $$
DECLARE total_paid numeric; saved_total numeric; legacy_applied numeric; legacy_raw text; entries jsonb; linked_paid numeric:=0; linked_count bigint:=0; linked_entries jsonb:='[]'::jsonb; matched boolean:=false; can_balance boolean:=false;
BEGIN
 PERFORM fortpeck_staff_import.assert_repair_payment_order(p_kind,p_record);
 SELECT coalesce(sum(p.amount) FILTER(WHERE p.voided_at IS NULL),0),
 coalesce(jsonb_agg(jsonb_build_object('id',p.id,'source','Manual','amount',p.amount,'method',p.method,'paid_on',p.paid_on,'reference',p.reference,'voided_at',p.voided_at,'void_reason',p.void_reason) ORDER BY p.paid_on DESC,p.created_at DESC,p.id),'[]'::jsonb)
 INTO total_paid,entries FROM fortpeck_staff_import.repair_payments p WHERE p.source_kind=p_kind AND p.record_id=p_record;
 SELECT e.grand_total INTO saved_total FROM fortpeck_staff_import.repair_edits e WHERE e.source_kind=p_kind AND e.record_id=p_record;
 IF p_kind='TRACS' THEN
 SELECT o.original_values->>'PaymentAppliedAmount' INTO legacy_raw FROM fortpeck_staff_import.tracs_history_orders o WHERE o.source_id=p_record;
 IF legacy_raw ~ '^[+-]?[0-9]{1,18}([.][0-9]{1,8})?$' THEN legacy_applied:=legacy_raw::numeric; END IF;
 SELECT coalesce(sum(p.amount),0),count(*),coalesce(jsonb_agg(jsonb_build_object('id',p.source_id,'source','Historical','amount',p.amount,'method',p.method,'paid_on',p.paid_on) ORDER BY p.paid_on DESC,p.source_id),'[]'::jsonb)
 INTO linked_paid,linked_count,linked_entries FROM fortpeck_staff_import.tracs_history_payments p WHERE p.work_order_source_id=p_record;
 matched:=linked_count>0 AND legacy_applied IS NOT NULL AND linked_paid=legacy_applied;
 END IF;
 can_balance:=saved_total IS NOT NULL AND (p_kind='Operations' OR matched OR (linked_count=0 AND legacy_applied=0));
 RETURN jsonb_build_object('entries',linked_entries||entries,'manual_paid',total_paid,'linked_paid',linked_paid,'linked_count',linked_count,'total_paid',total_paid+linked_paid,'saved_total',saved_total,'balance',CASE WHEN can_balance THEN saved_total-total_paid-linked_paid END,
 'legacy_applied',legacy_applied,'legacy_matched',matched,'balance_basis',CASE WHEN saved_total IS NULL THEN 'No saved calculated total' WHEN p_kind='TRACS' AND NOT can_balance THEN 'Prior applied amount requires reconciliation' WHEN p_kind='TRACS' THEN 'Saved calculated charge lines less linked and manual payments; historical final balance not verified' ELSE 'Saved calculated work order total less manual payments' END);
END $$;
REVOKE ALL ON FUNCTION public.fortpeck_staff_repair_payments_get(text,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.fortpeck_staff_repair_payments_get(text,text) TO authenticated;

CREATE FUNCTION public.fortpeck_staff_repair_payment_add(p_kind text,p_record text,p_id uuid,p_amount numeric,p_method text,p_paid_on date,p_reference text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE entry fortpeck_staff_import.repair_payments; ref text:=nullif(btrim(p_reference),'');
BEGIN
 PERFORM fortpeck_staff_import.assert_repair_payment_order(p_kind,p_record);
 IF p_id IS NULL OR p_amount IS NULL OR p_amount<=0 OR p_amount>1000000 OR p_amount<>round(p_amount,2) OR p_method IS NULL OR p_method NOT IN ('Cash','Card','Check','Other')
 OR p_paid_on IS NULL OR p_paid_on>current_date OR length(coalesce(ref,''))>200 OR coalesce(ref,'') ~ '([0-9][ -]?){12,19}'
 THEN RAISE EXCEPTION 'Invalid payment details; no card or bank numbers allowed' USING ERRCODE='22023'; END IF;
 INSERT INTO fortpeck_staff_import.repair_payments(id,source_kind,record_id,amount,method,paid_on,reference,created_by)
 VALUES(p_id,p_kind,p_record,p_amount,p_method,p_paid_on,ref,auth.uid()) ON CONFLICT(id) DO NOTHING;
 SELECT * INTO entry FROM fortpeck_staff_import.repair_payments p WHERE p.id=p_id;
 IF entry.source_kind IS DISTINCT FROM p_kind OR entry.record_id IS DISTINCT FROM p_record OR entry.amount IS DISTINCT FROM p_amount OR entry.method IS DISTINCT FROM p_method OR entry.paid_on IS DISTINCT FROM p_paid_on OR entry.reference IS DISTINCT FROM ref OR entry.voided_at IS NOT NULL
 THEN RAISE EXCEPTION 'Payment already recorded or changed' USING ERRCODE='40001'; END IF;
 RETURN public.fortpeck_staff_repair_payments_get(p_kind,p_record);
END $$;
REVOKE ALL ON FUNCTION public.fortpeck_staff_repair_payment_add(text,text,uuid,numeric,text,date,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.fortpeck_staff_repair_payment_add(text,text,uuid,numeric,text,date,text) TO authenticated;

CREATE FUNCTION public.fortpeck_staff_repair_payment_void(p_kind text,p_record text,p_id uuid,p_reason text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE reason text:=nullif(btrim(p_reason),'');
BEGIN
 PERFORM fortpeck_staff_import.assert_repair_payment_order(p_kind,p_record);
 IF p_id IS NULL OR reason IS NULL OR length(reason)>200 OR reason ~ '([0-9][ -]?){12,19}' THEN RAISE EXCEPTION 'Enter a brief void reason; no card or bank numbers' USING ERRCODE='22023'; END IF;
 UPDATE fortpeck_staff_import.repair_payments p SET voided_at=clock_timestamp(),voided_by=auth.uid(),void_reason=reason
 WHERE p.id=p_id AND p.source_kind=p_kind AND p.record_id=p_record AND p.voided_at IS NULL;
 IF NOT FOUND THEN RAISE EXCEPTION 'Payment unavailable or already voided' USING ERRCODE='40001'; END IF;
 RETURN public.fortpeck_staff_repair_payments_get(p_kind,p_record);
END $$;
REVOKE ALL ON FUNCTION public.fortpeck_staff_repair_payment_void(text,text,uuid,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.fortpeck_staff_repair_payment_void(text,text,uuid,text) TO authenticated;
NOTIFY pgrst, 'reload schema';
COMMIT;
