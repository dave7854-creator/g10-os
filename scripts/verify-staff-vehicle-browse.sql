-- Run ONLY after all owner-controlled Operations migrations, in clean disposable DB
-- or private authorized test transaction; synthetic fixtures not real customer data.
BEGIN;
DO $$ BEGIN
 IF has_function_privilege('anon','public.fortpeck_staff_vehicle_list(text,integer,integer)','EXECUTE')
 OR has_function_privilege('anon','public.fortpeck_staff_vehicle_history(text,integer,integer)','EXECUTE') THEN RAISE EXCEPTION 'anon list granted'; END IF;
 IF fortpeck_staff_import.recorded_date('9/30/2026 4:13:05 PM') IS DISTINCT FROM date '2026-09-30'
 OR fortpeck_staff_import.recorded_date('2026-09-30 12:00:00') IS DISTINCT FROM date '2026-09-30'
 OR fortpeck_staff_import.recorded_date('2/30/2026 1:00:00 AM') IS NOT NULL
 OR fortpeck_staff_import.recorded_date('invalid') IS NOT NULL
 THEN RAISE EXCEPTION 'Date normalization failed'; END IF;
 IF NOT EXISTS(SELECT 1 FROM fortpeck_staff_import.staff_access WHERE active) THEN RAISE EXCEPTION 'Need verified test staff'; END IF;
END $$;
SELECT set_config('fortpeck.test_uid',(SELECT auth_user_id::text FROM fortpeck_staff_import.staff_access WHERE active LIMIT 1),true);
SELECT set_config('request.jwt.claim.sub',gen_random_uuid()::text,true);
DO $$ DECLARE v text; n bigint; BEGIN
 SELECT vehicle_source_id,count(*) INTO v,n FROM fortpeck_staff_import.tracs_history_orders WHERE vehicle_source_id IS NOT NULL GROUP BY vehicle_source_id ORDER BY count(*) DESC LIMIT 1;
 PERFORM set_config('fortpeck.test_vehicle',coalesce(v,''),true);
 PERFORM set_config('fortpeck.test_history_count',coalesce(n,0)::text,true);
 PERFORM set_config('fortpeck.test_vehicle_count',(SELECT count(*)::text FROM fortpeck_staff_import.vehicles),true);
END $$;
SET LOCAL ROLE authenticated;
DO $$ BEGIN
 BEGIN PERFORM * FROM public.fortpeck_staff_vehicle_list('vehicle',0,25); RAISE EXCEPTION 'Nonstaff list succeeded'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM * FROM public.fortpeck_staff_vehicle_history('1',0,25); RAISE EXCEPTION 'Nonstaff history succeeded'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
SELECT set_config('request.jwt.claim.sub',current_setting('fortpeck.test_uid'),true);
DO $$ DECLARE n integer; total bigint; page_count bigint; prev text; current_date_label text; ids text[] := '{}'; id text; hist_count bigint:=0; hist_offset integer:=0; rec record; BEGIN
 total:=current_setting('fortpeck.test_vehicle_count')::bigint;
 FOR n IN 0..greatest(0,((total+24)/25)::integer-1) LOOP
 FOR rec IN SELECT * FROM public.fortpeck_staff_vehicle_list('last_repair',n*25,25) LOOP
 id:=rec.vehicle_id; current_date_label:=rec.last_repair_date;
 IF id=ANY(ids) THEN RAISE EXCEPTION 'Duplicate page ID'; END IF;
 ids:=array_append(ids,id);
 IF prev IS NOT NULL AND current_date_label IS NOT NULL AND current_date_label>prev THEN RAISE EXCEPTION 'Recent work sort failed'; END IF;
 IF current_date_label IS NOT NULL THEN prev:=current_date_label; END IF;
 END LOOP;
 END LOOP;
 IF cardinality(ids)<>total THEN RAISE EXCEPTION 'All page IDs not reconciled'; END IF;
 IF current_setting('fortpeck.test_history_count')::bigint>0 THEN
 IF prev IS NULL THEN RAISE EXCEPTION 'All repair date sorting absent'; END IF;
 LOOP
 SELECT count(*) FILTER (WHERE source_kind='TRACS'),count(*) INTO page_count,n FROM public.fortpeck_staff_vehicle_history(current_setting('fortpeck.test_vehicle'),hist_offset,25);
 hist_count:=hist_count+page_count; EXIT WHEN n<25; hist_offset:=hist_offset+25;
 END LOOP;
 IF hist_count<>current_setting('fortpeck.test_history_count')::bigint THEN RAISE EXCEPTION 'Archived history count mismatch'; END IF;
 END IF;
 IF EXISTS(SELECT 1 FROM public.fortpeck_staff_vehicle_history('synthetic-absent-'||gen_random_uuid()::text,0,25)) THEN RAISE EXCEPTION 'Unknown vehicle key returned records'; END IF;
 BEGIN PERFORM * FROM public.fortpeck_staff_vehicle_history('',0,25); RAISE EXCEPTION 'Blank vehicle key accepted'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN PERFORM * FROM public.fortpeck_staff_vehicle_history('synthetic',0,51); RAISE EXCEPTION 'History page unbounded'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 IF (SELECT count(*) FROM public.fortpeck_staff_vehicle_list('vehicle',0,25))>25 THEN RAISE EXCEPTION 'Unbounded page'; END IF;
 IF EXISTS(SELECT vehicle_id FROM public.fortpeck_staff_vehicle_list('vehicle',0,25) INTERSECT SELECT vehicle_id FROM public.fortpeck_staff_vehicle_list('vehicle',25,25)) THEN RAISE EXCEPTION 'Unstable pagination overlap'; END IF;
 BEGIN PERFORM * FROM public.fortpeck_staff_vehicle_list('vehicle',0,51); RAISE EXCEPTION 'Unbounded request'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN PERFORM * FROM public.fortpeck_staff_import_search(''); RAISE EXCEPTION 'Blank auth probe exposed list'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
END $$;
RESET ROLE;
SELECT 'List permissions, bounds, stable paging and blank-search probe verified' AS result;
ROLLBACK;
