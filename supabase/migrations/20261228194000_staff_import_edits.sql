BEGIN;
-- Caller must have authenticated Supabase identity explicitly in private allowlist.
-- Staff changes never alter source_id. New records use disjoint local UUID namespace.
CREATE FUNCTION public.fortpeck_staff_save_customer(
p_id text,p_expected timestamptz,p_first text,p_last text,p_name text,p_company text,
p_phone text,p_email text,p_address text,p_active boolean)
RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
DECLARE new_id text; changed integer;
BEGIN
IF auth.uid() IS NULL OR NOT EXISTS(SELECT 1 FROM fortpeck_staff_import.staff_access s WHERE s.auth_user_id=auth.uid() AND s.active)
THEN RAISE EXCEPTION 'Staff access required' USING ERRCODE='42501'; END IF;
IF length(trim(concat_ws(' ',p_first,p_last,p_name,p_company)))=0 THEN
RAISE EXCEPTION 'Customer name required' USING ERRCODE='22023'; END IF;
IF p_id IS NULL THEN
new_id:='local:'||gen_random_uuid()::text;
INSERT INTO fortpeck_staff_import.customers(source_id,first_name,last_name,customer_name,company_name,phone,email,address,is_active,local_edit_at,updated_at)
VALUES(new_id,p_first,p_last,p_name,p_company,p_phone,p_email,p_address,p_active,clock_timestamp(),clock_timestamp());
RETURN new_id;
END IF;
UPDATE fortpeck_staff_import.customers SET first_name=p_first,last_name=p_last,customer_name=p_name,company_name=p_company,
phone=p_phone,email=p_email,address=p_address,is_active=p_active,local_edit_at=clock_timestamp(),updated_at=clock_timestamp()
WHERE source_id=p_id AND updated_at=p_expected;
GET DIAGNOSTICS changed=ROW_COUNT;
IF changed<>1 THEN RAISE EXCEPTION 'Record changed or unavailable; reload before editing' USING ERRCODE='40001'; END IF;
RETURN p_id;
END $$;
REVOKE EXECUTE ON FUNCTION public.fortpeck_staff_save_customer(text,timestamptz,text,text,text,text,text,text,text,boolean) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.fortpeck_staff_save_customer(text,timestamptz,text,text,text,text,text,text,text,boolean) TO authenticated;

CREATE FUNCTION public.fortpeck_staff_save_vehicle(
p_id text,p_expected timestamptz,p_customer_id text,p_vin text,p_year text,p_make text,p_model text,p_trim text,p_name text,
p_plate text,p_state text,p_engine text,p_mileage numeric,p_active boolean)
RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $$
DECLARE new_id text; changed integer;
BEGIN
IF auth.uid() IS NULL OR NOT EXISTS(SELECT 1 FROM fortpeck_staff_import.staff_access s WHERE s.auth_user_id=auth.uid() AND s.active)
THEN RAISE EXCEPTION 'Staff access required' USING ERRCODE='42501'; END IF;
IF length(trim(concat_ws(' ',p_vin,p_make,p_model,p_name,p_plate)))=0 THEN
RAISE EXCEPTION 'Vehicle identification required' USING ERRCODE='22023'; END IF;
IF p_mileage IS NOT NULL AND (p_mileage<0 OR p_mileage::text IN ('NaN','Infinity','-Infinity')) THEN
RAISE EXCEPTION 'Mileage must be nonnegative' USING ERRCODE='22023'; END IF;
IF p_customer_id IS NOT NULL AND NOT EXISTS(SELECT 1 FROM fortpeck_staff_import.customers WHERE source_id=p_customer_id)
THEN RAISE EXCEPTION 'Customer not found' USING ERRCODE='22023'; END IF;
IF p_id IS NULL THEN
new_id:='local:'||gen_random_uuid()::text;
INSERT INTO fortpeck_staff_import.vehicles(source_id,customer_source_id,vin,year,make,model,"trim",vehicle_name,license_tag,license_state,engine,mileage,is_active,local_edit_at,updated_at)
VALUES(new_id,p_customer_id,p_vin,p_year,p_make,p_model,p_trim,p_name,p_plate,p_state,p_engine,p_mileage,p_active,clock_timestamp(),clock_timestamp());
RETURN new_id;
END IF;
UPDATE fortpeck_staff_import.vehicles SET customer_source_id=p_customer_id,vin=p_vin,year=p_year,make=p_make,model=p_model,"trim"=p_trim,
vehicle_name=p_name,license_tag=p_plate,license_state=p_state,engine=p_engine,mileage=p_mileage,is_active=p_active,
local_edit_at=clock_timestamp(),updated_at=clock_timestamp()
WHERE source_id=p_id AND updated_at=p_expected;
GET DIAGNOSTICS changed=ROW_COUNT;
IF changed<>1 THEN RAISE EXCEPTION 'Record changed or unavailable; reload before editing' USING ERRCODE='40001'; END IF;
RETURN p_id;
END $$;
REVOKE EXECUTE ON FUNCTION public.fortpeck_staff_save_vehicle(text,timestamptz,text,text,text,text,text,text,text,text,text,text,numeric,boolean) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.fortpeck_staff_save_vehicle(text,timestamptz,text,text,text,text,text,text,text,text,text,text,numeric,boolean) TO authenticated;
COMMIT;
