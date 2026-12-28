-- Rollback-only, synthetic customer/orders and payment identifiers. No actual payments or sequences.
BEGIN;
DO $$ BEGIN
 IF has_function_privilege('anon','public.fortpeck_staff_repair_payments_get(text,text)','EXECUTE')
 OR has_function_privilege('anon','public.fortpeck_staff_repair_payment_add(text,text,uuid,numeric,text,date,text)','EXECUTE')
 OR has_table_privilege('authenticated','fortpeck_staff_import.repair_payments','SELECT')
 OR has_table_privilege('authenticated','fortpeck_staff_import.tracs_history_payments','UPDATE') THEN RAISE EXCEPTION 'Payment privilege leak'; END IF;
 PERFORM set_config('fortpeck.test_uid',(SELECT auth_user_id::text FROM fortpeck_staff_import.staff_access WHERE active LIMIT 1),true);
 PERFORM set_config('request.jwt.claim.sub',gen_random_uuid()::text,true);
END $$;
INSERT INTO fortpeck_staff_import.customers(source_id,customer_name) VALUES('syn-payment-c','Synthetic payment test');
INSERT INTO fortpeck_staff_import.vehicles(source_id,customer_source_id,make) VALUES('syn-payment-v','syn-payment-c','Synthetic');
INSERT INTO fortpeck_staff_import.tracs_history_orders(source_id,customer_source_id,vehicle_source_id,work_order_number,source_status,source_created_on,original_values) VALUES
 ('99999999999999881','syn-payment-c','syn-payment-v','SYN-PAYMENT-1','Invoice','1/1/2020 1:00:00 PM','{"PaymentAppliedAmount":"90"}'),
 ('99999999999999882','syn-payment-c','syn-payment-v','SYN-PAYMENT-2','Invoice','1/1/2020 1:00:00 PM','{"PaymentAppliedAmount":"30"}');
INSERT INTO fortpeck_staff_import.tracs_history_payments(source_id,work_order_source_id,amount,method,original_method,paid_on) VALUES
 ('syn-assoc-1','99999999999999881',100,'Card','Credit Card Payment',date '2020-01-01'),
 ('syn-assoc-2','99999999999999881',-10,'Card refund','Refund Credit Card',date '2020-01-02');
SET LOCAL ROLE authenticated;
DO $$ DECLARE d jsonb; r jsonb; BEGIN
 BEGIN PERFORM public.fortpeck_staff_repair_payments_get('TRACS','99999999999999881'); RAISE EXCEPTION 'Nonstaff read permitted'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM set_config('request.jwt.claim.sub',current_setting('fortpeck.test_uid'),true);
 r:=public.fortpeck_staff_repair_payments_get('TRACS','99999999999999881');
 IF (r->>'total_paid')::numeric<>90 OR NOT (r->>'legacy_matched')::boolean OR r->>'balance' IS NOT NULL THEN RAISE EXCEPTION 'Historical refund or unknown balance mismatch'; END IF;
 d:=public.fortpeck_staff_repair_editor_get('TRACS','99999999999999881')||'{"lines":[{"type":"Labor","item":"SYN","description":"Synthetic","qty":2,"rate":100}]}';
 PERFORM public.fortpeck_staff_repair_editor_save('TRACS','99999999999999881',NULL,d);
 r:=public.fortpeck_staff_repair_payment_add('TRACS','99999999999999881','a0000000-0000-4000-8000-000000000091',25,'Cash',date '2020-01-03','Synthetic');
 IF (r->>'total_paid')::numeric<>115 OR (r->>'balance')::numeric<>85 OR (r->>'manual_paid')::numeric<>25 THEN RAISE EXCEPTION 'Manual/historical total mismatch'; END IF;
 r:=public.fortpeck_staff_repair_payment_add('TRACS','99999999999999881','a0000000-0000-4000-8000-000000000091',25,'Cash',date '2020-01-03','Synthetic');
 IF (r->>'total_paid')::numeric<>115 THEN RAISE EXCEPTION 'Duplicate request added payment twice'; END IF;
 BEGIN PERFORM public.fortpeck_staff_repair_payment_add('TRACS','99999999999999882','a0000000-0000-4000-8000-000000000091',25,'Cash',date '2020-01-03','Synthetic'); RAISE EXCEPTION 'Duplicate cross order payment accepted'; EXCEPTION WHEN serialization_failure THEN NULL; END;
 r:=public.fortpeck_staff_repair_payment_void('TRACS','99999999999999881','a0000000-0000-4000-8000-000000000091','Synthetic void');
 IF (r->>'total_paid')::numeric<>90 OR (r->>'balance')::numeric<>110 OR jsonb_array_length(r->'entries')<>3 THEN RAISE EXCEPTION 'Void lost history or changed wrong totals'; END IF;
 d:=public.fortpeck_staff_repair_editor_get('TRACS','99999999999999882')||'{"lines":[{"type":"Labor","item":"SYN","description":"Synthetic","qty":2,"rate":100}]}';
 PERFORM public.fortpeck_staff_repair_editor_save('TRACS','99999999999999882',NULL,d);
 r:=public.fortpeck_staff_repair_payments_get('TRACS','99999999999999882');
 IF r->>'balance' IS NOT NULL OR (r->>'legacy_applied')::numeric<>30 OR (r->>'total_paid')::numeric<>0 THEN RAISE EXCEPTION 'Unmatched original payment incorrectly counted or balanced'; END IF;
END $$;
RESET ROLE;
DO $$ BEGIN
 IF (SELECT original_values->>'PaymentAppliedAmount' FROM fortpeck_staff_import.tracs_history_orders WHERE source_id='99999999999999881')<>'90' THEN RAISE EXCEPTION 'Original payment field changed'; END IF;
END $$;
SELECT 'Staff payment access, imported refund, manual payment, duplicate prevention, void and reconciliation verified' AS result;
ROLLBACK;
