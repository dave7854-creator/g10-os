-- Synthetic rollback only; no provider API or real link creation.
BEGIN;
DO $$ BEGIN
 IF has_function_privilege('authenticated','public.fortpeck_square_resolve_service(uuid,uuid,text,text,bigint,text,timestamptz,text)','EXECUTE')
 OR has_function_privilege('anon','public.fortpeck_staff_square_link_state(text)','EXECUTE') THEN RAISE EXCEPTION 'Provider state privileges leaked'; END IF;
 PERFORM set_config('fortpeck.test_uid',(SELECT auth_user_id::text FROM fortpeck_staff_import.staff_access WHERE active LIMIT 1),true);
END $$;
INSERT INTO fortpeck_staff_import.customers(source_id,customer_name) VALUES('syn-square-c','Synthetic');
INSERT INTO fortpeck_staff_import.vehicles(source_id,customer_source_id,make) VALUES('syn-square-v','syn-square-c','Synthetic');
INSERT INTO fortpeck_staff_import.repair_orders(id,work_order_number,customer_source_id,vehicle_source_id,description)
VALUES('b0000000-0000-4000-8000-000000000011','SYN-SQUARE-LINK','syn-square-c','syn-square-v','Synthetic');
SELECT set_config('request.jwt.claim.sub',current_setting('fortpeck.test_uid'),true);
SET LOCAL ROLE authenticated;
DO $$ DECLARE d jsonb; q jsonb; BEGIN
 d:=public.fortpeck_staff_repair_editor_get('Operations','b0000000-0000-4000-8000-000000000011')||'{"document_status":"Invoice","lines":[{"type":"Labor","item":"SYN","description":"Synthetic","qty":1,"rate":100}]}';
 PERFORM public.fortpeck_staff_repair_editor_save('Operations','b0000000-0000-4000-8000-000000000011',NULL,d);
 q:=public.fortpeck_staff_payment_link_quote('Operations','b0000000-0000-4000-8000-000000000011');
 PERFORM set_config('fortpeck.test_revision',q->>'revision',true);
END $$;
RESET ROLE;
SET LOCAL ROLE service_role;
DO $$ DECLARE a uuid:=current_setting('fortpeck.test_uid')::uuid; l jsonb; m jsonb; BEGIN
 l:=public.fortpeck_square_reserve_service(a,'b0000000-0000-4000-8000-000000000011',10000,current_setting('fortpeck.test_revision')::timestamptz,'SYN-LOCATION');
 m:=public.fortpeck_square_reserve_service(a,'b0000000-0000-4000-8000-000000000011',10000,current_setting('fortpeck.test_revision')::timestamptz,'SYN-LOCATION');
 IF m->>'id'<>l->>'id' THEN RAISE EXCEPTION 'Multiple open reservations'; END IF;
 PERFORM set_config('fortpeck.test_link_id',l->>'id',true);
 PERFORM public.fortpeck_square_attach_service(a,(l->>'id')::uuid,'SYN-LINK','SYN-ORDER','https://square.link/u/SYNTHETIC');
END $$;
RESET ROLE;
SET LOCAL ROLE authenticated;
DO $$ DECLARE d jsonb; BEGIN
 BEGIN PERFORM public.fortpeck_staff_repair_payment_add('Operations','b0000000-0000-4000-8000-000000000011','b0000000-0000-4000-8000-000000000012',25,'Cash',current_date,NULL); RAISE EXCEPTION 'Alternate payment allowed while link open'; EXCEPTION WHEN object_not_in_prerequisite_state THEN NULL; END;
 d:=public.fortpeck_staff_repair_editor_get('Operations','b0000000-0000-4000-8000-000000000011');
 BEGIN PERFORM public.fortpeck_staff_repair_editor_save('Operations','b0000000-0000-4000-8000-000000000011',(d->>'updated_at')::timestamptz,d); RAISE EXCEPTION 'Invoice edit allowed while link open'; EXCEPTION WHEN object_not_in_prerequisite_state THEN NULL; END;
END $$;
RESET ROLE;
SET LOCAL ROLE service_role;
DO $$ DECLARE a uuid:=current_setting('fortpeck.test_uid')::uuid; lid uuid:=current_setting('fortpeck.test_link_id')::uuid; BEGIN
 BEGIN PERFORM public.fortpeck_square_resolve_service(a,lid,'paid','SYN-PAYMENT',9999,'Card','2026-12-29T00:15:00Z'::timestamptz,'America/Denver'); RAISE EXCEPTION 'Wrong amount accepted'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 PERFORM public.fortpeck_square_resolve_service(a,lid,'paid','SYN-PAYMENT',10000,'Card','2026-12-29T00:15:00Z'::timestamptz,'America/Denver');
 PERFORM public.fortpeck_square_resolve_service(a,lid,'paid','SYN-PAYMENT',10000,'Card','2026-12-29T00:15:00Z'::timestamptz,'America/Denver');
END $$;
RESET ROLE;
SET LOCAL ROLE authenticated;
DO $$ DECLARE s jsonb; BEGIN
 s:=public.fortpeck_staff_repair_payments_get('Operations','b0000000-0000-4000-8000-000000000011');
 IF (s->'entries'->0->>'paid_on') IS DISTINCT FROM '2026-12-28' THEN RAISE EXCEPTION 'Incorrect shop-local payment date'; END IF;
 IF (s->>'total_paid')::numeric<>100 OR (s->>'balance')::numeric<>0 OR jsonb_array_length(s->'entries')<>1 THEN RAISE EXCEPTION 'Provider payment duplicated or balance incorrect'; END IF;
 BEGIN PERFORM public.fortpeck_staff_repair_payment_void('Operations','b0000000-0000-4000-8000-000000000011',current_setting('fortpeck.test_link_id')::uuid,'Synthetic'); RAISE EXCEPTION 'Provider receipt void allowed'; EXCEPTION WHEN object_not_in_prerequisite_state THEN NULL; END;
END $$;
RESET ROLE;
DO $$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM fortpeck_staff_import.square_repair_links WHERE id=current_setting('fortpeck.test_link_id')::uuid AND provider_created_at='2026-12-29T00:15:00Z'::timestamptz AND provider_location_timezone='America/Denver') THEN RAISE EXCEPTION 'Provider instant or timezone not preserved'; END IF;
END $$;
SELECT 'Single live reservation, balance locks, amount check, idempotent provider reconciliation and void guard verified' AS result;
ROLLBACK;
