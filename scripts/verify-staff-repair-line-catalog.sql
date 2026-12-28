-- Rollback-only synthetic tests, no customer data or sequence changes.
BEGIN;
DO $$ BEGIN
 IF has_function_privilege('anon','public.fortpeck_staff_repair_catalog_search(text,text,text)','EXECUTE') OR has_function_privilege('authenticated','public.fortpeck_staff_repair_editor_save_financial_base(text,text,timestamptz,jsonb)','EXECUTE') OR has_table_privilege('authenticated','fortpeck_staff_import.repair_line_catalog','SELECT') THEN RAISE EXCEPTION 'Catalog or financial base access leaked'; END IF;
 PERFORM set_config('fortpeck.test_uid',(SELECT auth_user_id::text FROM fortpeck_staff_import.staff_access WHERE active LIMIT 1),true);
 PERFORM set_config('request.jwt.claim.sub',gen_random_uuid()::text,true);
END $$;
INSERT INTO fortpeck_staff_import.customers(source_id,customer_name) VALUES('synthetic-line-cat-c','Synthetic catalog test');
INSERT INTO fortpeck_staff_import.vehicles(source_id,customer_source_id,year,make,model,engine,"trim") VALUES
 ('synthetic-line-cat-v1','synthetic-line-cat-c','2026','Synthetic','Test','Engine A','Trim A'),
 ('synthetic-line-cat-v2','synthetic-line-cat-c','2026','Synthetic','Test','Engine A','Trim A'),
 ('synthetic-line-cat-v3','synthetic-line-cat-c','2026','Synthetic','Test','Engine B','Trim A');
INSERT INTO fortpeck_staff_import.repair_orders(id,work_order_number,customer_source_id,vehicle_source_id,description)
VALUES('a0000000-0000-4000-8000-000000000001','SYN-CATALOG-TEST','synthetic-line-cat-c','synthetic-line-cat-v1','Synthetic test');
SET LOCAL ROLE authenticated;
DO $$ DECLARE d jsonb; r jsonb; n bigint; BEGIN
 BEGIN PERFORM * FROM public.fortpeck_staff_repair_catalog_search('Part',NULL,''); RAISE EXCEPTION 'Nonstaff catalog access'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM set_config('request.jwt.claim.sub',current_setting('fortpeck.test_uid'),true);
 d:=public.fortpeck_staff_repair_editor_get('Operations','a0000000-0000-4000-8000-000000000001');
 d:=d||'{"lines":[{"type":"Labor","item":"SYN-CAT-JOB","description":"Synthetic labor","qty":2.5,"rate":100,"guide_provider":"Manual","guide_reference":"SYN-CAT-REF","book_hours":2,"save_to_catalog":true},{"type":"Part","item":"SYN-CAT-PART","description":"Synthetic part","qty":1,"rate":25,"supplier":"NAPA PROLink","supplier_cost":15,"save_to_catalog":true}]}';
 r:=public.fortpeck_staff_repair_editor_save('Operations','a0000000-0000-4000-8000-000000000001',NULL,d);
 IF (r->>'grand_total')::numeric<>275 OR (r->'lines'->1->>'supplier_cost')::numeric<>15 OR (r->'lines'->0->>'book_hours')::numeric<>2 THEN RAISE EXCEPTION 'Finance or metadata mismatch'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.fortpeck_staff_repair_catalog_search('Part',NULL,'SYN-CAT-PART') WHERE last_rate=25 AND supplier_cost=15) THEN RAISE EXCEPTION 'Part reuse unavailable'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.fortpeck_staff_repair_catalog_search('Labor','synthetic-line-cat-v2','SYN-CAT-REF') WHERE book_hours=2 AND last_qty=2.5) THEN RAISE EXCEPTION 'Matching vehicle labor reuse unavailable'; END IF;
 IF EXISTS(SELECT 1 FROM public.fortpeck_staff_repair_catalog_search('Labor','synthetic-line-cat-v3','SYN-CAT-REF')) THEN RAISE EXCEPTION 'Labor reused for different engine'; END IF;
 d:=jsonb_set(r,'{lines,1,rate}','30');
 d:=jsonb_set(d,'{lines,1,save_to_catalog}','true');
 d:=jsonb_set(d,'{lines,1,supplier}','"napa prolink"');
 r:=public.fortpeck_staff_repair_editor_save('Operations','a0000000-0000-4000-8000-000000000001',(r->>'updated_at')::timestamptz,d);
 SELECT count(*) INTO n FROM public.fortpeck_staff_repair_catalog_search('Part',NULL,'SYN-CAT-PART');
 IF n<>1 OR NOT EXISTS(SELECT 1 FROM public.fortpeck_staff_repair_catalog_search('Part',NULL,'SYN-CAT-PART') WHERE last_rate=30) THEN RAISE EXCEPTION 'Catalog dedupe or explicit update failed'; END IF;
 d:=jsonb_set(r,'{lines,1,supplier_cost}','-1');
 BEGIN PERFORM public.fortpeck_staff_repair_editor_save('Operations','a0000000-0000-4000-8000-000000000001',(r->>'updated_at')::timestamptz,d); RAISE EXCEPTION 'Invalid cost accepted'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 IF (public.fortpeck_staff_repair_editor_get('Operations','a0000000-0000-4000-8000-000000000001')->'lines'->1->>'supplier_cost')::numeric<>15 THEN RAISE EXCEPTION 'Failed metadata validation did not roll back'; END IF;
END $$;
RESET ROLE;
SELECT 'Staff catalog scope, metadata persistence, dedupe, finance and rollback verified' AS result;
ROLLBACK;
