-- Clean owner-controlled Supabase project only, after all four reviewed migrations
-- and one genuine staff Auth UID allowlisted. No real data should be loaded yet.
-- Synthetic records and temporary claims are local to this transaction; rollback.
-- Never use as substitute for signed-in browser/Data API checks.
BEGIN;
DO $$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM fortpeck_staff_import.staff_access WHERE active) THEN RAISE EXCEPTION 'Allowlist one verified owner Auth identity first'; END IF;
 IF has_function_privilege('anon','public.fortpeck_staff_import_search(text)','EXECUTE')
 OR has_function_privilege('anon','public.fortpeck_staff_active_impounds()','EXECUTE')
 OR has_function_privilege('anon','public.fortpeck_staff_save_customer(text,timestamptz,text,text,text,text,text,text,text,boolean)','EXECUTE')
 OR has_function_privilege('anon','public.fortpeck_staff_save_vehicle(text,timestamptz,text,text,text,text,text,text,text,text,text,text,numeric,boolean)','EXECUTE')
 OR has_function_privilege('anon','public.fortpeck_staff_save_impound(text,timestamptz,jsonb)','EXECUTE')
 OR has_function_privilege('anon','public.fortpeck_staff_repair_orders()','EXECUTE')
 OR has_function_privilege('anon','public.fortpeck_staff_save_repair_order(uuid,timestamptz,text,text,text,text,text)','EXECUTE')
 THEN RAISE EXCEPTION 'Unexpected anon RPC grant'; END IF;
 IF has_schema_privilege('authenticated','fortpeck_staff_import','USAGE')
 OR has_table_privilege('authenticated','fortpeck_staff_import.customers','SELECT')
 OR has_table_privilege('authenticated','fortpeck_staff_import.active_impounds','SELECT')
 OR has_table_privilege('authenticated','fortpeck_staff_import.repair_orders','SELECT')
 OR has_table_privilege('authenticated','fortpeck_staff_import.staff_access','INSERT')
 THEN RAISE EXCEPTION 'Unexpected direct data or membership grant'; END IF;
END $$;
SELECT set_config('fortpeck.test_uid',(SELECT auth_user_id::text FROM fortpeck_staff_import.staff_access WHERE active LIMIT 1),true);
INSERT INTO fortpeck_staff_import.active_impounds(source_call_id,original_values,current_values)
SELECT 'SYNTHETIC-TEST',a,a FROM (SELECT '["SYNTHETIC-TEST","","","Synthetic","Fixture","","","09/08/2026","3","$12.50","$2.50","","","Original"]'::jsonb a) q;
SELECT set_config('request.jwt.claim.sub',gen_random_uuid()::text,true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
 BEGIN PERFORM * FROM public.fortpeck_staff_import_search('Synthetic'); RAISE EXCEPTION 'Nonstaff customer lookup succeeded'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM * FROM public.fortpeck_staff_active_impounds(); RAISE EXCEPTION 'Nonstaff impounds lookup succeeded'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM * FROM public.fortpeck_staff_repair_orders(); RAISE EXCEPTION 'Nonstaff work order lookup succeeded'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM public.fortpeck_staff_save_customer(NULL,NULL,'Denied',NULL,NULL,NULL,NULL,NULL,NULL,true); RAISE EXCEPTION 'Nonstaff edit succeeded'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
SELECT set_config('request.jwt.claim.sub',current_setting('fortpeck.test_uid'),true);
DO $$ DECLARE cid text; vid text; orderid uuid; ver timestamptz; i jsonb; BEGIN
 cid:=public.fortpeck_staff_save_customer(NULL,NULL,'Synthetic','Verification',NULL,NULL,NULL,NULL,NULL,true);
 vid:=public.fortpeck_staff_save_vehicle(NULL,NULL,cid,'SYNTHETIC-VERIFY-VIN','2026','Fixture','Truck',NULL,NULL,NULL,NULL,NULL,12.75,true);
 IF (SELECT mileage FROM public.fortpeck_staff_import_search('SYNTHETIC-VERIFY-VIN')) IS DISTINCT FROM 12.75 THEN RAISE EXCEPTION 'Mileage verification failed'; END IF;
 SELECT customer_updated_at INTO ver FROM public.fortpeck_staff_import_search('SYNTHETIC-VERIFY-VIN');
 PERFORM public.fortpeck_staff_save_customer(cid,ver,'Synthetic','Updated',NULL,NULL,NULL,NULL,NULL,true);
 IF (SELECT last_name FROM public.fortpeck_staff_import_search('SYNTHETIC-VERIFY-VIN')) IS DISTINCT FROM 'Updated' THEN RAISE EXCEPTION 'Customer edit failed'; END IF;
 orderid:=public.fortpeck_staff_save_repair_order(NULL,NULL,cid,vid,'Synthetic inspection',NULL,'estimate');
 SELECT updated_at INTO ver FROM public.fortpeck_staff_repair_orders() WHERE id=orderid;
 PERFORM public.fortpeck_staff_save_repair_order(orderid,ver,cid,vid,'Synthetic inspection revised',NULL,'in_progress');
 IF (SELECT status FROM public.fortpeck_staff_repair_orders() WHERE id=orderid) IS DISTINCT FROM 'in_progress' THEN RAISE EXCEPTION 'Repair edit failed'; END IF;
 SELECT current_values,updated_at INTO i,ver FROM public.fortpeck_staff_active_impounds() WHERE source_call_id='SYNTHETIC-TEST';
 PERFORM public.fortpeck_staff_save_impound('SYNTHETIC-TEST',ver,jsonb_set(i,'{13}','"Edited"'));
 IF (SELECT current_values->>13 FROM public.fortpeck_staff_active_impounds() WHERE source_call_id='SYNTHETIC-TEST') IS DISTINCT FROM 'Edited' THEN RAISE EXCEPTION 'Impound edit failed'; END IF;
END $$;
RESET ROLE;
DO $$ BEGIN IF (SELECT original_values->>13 FROM fortpeck_staff_import.active_impounds WHERE source_call_id='SYNTHETIC-TEST') IS DISTINCT FROM 'Original' THEN RAISE EXCEPTION 'Original changed'; END IF; END $$;
SELECT 'Private staff synthetic database checks passed; rolling back' AS result;
ROLLBACK;
