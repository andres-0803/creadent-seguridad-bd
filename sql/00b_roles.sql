-- ============================================================================
-- CreaDent — Script 00b: Creación de roles de grupo y usuarios con SCRAM-SHA-256
-- Ejecutar conectado a la base de datos 'postgres' como superusuario (postgres).
-- ============================================================================

SET password_encryption = 'scram-sha-256';

DO $$
BEGIN
    -- ------------------------------------------------------------------------
    -- 1. Roles de grupo (NOLOGIN) para separación de privilegios
    -- ------------------------------------------------------------------------
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'odonto_owner') THEN
        CREATE ROLE odonto_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS NOREPLICATION;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'rol_admin') THEN
        CREATE ROLE rol_admin NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS NOREPLICATION;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'rol_odontologo') THEN
        CREATE ROLE rol_odontologo NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS NOREPLICATION;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'rol_auditor') THEN
        CREATE ROLE rol_auditor NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS NOREPLICATION;
    END IF;

    -- ------------------------------------------------------------------------
    -- 2. Usuarios de aplicación (LOGIN con SCRAM-SHA-256, sin privilegios DDL)
    -- ------------------------------------------------------------------------
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'admin_clinica') THEN
        CREATE ROLE admin_clinica LOGIN INHERIT
            NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS NOREPLICATION
            PASSWORD 'Admin#2026';
    ELSE
        ALTER ROLE admin_clinica LOGIN INHERIT
            NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS NOREPLICATION
            PASSWORD 'Admin#2026';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'dr_perez') THEN
        CREATE ROLE dr_perez LOGIN INHERIT
            NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS NOREPLICATION
            CONNECTION LIMIT 5
            VALID UNTIL '2027-12-31'
            PASSWORD 'Odonto#2026';
    ELSE
        ALTER ROLE dr_perez LOGIN INHERIT
            NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS NOREPLICATION
            CONNECTION LIMIT 5
            VALID UNTIL '2027-12-31'
            PASSWORD 'Odonto#2026';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'dra_lopez') THEN
        CREATE ROLE dra_lopez LOGIN INHERIT
            NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS NOREPLICATION
            CONNECTION LIMIT 5
            VALID UNTIL '2027-12-31'
            PASSWORD 'Odonto#2026';
    ELSE
        ALTER ROLE dra_lopez LOGIN INHERIT
            NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS NOREPLICATION
            CONNECTION LIMIT 5
            VALID UNTIL '2027-12-31'
            PASSWORD 'Odonto#2026';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'auditor') THEN
        CREATE ROLE auditor LOGIN INHERIT
            NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS NOREPLICATION
            CONNECTION LIMIT 3
            PASSWORD 'Audit#2026';
    ELSE
        ALTER ROLE auditor LOGIN INHERIT
            NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS NOREPLICATION
            CONNECTION LIMIT 3
            PASSWORD 'Audit#2026';
    END IF;
END
$$;

-- Límite de tiempo de consulta para evitar abuso/DoS en sesiones de odontólogos
ALTER ROLE rol_odontologo SET statement_timeout = '5s';

-- Asignación de membresías de grupo
GRANT rol_admin      TO admin_clinica;
GRANT rol_odontologo TO dr_perez;
GRANT rol_odontologo TO dra_lopez;
GRANT rol_auditor    TO auditor;
