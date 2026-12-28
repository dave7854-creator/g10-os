-- Run in fresh disposable test DB after scripts/test-staff-import-search.sql.
\set ON_ERROR_STOP on
\ir ../supabase/migrations/20261228195000_staff_impound_import.sql
INSERT INTO fortpeck_staff_import.active_impounds(source_call_id,original_values,current_values)
SELECT '001',a,a FROM (SELECT '["001","0001","2","Synthetic, Owner","Test Vehicle","","","09/08/2026","3","$1,200.50","$45.00","Lot","","Note"]'::jsonb a) q;
DO $$ BEGIN
 IF has_function_privilege('anon','public.fortpeck_staff_active_impounds()','EXECUTE') THEN RAISE EXCEPTION 'anon list allowed'; END IF;
 IF has_function_privilege('anon','public.fortpeck_staff_save_impound(text,timestamptz,jsonb)','EXECUTE') THEN RAISE EXCEPTION 'anon edit allowed'; END IF;
 IF has_table_privilege('authenticated','fortpeck_staff_import.active_impounds','SELECT') THEN RAISE EXCEPTION 'private table grant'; END IF;
END $$;
UPDATE fortpeck_staff_import.staff_access SET active=true;
SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false);
DO $$ BEGIN
 BEGIN PERFORM * FROM public.fortpeck_staff_active_impounds(); RAISE EXCEPTION 'nonstaff list succeeded'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM public.fortpeck_staff_save_impound('001',now(),'[]'); RAISE EXCEPTION 'nonstaff write succeeded'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
SELECT set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',false);
DO $$ DECLARE v jsonb; stamp timestamptz; BEGIN
 SELECT current_values,updated_at INTO v,stamp FROM public.fortpeck_staff_active_impounds();
 IF v->>5<>'' OR v->>9<>'$1,200.50' OR v->>12<>'' THEN RAISE EXCEPTION 'source not exact'; END IF;
 PERFORM public.fortpeck_staff_save_impound('001',stamp,jsonb_set(v,'{13}','"Edited task"'));
 BEGIN PERFORM public.fortpeck_staff_save_impound('001',stamp,v); RAISE EXCEPTION 'stale write succeeded'; EXCEPTION WHEN serialization_failure THEN NULL; END;
END $$;
RESET ROLE;
DO $$ BEGIN
 IF (SELECT original_values->>13 FROM fortpeck_staff_import.active_impounds WHERE source_call_id='001')<>'Note' THEN RAISE EXCEPTION 'original overwritten'; END IF;
 IF (SELECT current_values->>13 FROM fortpeck_staff_import.active_impounds WHERE source_call_id='001')<>'Edited task' THEN RAISE EXCEPTION 'edit missing'; END IF;
END $$;
SELECT 'impound synthetic security and field fidelity checks passed' AS result;
