BEGIN;
-- Only the owner-controlled Operations database, after vehicle-browse migration.
CREATE FUNCTION public.fortpeck_staff_tracs_history_list(p_offset integer DEFAULT 0,p_limit integer DEFAULT 25)
RETURNS TABLE(source_id text,work_order_number text,source_status text,source_created_on text,customer_label text,vehicle_label text,line_count bigint,total_count bigint)
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' STABLE AS $$
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS(SELECT 1 FROM fortpeck_staff_import.staff_access s WHERE s.auth_user_id=auth.uid() AND s.active)
 THEN RAISE EXCEPTION 'Staff access required' USING ERRCODE='42501'; END IF;
 IF p_offset IS NULL OR p_offset<0 OR p_offset>100000 OR p_limit IS NULL OR p_limit NOT BETWEEN 1 AND 50
 THEN RAISE EXCEPTION 'Invalid page bounds' USING ERRCODE='22023'; END IF;
 RETURN QUERY SELECT o.source_id,o.work_order_number,o.source_status,o.source_created_on,
 coalesce(c.customer_name,nullif(concat_ws(' ',c.first_name,c.last_name),''),c.company_name,'Unlinked customer'),
 concat_ws(' ',v.year,v.make,v.model,v.vin),
 (SELECT count(*) FROM fortpeck_staff_import.tracs_history_lines l WHERE l.work_order_source_id=o.source_id),count(*) OVER()
 FROM fortpeck_staff_import.tracs_history_orders o
 LEFT JOIN fortpeck_staff_import.customers c ON c.source_id=o.customer_source_id
 LEFT JOIN fortpeck_staff_import.vehicles v ON v.source_id=o.vehicle_source_id
 ORDER BY fortpeck_staff_import.recorded_date(o.source_created_on) DESC NULLS LAST,o.source_id::numeric DESC
 OFFSET p_offset LIMIT p_limit;
END $$;
REVOKE EXECUTE ON FUNCTION public.fortpeck_staff_tracs_history_list(integer,integer) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.fortpeck_staff_tracs_history_list(integer,integer) TO authenticated;
COMMIT;
