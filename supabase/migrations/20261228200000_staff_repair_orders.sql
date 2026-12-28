BEGIN;
-- New manual repair work orders only; no historical invoices imported or invented.
CREATE SEQUENCE fortpeck_staff_import.repair_order_number;
CREATE TABLE fortpeck_staff_import.repair_orders (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 work_order_number text NOT NULL UNIQUE DEFAULT ('OPS-'||nextval('fortpeck_staff_import.repair_order_number'::regclass)::text),
 customer_source_id text NOT NULL REFERENCES fortpeck_staff_import.customers(source_id),
 vehicle_source_id text NOT NULL REFERENCES fortpeck_staff_import.vehicles(source_id),
 description text NOT NULL CHECK(length(trim(description))>0),
 notes text,
 status text NOT NULL DEFAULT 'estimate' CHECK(status IN ('estimate','approved','in_progress','waiting_parts','completed','cancelled')),
 created_at timestamptz NOT NULL DEFAULT now(),
 updated_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE fortpeck_staff_import.repair_orders ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON fortpeck_staff_import.repair_orders FROM PUBLIC,anon,authenticated;
REVOKE ALL ON SEQUENCE fortpeck_staff_import.repair_order_number FROM PUBLIC,anon,authenticated;

CREATE FUNCTION public.fortpeck_staff_repair_orders()
RETURNS TABLE(id uuid,work_order_number text,customer_id text,vehicle_id text, customer_name text,vehicle_label text,
 description text,notes text,status text,created_at timestamptz,updated_at timestamptz)
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' STABLE AS $$
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS(SELECT 1 FROM fortpeck_staff_import.staff_access s WHERE s.auth_user_id=auth.uid() AND s.active)
 THEN RAISE EXCEPTION 'Staff access required' USING ERRCODE='42501'; END IF;
 RETURN QUERY SELECT o.id,o.work_order_number,o.customer_source_id,o.vehicle_source_id,
 coalesce(c.customer_name,nullif(concat_ws(' ',c.first_name,c.last_name),''),c.company_name,'Unnamed customer'),
 concat_ws(' ',v.year,v.make,v.model,v.vin),o.description,o.notes,o.status,o.created_at,o.updated_at
 FROM fortpeck_staff_import.repair_orders o JOIN fortpeck_staff_import.customers c ON c.source_id=o.customer_source_id
 JOIN fortpeck_staff_import.vehicles v ON v.source_id=o.vehicle_source_id ORDER BY o.created_at DESC LIMIT 100;
END $$;
REVOKE EXECUTE ON FUNCTION public.fortpeck_staff_repair_orders() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.fortpeck_staff_repair_orders() TO authenticated;
CREATE FUNCTION public.fortpeck_staff_save_repair_order(
 p_id uuid,p_expected timestamptz,p_customer text,p_vehicle text,p_description text,p_notes text,p_status text)
RETURNS uuid LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE result_id uuid;
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS(SELECT 1 FROM fortpeck_staff_import.staff_access s WHERE s.auth_user_id=auth.uid() AND s.active)
 THEN RAISE EXCEPTION 'Staff access required' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM fortpeck_staff_import.vehicles v WHERE v.source_id=p_vehicle AND v.customer_source_id=p_customer)
 THEN RAISE EXCEPTION 'Select a vehicle belonging to the selected customer' USING ERRCODE='22023'; END IF;
 IF p_id IS NULL THEN
 INSERT INTO fortpeck_staff_import.repair_orders(customer_source_id,vehicle_source_id,description,notes,status)
 VALUES(p_customer,p_vehicle,p_description,p_notes,p_status) RETURNING id INTO result_id;
 ELSE
 UPDATE fortpeck_staff_import.repair_orders o SET customer_source_id=p_customer,vehicle_source_id=p_vehicle,description=p_description,notes=p_notes,status=p_status,updated_at=clock_timestamp()
 WHERE o.id=p_id AND o.updated_at=p_expected RETURNING o.id INTO result_id;
 IF result_id IS NULL THEN RAISE EXCEPTION 'Record changed or unavailable; reload before editing' USING ERRCODE='40001'; END IF;
 END IF;
 RETURN result_id;
END $$;
REVOKE EXECUTE ON FUNCTION public.fortpeck_staff_save_repair_order(uuid,timestamptz,text,text,text,text,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.fortpeck_staff_save_repair_order(uuid,timestamptz,text,text,text,text,text) TO authenticated;
COMMIT;
