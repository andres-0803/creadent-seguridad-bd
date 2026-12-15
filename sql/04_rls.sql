-- ============================================================================
-- CreaDent — Script 04: Control de Acceso Granular (Row Level Security)
-- Ejecutar conectado a 'creadent' como superusuario (postgres).
-- Habilita y fuerza RLS en odonto.pacientes y odonto.citas_historiales.
-- ============================================================================

SET ROLE odonto_owner;

-- Función auxiliar que resuelve el id de odonto.personal para el usuario conectado.
-- Se usa session_user porque dentro de funciones SECURITY DEFINER current_user
-- cambia al dueño (odonto_owner), mientras session_user conserva el login real.
CREATE OR REPLACE FUNCTION odonto.id_personal_actual()
RETURNS INT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = pg_catalog, odonto
AS $$
    SELECT p.id
    FROM odonto.personal p
    WHERE p.usuario_bd = session_user
      AND p.activo = TRUE
    LIMIT 1;
$$;

REVOKE ALL ON FUNCTION odonto.id_personal_actual() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION odonto.id_personal_actual() TO rol_admin, rol_odontologo, rol_auditor;

-- ----------------------------------------------------------------------------
-- 1. Activar y FORZAR RLS en ambas tablas clínicas
-- ----------------------------------------------------------------------------
ALTER TABLE odonto.pacientes ENABLE ROW LEVEL SECURITY;
ALTER TABLE odonto.pacientes FORCE ROW LEVEL SECURITY;

ALTER TABLE odonto.citas_historiales ENABLE ROW LEVEL SECURITY;
ALTER TABLE odonto.citas_historiales FORCE ROW LEVEL SECURITY;

-- ----------------------------------------------------------------------------
-- 2. Políticas RLS para odonto.pacientes
-- ----------------------------------------------------------------------------
DROP POLICY IF EXISTS pol_pacientes_owner_interno  ON odonto.pacientes;
DROP POLICY IF EXISTS pol_pacientes_admin_all      ON odonto.pacientes;
DROP POLICY IF EXISTS pol_pacientes_auditor_select ON odonto.pacientes;
DROP POLICY IF EXISTS pol_pacientes_odonto_select  ON odonto.pacientes;
DROP POLICY IF EXISTS pol_pacientes_odonto_insert  ON odonto.pacientes;
DROP POLICY IF EXISTS pol_pacientes_odonto_update  ON odonto.pacientes;

-- Permite a funciones SECURITY DEFINER propiedad de odonto_owner leer bajo FORCE RLS
CREATE POLICY pol_pacientes_owner_interno
    ON odonto.pacientes
    FOR SELECT
    TO odonto_owner
    USING (true);

CREATE POLICY pol_pacientes_admin_all
    ON odonto.pacientes
    FOR ALL
    TO rol_admin
    USING (true)
    WITH CHECK (true);

CREATE POLICY pol_pacientes_auditor_select
    ON odonto.pacientes
    FOR SELECT
    TO rol_auditor
    USING (true);

CREATE POLICY pol_pacientes_odonto_select
    ON odonto.pacientes
    FOR SELECT
    TO rol_odontologo
    USING (odontologo_id = odonto.id_personal_actual());

CREATE POLICY pol_pacientes_odonto_insert
    ON odonto.pacientes
    FOR INSERT
    TO rol_odontologo
    WITH CHECK (odontologo_id = odonto.id_personal_actual());

CREATE POLICY pol_pacientes_odonto_update
    ON odonto.pacientes
    FOR UPDATE
    TO rol_odontologo
    USING (odontologo_id = odonto.id_personal_actual())
    WITH CHECK (odontologo_id = odonto.id_personal_actual());

-- ----------------------------------------------------------------------------
-- 3. Políticas RLS para odonto.citas_historiales
-- ----------------------------------------------------------------------------
DROP POLICY IF EXISTS pol_citas_owner_interno  ON odonto.citas_historiales;
DROP POLICY IF EXISTS pol_citas_admin_all      ON odonto.citas_historiales;
DROP POLICY IF EXISTS pol_citas_auditor_select ON odonto.citas_historiales;
DROP POLICY IF EXISTS pol_citas_odonto_select  ON odonto.citas_historiales;
DROP POLICY IF EXISTS pol_citas_odonto_insert  ON odonto.citas_historiales;
DROP POLICY IF EXISTS pol_citas_odonto_update  ON odonto.citas_historiales;

CREATE POLICY pol_citas_owner_interno
    ON odonto.citas_historiales
    FOR SELECT
    TO odonto_owner
    USING (true);

CREATE POLICY pol_citas_admin_all
    ON odonto.citas_historiales
    FOR ALL
    TO rol_admin
    USING (true)
    WITH CHECK (true);

CREATE POLICY pol_citas_auditor_select
    ON odonto.citas_historiales
    FOR SELECT
    TO rol_auditor
    USING (true);

CREATE POLICY pol_citas_odonto_select
    ON odonto.citas_historiales
    FOR SELECT
    TO rol_odontologo
    USING (odontologo_id = odonto.id_personal_actual());

-- El odontólogo solo puede crear o reasignar citas para sus propios pacientes
CREATE POLICY pol_citas_odonto_insert
    ON odonto.citas_historiales
    FOR INSERT
    TO rol_odontologo
    WITH CHECK (
        odontologo_id = odonto.id_personal_actual()
        AND EXISTS (
            SELECT 1
            FROM odonto.pacientes p
            WHERE p.id = paciente_id
              AND p.odontologo_id = odonto.id_personal_actual()
        )
    );

CREATE POLICY pol_citas_odonto_update
    ON odonto.citas_historiales
    FOR UPDATE
    TO rol_odontologo
    USING (odontologo_id = odonto.id_personal_actual())
    WITH CHECK (
        odontologo_id = odonto.id_personal_actual()
        AND EXISTS (
            SELECT 1
            FROM odonto.pacientes p
            WHERE p.id = paciente_id
              AND p.odontologo_id = odonto.id_personal_actual()
        )
    );

RESET ROLE;
