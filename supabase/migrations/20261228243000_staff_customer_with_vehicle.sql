-- Operations only: atomically create a new customer and their first vehicle.
-- The existing private save functions validate both records and generate local IDs.
BEGIN;
CREATE FUNCTION public.fortpeck_staff_create_customer_vehicle(
 p_first text,p_last text,p_name text,p_company text,p_phone text,p_email text,p_address text,p_active boolean,
 p_vin text,p_year text,p_make text,p_model text,p_trim text,p_plate text,p_plate_state text,p_engine text,p_mileage numeric)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE cid text; vid text; result jsonb;
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS(SELECT 1 FROM fortpeck_staff_import.staff_access s WHERE s.auth_user_id=auth.uid() AND s.active)
 THEN RAISE EXCEPTION 'Staff access required' USING ERRCODE='42501'; END IF;
 -- VIN is optional; a plate or make and model can identify a vehicle.
 IF nullif(btrim(p_vin),'') IS NULL AND nullif(btrim(p_plate),'') IS NULL
 AND (nullif(btrim(p_make),'') IS NULL OR nullif(btrim(p_model),'') IS NULL)
 THEN RAISE EXCEPTION 'Enter VIN, plate, or vehicle make and model' USING ERRCODE='22023'; END IF;
 cid:=public.fortpeck_staff_save_customer(NULL,NULL,p_first,p_last,p_name,p_company,p_phone,p_email,p_address,p_active);
 -- Any validation or write error here propagates: the customer insert rolls back as well.
 vid:=public.fortpeck_staff_save_vehicle(NULL,NULL,cid,p_vin,p_year,p_make,p_model,p_trim,NULL,p_plate,p_plate_state,p_engine,p_mileage,true);
 SELECT jsonb_build_object(
 'customer_id',c.source_id,'first_name',c.first_name,'last_name',c.last_name,'phone',c.phone,'email',c.email,
 'address',c.address,'customer_name',c.customer_name,'company_name',c.company_name,'customer_active',c.is_active,
 'vehicle_id',v.source_id,'vin',v.vin,'year',v.year,'make',v.make,'model',v.model,'trim',v."trim",
 'mileage',v.mileage,'vehicle_name',v.vehicle_name,'license_tag',v.license_tag,'license_state',v.license_state,
 'engine',v.engine,'vehicle_active',v.is_active,'customer_updated_at',c.updated_at,'vehicle_updated_at',v.updated_at)
 INTO result FROM fortpeck_staff_import.customers c
 JOIN fortpeck_staff_import.vehicles v ON v.customer_source_id=c.source_id
 WHERE c.source_id=cid AND v.source_id=vid;
 IF result IS NULL THEN RAISE EXCEPTION 'Customer and vehicle could not be linked' USING ERRCODE='22023'; END IF;
 RETURN result;
END $$;
REVOKE ALL ON FUNCTION public.fortpeck_staff_create_customer_vehicle(text,text,text,text,text,text,text,boolean,text,text,text,text,text,text,text,text,numeric) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.fortpeck_staff_create_customer_vehicle(text,text,text,text,text,text,text,boolean,text,text,text,text,text,text,text,text,numeric) TO authenticated;
NOTIFY pgrst, 'reload schema';
COMMIT;
