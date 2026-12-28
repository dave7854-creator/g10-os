-- Rollback-only synthetic data; no real customer rows or sequence increment.
BEGIN;
DO $$ BEGIN
 IF has_table_privilege('anon','fortpeck_staff_import.repair_edits','SELECT') OR has_table_privilege('authenticated','fortpeck_staff_import.repair_edits','UPDATE') THEN RAISE EXCEPTION 'Direct overlay privileges granted'; END IF;
 IF has_function_privilege('anon','public.fortpeck_staff_repair_editor_get(text,text)','EXECUTE') OR has_function_privilege('anon','public.fortpeck_staff_repair_editor_save(text,text,timestamptz,jsonb)','EXECUTE') THEN RAISE EXCEPTION 'Anon editor allowed'; END IF;
 PERFORM set_config('fortpeck.test_uid',(SELECT auth_user_id::text FROM fortpeck_staff_import.staff_access WHERE active LIMIT 1),true);
 PERFORM set_config('request.jwt.claim.sub',gen_random_uuid()::text,true);
END $$;
INSERT INTO fortpeck_staff_import.customers(source_id,customer_name) VALUES('synthetic-repair-editor-c','Synthetic repair test');
INSERT INTO fortpeck_staff_import.vehicles(source_id,customer_source_id,make) VALUES('synthetic-repair-editor-v','synthetic-repair-editor-c','Synthetic');
INSERT INTO fortpeck_staff_import.tracs_history_orders(source_id,customer_source_id,vehicle_source_id,work_order_number,source_status,source_created_on,original_values)
VALUES('99999999999999991','synthetic-repair-editor-c','synthetic-repair-editor-v','SYNTH-EDITOR','Repair Order','1/1/2020 1:00:00 PM','{"OdometerIn":"100","OdometerOut":"101","Note":"Synthetic","WorkComplete":"False"}');
INSERT INTO fortpeck_staff_import.tracs_history_lines(source_id,work_order_source_id,original_values)
VALUES('99999999999999992','99999999999999991','{"ItemType":"Labor","ItemCode":"SYNTH","Description":"Synthetic charge","Qty":"2","UnitPrice":"100","Total":"180","Note":"discount"}'),
 ('99999999999999993','99999999999999991','{"ItemType":"Charge","ItemCode":"CREDIT","Description":"Synthetic credit","Qty":"1","UnitPrice":"-10","Total":"-10","ParentId":"99999999999999992"}');
SET LOCAL ROLE authenticated;
DO $$ DECLARE d jsonb; saved jsonb; wrong jsonb; BEGIN
 BEGIN PERFORM public.fortpeck_staff_repair_editor_get('TRACS','99999999999999991'); RAISE EXCEPTION 'Nonstaff read succeeded'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM public.fortpeck_staff_repair_editor_save('TRACS','99999999999999991',NULL,'{}'); RAISE EXCEPTION 'Nonstaff write succeeded'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM set_config('request.jwt.claim.sub',current_setting('fortpeck.test_uid'),true);
 d:=public.fortpeck_staff_repair_editor_get('TRACS','99999999999999991');
 IF (d->'lines'->0->>'total')::numeric<>180 OR (d->>'odometer_in')::numeric<>100 THEN RAISE EXCEPTION 'Historic fields not preserved'; END IF;
 d:=d||'{"document_status":"Repair Order","stage":"Completed","shop_percent":5}';
 IF NOT (d->>'hierarchy_review_required')::boolean THEN RAISE EXCEPTION 'Hierarchy not identified'; END IF;
 BEGIN PERFORM public.fortpeck_staff_repair_editor_save('TRACS','99999999999999991',NULL,d); RAISE EXCEPTION 'Unreviewed hierarchy saved'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 d:=d||'{"reviewed_hierarchy":true}';
 saved:=public.fortpeck_staff_repair_editor_save('TRACS','99999999999999991',NULL,d);
 IF (saved->>'labor_total')::numeric<>180 OR (saved->>'shop_total')::numeric<>9 OR (saved->>'grand_total')::numeric<>179 THEN RAISE EXCEPTION 'Original discount or shop basis not preserved'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.fortpeck_staff_repair_workboard('completed','SYNTH-EDITOR','created',true,0,25) WHERE total::numeric=179) THEN RAISE EXCEPTION 'Board overlay not reflected'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.fortpeck_staff_vehicle_history_amounts('synthetic-repair-editor-v',0,25) WHERE total::numeric=179) THEN RAISE EXCEPTION 'Vehicle history overlay not reflected'; END IF;
 BEGIN PERFORM public.fortpeck_staff_repair_editor_save('TRACS','99999999999999991',NULL,d); RAISE EXCEPTION 'Stale edit accepted'; EXCEPTION WHEN serialization_failure THEN NULL; END;
 d:=jsonb_set(saved,'{lines,0,rate}','110')||'{"reviewed_hierarchy":true}';
 saved:=public.fortpeck_staff_repair_editor_save('TRACS','99999999999999991',(saved->>'updated_at')::timestamptz,d);
 IF (saved->>'labor_total')::numeric<>220 OR (saved->>'grand_total')::numeric<>221 THEN RAISE EXCEPTION 'Changed rate not recalculated'; END IF;
END $$;
RESET ROLE;
DO $$ BEGIN
 IF (SELECT original_values->>'Total' FROM fortpeck_staff_import.tracs_history_lines WHERE source_id='99999999999999992')<>'180' THEN RAISE EXCEPTION 'Archive modified'; END IF;
END $$;
SELECT 'Synthetic repair overlay, original pricing, edit conflict and workboard verified' AS result;
ROLLBACK;
