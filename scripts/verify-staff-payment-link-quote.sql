BEGIN;
DO $$ BEGIN
 IF has_function_privilege('anon','public.fortpeck_staff_payment_link_quote(text,text)','EXECUTE') THEN RAISE EXCEPTION 'Anon quote granted'; END IF;
 PERFORM set_config('fortpeck.test_uid',(SELECT auth_user_id::text FROM fortpeck_staff_import.staff_access WHERE active LIMIT 1),true);
 PERFORM set_config('request.jwt.claim.sub',gen_random_uuid()::text,true);
END $$;
INSERT INTO fortpeck_staff_import.customers(source_id,customer_name) VALUES('syn-link-c','Synthetic');
INSERT INTO fortpeck_staff_import.vehicles(source_id,customer_source_id,make) VALUES('syn-link-v','syn-link-c','Synthetic');
INSERT INTO fortpeck_staff_import.repair_orders(id,work_order_number,customer_source_id,vehicle_source_id,description)
VALUES('b0000000-0000-4000-8000-000000000001','SYN-LINK','syn-link-c','syn-link-v','Synthetic');
SET LOCAL ROLE authenticated;
DO $$ DECLARE q jsonb; d jsonb; BEGIN
 BEGIN PERFORM public.fortpeck_staff_payment_link_quote('Operations','b0000000-0000-4000-8000-000000000001'); RAISE EXCEPTION 'Nonstaff quote allowed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM set_config('request.jwt.claim.sub',current_setting('fortpeck.test_uid'),true);
 BEGIN PERFORM public.fortpeck_staff_payment_link_quote('Operations','b0000000-0000-4000-8000-000000000001'); RAISE EXCEPTION 'Unsaved invoice allowed'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 d:=public.fortpeck_staff_repair_editor_get('Operations','b0000000-0000-4000-8000-000000000001')||'{"document_status":"Invoice","lines":[{"type":"Labor","item":"SYN","description":"Synthetic","qty":1,"rate":100.25}]}';
 PERFORM public.fortpeck_staff_repair_editor_save('Operations','b0000000-0000-4000-8000-000000000001',NULL,d);
 PERFORM public.fortpeck_staff_repair_payment_add('Operations','b0000000-0000-4000-8000-000000000001','b0000000-0000-4000-8000-000000000002',25,'Cash',current_date,NULL);
 q:=public.fortpeck_staff_payment_link_quote('Operations','b0000000-0000-4000-8000-000000000001');
 IF (q->>'amount_cents')::integer<>7525 OR q->>'currency'<>'USD' THEN RAISE EXCEPTION 'Exact saved balance wrong'; END IF;
 PERFORM public.fortpeck_staff_repair_payment_add('Operations','b0000000-0000-4000-8000-000000000001','b0000000-0000-4000-8000-000000000003',75.25,'Cash',current_date,NULL);
 BEGIN PERFORM public.fortpeck_staff_payment_link_quote('Operations','b0000000-0000-4000-8000-000000000001'); RAISE EXCEPTION 'Paid invoice allowed'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
END $$;
RESET ROLE;
SELECT 'Staff-only saved invoice quote and exact outstanding cents verified' AS result;
ROLLBACK;
