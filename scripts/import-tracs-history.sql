-- Secure psql working dir with tracs-history-orders.csv, tracs-history-lines.csv.
-- Apply history migration first and verify staff-only access. Dry-run default.
\set ON_ERROR_STOP on
BEGIN;
CREATE TEMP TABLE history_o(source_id text PRIMARY KEY,customer_source_id text,vehicle_source_id text,work_order_number text,source_status text,source_created_on text,original_values jsonb NOT NULL);
CREATE TEMP TABLE history_l(source_id text PRIMARY KEY,work_order_source_id text NOT NULL,original_values jsonb NOT NULL);
\copy history_o(source_id,customer_source_id,vehicle_source_id,work_order_number,source_status,source_created_on,original_values) FROM 'tracs-history-orders.csv' WITH (FORMAT csv, HEADER MATCH)
\copy history_l(source_id,work_order_source_id,original_values) FROM 'tracs-history-lines.csv' WITH (FORMAT csv, HEADER MATCH)
DO $$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM history_o) OR NOT EXISTS(SELECT 1 FROM history_l) THEN RAISE EXCEPTION 'Empty export'; END IF;
 IF EXISTS(SELECT 1 FROM history_o o LEFT JOIN fortpeck_staff_import.customers c ON c.source_id=o.customer_source_id WHERE o.customer_source_id IS NOT NULL AND c.source_id IS NULL)
 OR EXISTS(SELECT 1 FROM history_o o LEFT JOIN fortpeck_staff_import.vehicles v ON v.source_id=o.vehicle_source_id WHERE o.vehicle_source_id IS NOT NULL AND v.source_id IS NULL)
 OR EXISTS(SELECT 1 FROM history_l l LEFT JOIN history_o o ON o.source_id=l.work_order_source_id WHERE o.source_id IS NULL)
 THEN RAISE EXCEPTION 'Unresolved source relationships'; END IF;
END $$;
INSERT INTO fortpeck_staff_import.tracs_history_orders(source_id,customer_source_id,vehicle_source_id,work_order_number,source_status,source_created_on,original_values)
SELECT source_id,customer_source_id,vehicle_source_id,work_order_number,source_status,source_created_on,original_values FROM history_o ON CONFLICT(source_id) DO NOTHING;
INSERT INTO fortpeck_staff_import.tracs_history_lines(source_id,work_order_source_id,original_values)
SELECT source_id,work_order_source_id,original_values FROM history_l ON CONFLICT(source_id) DO NOTHING;
SELECT (SELECT count(*) FROM history_o) AS source_orders,
 (SELECT count(*) FROM history_l) AS source_lines,
 (SELECT count(*) FROM fortpeck_staff_import.tracs_history_orders) AS archived_orders,
 (SELECT count(*) FROM fortpeck_staff_import.tracs_history_lines) AS archived_lines,
 (SELECT count(*) FROM history_o s JOIN fortpeck_staff_import.tracs_history_orders t USING(source_id) WHERE s.original_values<>t.original_values) AS order_conflicts,
 (SELECT count(*) FROM history_l s JOIN fortpeck_staff_import.tracs_history_lines t USING(source_id) WHERE s.original_values<>t.original_values OR s.work_order_source_id<>t.work_order_source_id) AS line_conflicts;
-- Never overwrite original data; after explicit owner-approved verification, change to COMMIT in a private copy only.
ROLLBACK;
