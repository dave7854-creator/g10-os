BEGIN;
-- Read-only archived original TRACS work orders and line items; no live accounting changes.
CREATE TABLE fortpeck_staff_import.tracs_history_orders (
 source_id text PRIMARY KEY CHECK(source_id ~ '^[0-9]+$'),
 customer_source_id text REFERENCES fortpeck_staff_import.customers(source_id),
 vehicle_source_id text REFERENCES fortpeck_staff_import.vehicles(source_id),
 work_order_number text,
 source_status text,
 source_created_on text,
 original_values jsonb NOT NULL CHECK(jsonb_typeof(original_values)='object'),
 imported_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE fortpeck_staff_import.tracs_history_lines (
 source_id text PRIMARY KEY CHECK(source_id ~ '^[0-9]+$'),
 work_order_source_id text NOT NULL REFERENCES fortpeck_staff_import.tracs_history_orders(source_id),
 original_values jsonb NOT NULL CHECK(jsonb_typeof(original_values)='object'),
 imported_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX staff_history_line_order_idx ON fortpeck_staff_import.tracs_history_lines(work_order_source_id);
CREATE INDEX staff_history_customer_idx ON fortpeck_staff_import.tracs_history_orders(customer_source_id);
CREATE INDEX staff_history_vehicle_idx ON fortpeck_staff_import.tracs_history_orders(vehicle_source_id);
ALTER TABLE fortpeck_staff_import.tracs_history_orders ENABLE ROW LEVEL SECURITY;
ALTER TABLE fortpeck_staff_import.tracs_history_lines ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON fortpeck_staff_import.tracs_history_orders,fortpeck_staff_import.tracs_history_lines FROM PUBLIC,anon,authenticated;
CREATE FUNCTION public.fortpeck_staff_tracs_history_search(p_query text)
RETURNS TABLE(source_id text, work_order_number text, source_status text, source_created_on text, customer_label text, vehicle_label text,line_count bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' STABLE AS $$
DECLARE needle text:=lower(trim(coalesce(p_query,'')));
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS(SELECT 1 FROM fortpeck_staff_import.staff_access s WHERE s.auth_user_id=auth.uid() AND s.active)
 THEN RAISE EXCEPTION 'Staff access required' USING ERRCODE='42501'; END IF;
 IF length(needle)<2 OR length(needle)>120 THEN RAISE EXCEPTION 'Search must contain 2–120 characters' USING ERRCODE='22023'; END IF;
 RETURN QUERY SELECT o.source_id,o.work_order_number,o.source_status,o.source_created_on,
 coalesce(c.customer_name,nullif(concat_ws(' ',c.first_name,c.last_name),''),c.company_name,'Unlinked customer'),
 concat_ws(' ',v.year,v.make,v.model,v.vin),
 (SELECT count(*) FROM fortpeck_staff_import.tracs_history_lines l WHERE l.work_order_source_id=o.source_id)
 FROM fortpeck_staff_import.tracs_history_orders o
 LEFT JOIN fortpeck_staff_import.customers c ON c.source_id=o.customer_source_id
 LEFT JOIN fortpeck_staff_import.vehicles v ON v.source_id=o.vehicle_source_id
 WHERE position(needle IN lower(concat_ws(' ',o.source_id,o.work_order_number,o.source_status,o.source_created_on,c.customer_name,c.first_name,c.last_name,c.company_name,c.phone,c.email,v.vin,v.make,v.model,v.license_tag)))>0
 ORDER BY o.source_id::numeric DESC LIMIT 100;
END $$;
REVOKE EXECUTE ON FUNCTION public.fortpeck_staff_tracs_history_search(text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.fortpeck_staff_tracs_history_search(text) TO authenticated;
CREATE FUNCTION public.fortpeck_staff_tracs_history_detail(p_id text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' STABLE AS $$
DECLARE result jsonb;
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS(SELECT 1 FROM fortpeck_staff_import.staff_access s WHERE s.auth_user_id=auth.uid() AND s.active)
 THEN RAISE EXCEPTION 'Staff access required' USING ERRCODE='42501'; END IF;
 SELECT jsonb_build_object('order',o.original_values,'lines',coalesce((SELECT jsonb_agg(l.original_values ORDER BY l.source_id::numeric)
 FROM fortpeck_staff_import.tracs_history_lines l WHERE l.work_order_source_id=o.source_id),'[]'::jsonb)) INTO result
 FROM fortpeck_staff_import.tracs_history_orders o WHERE o.source_id=p_id;
 RETURN result;
END $$;
REVOKE EXECUTE ON FUNCTION public.fortpeck_staff_tracs_history_detail(text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.fortpeck_staff_tracs_history_detail(text) TO authenticated;
COMMIT;
