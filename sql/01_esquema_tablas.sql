-- ============================================================================
-- CreaDent — Script 01: Esquema, extensión pgcrypto y tablas relacionales
-- Ejecutar conectado a 'creadent' como superusuario (postgres).
-- Todos los objetos pertenecen a 'odonto_owner' (NOLOGIN).
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS pgcrypto SCHEMA public;

CREATE SCHEMA IF NOT EXISTS odonto AUTHORIZATION odonto_owner;

-- Garantiza que todas las tablas, secuencias e índices pertenezcan a odonto_owner
SET ROLE odonto_owner;

-- 1. Personal de la clínica (vínculo entre rol de PostgreSQL y datos clínicos)
CREATE TABLE IF NOT EXISTS odonto.personal (
    id           SERIAL PRIMARY KEY,
    usuario_bd   VARCHAR(64)  NOT NULL UNIQUE,
    nombre       VARCHAR(120) NOT NULL,
    especialidad VARCHAR(100) NOT NULL,
    cargo        VARCHAR(20)  NOT NULL CHECK (cargo IN ('ADMIN', 'ODONTOLOGO', 'AUDITOR')),
    activo       BOOLEAN      NOT NULL DEFAULT TRUE
);

-- 2. Catálogo de tratamientos dentales
CREATE TABLE IF NOT EXISTS odonto.tratamientos (
    id           SERIAL PRIMARY KEY,
    nombre       VARCHAR(120)   NOT NULL UNIQUE,
    costo        NUMERIC(10, 2) NOT NULL CHECK (costo > 0),
    duracion_min INT            NOT NULL CHECK (duracion_min > 0)
);

-- 3. Pacientes asignados a un odontólogo responsable (sujeta a RLS)
CREATE TABLE IF NOT EXISTS odonto.pacientes (
    id            SERIAL PRIMARY KEY,
    nombre        VARCHAR(120) NOT NULL,
    ci            VARCHAR(25)  NOT NULL UNIQUE,
    telefono      VARCHAR(25)  NOT NULL,
    email         VARCHAR(120) NOT NULL UNIQUE,
    odontologo_id INT          NOT NULL REFERENCES odonto.personal(id)
                               ON UPDATE RESTRICT ON DELETE RESTRICT,
    creado_en     TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- 4. Citas e historiales clínicos (sujeta a RLS)
CREATE TABLE IF NOT EXISTS odonto.citas_historiales (
    id             SERIAL PRIMARY KEY,
    paciente_id    INT            NOT NULL REFERENCES odonto.pacientes(id)
                                  ON UPDATE RESTRICT ON DELETE RESTRICT,
    odontologo_id  INT            NOT NULL REFERENCES odonto.personal(id)
                                  ON UPDATE RESTRICT ON DELETE RESTRICT,
    tratamiento_id INT            NOT NULL REFERENCES odonto.tratamientos(id)
                                  ON UPDATE RESTRICT ON DELETE RESTRICT,
    fecha_cita     TIMESTAMP      NOT NULL,
    estado         VARCHAR(20)    NOT NULL DEFAULT 'PENDIENTE'
                                  CHECK (estado IN ('PENDIENTE', 'ATENDIDA', 'CANCELADA')),
    diagnostico    TEXT,
    costo_final    NUMERIC(10, 2) NOT NULL CHECK (costo_final >= 0)
);

-- 5. Bóveda clínica cifrada con pgcrypto (sin acceso directo para ningún rol app)
CREATE TABLE IF NOT EXISTS odonto.boveda_clinica (
    paciente_id           INT PRIMARY KEY REFERENCES odonto.pacientes(id)
                              ON UPDATE RESTRICT ON DELETE CASCADE,
    antecedentes_cifrados BYTEA     NOT NULL,
    actualizado_en        TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- 6. Bitácora de auditoría inmutable (protegida contra UPDATE, DELETE y TRUNCATE)
CREATE TABLE IF NOT EXISTS odonto.auditoria (
    id            SERIAL PRIMARY KEY,
    fecha         TIMESTAMP   NOT NULL DEFAULT CURRENT_TIMESTAMP,
    usuario_bd    VARCHAR(64) NOT NULL,
    aplicacion    VARCHAR(120),
    ip_cliente    INET,
    tabla         VARCHAR(64) NOT NULL,
    operacion     VARCHAR(20) NOT NULL
                              CHECK (operacion IN ('INSERT', 'UPDATE', 'DELETE', 'DESCIFRADO', 'CIFRADO')),
    registro_id   INT,
    datos_antes   JSONB,
    datos_despues JSONB
);

-- 7. Tabla interna de llave maestra para la bóveda (inaccesible fuera de SECURITY DEFINER)
CREATE TABLE IF NOT EXISTS odonto._secretos_boveda (
    id            SMALLINT PRIMARY KEY CHECK (id = 1),
    llave_maestra TEXT      NOT NULL,
    creado_en     TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- Índices para acelerar filtros RLS y consultas de auditoría
CREATE INDEX IF NOT EXISTS idx_pacientes_odontologo
    ON odonto.pacientes (odontologo_id);

CREATE INDEX IF NOT EXISTS idx_citas_odontologo
    ON odonto.citas_historiales (odontologo_id);

CREATE INDEX IF NOT EXISTS idx_citas_paciente
    ON odonto.citas_historiales (paciente_id);

CREATE INDEX IF NOT EXISTS idx_auditoria_fecha_desc
    ON odonto.auditoria (fecha DESC);

RESET ROLE;
