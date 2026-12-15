-- ============================================================================
-- CreaDent — Script 05: Enmascaramiento Dinámico (v_pacientes) y Bóveda pgcrypto
-- Ejecutar conectado a 'creadent' como superusuario (postgres).
-- ============================================================================

SET ROLE odonto_owner;

-- ----------------------------------------------------------------------------
-- 1. Enmascaramiento Dinámico compatible con security_invoker = true y columnas PII restringidas
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION odonto.fn_enmascarar_pii(p_paciente_id INT, p_campo TEXT)
RETURNS TEXT
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, odonto
AS $$
DECLARE
    v_ci            VARCHAR(25);
    v_telefono      VARCHAR(25);
    v_email         VARCHAR(120);
    v_odontologo_id INT;
    v_autorizado    BOOLEAN := FALSE;
    v_es_admin      BOOLEAN := FALSE;
BEGIN
    SELECT p.ci, p.telefono, p.email, p.odontologo_id
    INTO v_ci, v_telefono, v_email, v_odontologo_id
    FROM odonto.pacientes p
    WHERE p.id = p_paciente_id;

    IF NOT FOUND THEN
        RETURN NULL;
    END IF;

    v_es_admin := pg_has_role(session_user, 'rol_admin', 'MEMBER');

    IF v_es_admin THEN
        v_autorizado := TRUE;
    ELSIF pg_has_role(session_user, 'rol_auditor', 'MEMBER') THEN
        v_autorizado := TRUE;
    ELSIF pg_has_role(session_user, 'rol_odontologo', 'MEMBER')
      AND v_odontologo_id = odonto.id_personal_actual() THEN
        v_autorizado := TRUE;
    END IF;

    IF NOT v_autorizado THEN
        RETURN NULL;
    END IF;

    RETURN CASE
        WHEN v_es_admin THEN
            CASE p_campo
                WHEN 'ci'       THEN v_ci
                WHEN 'telefono' THEN v_telefono
                WHEN 'email'    THEN v_email
                ELSE NULL
            END
        ELSE
            CASE p_campo
                WHEN 'ci'       THEN '*****' || RIGHT(v_ci, 3)
                WHEN 'telefono' THEN 'XXXXXX' || RIGHT(v_telefono, 2)
                WHEN 'email'    THEN LEFT(v_email, 2) || '****@' || SPLIT_PART(v_email, '@', 2)
                ELSE NULL
            END
    END;
END;
$$;

REVOKE ALL ON FUNCTION odonto.fn_enmascarar_pii(INT, TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION odonto.fn_enmascarar_pii(INT, TEXT) TO rol_admin, rol_odontologo, rol_auditor;

-- Vista principal para pacientes: security_invoker = true aplica el RLS de odonto.pacientes
CREATE OR REPLACE VIEW odonto.v_pacientes
WITH (security_invoker = true) AS
SELECT
    p.id,
    p.nombre,
    odonto.fn_enmascarar_pii(p.id, 'ci')       AS ci,
    odonto.fn_enmascarar_pii(p.id, 'telefono') AS telefono,
    odonto.fn_enmascarar_pii(p.id, 'email')    AS email,
    p.odontologo_id,
    p.creado_en
FROM odonto.pacientes p;

REVOKE ALL ON odonto.v_pacientes FROM PUBLIC;
GRANT SELECT ON odonto.v_pacientes TO rol_admin, rol_odontologo, rol_auditor;

-- ----------------------------------------------------------------------------
-- 2. Bóveda Clínica Cifrada (pgcrypto) sin acceso directo a la tabla
-- ----------------------------------------------------------------------------
REVOKE ALL ON odonto.boveda_clinica, odonto._secretos_boveda
FROM PUBLIC, rol_admin, rol_odontologo, rol_auditor;

CREATE OR REPLACE FUNCTION odonto.guardar_antecedente(p_paciente_id INT, p_texto TEXT)
RETURNS VOID
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = pg_catalog, odonto, public
AS $$
DECLARE
    v_llave TEXT;
BEGIN
    -- Secreto médico: solo el odontólogo tratante asignado al paciente puede guardar antecedentes
    IF NOT pg_has_role(session_user, 'rol_odontologo', 'MEMBER')
       OR NOT EXISTS (
           SELECT 1
           FROM odonto.pacientes p
           WHERE p.id = p_paciente_id
             AND p.odontologo_id = odonto.id_personal_actual()
       ) THEN
        RAISE EXCEPTION 'Acceso denegado: solo el odontólogo asignado puede actualizar antecedentes clínicos de este paciente.'
            USING ERRCODE = '42501';
    END IF;

    SELECT s.llave_maestra
    INTO v_llave
    FROM odonto._secretos_boveda s
    WHERE s.id = 1;

    IF v_llave IS NULL THEN
        RAISE EXCEPTION 'Llave maestra de bóveda no inicializada.';
    END IF;

    INSERT INTO odonto.boveda_clinica (paciente_id, antecedentes_cifrados, actualizado_en)
    VALUES (
        p_paciente_id,
        public.pgp_sym_encrypt(COALESCE(p_texto, ''), v_llave),
        CURRENT_TIMESTAMP
    )
    ON CONFLICT (paciente_id) DO UPDATE
        SET antecedentes_cifrados = EXCLUDED.antecedentes_cifrados,
            actualizado_en        = CURRENT_TIMESTAMP;

    -- Registra el evento de cifrado sin exponer el texto clínico en la bitácora
    INSERT INTO odonto.auditoria (
        usuario_bd, aplicacion, ip_cliente, tabla, operacion, registro_id, datos_antes, datos_despues
    )
    VALUES (
        session_user,
        NULLIF(current_setting('application_name', true), ''),
        inet_client_addr(),
        'boveda_clinica',
        'CIFRADO',
        p_paciente_id,
        NULL,
        jsonb_build_object('paciente_id', p_paciente_id, 'accion', 'Actualización cifrada de antecedentes')
    );
END;
$$;

REVOKE ALL ON FUNCTION odonto.guardar_antecedente(INT, TEXT) FROM PUBLIC, rol_admin, rol_auditor;
GRANT EXECUTE ON FUNCTION odonto.guardar_antecedente(INT, TEXT) TO rol_odontologo;

CREATE OR REPLACE FUNCTION odonto.ver_antecedente(p_paciente_id INT)
RETURNS TEXT
LANGUAGE plpgsql
VOLATILE
SECURITY DEFINER
SET search_path = pg_catalog, odonto, public
AS $$
DECLARE
    v_llave   TEXT;
    v_cifrado BYTEA;
    v_texto   TEXT;
BEGIN
    -- Secreto médico: ni admin_clinica ni auditor pueden descifrar; tampoco otro odontólogo
    IF NOT pg_has_role(session_user, 'rol_odontologo', 'MEMBER')
       OR NOT EXISTS (
           SELECT 1
           FROM odonto.pacientes p
           WHERE p.id = p_paciente_id
             AND p.odontologo_id = odonto.id_personal_actual()
       ) THEN
        RAISE EXCEPTION 'Acceso denegado: solo el odontólogo asignado puede descifrar antecedentes de este paciente.'
            USING ERRCODE = '42501';
    END IF;

    SELECT s.llave_maestra
    INTO v_llave
    FROM odonto._secretos_boveda s
    WHERE s.id = 1;

    SELECT b.antecedentes_cifrados
    INTO v_cifrado
    FROM odonto.boveda_clinica b
    WHERE b.paciente_id = p_paciente_id;

    IF v_cifrado IS NULL THEN
        RETURN NULL;
    END IF;

    v_texto := public.pgp_sym_decrypt(v_cifrado, v_llave);

    -- Toda lectura descifrada queda registrada en la bitácora inmutable (sin el texto clínico)
    INSERT INTO odonto.auditoria (
        usuario_bd, aplicacion, ip_cliente, tabla, operacion, registro_id, datos_antes, datos_despues
    )
    VALUES (
        session_user,
        NULLIF(current_setting('application_name', true), ''),
        inet_client_addr(),
        'boveda_clinica',
        'DESCIFRADO',
        p_paciente_id,
        NULL,
        jsonb_build_object('paciente_id', p_paciente_id, 'accion', 'Lectura descifrada de antecedentes')
    );

    RETURN v_texto;
END;
$$;

REVOKE ALL ON FUNCTION odonto.ver_antecedente(INT) FROM PUBLIC, rol_admin, rol_auditor;
GRANT EXECUTE ON FUNCTION odonto.ver_antecedente(INT) TO rol_odontologo;

RESET ROLE;
