-- Run after staff authorization test, from private folder containing active-impounds-stage.csv.
-- Data is never inserted into original insecure module tables.
\set ON_ERROR_STOP on
BEGIN;
CREATE TEMP TABLE tow_stage(source_call_id text PRIMARY KEY, original_values jsonb NOT NULL);
\copy tow_stage(source_call_id,original_values) FROM 'active-impounds-stage.csv' WITH (FORMAT csv, HEADER MATCH)
DO $$ BEGIN IF NOT EXISTS(SELECT 1 FROM tow_stage) THEN RAISE EXCEPTION 'Empty source'; END IF; END $$;
INSERT INTO fortpeck_staff_import.active_impounds(source_call_id,original_values,current_values)
SELECT source_call_id,original_values,original_values FROM tow_stage ON CONFLICT(source_call_id) DO NOTHING;
SELECT (SELECT count(*) FROM tow_stage) AS source_rows,
       (SELECT count(*) FROM fortpeck_staff_import.active_impounds) AS target_rows,
       (SELECT count(*) FROM tow_stage s JOIN fortpeck_staff_import.active_impounds t USING(source_call_id)
        WHERE s.original_values<>t.original_values) AS source_conflicts,
       (SELECT count(*) FROM tow_stage s JOIN fortpeck_staff_import.active_impounds t USING(source_call_id)
        WHERE t.local_edit_at IS NOT NULL) AS edits_preserved;
-- Review count equality and conflicts before changing final statement in approved private copy.
ROLLBACK;
