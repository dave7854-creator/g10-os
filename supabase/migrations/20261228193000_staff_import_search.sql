-- Staff-only imported customer and vehicle search. Do not expose this schema via Data API.
BEGIN;
CREATE SCHEMA fortpeck_staff_import;
REVOKE ALL ON SCHEMA fortpeck_staff_import FROM PUBLIC, anon, authenticated;
CREATE TABLE fortpeck_staff_import.staff_access (
  auth_user_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  active boolean NOT NULL DEFAULT true
);
CREATE TABLE fortpeck_staff_import.customers (
  source_id text PRIMARY KEY CHECK (length(source_id) > 0),
  first_name text,
  last_name text,
  customer_name text,
  company_name text,
  is_active boolean,
  phone text,
  email text,
  address text,
  updated_at timestamptz NOT NULL DEFAULT now(),
  local_edit_at timestamptz
);
CREATE TABLE fortpeck_staff_import.vehicles (
  source_id text PRIMARY KEY CHECK (length(source_id) > 0),
  customer_source_id text REFERENCES fortpeck_staff_import.customers(source_id),
  vin text,
  year text,
  make text,
  model text,
  "trim" text,
  vehicle_name text,
  license_tag text,
  license_state text,
  engine text,
  is_active boolean,
  mileage numeric,
  updated_at timestamptz NOT NULL DEFAULT now(),
  local_edit_at timestamptz
);
ALTER TABLE fortpeck_staff_import.staff_access ENABLE ROW LEVEL SECURITY;
ALTER TABLE fortpeck_staff_import.customers ENABLE ROW LEVEL SECURITY;
ALTER TABLE fortpeck_staff_import.vehicles ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON ALL TABLES IN SCHEMA fortpeck_staff_import FROM PUBLIC, anon, authenticated;
CREATE INDEX staff_import_vehicle_customer ON fortpeck_staff_import.vehicles(customer_source_id);

-- Deliberately limited RPC: all data lives in private schema; explicit operator allowlist,
-- not user-editable metadata, employee UUID, public PIN or client role.
CREATE FUNCTION public.fortpeck_staff_import_search(search_text text)
RETURNS TABLE(customer_id text, first_name text, last_name text, phone text, email text,
  address text, customer_name text, company_name text, customer_active boolean,
  vehicle_id text, vin text, year text, make text, model text, "trim" text, mileage numeric,
  vehicle_name text, license_tag text, license_state text, engine text, vehicle_active boolean, customer_updated_at timestamptz, vehicle_updated_at timestamptz)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' STABLE
AS $$
DECLARE needle text := lower(trim(coalesce(search_text,'')));
        phone_needle text := regexp_replace(needle,'[^0-9]','','g');
BEGIN
  IF auth.uid() IS NULL OR NOT EXISTS (
     SELECT 1 FROM fortpeck_staff_import.staff_access s WHERE s.auth_user_id=auth.uid() AND s.active
  ) THEN RAISE EXCEPTION 'Staff access required' USING ERRCODE='42501'; END IF;
  IF length(needle) < 2 OR length(needle) > 120 THEN
      RAISE EXCEPTION 'Search must contain 2–120 characters' USING ERRCODE='22023';
  END IF;
  RETURN QUERY
  SELECT c.source_id,c.first_name,c.last_name,c.phone,c.email,c.address,c.customer_name,c.company_name,c.is_active,
         v.source_id,v.vin,v.year,v.make,v.model,v."trim",v.mileage,v.vehicle_name,v.license_tag,v.license_state,v.engine,v.is_active,c.updated_at,v.updated_at
  FROM fortpeck_staff_import.customers c
  FULL JOIN fortpeck_staff_import.vehicles v ON c.source_id=v.customer_source_id
  WHERE position(needle IN lower(concat_ws(' ', c.first_name,c.last_name,c.customer_name,c.company_name,c.phone,c.email,c.address,v.vin,v.year,v.make,v.model,v."trim",v.vehicle_name,v.license_tag,v.license_state,v.engine))) > 0
     OR (length(phone_needle)>=3 AND needle ~ '^[0-9() +.-]+$' AND
          position(phone_needle IN regexp_replace(coalesce(c.phone,''),'[^0-9]','','g'))>0)
  ORDER BY c.last_name NULLS LAST,c.first_name NULLS LAST,c.source_id NULLS LAST,v.source_id NULLS LAST
  LIMIT 50;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.fortpeck_staff_import_search(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fortpeck_staff_import_search(text) TO authenticated;
COMMIT;
