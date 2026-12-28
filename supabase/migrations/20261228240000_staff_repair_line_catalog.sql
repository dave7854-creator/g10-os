BEGIN;
-- Private staff reusable parts and labor reference catalog. No automatic archive ingestion.
CREATE TABLE fortpeck_staff_import.repair_line_catalog (
 catalog_key text PRIMARY KEY,
 line_type text NOT NULL CHECK(line_type IN ('Labor','Part')),
 vehicle_scope text,
 supplier text,
 guide_provider text,
 guide_reference text,
 book_hours numeric CHECK(book_hours BETWEEN 0 AND 10000),
 supplier_cost numeric CHECK(supplier_cost BETWEEN 0 AND 1000000),
 item text,
 description text,
 last_qty numeric NOT NULL,
 last_rate numeric NOT NULL,
 updated_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
ALTER TABLE fortpeck_staff_import.repair_line_catalog ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON fortpeck_staff_import.repair_line_catalog FROM PUBLIC,anon,authenticated;
CREATE INDEX repair_line_catalog_type_recent ON fortpeck_staff_import.repair_line_catalog(line_type,updated_at DESC);

-- Use exact complete vehicle specification only; unknown engine/trim falls back to exact vehicle ID.
CREATE FUNCTION fortpeck_staff_import.repair_catalog_vehicle_scope(p_vehicle text)
RETURNS text LANGUAGE sql STABLE SET search_path='' AS $$
 SELECT CASE WHEN nullif(btrim(v.year),'') IS NOT NULL AND nullif(btrim(v.make),'') IS NOT NULL AND nullif(btrim(v.model),'') IS NOT NULL
 AND nullif(btrim(v.engine),'') IS NOT NULL AND nullif(btrim(v."trim"),'') IS NOT NULL
 THEN jsonb_build_array(lower(btrim(v.year)),lower(btrim(v.make)),lower(btrim(v.model)),lower(btrim(v.engine)),lower(btrim(v."trim")))::text
 ELSE 'vehicle:'||v.source_id END
 FROM fortpeck_staff_import.vehicles v WHERE v.source_id=p_vehicle
$$;
REVOKE ALL ON FUNCTION fortpeck_staff_import.repair_catalog_vehicle_scope(text) FROM PUBLIC,anon,authenticated;

CREATE FUNCTION public.fortpeck_staff_repair_catalog_search(p_type text,p_vehicle text,p_query text DEFAULT '')
RETURNS TABLE(catalog_key text,line_type text,supplier text,guide_provider text,guide_reference text,book_hours numeric,supplier_cost numeric,item text,description text,last_qty numeric,last_rate numeric,updated_at timestamptz)
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' STABLE AS $$
DECLARE needle text:=lower(btrim(coalesce(p_query,''))); scope text;
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS(SELECT 1 FROM fortpeck_staff_import.staff_access s WHERE s.auth_user_id=auth.uid() AND s.active)
 THEN RAISE EXCEPTION 'Staff access required' USING ERRCODE='42501'; END IF;
 IF p_type IS NULL OR p_type NOT IN ('Labor','Part') OR length(needle)>120 THEN RAISE EXCEPTION 'Invalid line catalog search' USING ERRCODE='22023'; END IF;
 IF p_type='Labor' THEN scope:=fortpeck_staff_import.repair_catalog_vehicle_scope(p_vehicle); IF scope IS NULL THEN RETURN; END IF; END IF;
 RETURN QUERY SELECT c.catalog_key,c.line_type,c.supplier,c.guide_provider,c.guide_reference,c.book_hours,c.supplier_cost,c.item,c.description,c.last_qty,c.last_rate,c.updated_at
 FROM fortpeck_staff_import.repair_line_catalog c WHERE c.line_type=p_type AND (p_type='Part' OR c.vehicle_scope=scope)
 AND (needle='' OR position(needle IN lower(concat_ws(' ',c.item,c.description,c.supplier,c.guide_provider,c.guide_reference)))>0)
 ORDER BY c.updated_at DESC,c.catalog_key LIMIT 25;
END $$;
REVOKE ALL ON FUNCTION public.fortpeck_staff_repair_catalog_search(text,text,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.fortpeck_staff_repair_catalog_search(text,text,text) TO authenticated;

-- Preserve prior validated financial/optimistic-lock implementation, then add staff-only metadata
-- in the same transaction. If any metadata validation/write fails, the entire order save rolls back.
ALTER FUNCTION public.fortpeck_staff_repair_editor_save(text,text,timestamptz,jsonb) RENAME TO fortpeck_staff_repair_editor_save_financial_base;
REVOKE ALL ON FUNCTION public.fortpeck_staff_repair_editor_save_financial_base(text,text,timestamptz,jsonb) FROM PUBLIC,anon,authenticated;
CREATE FUNCTION public.fortpeck_staff_repair_editor_save(p_kind text,p_id text,p_expected timestamptz,p_values jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE raw_line jsonb; safe_line jsonb; meta jsonb; saved jsonb; merged jsonb:='[]'::jsonb; i integer:=0;
 supplier_value text; provider_value text; reference_value text; book_value numeric; cost_value numeric; key_value text; scope_value text;
 line_kind text; item_value text; desc_value text; rid text;
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS(SELECT 1 FROM fortpeck_staff_import.staff_access s WHERE s.auth_user_id=auth.uid() AND s.active)
 THEN RAISE EXCEPTION 'Staff access required' USING ERRCODE='42501'; END IF;
 saved:=public.fortpeck_staff_repair_editor_save_financial_base(p_kind,p_id,p_expected,p_values);
 rid:=saved->>'record_id';
 IF rid IS NULL OR jsonb_typeof(saved->'lines')<>'array' THEN RAISE EXCEPTION 'Work order save unavailable' USING ERRCODE='22023'; END IF;
 FOR raw_line IN SELECT value FROM jsonb_array_elements(p_values->'lines') LOOP
 safe_line:=saved->'lines'->i;
 line_kind:=safe_line->>'type';item_value:=nullif(btrim(safe_line->>'item'),'');desc_value:=nullif(btrim(safe_line->>'description'),'');
 supplier_value:=nullif(btrim(raw_line->>'supplier'),'');provider_value:=nullif(btrim(raw_line->>'guide_provider'),'');reference_value:=nullif(btrim(raw_line->>'guide_reference'),'');
 book_value:=nullif(raw_line->>'book_hours','')::numeric;cost_value:=nullif(raw_line->>'supplier_cost','')::numeric;
 IF length(coalesce(supplier_value,''))>200 OR length(coalesce(provider_value,''))>200 OR length(coalesce(reference_value,''))>500
 OR (book_value IS NOT NULL AND (book_value<0 OR book_value>10000)) OR (cost_value IS NOT NULL AND (cost_value<0 OR cost_value>1000000))
 THEN RAISE EXCEPTION 'Invalid supplier or guide information' USING ERRCODE='22023'; END IF;
 IF line_kind<>'Labor' THEN provider_value:=NULL;reference_value:=NULL;book_value:=NULL; END IF;
 IF line_kind<>'Part' THEN supplier_value:=NULL;cost_value:=NULL; END IF;
 meta:=jsonb_build_object('supplier',supplier_value,'guide_provider',provider_value,'guide_reference',reference_value,'book_hours',book_value,'supplier_cost',cost_value);
 merged:=merged||jsonb_build_array(safe_line||meta);
 key_value:=NULL;scope_value:=NULL;
 IF raw_line->>'save_to_catalog'='true' AND line_kind='Part' AND item_value IS NOT NULL THEN
 key_value:=jsonb_build_array('Part',lower(coalesce(supplier_value,'manual')),lower(item_value))::text;
 ELSIF raw_line->>'save_to_catalog'='true' AND line_kind='Labor' AND coalesce(reference_value,desc_value,item_value) IS NOT NULL THEN
 scope_value:=fortpeck_staff_import.repair_catalog_vehicle_scope(saved->>'vehicle_id');
 IF scope_value IS NOT NULL THEN key_value:=jsonb_build_array('Labor',scope_value,lower(coalesce(provider_value,'manual')),lower(coalesce(reference_value,desc_value,item_value)))::text; END IF;
 END IF;
 IF key_value IS NOT NULL THEN
 INSERT INTO fortpeck_staff_import.repair_line_catalog(catalog_key,line_type,vehicle_scope,supplier,guide_provider,guide_reference,book_hours,supplier_cost,item,description,last_qty,last_rate)
 VALUES(key_value,line_kind,scope_value,supplier_value,provider_value,reference_value,book_value,cost_value,item_value,desc_value,(safe_line->>'qty')::numeric,(safe_line->>'rate')::numeric)
 ON CONFLICT(catalog_key) DO UPDATE SET supplier=excluded.supplier,guide_provider=excluded.guide_provider,guide_reference=excluded.guide_reference,
 book_hours=excluded.book_hours,supplier_cost=excluded.supplier_cost,item=excluded.item,description=excluded.description,last_qty=excluded.last_qty,last_rate=excluded.last_rate,updated_at=clock_timestamp();
 END IF;
 i:=i+1;
 END LOOP;
 UPDATE fortpeck_staff_import.repair_edits e SET lines=merged WHERE e.source_kind=p_kind AND e.record_id=rid;
 IF NOT FOUND THEN RAISE EXCEPTION 'Work order metadata unavailable' USING ERRCODE='22023'; END IF;
 RETURN saved||jsonb_build_object('lines',merged);
END $$;
REVOKE ALL ON FUNCTION public.fortpeck_staff_repair_editor_save(text,text,timestamptz,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.fortpeck_staff_repair_editor_save(text,text,timestamptz,jsonb) TO authenticated;
NOTIFY pgrst, 'reload schema';
COMMIT;
