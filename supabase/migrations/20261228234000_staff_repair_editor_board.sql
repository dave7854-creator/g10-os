BEGIN;
-- Combined read-only work board. Source status and amount remain unmodified.
CREATE OR REPLACE FUNCTION public.fortpeck_staff_repair_workboard(p_filter text DEFAULT 'all',p_query text DEFAULT '',p_sort text DEFAULT 'created',p_desc boolean DEFAULT true,p_offset integer DEFAULT 0,p_limit integer DEFAULT 25)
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
 CASE WHEN e.record_id IS NOT NULL THEN e.document_status||coalesce(' · '||e.stage,'') WHEN lower(btrim(coalesce(o.source_status,'')))='repair order' AND lower(btrim(coalesce(o.original_values->>'WorkComplete','')))='true' AND nullif(btrim(o.original_values->>'CompletedOn'),'') IS NOT NULL THEN o.source_status||' · Completed' ELSE o.source_status END AS display_status,
 v.vin AS vehicle_vin,CASE WHEN e.record_id IS NOT NULL THEN e.phone ELSE coalesce(nullif(btrim(o.original_values->>'ContactPhone'),''),nullif(btrim(o.original_values->>'PhoneNbr'),''),c.phone) END AS customer_phone,
 -- PaymentAppliedAmount is not an invoice total. No verified source bill-total field exists.
 CASE WHEN e.record_id IS NOT NULL THEN e.created_date::text ELSE o.source_created_on END AS display_date,coalesce(e.grand_total,arch.recorded_sum)::text AS amount,coalesce(e.customer_id,o.customer_source_id) AS cid,coalesce(e.vehicle_id,o.vehicle_source_id) AS vid,
 CASE WHEN e.record_id IS NOT NULL THEN 'Calculated charge lines' WHEN arch.has_parent THEN 'Recorded line sum — review linked charges' ELSE 'Recorded line sum — verify' END AS descr,e.invoice_notes AS work_notes,e.updated_at AS updated,NULL::timestamptz AS creation,
 CASE WHEN e.record_id IS NOT NULL THEN e.created_date ELSE fortpeck_staff_import.recorded_date(o.source_created_on) END AS sort_date,
 CASE WHEN e.record_id IS NOT NULL THEN CASE e.document_status WHEN 'Estimate' THEN 'estimates' WHEN 'Invoice' THEN 'invoices' WHEN 'Canceled' THEN 'canceled' WHEN 'Repair Order' THEN CASE WHEN e.stage='Completed' THEN 'completed' ELSE 'repair' END ELSE 'unknown' END ELSE CASE lower(btrim(coalesce(o.source_status,'')))
 WHEN 'estimate' THEN 'estimates' WHEN 'repair order' THEN CASE WHEN lower(btrim(coalesce(o.original_values->>'WorkComplete','')))='true' AND nullif(btrim(o.original_values->>'CompletedOn'),'') IS NOT NULL THEN 'completed' ELSE 'repair' END WHEN 'completed' THEN 'completed'
 WHEN 'invoice' THEN 'invoices' WHEN 'canceled' THEN 'canceled' WHEN 'cancelled' THEN 'canceled' ELSE 'unknown' END END AS category
 FROM fortpeck_staff_import.tracs_history_orders o
 LEFT JOIN fortpeck_staff_import.repair_edits e ON e.source_kind='TRACS' AND e.record_id=o.source_id
 LEFT JOIN LATERAL (SELECT CASE WHEN count(*)=count(amount) THEN sum(amount) END AS recorded_sum,coalesce(bool_or(parent_exists),false) AS has_parent FROM (SELECT CASE WHEN (l.original_values->>'Total') ~ '^[+-]?[0-9]{1,18}(\\.[0-9]{1,8})?
 LEFT JOIN fortpeck_staff_import.customers c ON c.source_id=coalesce(e.customer_id,o.customer_source_id)
 LEFT JOIN fortpeck_staff_import.vehicles v ON v.source_id=coalesce(e.vehicle_id,o.vehicle_source_id)
 UNION ALL
 SELECT 'Operations',r.id::text,r.work_order_number,coalesce(c.customer_name,nullif(concat_ws(' ',c.first_name,c.last_name),''),c.company_name,'Unnamed customer'),
 concat_ws(' ',v.year,v.make,v.model),CASE WHEN e.record_id IS NOT NULL THEN e.document_status||coalesce(' · '||e.stage,'') ELSE r.status END,v.vin,CASE WHEN e.record_id IS NOT NULL THEN e.phone ELSE c.phone END,CASE WHEN e.record_id IS NOT NULL THEN e.created_date::text ELSE to_char(r.created_at AT TIME ZONE 'UTC','YYYY-MM-DD HH24:MI:SS') END,e.grand_total::text,
 coalesce(e.customer_id,r.customer_source_id),coalesce(e.vehicle_id,r.vehicle_source_id),r.description,CASE WHEN e.record_id IS NOT NULL THEN e.invoice_notes ELSE r.notes END,coalesce(e.updated_at,r.updated_at),r.created_at,CASE WHEN e.record_id IS NOT NULL THEN e.created_date ELSE (r.created_at AT TIME ZONE 'UTC')::date END,
 CASE WHEN e.record_id IS NOT NULL THEN CASE e.document_status WHEN 'Estimate' THEN 'estimates' WHEN 'Invoice' THEN 'invoices' WHEN 'Canceled' THEN 'canceled' WHEN 'Repair Order' THEN CASE WHEN e.stage='Completed' THEN 'completed' ELSE 'repair' END ELSE 'unknown' END ELSE CASE WHEN r.status='estimate' THEN 'estimates' WHEN r.status='completed' THEN 'completed' WHEN r.status='cancelled' THEN 'canceled'
 WHEN r.status IN ('approved','in_progress','waiting_parts') THEN 'repair' ELSE 'unknown' END END
 FROM fortpeck_staff_import.repair_orders r LEFT JOIN fortpeck_staff_import.repair_edits e ON e.source_kind='Operations' AND e.record_id=r.id::text JOIN fortpeck_staff_import.customers c ON c.source_id=coalesce(e.customer_id,r.customer_source_id)
 JOIN fortpeck_staff_import.vehicles v ON v.source_id=coalesce(e.vehicle_id,r.vehicle_source_id)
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
 THEN (l.original_values->>'Total')::numeric END AS amount,EXISTS(SELECT 1 FROM fortpeck_staff_import.tracs_history_lines p WHERE p.source_id=l.original_values->>'ParentId' AND p.work_order_source_id=o.source_id) AS parent_exists FROM fortpeck_staff_import.tracs_history_lines l WHERE l.work_order_source_id=o.source_id) amounts) arch ON e.record_id IS NULL
 LEFT JOIN fortpeck_staff_import.customers c ON c.source_id=coalesce(e.customer_id,o.customer_source_id)
 LEFT JOIN fortpeck_staff_import.vehicles v ON v.source_id=coalesce(e.vehicle_id,o.vehicle_source_id)
 UNION ALL
 SELECT 'Operations',r.id::text,r.work_order_number,coalesce(c.customer_name,nullif(concat_ws(' ',c.first_name,c.last_name),''),c.company_name,'Unnamed customer'),
 concat_ws(' ',v.year,v.make,v.model),CASE WHEN e.record_id IS NOT NULL THEN e.document_status||coalesce(' · '||e.stage,'') ELSE r.status END,v.vin,CASE WHEN e.record_id IS NOT NULL THEN e.phone ELSE c.phone END,CASE WHEN e.record_id IS NOT NULL THEN e.created_date::text ELSE to_char(r.created_at AT TIME ZONE 'UTC','YYYY-MM-DD HH24:MI:SS') END,e.grand_total::text,
 coalesce(e.customer_id,r.customer_source_id),coalesce(e.vehicle_id,r.vehicle_source_id),r.description,CASE WHEN e.record_id IS NOT NULL THEN e.invoice_notes ELSE r.notes END,coalesce(e.updated_at,r.updated_at),r.created_at,CASE WHEN e.record_id IS NOT NULL THEN e.created_date ELSE (r.created_at AT TIME ZONE 'UTC')::date END,
 CASE WHEN e.record_id IS NOT NULL THEN CASE e.document_status WHEN 'Estimate' THEN 'estimates' WHEN 'Invoice' THEN 'invoices' WHEN 'Canceled' THEN 'canceled' WHEN 'Repair Order' THEN CASE WHEN e.stage='Completed' THEN 'completed' ELSE 'repair' END ELSE 'unknown' END ELSE CASE WHEN r.status='estimate' THEN 'estimates' WHEN r.status='completed' THEN 'completed' WHEN r.status='cancelled' THEN 'canceled'
 WHEN r.status IN ('approved','in_progress','waiting_parts') THEN 'repair' ELSE 'unknown' END END
 FROM fortpeck_staff_import.repair_orders r LEFT JOIN fortpeck_staff_import.repair_edits e ON e.source_kind='Operations' AND e.record_id=r.id::text JOIN fortpeck_staff_import.customers c ON c.source_id=coalesce(e.customer_id,r.customer_source_id)
 JOIN fortpeck_staff_import.vehicles v ON v.source_id=coalesce(e.vehicle_id,r.vehicle_source_id)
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
