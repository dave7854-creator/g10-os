BEGIN;
-- Preserve source strings; normalize only for comparison. Invalid dates sort last.
CREATE FUNCTION fortpeck_staff_import.recorded_date(p_source text)
RETURNS date LANGUAGE plpgsql IMMUTABLE STRICT SET search_path='' AS $$
DECLARE m text[];
BEGIN
 m:=pg_catalog.regexp_match(p_source,'^([0-9]{1,2})/([0-9]{1,2})/([0-9]{4})([ T]|$)');
 IF m IS NOT NULL THEN RETURN pg_catalog.make_date(m[3]::integer,m[1]::integer,m[2]::integer); END IF;
 m:=pg_catalog.regexp_match(p_source,'^([0-9]{4})-([0-9]{2})-([0-9]{2})([ T]|$)');
 IF m IS NOT NULL THEN RETURN pg_catalog.make_date(m[1]::integer,m[2]::integer,m[3]::integer); END IF;
 RETURN NULL;
EXCEPTION WHEN datetime_field_overflow THEN RETURN NULL;
END $$;
REVOKE ALL ON FUNCTION fortpeck_staff_import.recorded_date(text) FROM PUBLIC,anon,authenticated;
-- Dedicated staff-only paginated browsing; preserve zero-result blank authorization probe.
CREATE FUNCTION public.fortpeck_staff_vehicle_list(p_sort text DEFAULT 'vehicle',p_offset integer DEFAULT 0,p_limit integer DEFAULT 25)
RETURNS TABLE(customer_id text,first_name text,last_name text,phone text,email text,address text,customer_name text,company_name text,customer_active boolean,
 vehicle_id text,vin text,year text,make text,model text,"trim" text,mileage numeric,vehicle_name text,license_tag text,license_state text,engine text,
 vehicle_active boolean,customer_updated_at timestamptz,vehicle_updated_at timestamptz,last_repair_date text,total_count bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' STABLE AS $$
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS(SELECT 1 FROM fortpeck_staff_import.staff_access s WHERE s.auth_user_id=auth.uid() AND s.active)
 THEN RAISE EXCEPTION 'Staff access required' USING ERRCODE='42501'; END IF;
 IF p_sort IS NULL OR p_sort NOT IN ('vehicle','customer','vin','last_repair') OR p_offset IS NULL OR p_offset<0 OR p_offset>100000 OR p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 50
 THEN RAISE EXCEPTION 'Invalid sort or page bounds' USING ERRCODE='22023'; END IF;
 RETURN QUERY
 SELECT c.source_id,c.first_name,c.last_name,c.phone,c.email,c.address,c.customer_name,c.company_name,c.is_active,
 v.source_id,v.vin,v.year,v.make,v.model,v."trim",v.mileage,v.vehicle_name,v.license_tag,v.license_state,v.engine,v.is_active,c.updated_at,v.updated_at,
 to_char(h.latest,'YYYY-MM-DD'),count(*) OVER()
 FROM fortpeck_staff_import.vehicles v
 LEFT JOIN fortpeck_staff_import.customers c ON c.source_id=v.customer_source_id
 LEFT JOIN LATERAL (
  SELECT max(candidate) AS latest FROM (
   SELECT fortpeck_staff_import.recorded_date(o.source_created_on) AS candidate FROM fortpeck_staff_import.tracs_history_orders o
   WHERE o.vehicle_source_id=v.source_id
   UNION ALL
   SELECT (r.created_at AT TIME ZONE 'UTC')::date FROM fortpeck_staff_import.repair_orders r
   WHERE r.vehicle_source_id=v.source_id AND r.status='completed'
  ) dates
 ) h ON true
 ORDER BY
 CASE WHEN p_sort='vehicle' THEN CASE WHEN v.year ~ '^[0-9]{4}$' THEN v.year END END DESC NULLS LAST,
 CASE WHEN p_sort='vehicle' THEN lower(v.make) END NULLS LAST,
 CASE WHEN p_sort='vehicle' THEN lower(v.model) END NULLS LAST,
 CASE WHEN p_sort='customer' THEN lower(coalesce(nullif(concat_ws(' ',c.last_name,c.first_name),''),c.customer_name,c.company_name)) END NULLS LAST,
 CASE WHEN p_sort='vin' THEN lower(v.vin) END NULLS LAST,
 CASE WHEN p_sort='last_repair' THEN h.latest END DESC NULLS LAST,
 v.source_id OFFSET p_offset LIMIT p_limit;
END $$;
REVOKE EXECUTE ON FUNCTION public.fortpeck_staff_vehicle_list(text,integer,integer) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.fortpeck_staff_vehicle_list(text,integer,integer) TO authenticated;

CREATE FUNCTION public.fortpeck_staff_vehicle_history(p_vehicle text,p_offset integer DEFAULT 0,p_limit integer DEFAULT 25)
RETURNS TABLE(source_kind text,record_id text,work_order_number text,source_date text,source_status text,description text,line_count bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' STABLE AS $$
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS(SELECT 1 FROM fortpeck_staff_import.staff_access s WHERE s.auth_user_id=auth.uid() AND s.active)
 THEN RAISE EXCEPTION 'Staff access required' USING ERRCODE='42501'; END IF;
 IF p_vehicle IS NULL OR btrim(p_vehicle)='' OR length(p_vehicle)>100 OR p_offset IS NULL OR p_offset<0 OR p_offset>100000 OR p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 50
 THEN RAISE EXCEPTION 'Invalid page or vehicle key' USING ERRCODE='22023'; END IF;
 RETURN QUERY
 SELECT x.source_kind,x.record_id,x.work_order_number,x.source_date,x.source_status,x.description,x.line_count FROM (
  SELECT 'TRACS'::text AS source_kind,o.source_id AS record_id,o.work_order_number,o.source_created_on AS source_date,o.source_status,
  o.original_values->>'Note' AS description,(SELECT count(*) FROM fortpeck_staff_import.tracs_history_lines l WHERE l.work_order_source_id=o.source_id) AS line_count
  FROM fortpeck_staff_import.tracs_history_orders o WHERE o.vehicle_source_id=p_vehicle
  UNION ALL
  SELECT 'Operations',r.id::text,r.work_order_number,to_char(r.created_at AT TIME ZONE 'UTC','YYYY-MM-DD HH24:MI:SS'),r.status,r.description,0::bigint
  FROM fortpeck_staff_import.repair_orders r WHERE r.vehicle_source_id=p_vehicle
 ) x ORDER BY fortpeck_staff_import.recorded_date(x.source_date) DESC NULLS LAST,x.source_kind,x.record_id OFFSET p_offset LIMIT p_limit;
END $$;
REVOKE EXECUTE ON FUNCTION public.fortpeck_staff_vehicle_history(text,integer,integer) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.fortpeck_staff_vehicle_history(text,integer,integer) TO authenticated;
COMMIT;
