BEGIN;
CREATE TABLE fortpeck_staff_import.repair_edits (
 source_kind text NOT NULL CHECK(source_kind IN ('TRACS','Operations')),
 record_id text NOT NULL,
 customer_id text REFERENCES fortpeck_staff_import.customers(source_id),
 vehicle_id text REFERENCES fortpeck_staff_import.vehicles(source_id),
 phone text,
 document_status text NOT NULL CHECK(document_status IN ('Estimate','Repair Order','Invoice','Canceled')),
 stage text CHECK(stage IN ('Waiting for Approval','Approved','Waiting for Parts','In Progress','Completed')),
 created_date date,
 odometer_in numeric CHECK(odometer_in>=0), odometer_out numeric CHECK(odometer_out>=0),
 invoice_notes text, shop_percent numeric CHECK(shop_percent BETWEEN 0 AND 100),
 lines jsonb NOT NULL CHECK(jsonb_typeof(lines)='array'),
 labor_total numeric NOT NULL, parts_total numeric NOT NULL, items_total numeric NOT NULL,
 shop_total numeric NOT NULL, grand_total numeric NOT NULL,
 updated_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(source_kind,record_id)
);
ALTER TABLE fortpeck_staff_import.repair_edits ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON fortpeck_staff_import.repair_edits FROM PUBLIC,anon,authenticated;
CREATE FUNCTION public.fortpeck_staff_repair_customer_vehicles(p_customer text)
RETURNS TABLE(vehicle_id text,vehicle_label text,vin text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' STABLE AS $$
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS(SELECT 1 FROM fortpeck_staff_import.staff_access s WHERE s.auth_user_id=auth.uid() AND s.active)
 THEN RAISE EXCEPTION 'Staff access required' USING ERRCODE='42501'; END IF;
 RETURN QUERY SELECT v.source_id,coalesce(nullif(concat_ws(' ',v.year,v.make,v.model,v."trim"),''),v.vehicle_name,'Vehicle'),v.vin
 FROM fortpeck_staff_import.vehicles v WHERE v.customer_source_id=p_customer ORDER BY v.year DESC,v.make,v.model,v.source_id;
END $$;
REVOKE ALL ON FUNCTION public.fortpeck_staff_repair_customer_vehicles(text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.fortpeck_staff_repair_customer_vehicles(text) TO authenticated;

CREATE FUNCTION public.fortpeck_staff_repair_editor_get(p_kind text,p_id text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' STABLE AS $$
DECLARE e fortpeck_staff_import.repair_edits; o fortpeck_staff_import.tracs_history_orders; r fortpeck_staff_import.repair_orders;
 c fortpeck_staff_import.customers; v fortpeck_staff_import.vehicles; result jsonb;
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS(SELECT 1 FROM fortpeck_staff_import.staff_access s WHERE s.auth_user_id=auth.uid() AND s.active)
 THEN RAISE EXCEPTION 'Staff access required' USING ERRCODE='42501'; END IF;
 IF p_kind NOT IN ('TRACS','Operations') OR p_id IS NULL OR length(p_id)>100 THEN RAISE EXCEPTION 'Invalid work order key' USING ERRCODE='22023'; END IF;
 SELECT * INTO e FROM fortpeck_staff_import.repair_edits x WHERE x.source_kind=p_kind AND x.record_id=p_id;
 IF p_kind='TRACS' THEN
 SELECT * INTO o FROM fortpeck_staff_import.tracs_history_orders x WHERE x.source_id=p_id;
 IF NOT FOUND THEN RETURN NULL; END IF;
 result:=jsonb_build_object('source_kind',p_kind,'record_id',p_id,'work_order_number',o.work_order_number,'customer_id',o.customer_source_id,'vehicle_id',o.vehicle_source_id,
 'phone',coalesce(nullif(btrim(o.original_values->>'ContactPhone'),''),nullif(btrim(o.original_values->>'PhoneNbr'),'')),
 'document_status',o.source_status,'stage',CASE WHEN lower(btrim(coalesce(o.original_values->>'WorkComplete','')))='true' AND nullif(btrim(o.original_values->>'CompletedOn'),'') IS NOT NULL THEN 'Completed' WHEN lower(btrim(coalesce(o.original_values->>'SubStatus','')))='waiting for approval' THEN 'Waiting for Approval' WHEN lower(btrim(coalesce(o.original_values->>'SubStatus','')))='in progress' THEN 'In Progress' WHEN lower(btrim(coalesce(o.original_values->>'SubStatus','')))='completed' THEN 'Completed' END,
 'created_date',fortpeck_staff_import.recorded_date(o.source_created_on),'odometer_in',o.original_values->>'OdometerIn','odometer_out',o.original_values->>'OdometerOut','invoice_notes',o.original_values->>'Note','shop_percent',NULL,
 'original_stage',o.original_values->>'SubStatus','hierarchy_review_required',EXISTS(SELECT 1 FROM fortpeck_staff_import.tracs_history_lines child JOIN fortpeck_staff_import.tracs_history_lines parent ON parent.source_id=child.original_values->>'ParentId' AND parent.work_order_source_id=child.work_order_source_id WHERE child.work_order_source_id=o.source_id),'lines',coalesce((SELECT jsonb_agg(jsonb_build_object('source_id',l.source_id,'parent_id',l.original_values->>'ParentId','type',l.original_values->>'ItemType','item',l.original_values->>'ItemCode','description',coalesce(nullif(l.original_values->>'Description',''),l.original_values->>'DisplayItem'),'qty',l.original_values->>'Qty','rate',l.original_values->>'UnitPrice','original_qty',l.original_values->>'Qty','original_rate',l.original_values->>'UnitPrice','original_total',l.original_values->>'Total','notes',l.original_values->>'Note','total',l.original_values->>'Total') ORDER BY l.source_id::numeric) FROM fortpeck_staff_import.tracs_history_lines l WHERE l.work_order_source_id=o.source_id),'[]'::jsonb),'updated_at',NULL);
 ELSE
 SELECT * INTO r FROM fortpeck_staff_import.repair_orders x WHERE x.id::text=p_id;
 IF NOT FOUND THEN RETURN NULL; END IF;
 result:=jsonb_build_object('source_kind',p_kind,'record_id',p_id,'work_order_number',r.work_order_number,'customer_id',r.customer_source_id,'vehicle_id',r.vehicle_source_id,
 'document_status',CASE WHEN r.status='estimate' THEN 'Estimate' WHEN r.status='cancelled' THEN 'Canceled' ELSE 'Repair Order' END,
 'stage',CASE r.status WHEN 'estimate' THEN 'Waiting for Approval' WHEN 'approved' THEN 'Approved' WHEN 'waiting_parts' THEN 'Waiting for Parts' WHEN 'in_progress' THEN 'In Progress' WHEN 'completed' THEN 'Completed' END,
 'created_date',(r.created_at AT TIME ZONE 'UTC')::date,'invoice_notes',r.notes,'description',r.description,'lines','[]'::jsonb,'updated_at',NULL);
 END IF;
 IF e.record_id IS NOT NULL THEN result:=result||to_jsonb(e); END IF;
 SELECT * INTO c FROM fortpeck_staff_import.customers x WHERE x.source_id=result->>'customer_id';
 SELECT * INTO v FROM fortpeck_staff_import.vehicles x WHERE x.source_id=result->>'vehicle_id';
 RETURN result||jsonb_build_object('customer_name',coalesce(c.customer_name,nullif(concat_ws(' ',c.first_name,c.last_name),''),c.company_name),'phone',coalesce(result->>'phone',c.phone),
 'vehicle_label',concat_ws(' ',v.year,v.make,v.model),'vin',v.vin);
END $$;
REVOKE ALL ON FUNCTION public.fortpeck_staff_repair_editor_get(text,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.fortpeck_staff_repair_editor_get(text,text) TO authenticated;

CREATE FUNCTION public.fortpeck_staff_repair_editor_save(p_kind text,p_id text,p_expected timestamptz,p_values jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE e fortpeck_staff_import.repair_edits; rid text:=p_id; cid text; vid text; doc text; st text; dt date; odo_in numeric; odo_out numeric; pct numeric; lines jsonb; l jsonb; qty numeric; rate numeric; amount numeric; labor numeric:=0; parts numeric:=0; items numeric:=0; supplies numeric:=0; clean jsonb:='[]'::jsonb; base_id uuid; base_status text; original_line jsonb; sid text; seen text[]:='{}';
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS(SELECT 1 FROM fortpeck_staff_import.staff_access s WHERE s.auth_user_id=auth.uid() AND s.active)
 THEN RAISE EXCEPTION 'Staff access required' USING ERRCODE='42501'; END IF;
 IF p_kind NOT IN ('TRACS','Operations') OR p_values IS NULL OR jsonb_typeof(p_values)<>'object' THEN RAISE EXCEPTION 'Invalid work order' USING ERRCODE='22023'; END IF;
 cid:=nullif(p_values->>'customer_id',''); vid:=nullif(p_values->>'vehicle_id','');doc:=p_values->>'document_status';st:=nullif(p_values->>'stage','');
 IF doc IS NULL OR doc NOT IN ('Estimate','Repair Order','Invoice','Canceled') OR (st IS NOT NULL AND st NOT IN ('Waiting for Approval','Approved','Waiting for Parts','In Progress','Completed'))
 THEN RAISE EXCEPTION 'Invalid status or stage' USING ERRCODE='22023'; END IF;
 IF p_kind='TRACS' AND EXISTS(SELECT 1 FROM fortpeck_staff_import.tracs_history_lines child JOIN fortpeck_staff_import.tracs_history_lines parent ON parent.source_id=child.original_values->>'ParentId' AND parent.work_order_source_id=child.work_order_source_id WHERE child.work_order_source_id=rid)
 AND coalesce(p_values->>'reviewed_hierarchy','false')<>'true' THEN RAISE EXCEPTION 'Review original parent and child charges before saving' USING ERRCODE='22023'; END IF;
 IF cid IS NULL OR vid IS NULL OR NOT EXISTS(SELECT 1 FROM fortpeck_staff_import.vehicles v WHERE v.source_id=vid AND v.customer_source_id=cid)
 THEN RAISE EXCEPTION 'Select a vehicle belonging to the selected customer' USING ERRCODE='22023'; END IF;
 dt:=nullif(p_values->>'created_date','')::date;odo_in:=nullif(p_values->>'odometer_in','')::numeric;odo_out:=nullif(p_values->>'odometer_out','')::numeric;pct:=nullif(p_values->>'shop_percent','')::numeric;
 IF (odo_in IS NOT NULL AND (odo_in<0 OR odo_in>1000000000)) OR (odo_out IS NOT NULL AND (odo_out<0 OR odo_out>1000000000)) OR (pct IS NOT NULL AND (pct<0 OR pct>100))
 THEN RAISE EXCEPTION 'Invalid mileage or shop percentage' USING ERRCODE='22023'; END IF;
 lines:=p_values->'lines';
 IF lines IS NULL OR jsonb_typeof(lines)<>'array' OR jsonb_array_length(lines)>500 THEN RAISE EXCEPTION 'Invalid charge lines' USING ERRCODE='22023'; END IF;
 FOR l IN SELECT value FROM jsonb_array_elements(lines) LOOP
 IF jsonb_typeof(l)<>'object' OR coalesce(l->>'type','') NOT IN ('Labor','Part','Item','Charge','Tire','Note','Job','Wheel') OR length(coalesce(l->>'item',''))>500 OR length(coalesce(l->>'description',''))>10000 OR length(coalesce(l->>'notes',''))>10000
 THEN RAISE EXCEPTION 'Invalid charge line' USING ERRCODE='22023'; END IF;
 qty:=nullif(l->>'qty','')::numeric; rate:=nullif(l->>'rate','')::numeric;
 IF qty IS NULL OR rate IS NULL OR abs(qty)>1000000 OR abs(rate)>1000000 THEN RAISE EXCEPTION 'Enter quantity and rate' USING ERRCODE='22023'; END IF;
 amount:=round(qty*rate,2);
 sid:=nullif(l->>'source_id','');original_line:=NULL;
 IF sid IS NOT NULL THEN
 IF p_kind<>'TRACS' OR sid=ANY(seen) THEN RAISE EXCEPTION 'Invalid original charge reference' USING ERRCODE='22023'; END IF;
 SELECT x.original_values INTO original_line FROM fortpeck_staff_import.tracs_history_lines x WHERE x.source_id=sid AND x.work_order_source_id=rid;
 IF NOT FOUND THEN RAISE EXCEPTION 'Original charge does not belong to order' USING ERRCODE='22023'; END IF;
 seen:=array_append(seen,sid);
 IF qty=(original_line->>'Qty')::numeric AND rate=(original_line->>'UnitPrice')::numeric THEN amount:=(original_line->>'Total')::numeric; END IF;
 END IF;
 IF l->>'type'='Labor' THEN labor:=labor+amount; ELSIF l->>'type' IN ('Part','Tire','Wheel') THEN parts:=parts+amount; ELSE items:=items+amount; END IF;
 clean:=clean||jsonb_build_array(jsonb_build_object('source_id',sid,'parent_id',original_line->>'ParentId','original_qty',original_line->>'Qty','original_rate',original_line->>'UnitPrice','original_total',original_line->>'Total','type',l->>'type','item',l->>'item','description',l->>'description','notes',l->>'notes','qty',qty,'rate',rate,'total',amount));
 END LOOP;
 supplies:=round(labor*coalesce(pct,0)/100,2);
 IF rid IS NULL THEN
 IF p_kind<>'Operations' OR p_expected IS NOT NULL THEN RAISE EXCEPTION 'Invalid new work order' USING ERRCODE='22023'; END IF;
 base_status:=CASE WHEN doc='Canceled' THEN 'cancelled' WHEN doc='Estimate' THEN 'estimate' WHEN st='Completed' THEN 'completed' WHEN st='Waiting for Parts' THEN 'waiting_parts' WHEN st='In Progress' THEN 'in_progress' ELSE 'approved' END;
 INSERT INTO fortpeck_staff_import.repair_orders(customer_source_id,vehicle_source_id,description,notes,status)
 VALUES(cid,vid,coalesce(nullif(clean->0->>'description',''),nullif(p_values->>'invoice_notes',''),'Work order'),p_values->>'invoice_notes',base_status) RETURNING id INTO base_id;
 rid:=base_id::text;
 ELSIF (p_kind='TRACS' AND NOT EXISTS(SELECT 1 FROM fortpeck_staff_import.tracs_history_orders o WHERE o.source_id=rid)) OR
 (p_kind='Operations' AND NOT EXISTS(SELECT 1 FROM fortpeck_staff_import.repair_orders r WHERE r.id::text=rid)) THEN
 RAISE EXCEPTION 'Work order not found' USING ERRCODE='22023';
 END IF;
 SELECT * INTO e FROM fortpeck_staff_import.repair_edits x WHERE x.source_kind=p_kind AND x.record_id=rid FOR UPDATE;
 IF e.record_id IS NOT NULL AND e.updated_at IS DISTINCT FROM p_expected OR e.record_id IS NULL AND p_expected IS NOT NULL THEN RAISE EXCEPTION 'Work order changed; reload' USING ERRCODE='40001'; END IF;
 IF e.record_id IS NULL THEN
 INSERT INTO fortpeck_staff_import.repair_edits(source_kind,record_id,customer_id,vehicle_id,phone,document_status,stage,created_date,odometer_in,odometer_out,invoice_notes,shop_percent,lines,labor_total,parts_total,items_total,shop_total,grand_total)
 VALUES(p_kind,rid,cid,vid,p_values->>'phone',doc,st,dt,odo_in,odo_out,p_values->>'invoice_notes',pct,clean,labor,parts,items,supplies,labor+parts+items+supplies);
 ELSE
 UPDATE fortpeck_staff_import.repair_edits x SET customer_id=cid,vehicle_id=vid,phone=p_values->>'phone',document_status=doc,stage=st,created_date=dt,odometer_in=odo_in,odometer_out=odo_out,invoice_notes=p_values->>'invoice_notes',shop_percent=pct,lines=clean,labor_total=labor,parts_total=parts,items_total=items,shop_total=supplies,grand_total=labor+parts+items+supplies,updated_at=clock_timestamp()
 WHERE x.source_kind=p_kind AND x.record_id=rid;
 END IF;
 RETURN public.fortpeck_staff_repair_editor_get(p_kind,rid);
EXCEPTION WHEN unique_violation THEN RAISE EXCEPTION 'Work order changed; reload' USING ERRCODE='40001';
END $$;
REVOKE ALL ON FUNCTION public.fortpeck_staff_repair_editor_save(text,text,timestamptz,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.fortpeck_staff_repair_editor_save(text,text,timestamptz,jsonb) TO authenticated;
COMMIT;
