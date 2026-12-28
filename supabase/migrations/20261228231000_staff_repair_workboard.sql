BEGIN;
-- Combined read-only work board. Source status and amount remain unmodified.
CREATE FUNCTION public.fortpeck_staff_repair_workboard(p_filter text DEFAULT 'all',p_query text DEFAULT '',p_sort text DEFAULT 'created',p_desc boolean DEFAULT true,p_offset integer DEFAULT 0,p_limit integer DEFAULT 25)
RETURNS TABLE(source_kind text,record_id text,work_order_number text,customer_name text,vehicle_label text,status text,vin text,phone text,created text,total text,customer_id text,vehicle_id text,description text,notes text,updated_at timestamptz,created_at timestamptz,total_count bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' STABLE AS $$
DECLARE needle text:=lower(btrim(coalesce(p_query,'')));
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS(SELECT 1 FROM fortpeck_staff_import.staff_access s WHERE s.auth_user_id=auth.uid() AND s.active)
 THEN RAISE EXCEPTION 'Staff access required' USING ERRCODE='42501'; END IF;
 IF p_filter IS NULL OR p_filter NOT IN ('estimates','repair','completed','invoices','canceled','all')
 OR p_sort IS NULL OR p_sort NOT IN ('number','customer','vehicle','status','vin','phone','created','total') OR p_desc IS NULL
 OR length(needle)>120 OR (length(needle)>0 AND length(needle)<2)
 OR p_offset IS NULL OR p_offset<0 OR p_offset>100000 OR p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 50
 THEN RAISE EXCEPTION 'Invalid board filters or bounds' USING ERRCODE='22023'; END IF;
 RETURN QUERY WITH combined AS (
 SELECT 'TRACS'::text AS kind,o.source_id AS rid,o.work_order_number AS number,
 coalesce(c.customer_name,nullif(concat_ws(' ',c.first_name,c.last_name),''),c.company_name,'Unlinked customer') AS cname,
 concat_ws(' ',v.year,v.make,v.model) AS vehicle,
 CASE WHEN lower(btrim(coalesce(o.source_status,'')))='repair order' AND lower(btrim(coalesce(o.original_values->>'WorkComplete','')))='true' AND nullif(btrim(o.original_values->>'CompletedOn'),'') IS NOT NULL THEN o.source_status||' · Completed' ELSE o.source_status END AS display_status,
 v.vin AS vehicle_vin,coalesce(nullif(btrim(o.original_values->>'ContactPhone'),''),nullif(btrim(o.original_values->>'PhoneNbr'),''),c.phone) AS customer_phone,
 -- PaymentAppliedAmount is not an invoice total. No verified source bill-total field exists.
 o.source_created_on AS display_date,NULL::text AS amount,o.customer_source_id AS cid,o.vehicle_source_id AS vid,
 NULL::text AS descr,NULL::text AS work_notes,NULL::timestamptz AS updated,NULL::timestamptz AS creation,
 fortpeck_staff_import.recorded_date(o.source_created_on) AS sort_date,
 CASE lower(btrim(coalesce(o.source_status,'')))
 WHEN 'estimate' THEN 'estimates' WHEN 'repair order' THEN CASE WHEN lower(btrim(coalesce(o.original_values->>'WorkComplete','')))='true' AND nullif(btrim(o.original_values->>'CompletedOn'),'') IS NOT NULL THEN 'completed' ELSE 'repair' END WHEN 'completed' THEN 'completed'
 WHEN 'invoice' THEN 'invoices' WHEN 'canceled' THEN 'canceled' WHEN 'cancelled' THEN 'canceled' ELSE 'unknown' END AS category
 FROM fortpeck_staff_import.tracs_history_orders o
 LEFT JOIN fortpeck_staff_import.customers c ON c.source_id=o.customer_source_id
 LEFT JOIN fortpeck_staff_import.vehicles v ON v.source_id=o.vehicle_source_id
 UNION ALL
 SELECT 'Operations',r.id::text,r.work_order_number,coalesce(c.customer_name,nullif(concat_ws(' ',c.first_name,c.last_name),''),c.company_name,'Unnamed customer'),
 concat_ws(' ',v.year,v.make,v.model),r.status,v.vin,c.phone,to_char(r.created_at AT TIME ZONE 'UTC','YYYY-MM-DD HH24:MI:SS'),NULL::text,
 r.customer_source_id,r.vehicle_source_id,r.description,r.notes,r.updated_at,r.created_at,(r.created_at AT TIME ZONE 'UTC')::date,
 CASE WHEN r.status='estimate' THEN 'estimates' WHEN r.status='completed' THEN 'completed' WHEN r.status='cancelled' THEN 'canceled'
 WHEN r.status IN ('approved','in_progress','waiting_parts') THEN 'repair' ELSE 'unknown' END
 FROM fortpeck_staff_import.repair_orders r JOIN fortpeck_staff_import.customers c ON c.source_id=r.customer_source_id
 JOIN fortpeck_staff_import.vehicles v ON v.source_id=r.vehicle_source_id
 ), filtered AS (
 SELECT b.*,CASE WHEN b.amount ~ '^[+-]?[0-9]{1,18}(\.[0-9]{1,8})?$' THEN b.amount::numeric END AS sort_amount,
 CASE p_sort WHEN 'number' THEN b.number WHEN 'customer' THEN lower(b.cname) WHEN 'vehicle' THEN lower(b.vehicle)
 WHEN 'status' THEN lower(b.display_status) WHEN 'vin' THEN b.vehicle_vin WHEN 'phone' THEN b.customer_phone END AS sort_text
 FROM combined b WHERE (p_filter='all' OR b.category=p_filter)
 AND (needle='' OR position(needle IN lower(concat_ws(' ',b.number,b.cname,b.vehicle,b.display_status,b.vehicle_vin,b.customer_phone,b.display_date)))>0)
 )
 SELECT f.kind,f.rid,f.number,f.cname,f.vehicle,f.display_status,f.vehicle_vin,f.customer_phone,f.display_date,f.amount,
 f.cid,f.vid,f.descr,f.work_notes,f.updated,f.creation,count(*) OVER()
 FROM filtered f ORDER BY
 CASE WHEN p_sort='created' AND p_desc THEN f.sort_date END DESC NULLS LAST,
 CASE WHEN p_sort='created' AND NOT p_desc THEN f.sort_date END ASC NULLS LAST,
 CASE WHEN p_sort='total' AND p_desc THEN f.sort_amount END DESC NULLS LAST,
 CASE WHEN p_sort='total' AND NOT p_desc THEN f.sort_amount END ASC NULLS LAST,
 CASE WHEN p_desc THEN f.sort_text END DESC NULLS LAST,
 CASE WHEN NOT p_desc THEN f.sort_text END ASC NULLS LAST,
 f.sort_date DESC NULLS LAST,f.kind,f.rid OFFSET p_offset LIMIT p_limit;
END $$;
REVOKE EXECUTE ON FUNCTION public.fortpeck_staff_repair_workboard(text,text,text,boolean,integer,integer) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.fortpeck_staff_repair_workboard(text,text,text,boolean,integer,integer) TO authenticated;
COMMIT;
