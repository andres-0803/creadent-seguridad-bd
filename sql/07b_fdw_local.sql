-- ============================================================================
-- CreaDent — Script 07b (Versión Local / 1 sola PC o Laptop Windows)
-- Ejecutar conectado a 'creadent' como superusuario (postgres).
-- Enlaza 'creadent' -> 'db_laboratorio' por 127.0.0.1 mediante postgres_fdw
-- para poder probar el proyecto completo sin necesitar una segunda VM.
-- Requiere haber ejecutado previamente 07a_vm2_laboratorio.sql.
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS postgres_fdw SCHEMA public;

DROP SERVER IF EXISTS srv_laboratorio CASCADE;

CREATE SERVER srv_laboratorio
    FOREIGN DATA WRAPPER postgres_fdw
    OPTIONS (
        host   '127.0.0.1',
        port   '5432',
        dbname 'db_laboratorio'
    );

ALTER SERVER srv_laboratorio OWNER TO odonto_owner;

GRANT USAGE ON FOREIGN SERVER srv_laboratorio TO rol_admin, rol_odontologo, rol_auditor;

-- Mapeo explícito por rol (NUNCA FOR PUBLIC): todos conectan como usr_enlace_fdw (solo SELECT)
CREATE USER MAPPING FOR postgres
    SERVER srv_laboratorio
    OPTIONS (user 'usr_enlace_fdw', password 'FdwLab#2026');

CREATE USER MAPPING FOR odonto_owner
    SERVER srv_laboratorio
    OPTIONS (user 'usr_enlace_fdw', password 'FdwLab#2026');

CREATE USER MAPPING FOR admin_clinica
    SERVER srv_laboratorio
    OPTIONS (user 'usr_enlace_fdw', password 'FdwLab#2026');

CREATE USER MAPPING FOR dr_perez
    SERVER srv_laboratorio
    OPTIONS (user 'usr_enlace_fdw', password 'FdwLab#2026');

CREATE USER MAPPING FOR dra_lopez
    SERVER srv_laboratorio
    OPTIONS (user 'usr_enlace_fdw', password 'FdwLab#2026');

CREATE USER MAPPING FOR auditor
    SERVER srv_laboratorio
    OPTIONS (user 'usr_enlace_fdw', password 'FdwLab#2026');

SET ROLE odonto_owner;

CREATE FOREIGN TABLE odonto.insumos_remotos (
    id              INT,
    codigo          VARCHAR(20),
    nombre          VARCHAR(120),
    stock           INT,
    unidad          VARCHAR(30),
    precio_unitario NUMERIC(10, 2)
)
SERVER srv_laboratorio
OPTIONS (schema_name 'public', table_name 'insumos_dentales');

REVOKE ALL ON odonto.insumos_remotos FROM PUBLIC, rol_admin, rol_odontologo, rol_auditor;

-- Se otorga SELECT y UPDATE local a admin y odontólogo para demostrar en vivo
-- que la orden viaja por FDW a db_laboratorio y es rechazada (Confused Deputy -> 42501).
GRANT SELECT, UPDATE ON odonto.insumos_remotos TO rol_admin, rol_odontologo;
GRANT SELECT         ON odonto.insumos_remotos TO rol_auditor;

RESET ROLE;
