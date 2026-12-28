-- Run ONLY after all owner-controlled Operations migrations, in clean disposable DB
-- or private authorized test transaction; synthetic fixtures not real customer data.
BEGIN;
DO $$ BEGIN
 IF has_function_privilege('anon','public.fortpeck_staff_vehicle_list(text,integer,integer)','EXECUTE')
 OR has_function_privilege('anon','public.fortpeck_staff_vehicle_history(text,integer,integer)','EXECUTE') THEN RAISE EXCEPTION 'anon list granted'; END IF;
 IF NOT EXISTS(SELECT 1 FROM fortpeck_staff_import.staff_access WHERE active) THEN RAISE EXCEPTION 'Need verified test staff'; END IF;
END $$;
SELECT set_config('fortpeck.test_uid',(SELECT auth_user_id::text FROM fortpeck_staff_import.staff_access WHERE active LIMIT 1),true);
SELECT set_config('request.jwt.claim.sub',gen_random_uuid()::text,true);
SET LOCAL ROLE authenticated;
DO $$ BEGIN
 BEGIN PERFORM * FROM public.fortpeck_staff_vehicle_list('vehicle',0,25); RAISE EXCEPTION 'Nonstaff list succeeded'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM * FROM public.fortpeck_staff_vehicle_history('1',0,25); RAISE EXCEPTION 'Nonstaff history succeeded'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
SELECT set_config('request.jwt.claim.sub',current_setting('fortpeck.test_uid'),true);
DO $$ BEGIN
 IF (SELECT count(*) FROM public.fortpeck_staff_vehicle_list('vehicle',0,25))>25 THEN RAISE EXCEPTION 'Unbounded page'; END IF;
 IF EXISTS(SELECT vehicle_id FROM public.fortpeck_staff_vehicle_list('vehicle',0,25) INTERSECT SELECT vehicle_id FROM public.fortpeck_staff_vehicle_list('vehicle',25,25)) THEN RAISE EXCEPTION 'Unstable pagination overlap'; END IF;
 BEGIN PERFORM * FROM public.fortpeck_staff_vehicle_list('vehicle',0,51); RAISE EXCEPTION 'Unbounded request'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN PERFORM * FROM public.fortpeck_staff_import_search(''); RAISE EXCEPTION 'Blank auth probe exposed list'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
END $$;
RESET ROLE;
SELECT 'List permissions, bounds, stable paging and blank-search probe verified' AS result;
ROLLBACK;
