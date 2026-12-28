-- Rollback-only test, using synthetic values and the existing authorized staff UID.
-- No actual customer is selected, changed, or displayed.
BEGIN;
DO $$ DECLARE staff_id text; BEGIN
 IF has_function_privilege('anon','public.fortpeck_staff_create_customer_vehicle(text,text,text,text,text,text,text,boolean,text,text,text,text,text,text,text,text,numeric)','EXECUTE')
 OR has_table_privilege('authenticated','fortpeck_staff_import.customers','SELECT')
 OR has_table_privilege('authenticated','fortpeck_staff_import.vehicles','SELECT') THEN
 RAISE EXCEPTION 'Private customer or vehicle access leaked';
 END IF;
 SELECT auth_user_id::text INTO staff_id FROM fortpeck_staff_import.staff_access WHERE active LIMIT 1;
 IF staff_id IS NULL THEN RAISE EXCEPTION 'Test requires one active authorized staff account'; END IF;
 PERFORM set_config('fortpeck.cv_staff_uid',staff_id,true);
 PERFORM set_config('request.jwt.claim.sub',gen_random_uuid()::text,true);
END $$;
SET LOCAL ROLE authenticated;
DO $$ DECLARE r jsonb; cid text; vid text; BEGIN
 BEGIN
  PERFORM public.fortpeck_staff_create_customer_vehicle('Synthetic-CV-Denied','Test',NULL,NULL,NULL,NULL,NULL,true,NULL,'2026','Synthetic','Test',NULL,NULL,NULL,NULL,12.5);
  RAISE EXCEPTION 'Unauthorized customer/vehicle create succeeded';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM set_config('request.jwt.claim.sub',current_setting('fortpeck.cv_staff_uid'),true);
 -- Existing save_vehicle rejects negative mileage only after the customer insert.
 BEGIN
  PERFORM public.fortpeck_staff_create_customer_vehicle('Synthetic-CV-Rollback','Test',NULL,NULL,NULL,NULL,NULL,true,NULL,'2026','Synthetic','Test',NULL,NULL,NULL,NULL,-1);
  RAISE EXCEPTION 'Invalid vehicle succeeded';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 IF EXISTS(SELECT 1 FROM public.fortpeck_staff_import_search('Synthetic-CV-Rollback')) THEN
 RAISE EXCEPTION 'Invalid vehicle left partial customer behind'; END IF;
 BEGIN
  PERFORM public.fortpeck_staff_create_customer_vehicle('Synthetic-CV-NoVehicle','Test',NULL,NULL,NULL,NULL,NULL,true,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL);
  RAISE EXCEPTION 'Blank vehicle succeeded';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 IF EXISTS(SELECT 1 FROM public.fortpeck_staff_import_search('Synthetic-CV-NoVehicle')) THEN
 RAISE EXCEPTION 'Blank vehicle left customer behind'; END IF;
 r:=public.fortpeck_staff_create_customer_vehicle('Synthetic-CV-New','Test',NULL,NULL,'5550100','synthetic-cv@example.invalid','Wolf Point, MT',true,NULL,'2026','Synthetic','Test','Trim',NULL,NULL,'Engine',12.5);
 cid:=r->>'customer_id';vid:=r->>'vehicle_id';
 IF cid IS NULL OR vid IS NULL OR cid NOT LIKE 'local:%' OR vid NOT LIKE 'local:%' OR cid=vid OR r->>'vin' IS NOT NULL OR
 (r->>'mileage')::numeric IS DISTINCT FROM 12.5 OR r->>'customer_updated_at' IS NULL OR r->>'vehicle_updated_at' IS NULL
 THEN RAISE EXCEPTION 'Created linked record is incomplete or incorrectly mapped'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.fortpeck_staff_import_search('Synthetic-CV-New') WHERE customer_id=cid AND vehicle_id=vid AND mileage=12.5)
 THEN RAISE EXCEPTION 'Created customer/vehicle unavailable in staff search'; END IF;
 PERFORM public.fortpeck_staff_save_vehicle(vid,(r->>'vehicle_updated_at')::timestamptz,cid,NULL,'2026','Synthetic','Test','Trim',NULL,NULL,NULL,'Engine',13.5,true);
 IF NOT EXISTS(SELECT 1 FROM public.fortpeck_staff_import_search('Synthetic-CV-New') WHERE customer_id=cid AND vehicle_id=vid AND mileage=13.5)
 THEN RAISE EXCEPTION 'Separate vehicle edit failed'; END IF;
END $$;
RESET ROLE;
SELECT 'Customer and first vehicle atomic create, staff authorization, search, fractional mileage, rollback and separate vehicle edit verified' AS result;
ROLLBACK;
