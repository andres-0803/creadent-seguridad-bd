-- ============================================================================
-- CreaDent — Script 07a: Servidor Remoto de Laboratorio (VM 2: srv-lab-remoto)
-- Ejecutar conectado a 'postgres' como superusuario (postgres) en VM 2.
-- Crea db_laboratorio, tabla insumos_dentales (20 registros) y usr_enlace_fdw
-- con privilegio estricto de SOLO LECTURA (anti Confused Deputy).
-- ============================================================================

SET password_encryption = 'scram-sha-256';

DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'lab_owner') THEN
        CREATE ROLE lab_owner NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS NOREPLICATION;
    END IF;

    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'usr_enlace_fdw') THEN
        CREATE ROLE usr_enlace_fdw LOGIN
            NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS NOREPLICATION
            CONNECTION LIMIT 10
            PASSWORD 'FdwLab#2026';
    ELSE
        ALTER ROLE usr_enlace_fdw LOGIN
            NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS NOREPLICATION
            CONNECTION LIMIT 10
            PASSWORD 'FdwLab#2026';
    END IF;
END
$$;

DROP DATABASE IF EXISTS db_laboratorio WITH (FORCE);

CREATE DATABASE db_laboratorio
    OWNER lab_owner
    ENCODING 'UTF8';

\connect db_laboratorio

-- Hardening inicial y mínimo privilegio en db_laboratorio
REVOKE ALL ON DATABASE db_laboratorio FROM PUBLIC;
REVOKE ALL ON SCHEMA public FROM PUBLIC;

GRANT CONNECT ON DATABASE db_laboratorio TO usr_enlace_fdw;
GRANT USAGE   ON SCHEMA public          TO usr_enlace_fdw;

SET ROLE lab_owner;

CREATE TABLE public.insumos_dentales (
    id              SERIAL PRIMARY KEY,
    codigo          VARCHAR(20)    NOT NULL UNIQUE,
    nombre          VARCHAR(120)   NOT NULL,
    stock           INT            NOT NULL CHECK (stock >= 0),
    unidad          VARCHAR(30)    NOT NULL,
    precio_unitario NUMERIC(10, 2) NOT NULL CHECK (precio_unitario > 0)
);

-- 20 registros realistas de laboratorio dental (incluye ítems con stock bajo <= 5)
INSERT INTO public.insumos_dentales (codigo, nombre, stock, unidad, precio_unitario)
VALUES
    ('LAB-01', 'Corona de Zirconio Monolítico',          18, 'unidades',  650.00),
    ('LAB-02', 'Resina Compuesta Nanohíbrida A2',        42, 'jeringas',  120.00),
    ('LAB-03', 'Implante de Titanio Grado 5 (4.0mm)',     4, 'unidades', 1200.00),
    ('LAB-04', 'Carilla Estética de Disilicato E-max',    9, 'unidades',  890.00),
    ('LAB-05', 'Anestesia Lidocaína 2% + Epinefrina',    65, 'cartuchos',  18.50),
    ('LAB-06', 'Alginato Cromático de Impresión',        24, 'bolsas',     85.00),
    ('LAB-07', 'Silicona de Adición Liviana + Pesada',    5, 'kits',      340.00),
    ('LAB-08', 'Limas Rotatorias NiTi Endodoncia',       16, 'blísteres', 210.00),
    ('LAB-09', 'Gutapercha Estéril Conos #25-#40',       30, 'cajas',      55.00),
    ('LAB-10', 'Cemento Ionómero de Vidrio Restaurador', 12, 'frascos',   195.00),
    ('LAB-11', 'Adhesivo Universal Fotopolimerizable',   14, 'frascos',   260.00),
    ('LAB-12', 'Brackets Metálicos Roth 0.22',           11, 'estuches',  290.00),
    ('LAB-13', 'Arco Ortodóncico NiTi Termoactivado',     3, 'paquetes',   95.00),
    ('LAB-14', 'Guantes de Nitrilo Clínicos Talla M',    50, 'cajas',      48.00),
    ('LAB-15', 'Agujas Dentales Cortas 30G',             38, 'cajas',      42.00),
    ('LAB-16', 'Prótesis Acrílica Parcial Removible',     4, 'unidades',  780.00),
    ('LAB-17', 'Perno de Fibra de Vidrio Translúcido',   22, 'unidades',   75.00),
    ('LAB-18', 'Ácido Grabador Fosfórico 37%',           27, 'jeringas',   32.00),
    ('LAB-19', 'Barniz Fluorado Desensibilizante 5%',    15, 'tubos',     145.00),
    ('LAB-20', 'Pilar Protésico Personalizado CAD/CAM',   2, 'unidades',  520.00);

-- Principio de mínimo privilegio: usr_enlace_fdw SOLO tiene SELECT (nunca INSERT/UPDATE/DELETE)
REVOKE ALL ON public.insumos_dentales FROM PUBLIC, usr_enlace_fdw;
GRANT SELECT ON public.insumos_dentales TO usr_enlace_fdw;

RESET ROLE;
