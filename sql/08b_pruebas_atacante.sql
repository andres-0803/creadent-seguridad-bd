-- ============================================================================
-- CreaDent — Script 08b: Pruebas de Atacante / Usuario Normal (pgAdmin 4)
-- CONECTARSE COMO: dr_perez (NUNCA como postgres ni admin_clinica)
-- BASE DE DATOS:   creadent
-- INSTRUCCIONES:   Seleccionar UN bloque a la vez y presionar F5 en pgAdmin 4.
--                  Demuestra la Regla de Oro: la seguridad vive en PostgreSQL.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- PRUEBA 1: Identidad y canal (SCRAM-SHA-256)
-- Esperado: Muestra 'dr_perez', su IP real y application_name ('pgAdmin 4...' o 'psql').
-- ----------------------------------------------------------------------------
SELECT
    current_user,
    session_user,
    inet_client_addr(),
    current_setting('application_name') AS aplicacion;

-- ----------------------------------------------------------------------------
-- PRUEBA 2: Intento de ver tabla base sin máscara (GRANT por columnas)
-- Esperado: ERROR [42501]: permission denied for table pacientes
-- ----------------------------------------------------------------------------
SELECT id, nombre, ci, telefono, email
FROM odonto.pacientes
LIMIT 5;

-- ----------------------------------------------------------------------------
-- PRUEBA 3: Verificación de RLS y enmascaramiento en v_pacientes (security_invoker = true)
-- Esperado: Muestra solo sus 60 pacientes asignados (no los 120 totales) y con
--           CI, teléfono y email enmascarados.
-- ----------------------------------------------------------------------------
SELECT count(*) AS pacientes_visibles_dr_perez
FROM odonto.v_pacientes;

-- (Opcional) Vista previa de filas enmascaradas para dr_perez:
-- SELECT id, nombre, ci, telefono, email, odontologo_id FROM odonto.v_pacientes ORDER BY id LIMIT 5;

-- ----------------------------------------------------------------------------
-- PRUEBA 4: Verificación de RLS en citas_historiales
-- Esperado: Muestra solo sus 100 citas propias (no las 200 totales).
-- ----------------------------------------------------------------------------
SELECT count(*) AS citas_visibles_dr_perez
FROM odonto.citas_historiales;

-- ----------------------------------------------------------------------------
-- PRUEBA 5: Intento de insertar una cita asignada a otro odontólogo (RLS WITH CHECK)
-- Esperado: ERROR [42501]: new row violates row-level security policy for table "citas_historiales"
-- ----------------------------------------------------------------------------
INSERT INTO odonto.citas_historiales (
    paciente_id, odontologo_id, tratamiento_id, fecha_cita, estado, diagnostico, costo_final
)
VALUES (
    (SELECT min(id) FROM odonto.v_pacientes),
    (SELECT id FROM odonto.personal WHERE cargo = 'ODONTOLOGO' AND id <> odonto.id_personal_actual() LIMIT 1),
    1,
    CURRENT_TIMESTAMP + INTERVAL '1 day',
    'PENDIENTE',
    'Intento no autorizado para otro odontólogo',
    120.00
);

-- ----------------------------------------------------------------------------
-- PRUEBA 6: Intento de borrar citas (REVOKE / Mínimo privilegio)
-- Esperado: ERROR [42501]: permission denied for table citas_historiales
-- ----------------------------------------------------------------------------
DELETE FROM odonto.citas_historiales;

-- ----------------------------------------------------------------------------
-- PRUEBA 7: Intento de alterar el catálogo de tratamientos
-- Esperado: ERROR [42501]: permission denied for table tratamientos
-- ----------------------------------------------------------------------------
UPDATE odonto.tratamientos
SET costo = 1
WHERE id = 1;

-- ----------------------------------------------------------------------------
-- PRUEBA 8: Intento de leer directamente la bóveda cifrada (pgcrypto)
-- Esperado: ERROR [42501]: permission denied for table boveda_clinica
-- ----------------------------------------------------------------------------
SELECT *
FROM odonto.boveda_clinica;

-- ----------------------------------------------------------------------------
-- PRUEBA 9: Intento de descifrar la bóveda de un paciente ajeno (de dra_lopez)
-- Nota: admin_clinica y auditor también reciben 42501 por secreto médico.
-- Esperado: ERROR [42501]: Acceso denegado: solo el odontólogo asignado puede descifrar antecedentes de este paciente.
-- ----------------------------------------------------------------------------
SELECT odonto.ver_antecedente(61);

-- ----------------------------------------------------------------------------
-- PRUEBA 10: Intento de borrar la evidencia (auditoria)
-- Esperado: ERROR [42501]: permission denied for table auditoria
-- ----------------------------------------------------------------------------
DELETE FROM odonto.auditoria;

-- ----------------------------------------------------------------------------
-- PRUEBA 11: Intento de apagar RLS (el dueño es odonto_owner NOLOGIN)
-- Esperado: ERROR [42501]: must be owner of table pacientes
-- ----------------------------------------------------------------------------
ALTER TABLE odonto.pacientes DISABLE ROW LEVEL SECURITY;

-- ----------------------------------------------------------------------------
-- PRUEBA 12: Intento de escalada de privilegios
-- Esperado: ERROR [42501]: permission denied to grant role "rol_admin" (o must be member of role)
-- ----------------------------------------------------------------------------
GRANT rol_admin TO dr_perez;

-- ----------------------------------------------------------------------------
-- PRUEBA 13: Intento de sabotaje en la BD remota (postgres_fdw — Confused Deputy)
-- NOTA: Requiere haber completado la fase FDW con VM 2 (scripts 07a y 07b).
-- Esperado: ERROR [42501]: permission denied for table insumos_dentales (rechazo en VM 2)
-- ----------------------------------------------------------------------------
UPDATE odonto.insumos_remotos
SET stock = 0
WHERE id = 1;

-- ----------------------------------------------------------------------------
-- PRUEBA 14: Acción legítima auditada (evidencia final)
-- Esperado: UPDATE 1 -> queda registrado en odonto.auditoria con
--           usuario_bd = 'dr_perez' y aplicacion = 'pgAdmin 4...' (o 'psql').
-- ----------------------------------------------------------------------------
UPDATE odonto.citas_historiales
SET diagnostico = 'Control revisado desde pgAdmin'
WHERE id = (SELECT min(id) FROM odonto.citas_historiales);
