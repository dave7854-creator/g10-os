-- Synthetic test ONLY: run on a brand-new disposable PostgreSQL database.
-- Stubbing auth.uid is local test setup, never on live Supabase.
\set ON_ERROR_STOP on
CREATE ROLE anon NOLOGIN;
CREATE ROLE authenticated NOLOGIN;
CREATE SCHEMA auth;
CREATE TABLE auth.users(id uuid PRIMARY KEY);
CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql STABLE AS
$$ SELECT NULLIF(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
\ir ../supabase/migrations/20261228193000_staff_import_search.sql

INSERT INTO auth.users VALUES ('00000000-0000-0000-0000-000000000001'),('00000000-0000-0000-0000-000000000002');
INSERT INTO fortpeck_staff_import.staff_access VALUES ('00000000-0000-0000-0000-000000000001',true);
INSERT INTO fortpeck_staff_import.customers (source_id,first_name,last_name,phone,email,address) VALUES ('1','Synthetic','Person','5551112222','fixture@example.invalid','Test A'),('2','Synthetic','Person','5551112222',null,null);
INSERT INTO fortpeck_staff_import.vehicles (source_id,customer_source_id,vin,year,make,model,trim,mileage) VALUES ('3','1','TESTVIN1','2025','Test Make','Test Model',null,100),('4',null,'TESTVIN2','2024','Test Make','Other',null,200);

DO $$ BEGIN
 IF has_function_privilege('anon','public.fortpeck_staff_import_search(text)','EXECUTE') THEN RAISE EXCEPTION 'anon RPC grant'; END IF;
 IF has_schema_privilege('authenticated','fortpeck_staff_import','USAGE') THEN RAISE EXCEPTION 'private schema grant'; END IF;
 IF has_table_privilege('authenticated','fortpeck_staff_import.customers','SELECT') OR
 has_table_privilege('authenticated','fortpeck_staff_import.staff_access','INSERT') THEN RAISE EXCEPTION 'private data or allowlist grant'; END IF;
END $$;

SET ROLE authenticated;
SELECT set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000002',false);
DO $$ BEGIN
 BEGIN PERFORM * FROM public.fortpeck_staff_import_search('Synthetic'); RAISE EXCEPTION 'unlisted customer got data';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
SELECT set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',false);
DO $$ BEGIN
 IF (SELECT count(*) FROM public.fortpeck_staff_import_search('Synthetic'))<>2 THEN RAISE EXCEPTION 'duplicate phone collapsed'; END IF;
 IF (SELECT count(*) FROM public.fortpeck_staff_import_search('TESTVIN1'))<>1 THEN RAISE EXCEPTION 'VIN lookup failed'; END IF;
 IF (SELECT count(*) FROM public.fortpeck_staff_import_search('TESTVIN2'))<>1 THEN RAISE EXCEPTION 'unlinked vehicle lost'; END IF;
 IF (SELECT count(*) FROM public.fortpeck_staff_import_search('(555) 111-2222'))<>2 THEN RAISE EXCEPTION 'formatted phone lookup failed'; END IF;
 BEGIN PERFORM * FROM public.fortpeck_staff_import_search(''); RAISE EXCEPTION 'empty search returned'; EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
END $$;
RESET ROLE;
UPDATE fortpeck_staff_import.staff_access SET active=false;
SET ROLE authenticated;
DO $$ BEGIN
 BEGIN PERFORM * FROM public.fortpeck_staff_import_search('Synthetic'); RAISE EXCEPTION 'revoked staff got data';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
SELECT 'synthetic staff authorization and search checks passed' AS result;
