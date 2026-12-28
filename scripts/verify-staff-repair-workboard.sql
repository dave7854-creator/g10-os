-- Run only on the owner-controlled Operations database. No customer data returned or changed.
BEGIN;
DO $$ BEGIN
 IF has_function_privilege('anon','public.fortpeck_staff_repair_workboard(text,text,text,boolean,integer,integer)','EXECUTE') THEN RAISE EXCEPTION 'Anon workboard granted'; END IF;
 PERFORM set_config('fortpeck.test_uid',(SELECT auth_user_id::text FROM fortpeck_staff_import.staff_access WHERE active LIMIT 1),true);
 PERFORM set_config('fortpeck.test_count',((SELECT count(*) FROM fortpeck_staff_import.tracs_history_orders)+(SELECT count(*) FROM fortpeck_staff_import.repair_orders))::text,true);
 -- Reconcile verified archive counts and any newly created Operations rows.
 IF (SELECT count(*) FROM fortpeck_staff_import.tracs_history_orders)<>2072 OR
 (SELECT count(*) FROM fortpeck_staff_import.tracs_history_orders WHERE source_status='Invoice')<>1375 OR
 (SELECT count(*) FROM fortpeck_staff_import.tracs_history_orders WHERE source_status='Canceled')<>648 OR
 (SELECT count(*) FROM fortpeck_staff_import.tracs_history_orders WHERE source_status='Repair Order')<>49 OR
 (SELECT count(*) FROM fortpeck_staff_import.tracs_history_orders WHERE source_status='Repair Order' AND lower(btrim(coalesce(original_values->>'WorkComplete','')))='true' AND nullif(btrim(original_values->>'CompletedOn'),'') IS NOT NULL)<>26
 THEN RAISE EXCEPTION 'Verified archive baseline changed, recheck mapping'; END IF;
 PERFORM set_config('fortpeck.expected_estimates',(SELECT count(*)::text FROM fortpeck_staff_import.repair_orders WHERE status='estimate'),true);
 PERFORM set_config('fortpeck.expected_repair',(SELECT (23+count(*))::text FROM fortpeck_staff_import.repair_orders WHERE status IN ('approved','in_progress','waiting_parts')),true);
 PERFORM set_config('fortpeck.expected_completed',(SELECT (26+count(*))::text FROM fortpeck_staff_import.repair_orders WHERE status='completed'),true);
 PERFORM set_config('fortpeck.expected_invoices','1375',true);
 PERFORM set_config('fortpeck.expected_canceled',(SELECT (648+count(*))::text FROM fortpeck_staff_import.repair_orders WHERE status='cancelled'),true);
 PERFORM set_config('request.jwt.claim.sub',gen_random_uuid()::text,true);
END $$;
SET LOCAL ROLE authenticated;
DO $$ DECLARE category text; page_total bigint; combined_total bigint:=0; BEGIN
 BEGIN PERFORM * FROM public.fortpeck_staff_repair_workboard('all','','created',true,0,25); RAISE EXCEPTION 'Nonstaff board allowed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM set_config('request.jwt.claim.sub',current_setting('fortpeck.test_uid'),true);
 IF (SELECT total_count FROM public.fortpeck_staff_repair_workboard('all','','created',true,0,25) LIMIT 1)<>current_setting('fortpeck.test_count')::bigint THEN RAISE EXCEPTION 'All count mismatch'; END IF;
 IF EXISTS(SELECT source_kind,record_id FROM public.fortpeck_staff_repair_workboard('all','','created',true,0,25) INTERSECT SELECT source_kind,record_id FROM public.fortpeck_staff_repair_workboard('all','','created',true,25,25)) THEN RAISE EXCEPTION 'Page overlap'; END IF;
 FOR category IN SELECT unnest(ARRAY['estimates','repair','completed','invoices','canceled']) LOOP
 SELECT coalesce(max(total_count),0) INTO page_total FROM public.fortpeck_staff_repair_workboard(category,'','created',true,0,25);
 IF page_total<>current_setting('fortpeck.expected_'||category)::bigint THEN RAISE EXCEPTION 'Status count mismatch: %',category; END IF;
 combined_total:=combined_total+page_total;
 END LOOP;
 IF combined_total>current_setting('fortpeck.test_count')::bigint THEN RAISE EXCEPTION 'Status categories overlap'; END IF;
 BEGIN PERFORM * FROM public.fortpeck_staff_repair_workboard('unknown','','created',true,0,25); RAISE EXCEPTION 'Invalid filter accepted'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN PERFORM * FROM public.fortpeck_staff_repair_workboard('all','','created',true,0,51); RAISE EXCEPTION 'Unbounded page accepted'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 IF EXISTS(SELECT 1 FROM public.fortpeck_staff_repair_workboard('all','synthetic-absent-'||gen_random_uuid()::text,'created',true,0,25)) THEN RAISE EXCEPTION 'Search mismatch'; END IF;
END $$;
RESET ROLE;
SELECT 'Staff workboard security, filters, search and page checks passed' AS result;
ROLLBACK;
