-- Run only after target authorization tests pass and owner approves actual import.
-- psql -X --set=ON_ERROR_STOP=1 --file=/path/to/this.sql
-- In a secure working directory containing customers.csv and vehicles.csv,
-- exported with exact aliases/order from tracs-staff-search-export.sql.
-- SQL schemas are NOT public. Transaction does not send invitations, modify shop
-- records/clock/towing or remove rows absent from input.
\set ON_ERROR_STOP on
BEGIN;
CREATE TEMP TABLE staged_customers (LIKE fortpeck_staff_import.customers INCLUDING DEFAULTS);
CREATE TEMP TABLE staged_vehicles (LIKE fortpeck_staff_import.vehicles INCLUDING DEFAULTS);
\copy staged_customers (source_id, first_name, last_name, customer_name, company_name, is_active, phone, email, address) FROM 'customers.csv' WITH (FORMAT csv, HEADER MATCH)
\copy staged_vehicles (source_id, customer_source_id, vin, year, make, model, "trim", vehicle_name, license_tag, license_state, engine, is_active, mileage) FROM 'vehicles.csv' WITH (FORMAT csv, HEADER MATCH)
DO $$
BEGIN
 IF NOT EXISTS(SELECT 1 FROM staged_customers) OR NOT EXISTS(SELECT 1 FROM staged_vehicles)
 THEN RAISE EXCEPTION 'Unexpected empty input; import aborted'; END IF;
 IF EXISTS(SELECT 1 FROM staged_customers WHERE source_id IS NULL OR source_id !~ '^[0-9]+)
 OR EXISTS(SELECT 1 FROM staged_vehicles WHERE source_id IS NULL OR source_id !~ '^[0-9]+)
 THEN RAISE EXCEPTION 'Non-TRACS source ID; expected numeric source key'; END IF;
 IF EXISTS(SELECT source_id FROM staged_customers GROUP BY source_id HAVING count(*)>1)
 OR EXISTS(SELECT source_id FROM staged_vehicles GROUP BY source_id HAVING count(*)>1)
 THEN RAISE EXCEPTION 'Duplicate source IDs'; END IF;
 IF EXISTS(SELECT 1 FROM staged_vehicles v LEFT JOIN staged_customers c ON c.source_id=v.customer_source_id
 WHERE v.customer_source_id IS NOT NULL AND c.source_id IS NULL)
 THEN RAISE EXCEPTION 'Unresolved source relationship; review before import'; END IF;
END $$;
INSERT INTO fortpeck_staff_import.customers AS target (source_id, first_name, last_name, customer_name, company_name, is_active, phone, email, address)
SELECT source_id,first_name,last_name,customer_name,company_name,is_active,phone,email,address FROM staged_customers
ON CONFLICT(source_id) DO UPDATE SET first_name=excluded.first_name,last_name=excluded.last_name,
customer_name=excluded.customer_name,company_name=excluded.company_name,is_active=excluded.is_active,
phone=excluded.phone,email=excluded.email,address=excluded.address,updated_at=clock_timestamp()
WHERE target.local_edit_at IS NULL;
INSERT INTO fortpeck_staff_import.vehicles AS target (source_id, customer_source_id, vin, year, make, model, "trim", vehicle_name, license_tag, license_state, engine, is_active, mileage)
SELECT source_id,customer_source_id,vin,year,make,model,"trim",vehicle_name,license_tag,license_state,engine,is_active,mileage FROM staged_vehicles
ON CONFLICT(source_id) DO UPDATE SET customer_source_id=excluded.customer_source_id,vin=excluded.vin,year=excluded.year,
make=excluded.make,model=excluded.model,"trim"=excluded."trim",vehicle_name=excluded.vehicle_name,license_tag=excluded.license_tag,
license_state=excluded.license_state,engine=excluded.engine,is_active=excluded.is_active,mileage=excluded.mileage,updated_at=clock_timestamp()
WHERE target.local_edit_at IS NULL;
DO $$
BEGIN
 IF EXISTS(SELECT 1 FROM staged_customers s LEFT JOIN fortpeck_staff_import.customers t USING(source_id) WHERE t.source_id IS NULL)
 OR EXISTS(SELECT 1 FROM staged_vehicles s LEFT JOIN fortpeck_staff_import.vehicles t USING(source_id) WHERE t.source_id IS NULL)
 THEN RAISE EXCEPTION 'Target reconciliation failed'; END IF;
END $$;
SELECT (SELECT count(*) FROM staged_customers) AS source_customers,
       (SELECT count(*) FROM staged_vehicles) AS source_vehicles,
       (SELECT count(*) FROM fortpeck_staff_import.customers) AS target_customers,
       (SELECT count(*) FROM fortpeck_staff_import.vehicles) AS target_vehicles,
       (SELECT count(*) FROM staged_customers s JOIN fortpeck_staff_import.customers t USING(source_id) WHERE t.local_edit_at IS NOT NULL) AS locally_edited_customers_preserved,
       (SELECT count(*) FROM staged_vehicles s JOIN fortpeck_staff_import.vehicles t USING(source_id) WHERE t.local_edit_at IS NOT NULL) AS locally_edited_vehicles_preserved;
-- Deliberately dry-run by default. Review aggregates/backup and change this
-- final statement to COMMIT only in a separately approved local operator copy.
ROLLBACK;
)
 OR EXISTS(SELECT 1 FROM staged_vehicles WHERE source_id IS NULL OR trim(source_id)='')
 THEN RAISE EXCEPTION 'Blank source ID'; END IF;
 IF EXISTS(SELECT source_id FROM staged_customers GROUP BY source_id HAVING count(*)>1)
 OR EXISTS(SELECT source_id FROM staged_vehicles GROUP BY source_id HAVING count(*)>1)
 THEN RAISE EXCEPTION 'Duplicate source IDs'; END IF;
 IF EXISTS(SELECT 1 FROM staged_vehicles v LEFT JOIN staged_customers c ON c.source_id=v.customer_source_id
 WHERE v.customer_source_id IS NOT NULL AND c.source_id IS NULL)
 THEN RAISE EXCEPTION 'Unresolved source relationship; review before import'; END IF;
END $$;
INSERT INTO fortpeck_staff_import.customers (source_id, first_name, last_name, customer_name, company_name, is_active, phone, email, address)
SELECT source_id,first_name,last_name,customer_name,company_name,is_active,phone,email,address FROM staged_customers
ON CONFLICT(source_id) DO UPDATE SET first_name=excluded.first_name,last_name=excluded.last_name,
customer_name=excluded.customer_name,company_name=excluded.company_name,is_active=excluded.is_active,
phone=excluded.phone,email=excluded.email,address=excluded.address,updated_at=clock_timestamp()
WHERE fortpeck_staff_import.customers.local_edit_at IS NULL;
INSERT INTO fortpeck_staff_import.vehicles (source_id, customer_source_id, vin, year, make, model, "trim", vehicle_name, license_tag, license_state, engine, is_active, mileage)
SELECT source_id,customer_source_id,vin,year,make,model,"trim",vehicle_name,license_tag,license_state,engine,is_active,mileage FROM staged_vehicles
ON CONFLICT(source_id) DO UPDATE SET customer_source_id=excluded.customer_source_id,vin=excluded.vin,year=excluded.year,
make=excluded.make,model=excluded.model,"trim"=excluded."trim",vehicle_name=excluded.vehicle_name,license_tag=excluded.license_tag,
license_state=excluded.license_state,engine=excluded.engine,is_active=excluded.is_active,mileage=excluded.mileage,updated_at=clock_timestamp()
WHERE fortpeck_staff_import.vehicles.local_edit_at IS NULL;
DO $$
BEGIN
 IF EXISTS(SELECT 1 FROM staged_customers s LEFT JOIN fortpeck_staff_import.customers t USING(source_id) WHERE t.source_id IS NULL)
 OR EXISTS(SELECT 1 FROM staged_vehicles s LEFT JOIN fortpeck_staff_import.vehicles t USING(source_id) WHERE t.source_id IS NULL)
 THEN RAISE EXCEPTION 'Target reconciliation failed'; END IF;
END $$;
SELECT (SELECT count(*) FROM staged_customers) AS source_customers,
       (SELECT count(*) FROM staged_vehicles) AS source_vehicles,
       (SELECT count(*) FROM fortpeck_staff_import.customers) AS target_customers,
       (SELECT count(*) FROM fortpeck_staff_import.vehicles) AS target_vehicles,
       (SELECT count(*) FROM staged_customers s JOIN fortpeck_staff_import.customers t USING(source_id) WHERE t.local_edit_at IS NOT NULL) AS locally_edited_customers_preserved,
       (SELECT count(*) FROM staged_vehicles s JOIN fortpeck_staff_import.vehicles t USING(source_id) WHERE t.local_edit_at IS NOT NULL) AS locally_edited_vehicles_preserved;
-- Deliberately dry-run by default. Review aggregates/backup and change this
-- final statement to COMMIT only in a separately approved local operator copy.
ROLLBACK;
)
 THEN RAISE EXCEPTION 'Blank source ID'; END IF;
 IF EXISTS(SELECT source_id FROM staged_customers GROUP BY source_id HAVING count(*)>1)
 OR EXISTS(SELECT source_id FROM staged_vehicles GROUP BY source_id HAVING count(*)>1)
 THEN RAISE EXCEPTION 'Duplicate source IDs'; END IF;
 IF EXISTS(SELECT 1 FROM staged_vehicles v LEFT JOIN staged_customers c ON c.source_id=v.customer_source_id
 WHERE v.customer_source_id IS NOT NULL AND c.source_id IS NULL)
 THEN RAISE EXCEPTION 'Unresolved source relationship; review before import'; END IF;
END $$;
INSERT INTO fortpeck_staff_import.customers (source_id, first_name, last_name, customer_name, company_name, is_active, phone, email, address)
SELECT source_id,first_name,last_name,customer_name,company_name,is_active,phone,email,address FROM staged_customers
ON CONFLICT(source_id) DO UPDATE SET first_name=excluded.first_name,last_name=excluded.last_name,
customer_name=excluded.customer_name,company_name=excluded.company_name,is_active=excluded.is_active,
phone=excluded.phone,email=excluded.email,address=excluded.address,updated_at=clock_timestamp()
WHERE fortpeck_staff_import.customers.local_edit_at IS NULL;
INSERT INTO fortpeck_staff_import.vehicles (source_id, customer_source_id, vin, year, make, model, "trim", vehicle_name, license_tag, license_state, engine, is_active, mileage)
SELECT source_id,customer_source_id,vin,year,make,model,"trim",vehicle_name,license_tag,license_state,engine,is_active,mileage FROM staged_vehicles
ON CONFLICT(source_id) DO UPDATE SET customer_source_id=excluded.customer_source_id,vin=excluded.vin,year=excluded.year,
make=excluded.make,model=excluded.model,"trim"=excluded."trim",vehicle_name=excluded.vehicle_name,license_tag=excluded.license_tag,
license_state=excluded.license_state,engine=excluded.engine,is_active=excluded.is_active,mileage=excluded.mileage,updated_at=clock_timestamp()
WHERE fortpeck_staff_import.vehicles.local_edit_at IS NULL;
DO $$
BEGIN
 IF EXISTS(SELECT 1 FROM staged_customers s LEFT JOIN fortpeck_staff_import.customers t USING(source_id) WHERE t.source_id IS NULL)
 OR EXISTS(SELECT 1 FROM staged_vehicles s LEFT JOIN fortpeck_staff_import.vehicles t USING(source_id) WHERE t.source_id IS NULL)
 THEN RAISE EXCEPTION 'Target reconciliation failed'; END IF;
END $$;
SELECT (SELECT count(*) FROM staged_customers) AS source_customers,
       (SELECT count(*) FROM staged_vehicles) AS source_vehicles,
       (SELECT count(*) FROM fortpeck_staff_import.customers) AS target_customers,
       (SELECT count(*) FROM fortpeck_staff_import.vehicles) AS target_vehicles,
       (SELECT count(*) FROM staged_customers s JOIN fortpeck_staff_import.customers t USING(source_id) WHERE t.local_edit_at IS NOT NULL) AS locally_edited_customers_preserved,
       (SELECT count(*) FROM staged_vehicles s JOIN fortpeck_staff_import.vehicles t USING(source_id) WHERE t.local_edit_at IS NOT NULL) AS locally_edited_vehicles_preserved;
-- Deliberately dry-run by default. Review aggregates/backup and change this
-- final statement to COMMIT only in a separately approved local operator copy.
ROLLBACK;
)
 OR EXISTS(SELECT 1 FROM staged_vehicles WHERE source_id IS NULL OR trim(source_id)='')
 THEN RAISE EXCEPTION 'Blank source ID'; END IF;
 IF EXISTS(SELECT source_id FROM staged_customers GROUP BY source_id HAVING count(*)>1)
 OR EXISTS(SELECT source_id FROM staged_vehicles GROUP BY source_id HAVING count(*)>1)
 THEN RAISE EXCEPTION 'Duplicate source IDs'; END IF;
 IF EXISTS(SELECT 1 FROM staged_vehicles v LEFT JOIN staged_customers c ON c.source_id=v.customer_source_id
 WHERE v.customer_source_id IS NOT NULL AND c.source_id IS NULL)
 THEN RAISE EXCEPTION 'Unresolved source relationship; review before import'; END IF;
END $$;
INSERT INTO fortpeck_staff_import.customers (source_id, first_name, last_name, customer_name, company_name, is_active, phone, email, address)
SELECT source_id,first_name,last_name,customer_name,company_name,is_active,phone,email,address FROM staged_customers
ON CONFLICT(source_id) DO UPDATE SET first_name=excluded.first_name,last_name=excluded.last_name,
customer_name=excluded.customer_name,company_name=excluded.company_name,is_active=excluded.is_active,
phone=excluded.phone,email=excluded.email,address=excluded.address,updated_at=clock_timestamp()
WHERE fortpeck_staff_import.customers.local_edit_at IS NULL;
INSERT INTO fortpeck_staff_import.vehicles (source_id, customer_source_id, vin, year, make, model, "trim", vehicle_name, license_tag, license_state, engine, is_active, mileage)
SELECT source_id,customer_source_id,vin,year,make,model,"trim",vehicle_name,license_tag,license_state,engine,is_active,mileage FROM staged_vehicles
ON CONFLICT(source_id) DO UPDATE SET customer_source_id=excluded.customer_source_id,vin=excluded.vin,year=excluded.year,
make=excluded.make,model=excluded.model,"trim"=excluded."trim",vehicle_name=excluded.vehicle_name,license_tag=excluded.license_tag,
license_state=excluded.license_state,engine=excluded.engine,is_active=excluded.is_active,mileage=excluded.mileage,updated_at=clock_timestamp()
WHERE fortpeck_staff_import.vehicles.local_edit_at IS NULL;
DO $$
BEGIN
 IF EXISTS(SELECT 1 FROM staged_customers s LEFT JOIN fortpeck_staff_import.customers t USING(source_id) WHERE t.source_id IS NULL)
 OR EXISTS(SELECT 1 FROM staged_vehicles s LEFT JOIN fortpeck_staff_import.vehicles t USING(source_id) WHERE t.source_id IS NULL)
 THEN RAISE EXCEPTION 'Target reconciliation failed'; END IF;
END $$;
SELECT (SELECT count(*) FROM staged_customers) AS source_customers,
       (SELECT count(*) FROM staged_vehicles) AS source_vehicles,
       (SELECT count(*) FROM fortpeck_staff_import.customers) AS target_customers,
       (SELECT count(*) FROM fortpeck_staff_import.vehicles) AS target_vehicles,
       (SELECT count(*) FROM staged_customers s JOIN fortpeck_staff_import.customers t USING(source_id) WHERE t.local_edit_at IS NOT NULL) AS locally_edited_customers_preserved,
       (SELECT count(*) FROM staged_vehicles s JOIN fortpeck_staff_import.vehicles t USING(source_id) WHERE t.local_edit_at IS NOT NULL) AS locally_edited_vehicles_preserved;
-- Deliberately dry-run by default. Review aggregates/backup and change this
-- final statement to COMMIT only in a separately approved local operator copy.
ROLLBACK;
