-- Run only in new Operations DB; no customer rows shown or changed.
BEGIN;
DO $$ BEGIN
 IF has_function_privilege('anon','public.fortpeck_staff_tracs_history_list(integer,integer)','EXECUTE') THEN RAISE EXCEPTION 'Anon access granted'; END IF;
 IF NOT EXISTS(SELECT 1 FROM fortpeck_staff_import.staff_access WHERE active) THEN RAISE EXCEPTION 'No test staff'; END IF;
 PERFORM set_config('fortpeck.test_uid',(SELECT auth_user_id::text FROM fortpeck_staff_import.staff_access WHERE active LIMIT 1),true);
 PERFORM set_config('fortpeck.test_count',(SELECT count(*)::text FROM fortpeck_staff_import.tracs_history_orders),true);
 PERFORM set_config('request.jwt.claim.sub',gen_random_uuid()::text,true);
END $$;
SET LOCAL ROLE authenticated;
DO $$ BEGIN
 BEGIN PERFORM * FROM public.fortpeck_staff_tracs_history_list(0,25); RAISE EXCEPTION 'Nonstaff allowed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM set_config('request.jwt.claim.sub',current_setting('fortpeck.test_uid'),true);
 IF (SELECT count(*) FROM public.fortpeck_staff_tracs_history_list(0,25))<>least(25,current_setting('fortpeck.test_count')::integer) THEN RAISE EXCEPTION 'Unexpected page size'; END IF;
 IF current_setting('fortpeck.test_count')::integer>0 AND (SELECT total_count FROM public.fortpeck_staff_tracs_history_list(0,25) LIMIT 1)<>current_setting('fortpeck.test_count')::integer THEN RAISE EXCEPTION 'Total mismatch'; END IF;
 IF EXISTS(SELECT source_id FROM public.fortpeck_staff_tracs_history_list(0,25) INTERSECT SELECT source_id FROM public.fortpeck_staff_tracs_history_list(25,25)) THEN RAISE EXCEPTION 'Duplicate page IDs'; END IF;
 BEGIN PERFORM * FROM public.fortpeck_staff_tracs_history_list(0,51); RAISE EXCEPTION 'Unbounded request accepted'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
END $$;
RESET ROLE;
SELECT 'History browse permissions and paging verified' AS result;
ROLLBACK;
