-- ============================================================================
-- CreaDent — Script 03: Hardening inicial y privilegios de mínimo acceso
-- Ejecutar conectado a 'creadent' como superusuario (postgres).
-- ============================================================================

-- 1. Hardening inicial: revocar permisos implícitos de PUBLIC
REVOKE ALL ON DATABASE creadent FROM PUBLIC;
REVOKE ALL ON SCHEMA public FROM PUBLIC;
REVOKE ALL ON SCHEMA odonto FROM PUBLIC;

-- Permitir conexión a la BD y uso del esquema únicamente a los roles del sistema
GRANT CONNECT ON DATABASE creadent TO rol_admin, rol_odontologo, rol_auditor;
GRANT USAGE   ON SCHEMA odonto         TO rol_admin, rol_odontologo, rol_auditor;

-- Permite que las funciones SECURITY DEFINER de odonto_owner resuelvan pgcrypto en public
GRANT USAGE ON SCHEMA public TO odonto_owner;

-- 2. Matriz de privilegios sobre objetos propiedad de odonto_owner
SET ROLE odonto_owner;

REVOKE ALL ON ALL TABLES    IN SCHEMA odonto FROM PUBLIC, rol_admin, rol_odontologo, rol_auditor;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA odonto FROM PUBLIC, rol_admin, rol_odontologo, rol_auditor;

-- ----------------------------------------------------------------------------
-- ROL ADMIN (admin_clinica):
--   Gestión operativa total sobre tablas clínicas y solo lectura en auditoría.
--   Sin acceso directo a boveda_clinica ni a _secretos_boveda, y sin DDL.
-- ----------------------------------------------------------------------------
GRANT SELECT, INSERT, UPDATE, DELETE ON
    odonto.personal,
    odonto.tratamientos,
    odonto.pacientes,
    odonto.citas_historiales
TO rol_admin;

GRANT USAGE, SELECT ON SEQUENCE
    odonto.personal_id_seq,
    odonto.tratamientos_id_seq,
    odonto.pacientes_id_seq,
    odonto.citas_historiales_id_seq
TO rol_admin;

GRANT SELECT ON odonto.auditoria TO rol_admin;

-- ----------------------------------------------------------------------------
-- ROL ODONTÓLOGO (dr_perez, dra_lopez):
--   Solo lectura en catálogo de tratamientos y columnas no sensibles de personal.
--   En pacientes: SIN SELECT sobre columnas PII (ci, telefono, email), por lo que
--   "SELECT * FROM odonto.pacientes" será rechazado con SQLSTATE 42501.
--   En citas_historiales: SELECT/INSERT/UPDATE (sin DELETE).
--   Cero acceso a auditoria, boveda_clinica y _secretos_boveda.
-- ----------------------------------------------------------------------------
GRANT SELECT ON odonto.tratamientos TO rol_odontologo;
GRANT SELECT (id, nombre, especialidad, cargo, activo) ON odonto.personal TO rol_odontologo;

GRANT SELECT (id, nombre, odontologo_id, creado_en) ON odonto.pacientes TO rol_odontologo;
GRANT INSERT (nombre, ci, telefono, email, odontologo_id) ON odonto.pacientes TO rol_odontologo;
GRANT UPDATE (nombre, telefono, email) ON odonto.pacientes TO rol_odontologo;
GRANT USAGE, SELECT ON SEQUENCE odonto.pacientes_id_seq TO rol_odontologo;

GRANT SELECT, INSERT, UPDATE ON odonto.citas_historiales TO rol_odontologo;
GRANT USAGE, SELECT ON SEQUENCE odonto.citas_historiales_id_seq TO rol_odontologo;

-- ----------------------------------------------------------------------------
-- ROL AUDITOR (auditor):
--   Solo lectura sobre bitácora de auditoría, citas, tratamientos, personal y
--   columnas no-PII de pacientes (para consultar v_pacientes con security_invoker).
--   Cero permisos de escritura y cero acceso a boveda_clinica / _secretos_boveda.
-- ----------------------------------------------------------------------------
GRANT SELECT ON
    odonto.auditoria,
    odonto.tratamientos,
    odonto.citas_historiales
TO rol_auditor;

GRANT SELECT (id, nombre, especialidad, cargo, activo) ON odonto.personal TO rol_auditor;
GRANT SELECT (id, nombre, odontologo_id, creado_en)    ON odonto.pacientes TO rol_auditor;

RESET ROLE;
