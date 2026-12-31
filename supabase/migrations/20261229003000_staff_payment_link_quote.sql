BEGIN;
-- Draft/sandbox only. Live processing requires verified reconciliation and stale-link invalidation.
CREATE FUNCTION public.fortpeck_staff_payment_link_quote(p_kind text,p_record text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' STABLE AS $$
DECLARE e fortpeck_staff_import.repair_edits; summary jsonb; order_number text; due numeric;
BEGIN
 PERFORM fortpeck_staff_import.assert_repair_payment_order(p_kind,p_record);
 IF p_kind<>'Operations' THEN RAISE EXCEPTION 'Historical final invoice amount has not been verified for online collection' USING ERRCODE='22023'; END IF;
 SELECT * INTO e FROM fortpeck_staff_import.repair_edits x WHERE x.source_kind=p_kind AND x.record_id=p_record;
 IF e.record_id IS NULL OR e.document_status<>'Invoice' THEN RAISE EXCEPTION 'Save a current invoice before preparing payment' USING ERRCODE='22023'; END IF;
 summary:=public.fortpeck_staff_repair_payments_get(p_kind,p_record);
 due:=(summary->>'balance')::numeric;
 IF due IS NULL OR due<=0 OR due>1000000 OR due<>round(due,2) THEN RAISE EXCEPTION 'No positive exact saved balance available' USING ERRCODE='22023'; END IF;
 SELECT r.work_order_number INTO order_number FROM fortpeck_staff_import.repair_orders r WHERE r.id::text=p_record;
 RETURN jsonb_build_object('amount_cents',(due*100)::bigint,'currency','USD','work_order_number',order_number,'revision',e.updated_at,'balance',due);
END $$;
REVOKE ALL ON FUNCTION public.fortpeck_staff_payment_link_quote(text,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.fortpeck_staff_payment_link_quote(text,text) TO authenticated;
COMMIT;
