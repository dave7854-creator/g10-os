BEGIN;
-- Live links are one-time Square checkouts, protected by a pending-order lock.
CREATE TABLE fortpeck_staff_import.square_repair_links (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), record_id text NOT NULL,
 amount_cents bigint NOT NULL CHECK(amount_cents>0 AND amount_cents<=100000000),
 revision timestamptz NOT NULL, location_id text NOT NULL,
 status text NOT NULL CHECK(status IN ('reserved','open','paid','canceled','review')),
 provider_link_id text UNIQUE, provider_order_id text UNIQUE, provider_payment_id text UNIQUE,
 provider_created_at timestamptz, provider_location_timezone text,
 hosted_url text, created_by uuid NOT NULL REFERENCES auth.users(id), created_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE fortpeck_staff_import.square_repair_links ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON fortpeck_staff_import.square_repair_links FROM PUBLIC,anon,authenticated;
CREATE UNIQUE INDEX square_one_pending_repair_link ON fortpeck_staff_import.square_repair_links(record_id)
 WHERE status IN ('reserved','open','review');

-- Serialize invoice edits, alternate payment changes, and link reservations on the base order.
CREATE FUNCTION fortpeck_staff_import.guard_square_pending_link()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE rid text; kind text;
BEGIN
 IF TG_OP='DELETE' THEN rid:=OLD.record_id;kind:=OLD.source_kind; ELSE rid:=NEW.record_id;kind:=NEW.source_kind; END IF;
 IF kind='Operations' THEN
 PERFORM 1 FROM fortpeck_staff_import.repair_orders r WHERE r.id::text=rid FOR UPDATE;
 IF EXISTS(SELECT 1 FROM fortpeck_staff_import.square_repair_links l WHERE l.record_id=rid AND l.status IN ('reserved','open','review'))
 THEN RAISE EXCEPTION 'Resolve or cancel pending online payment link first' USING ERRCODE='55000'; END IF;
 IF TG_TABLE_NAME='repair_payments' AND TG_OP IN ('UPDATE','DELETE') AND EXISTS(SELECT 1 FROM fortpeck_staff_import.square_repair_links l WHERE l.id::text=to_jsonb(OLD)->>'id' AND l.provider_payment_id IS NOT NULL)
 THEN RAISE EXCEPTION 'Provider payments must be reconciled through Square, not voided manually' USING ERRCODE='55000'; END IF;
 END IF;
 IF TG_OP='DELETE' THEN RETURN OLD; END IF; RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION fortpeck_staff_import.guard_square_pending_link() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER square_guard_invoice BEFORE INSERT OR UPDATE OR DELETE ON fortpeck_staff_import.repair_edits FOR EACH ROW EXECUTE FUNCTION fortpeck_staff_import.guard_square_pending_link();
CREATE TRIGGER square_guard_alternate_payment BEFORE INSERT OR UPDATE OR DELETE ON fortpeck_staff_import.repair_payments FOR EACH ROW EXECUTE FUNCTION fortpeck_staff_import.guard_square_pending_link();

CREATE FUNCTION fortpeck_staff_import.square_actor(p_actor uuid)
RETURNS void LANGUAGE plpgsql STABLE SET search_path='' AS $$
BEGIN
 IF p_actor IS NULL OR NOT EXISTS(SELECT 1 FROM fortpeck_staff_import.staff_access s WHERE s.auth_user_id=p_actor AND s.active)
 THEN RAISE EXCEPTION 'Staff access required' USING ERRCODE='42501'; END IF;
END $$;
REVOKE ALL ON FUNCTION fortpeck_staff_import.square_actor(uuid) FROM PUBLIC,anon,authenticated;

CREATE FUNCTION public.fortpeck_staff_square_link_state(p_record text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' STABLE AS $$
DECLARE l fortpeck_staff_import.square_repair_links;
BEGIN
 PERFORM fortpeck_staff_import.assert_repair_payment_order('Operations',p_record);
 SELECT * INTO l FROM fortpeck_staff_import.square_repair_links x WHERE x.record_id=p_record ORDER BY x.created_at DESC LIMIT 1;
 IF l.id IS NULL THEN RETURN NULL; END IF;
 RETURN jsonb_build_object('status',l.status,'id',l.id,'amount_cents',l.amount_cents,'url',CASE WHEN l.status='open' THEN l.hosted_url END);
END $$;
REVOKE ALL ON FUNCTION public.fortpeck_staff_square_link_state(text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.fortpeck_staff_square_link_state(text) TO authenticated;

CREATE FUNCTION public.fortpeck_square_reserve_service(p_actor uuid,p_record text,p_amount bigint,p_revision timestamptz,p_location text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE l fortpeck_staff_import.square_repair_links; e fortpeck_staff_import.repair_edits; due numeric;
BEGIN
 PERFORM fortpeck_staff_import.square_actor(p_actor);
 IF p_location IS NULL OR btrim(p_location)='' THEN RAISE EXCEPTION 'Location missing' USING ERRCODE='22023'; END IF;
 PERFORM 1 FROM fortpeck_staff_import.repair_orders r WHERE r.id::text=p_record FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Order missing' USING ERRCODE='22023'; END IF;
 SELECT * INTO l FROM fortpeck_staff_import.square_repair_links x WHERE x.record_id=p_record AND x.status IN ('reserved','open','review') FOR UPDATE;
 IF l.id IS NOT NULL THEN
 IF l.location_id<>p_location THEN RAISE EXCEPTION 'Existing checkout belongs to different location' USING ERRCODE='55000'; END IF;
 RETURN to_jsonb(l);
 END IF;
 IF EXISTS(SELECT 1 FROM fortpeck_staff_import.square_repair_links x WHERE x.record_id=p_record AND x.status='paid') THEN RAISE EXCEPTION 'A hosted payment was already collected; reconcile additional charges separately' USING ERRCODE='55000'; END IF;
 SELECT * INTO e FROM fortpeck_staff_import.repair_edits x WHERE x.source_kind='Operations' AND x.record_id=p_record;
 SELECT e.grand_total-coalesce(sum(p.amount) FILTER(WHERE p.voided_at IS NULL),0) INTO due FROM fortpeck_staff_import.repair_payments p WHERE p.source_kind='Operations' AND p.record_id=p_record;
 IF e.record_id IS NULL OR e.document_status<>'Invoice' OR e.updated_at IS DISTINCT FROM p_revision OR due IS NULL OR due<=0 OR due<>round(due,2) OR p_amount IS NULL OR due*100<>p_amount
 THEN RAISE EXCEPTION 'Saved balance changed' USING ERRCODE='40001'; END IF;
 INSERT INTO fortpeck_staff_import.square_repair_links(record_id,amount_cents,revision,location_id,status,created_by)
 VALUES(p_record,p_amount,p_revision,p_location,'reserved',p_actor) RETURNING * INTO l;
 RETURN to_jsonb(l);
END $$;
REVOKE ALL ON FUNCTION public.fortpeck_square_reserve_service(uuid,text,bigint,timestamptz,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.fortpeck_square_reserve_service(uuid,text,bigint,timestamptz,text) TO service_role;

CREATE FUNCTION public.fortpeck_square_read_service(p_actor uuid,p_record text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' STABLE AS $$
DECLARE l fortpeck_staff_import.square_repair_links;
BEGIN
 PERFORM fortpeck_staff_import.square_actor(p_actor);
 SELECT * INTO l FROM fortpeck_staff_import.square_repair_links x WHERE x.record_id=p_record ORDER BY x.created_at DESC LIMIT 1;
 IF l.id IS NULL THEN RETURN NULL; END IF; RETURN to_jsonb(l);
END $$;
REVOKE ALL ON FUNCTION public.fortpeck_square_read_service(uuid,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.fortpeck_square_read_service(uuid,text) TO service_role;

CREATE FUNCTION public.fortpeck_square_attach_service(p_actor uuid,p_id uuid,p_link text,p_order text,p_url text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE l fortpeck_staff_import.square_repair_links;
BEGIN
 PERFORM fortpeck_staff_import.square_actor(p_actor);
 IF p_link IS NULL OR p_order IS NULL OR p_url IS NULL OR p_url NOT LIKE 'https://square.link/%' THEN RAISE EXCEPTION 'Invalid hosted checkout' USING ERRCODE='22023'; END IF;
 SELECT * INTO l FROM fortpeck_staff_import.square_repair_links x WHERE x.id=p_id FOR UPDATE;
 IF l.id IS NULL OR l.status NOT IN ('reserved','open') OR (l.provider_link_id IS NOT NULL AND (l.provider_link_id<>p_link OR l.provider_order_id<>p_order OR l.hosted_url<>p_url))
 THEN RAISE EXCEPTION 'Link reservation changed' USING ERRCODE='40001'; END IF;
 UPDATE fortpeck_staff_import.square_repair_links x SET status='open',provider_link_id=p_link,provider_order_id=p_order,hosted_url=p_url WHERE x.id=p_id RETURNING * INTO l;
 RETURN to_jsonb(l);
END $$;
REVOKE ALL ON FUNCTION public.fortpeck_square_attach_service(uuid,uuid,text,text,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.fortpeck_square_attach_service(uuid,uuid,text,text,text) TO service_role;

-- Called only by Edge Function after independent provider API retrieval. No browser may confirm a payment.
CREATE FUNCTION public.fortpeck_square_resolve_service(p_actor uuid,p_id uuid,p_status text,p_provider_payment text DEFAULT NULL,p_amount bigint DEFAULT NULL,p_method text DEFAULT NULL,p_provider_created_at timestamptz DEFAULT NULL,p_location_timezone text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE l fortpeck_staff_import.square_repair_links;
BEGIN
 PERFORM fortpeck_staff_import.square_actor(p_actor);
 SELECT * INTO l FROM fortpeck_staff_import.square_repair_links x WHERE x.id=p_id;
 IF l.id IS NULL THEN RAISE EXCEPTION 'Link missing' USING ERRCODE='22023'; END IF;
 PERFORM 1 FROM fortpeck_staff_import.repair_orders r WHERE r.id::text=l.record_id FOR UPDATE;
 SELECT * INTO l FROM fortpeck_staff_import.square_repair_links x WHERE x.id=p_id FOR UPDATE;
 IF p_status='paid' THEN
 IF l.status='paid' AND l.provider_payment_id=p_provider_payment THEN RETURN to_jsonb(l); END IF;
 IF l.status<>'open' OR l.provider_order_id IS NULL OR p_provider_payment IS NULL OR p_amount IS DISTINCT FROM l.amount_cents OR p_method IS NULL OR p_method NOT IN ('Card','Other') OR p_provider_created_at IS NULL OR NOT isfinite(p_provider_created_at) OR p_location_timezone IS NULL
 OR NOT EXISTS(SELECT 1 FROM pg_catalog.pg_timezone_names z WHERE z.name=p_location_timezone)
 THEN RAISE EXCEPTION 'Provider payment requires review' USING ERRCODE='22023'; END IF;
 UPDATE fortpeck_staff_import.square_repair_links x SET status='paid',provider_payment_id=p_provider_payment,provider_created_at=p_provider_created_at,provider_location_timezone=p_location_timezone WHERE x.id=p_id RETURNING * INTO l;
 INSERT INTO fortpeck_staff_import.repair_payments(id,source_kind,record_id,amount,method,paid_on,reference,created_by)
 VALUES(l.id,'Operations',l.record_id,l.amount_cents::numeric/100,p_method,(p_provider_created_at AT TIME ZONE p_location_timezone)::date,'Verified Square hosted checkout',p_actor);
 ELSIF p_status='canceled' AND l.status IN ('open','canceled') AND l.provider_order_id IS NOT NULL THEN
 UPDATE fortpeck_staff_import.square_repair_links x SET status='canceled' WHERE x.id=p_id RETURNING * INTO l;
 ELSIF p_status='review' AND l.status IN ('open','paid','review') THEN
 UPDATE fortpeck_staff_import.square_repair_links x SET status='review' WHERE x.id=p_id RETURNING * INTO l;
 ELSE RAISE EXCEPTION 'Unconfirmed provider state' USING ERRCODE='22023'; END IF;
 RETURN to_jsonb(l);
END $$;
REVOKE ALL ON FUNCTION public.fortpeck_square_resolve_service(uuid,uuid,text,text,bigint,text,timestamptz,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.fortpeck_square_resolve_service(uuid,uuid,text,text,bigint,text,timestamptz,text) TO service_role;
NOTIFY pgrst,'reload schema';
COMMIT;
