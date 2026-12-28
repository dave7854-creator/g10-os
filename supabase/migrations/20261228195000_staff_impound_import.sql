BEGIN;
-- Active impound import: source snapshot remains immutable. No changes to towing_impounds,
-- fee/payment/release or notices, and no customer portal link.
CREATE TABLE fortpeck_staff_import.active_impounds (
  source_call_id text PRIMARY KEY CHECK (length(trim(source_call_id))>0),
  original_values jsonb NOT NULL CHECK (jsonb_typeof(original_values)='array' AND jsonb_array_length(original_values)=14 AND NOT jsonb_path_exists(original_values,'$[*] ? (@.type() != "string")')),
  current_values jsonb NOT NULL CHECK (jsonb_typeof(current_values)='array' AND jsonb_array_length(current_values)=14 AND NOT jsonb_path_exists(current_values,'$[*] ? (@.type() != "string")')),
  updated_at timestamptz NOT NULL DEFAULT now(),
  local_edit_at timestamptz,
  CHECK (original_values->>0=source_call_id),
  CHECK (length(trim(current_values->>0))>0)
);
ALTER TABLE fortpeck_staff_import.active_impounds ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON fortpeck_staff_import.active_impounds FROM PUBLIC,anon,authenticated;
CREATE UNIQUE INDEX unique_current_call_id ON fortpeck_staff_import.active_impounds ((current_values->>0));

CREATE FUNCTION public.fortpeck_staff_active_impounds()
RETURNS TABLE(source_call_id text, current_values jsonb, updated_at timestamptz)
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' STABLE AS $$
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS(SELECT 1 FROM fortpeck_staff_import.staff_access s WHERE s.auth_user_id=auth.uid() AND s.active)
 THEN RAISE EXCEPTION 'Staff access required' USING ERRCODE='42501'; END IF;
 RETURN QUERY SELECT i.source_call_id,i.current_values,i.updated_at
 FROM fortpeck_staff_import.active_impounds i ORDER BY i.source_call_id;
END $$;
REVOKE EXECUTE ON FUNCTION public.fortpeck_staff_active_impounds() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.fortpeck_staff_active_impounds() TO authenticated;

CREATE FUNCTION public.fortpeck_staff_save_impound(p_id text,p_expected timestamptz,p_values jsonb)
RETURNS text LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE changed integer;
BEGIN
 IF auth.uid() IS NULL OR NOT EXISTS(SELECT 1 FROM fortpeck_staff_import.staff_access s WHERE s.auth_user_id=auth.uid() AND s.active)
 THEN RAISE EXCEPTION 'Staff access required' USING ERRCODE='42501'; END IF;
 IF p_values IS NULL OR jsonb_typeof(p_values)<>'array' OR jsonb_array_length(p_values)<>14
 OR jsonb_path_exists(p_values,'$[*] ? (@.type() != "string")') OR length(trim(p_values->>0))=0
 THEN RAISE EXCEPTION 'Exact 14 text fields and call number required' USING ERRCODE='22023'; END IF;
 UPDATE fortpeck_staff_import.active_impounds SET current_values=p_values,updated_at=clock_timestamp(),local_edit_at=clock_timestamp()
 WHERE source_call_id=p_id AND updated_at=p_expected;
 GET DIAGNOSTICS changed=ROW_COUNT;
 IF changed<>1 THEN RAISE EXCEPTION 'Record changed or unavailable; reload before editing' USING ERRCODE='40001'; END IF;
 RETURN p_id;
END $$;
REVOKE EXECUTE ON FUNCTION public.fortpeck_staff_save_impound(text,timestamptz,jsonb) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.fortpeck_staff_save_impound(text,timestamptz,jsonb) TO authenticated;
COMMIT;
