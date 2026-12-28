BEGIN;
CREATE FUNCTION public.fortpeck_staff_vehicle_history_amounts(p_vehicle text,p_offset integer DEFAULT 0,p_limit integer DEFAULT 25)
RETURNS TABLE(source_kind text,record_id text,work_order_number text,source_date text,source_status text,description text,line_count bigint,total text,total_basis text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' STABLE AS $$
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS(SELECT 1 FROM fortpeck_staff_import.staff_access s WHERE s.auth_user_id=auth.uid() AND s.active)
 THEN RAISE EXCEPTION 'Staff access required' USING ERRCODE='42501'; END IF;
 IF p_vehicle IS NULL OR btrim(p_vehicle)='' OR length(p_vehicle)>100 OR p_offset IS NULL OR p_offset<0 OR p_offset>100000 OR p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 50 THEN RAISE EXCEPTION 'Invalid page or vehicle key' USING ERRCODE='22023'; END IF;
 RETURN QUERY SELECT x.kind,x.rid,x.number,x.dt,x.status,x.descr,x.lines,x.amount,x.basis FROM (
 SELECT 'TRACS'::text AS kind,o.source_id AS rid,o.work_order_number AS number,CASE WHEN e.record_id IS NOT NULL THEN e.created_date::text ELSE o.source_created_on END AS dt,
 CASE WHEN e.record_id IS NOT NULL THEN e.document_status||coalesce(' · '||e.stage,'') WHEN o.source_status='Repair Order' AND lower(btrim(coalesce(o.original_values->>'WorkComplete','')))='true' AND nullif(btrim(o.original_values->>'CompletedOn'),'') IS NOT NULL THEN o.source_status||' · Completed' ELSE o.source_status END AS status,
 CASE WHEN e.record_id IS NOT NULL THEN e.invoice_notes ELSE o.original_values->>'Note' END AS descr,
 CASE WHEN e.record_id IS NOT NULL THEN jsonb_array_length(e.lines)::bigint ELSE arch.n END AS lines,
 coalesce(e.grand_total,arch.recorded_sum)::text AS amount,
 CASE WHEN e.record_id IS NOT NULL THEN 'Calculated charge lines' WHEN arch.has_parent THEN 'Recorded line sum — review linked charges' ELSE 'Recorded line sum — verify' END AS basis
 FROM fortpeck_staff_import.tracs_history_orders o LEFT JOIN fortpeck_staff_import.repair_edits e ON e.source_kind='TRACS' AND e.record_id=o.source_id
 LEFT JOIN LATERAL (SELECT count(*) AS n,CASE WHEN count(*)=count(amount) THEN sum(amount) END AS recorded_sum,coalesce(bool_or(parent_exists),false) AS has_parent FROM (SELECT CASE WHEN (l.original_values->>'Total') ~ '^[+-]?[0-9]{1,18}(\.[0-9]{1,8})?$' THEN (l.original_values->>'Total')::numeric END AS amount,EXISTS(SELECT 1 FROM fortpeck_staff_import.tracs_history_lines p WHERE p.source_id=l.original_values->>'ParentId' AND p.work_order_source_id=o.source_id) AS parent_exists FROM fortpeck_staff_import.tracs_history_lines l WHERE l.work_order_source_id=o.source_id) amounts) arch ON e.record_id IS NULL
 WHERE coalesce(e.vehicle_id,o.vehicle_source_id)=p_vehicle
 UNION ALL
 SELECT 'Operations',r.id::text,r.work_order_number,CASE WHEN e.record_id IS NOT NULL THEN e.created_date::text ELSE to_char(r.created_at AT TIME ZONE 'UTC','YYYY-MM-DD HH24:MI:SS') END,
 CASE WHEN e.record_id IS NOT NULL THEN e.document_status||coalesce(' · '||e.stage,'') ELSE r.status END,r.description,coalesce(jsonb_array_length(e.lines),0)::bigint,e.grand_total::text,'Calculated charge lines'
 FROM fortpeck_staff_import.repair_orders r LEFT JOIN fortpeck_staff_import.repair_edits e ON e.source_kind='Operations' AND e.record_id=r.id::text WHERE coalesce(e.vehicle_id,r.vehicle_source_id)=p_vehicle
 ) x ORDER BY fortpeck_staff_import.recorded_date(x.dt) DESC NULLS LAST,x.kind,x.rid OFFSET p_offset LIMIT p_limit;
END $$;
REVOKE ALL ON FUNCTION public.fortpeck_staff_vehicle_history_amounts(text,integer,integer) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.fortpeck_staff_vehicle_history_amounts(text,integer,integer) TO authenticated;
COMMIT;
