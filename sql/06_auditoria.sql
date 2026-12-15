-- ============================================================================
-- CreaDent — Script 06: Triggers de Auditoría Automática e Inmutabilidad
-- Ejecutar conectado a 'creadent' como superusuario (postgres).
-- ============================================================================

SET ROLE odonto_owner;

-- Enmascara columnas PII (ci, telefono, email) antes de guardar en auditoría
-- para evitar fuga indirecta de datos sensibles hacia rol_auditor.
CREATE OR REPLACE FUNCTION odonto._sanitizar_json_paciente(p_json JSONB)
RETURNS JSONB
LANGUAGE sql
IMMUTABLE
AS $$
    SELECT CASE
        WHEN p_json IS NULL THEN NULL
        ELSE jsonb_build_object(
            'id',            p_json -> 'id',
            'nombre',        p_json -> 'nombre',
            'ci',            to_jsonb('*****' || RIGHT(COALESCE(p_json ->> 'ci', ''), 3)),
            'telefono',      to_jsonb('XXXXXX' || RIGHT(COALESCE(p_json ->> 'telefono', ''), 2)),
            'email',         to_jsonb(
                                 LEFT(COALESCE(p_json ->> 'email', ''), 2) || '****@' ||
                                 SPLIT_PART(COALESCE(p_json ->> 'email', ''), '@', 2)
                             ),
            'odontologo_id', p_json -> 'odontologo_id',
            'creado_en',     p_json -> 'creado_en'
        )
    END;
$$;

REVOKE ALL ON FUNCTION odonto._sanitizar_json_paciente(JSONB) FROM PUBLIC;

-- 1. Función de auditoría DML (INSERT, UPDATE, DELETE)
CREATE OR REPLACE FUNCTION odonto.fn_auditar_cambios()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, odonto
AS $$
DECLARE
    v_reg_id INT;
    v_antes  JSONB;
    v_desp   JSONB;
BEGIN
    IF TG_OP = 'INSERT' THEN
        v_reg_id := NEW.id;
        v_antes  := NULL;
        v_desp   := to_jsonb(NEW);
    ELSIF TG_OP = 'UPDATE' THEN
        v_reg_id := NEW.id;
        v_antes  := to_jsonb(OLD);
        v_desp   := to_jsonb(NEW);
    ELSIF TG_OP = 'DELETE' THEN
        v_reg_id := OLD.id;
        v_antes  := to_jsonb(OLD);
        v_desp   := NULL;
    END IF;

    IF TG_TABLE_NAME = 'pacientes' THEN
        v_antes := odonto._sanitizar_json_paciente(v_antes);
        v_desp  := odonto._sanitizar_json_paciente(v_desp);
    END IF;

    INSERT INTO odonto.auditoria (
        usuario_bd,
        aplicacion,
        ip_cliente,
        tabla,
        operacion,
        registro_id,
        datos_antes,
        datos_despues
    )
    VALUES (
        session_user,
        NULLIF(current_setting('application_name', true), ''),
        inet_client_addr(),
        TG_TABLE_NAME,
        TG_OP,
        v_reg_id,
        v_antes,
        v_desp
    );

    RETURN COALESCE(NEW, OLD);
END;
$$;

REVOKE ALL ON FUNCTION odonto.fn_auditar_cambios() FROM PUBLIC;

DROP TRIGGER IF EXISTS trg_auditar_pacientes ON odonto.pacientes;
CREATE TRIGGER trg_auditar_pacientes
    AFTER INSERT OR UPDATE OR DELETE ON odonto.pacientes
    FOR EACH ROW
    EXECUTE FUNCTION odonto.fn_auditar_cambios();

DROP TRIGGER IF EXISTS trg_auditar_citas ON odonto.citas_historiales;
CREATE TRIGGER trg_auditar_citas
    AFTER INSERT OR UPDATE OR DELETE ON odonto.citas_historiales
    FOR EACH ROW
    EXECUTE FUNCTION odonto.fn_auditar_cambios();

DROP TRIGGER IF EXISTS trg_auditar_tratamientos ON odonto.tratamientos;
CREATE TRIGGER trg_auditar_tratamientos
    AFTER INSERT OR UPDATE OR DELETE ON odonto.tratamientos
    FOR EACH ROW
    EXECUTE FUNCTION odonto.fn_auditar_cambios();

-- 2. Protección de inmutabilidad sobre odonto.auditoria (ni admin_clinica puede alterarla)
CREATE OR REPLACE FUNCTION odonto.fn_proteger_auditoria()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, odonto
AS $$
BEGIN
    RAISE EXCEPTION 'La bitácora de auditoría es inmutable.'
        USING ERRCODE = 'P0001';
END;
$$;

REVOKE ALL ON FUNCTION odonto.fn_proteger_auditoria() FROM PUBLIC;

DROP TRIGGER IF EXISTS trg_auditoria_inmutable_dml ON odonto.auditoria;
CREATE TRIGGER trg_auditoria_inmutable_dml
    BEFORE UPDATE OR DELETE ON odonto.auditoria
    FOR EACH ROW
    EXECUTE FUNCTION odonto.fn_proteger_auditoria();

DROP TRIGGER IF EXISTS trg_auditoria_inmutable_truncate ON odonto.auditoria;
CREATE TRIGGER trg_auditoria_inmutable_truncate
    BEFORE TRUNCATE ON odonto.auditoria
    FOR EACH STATEMENT
    EXECUTE FUNCTION odonto.fn_proteger_auditoria();

RESET ROLE;
