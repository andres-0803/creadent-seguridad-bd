-- ============================================================================
-- CreaDent — Script 08c: Consultas de Demostración para DBA / Administrador
-- CONECTARSE COMO: admin_clinica (o postgres en las consultas E y F)
-- BASE DE DATOS:   creadent
-- INSTRUCCIONES:   Seleccionar una consulta por letra (A–I) y presionar F5.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- CONSULTA A — Roles y políticas de cuenta (ninguno es superuser ni bypassrls)
-- ----------------------------------------------------------------------------
SELECT
    r.rolname                                          AS usuario_o_rol,
    COALESCE(string_agg(g.rolname, ', ' ORDER BY g.rolname), '(grupo base)') AS pertenece_a,
    r.rolcanlogin                                      AS puede_login,
    r.rolconnlimit                                     AS limite_conexiones,
    r.rolvaliduntil                                    AS expira_en,
    r.rolsuper                                         AS es_superuser,
    r.rolbypassrls                                     AS salta_rls
FROM pg_roles r
LEFT JOIN pg_auth_members am ON am.member = r.oid
LEFT JOIN pg_roles g         ON g.oid = am.roleid
WHERE r.rolname IN (
    'odonto_owner', 'rol_admin', 'rol_odontologo', 'rol_auditor',
    'admin_clinica', 'dr_perez', 'dra_lopez', 'auditor'
)
GROUP BY r.rolname, r.rolcanlogin, r.rolconnlimit, r.rolvaliduntil, r.rolsuper, r.rolbypassrls
ORDER BY r.rolcanlogin, r.rolname;

-- ----------------------------------------------------------------------------
-- CONSULTA B — Conteo de poblado masivo (100+ registros)
-- ----------------------------------------------------------------------------
SELECT 'personal'          AS tabla, count(*) AS total_registros FROM odonto.personal
UNION ALL
SELECT 'tratamientos'      AS tabla, count(*) AS total_registros FROM odonto.tratamientos
UNION ALL
SELECT 'pacientes'         AS tabla, count(*) AS total_registros FROM odonto.pacientes
UNION ALL
SELECT 'citas_historiales' AS tabla, count(*) AS total_registros FROM odonto.citas_historiales
UNION ALL
SELECT 'auditoria'         AS tabla, count(*) AS total_registros FROM odonto.auditoria;

-- (Si se ejecuta como postgres, puede agregarse el conteo directo de odonto.boveda_clinica)

-- ----------------------------------------------------------------------------
-- CONSULTA C — Matriz real de privilegios (DCL)
-- ----------------------------------------------------------------------------
SELECT
    grantee,
    table_name,
    string_agg(privilege_type, ', ' ORDER BY privilege_type) AS privilegios
FROM information_schema.role_table_grants
WHERE table_schema = 'odonto'
  AND grantee IN ('PUBLIC', 'odonto_owner', 'rol_admin', 'rol_odontologo', 'rol_auditor',
                  'admin_clinica', 'dr_perez', 'dra_lopez', 'auditor')
GROUP BY grantee, table_name
ORDER BY grantee, table_name;

-- ----------------------------------------------------------------------------
-- CONSULTA D — Políticas RLS activas en el esquema odonto
-- ----------------------------------------------------------------------------
SELECT
    tablename   AS tabla,
    policyname  AS politica,
    roles       AS aplica_a_roles,
    cmd         AS comando,
    qual        AS condicion_using,
    with_check  AS condicion_with_check
FROM pg_policies
WHERE schemaname = 'odonto'
ORDER BY tablename, policyname;

-- ----------------------------------------------------------------------------
-- CONSULTA E — Reglas de autenticación activas (pg_hba.conf)
-- NOTA: Ejecutar conectado como superusuario 'postgres'.
-- ----------------------------------------------------------------------------
SELECT
    line_number,
    type,
    database,
    user_name,
    address,
    netmask,
    auth_method,
    error
FROM pg_hba_file_rules
WHERE 'creadent' = ANY(database)
   OR 'all' = ANY(database)
ORDER BY line_number;

-- ----------------------------------------------------------------------------
-- CONSULTA F — Bóveda cifrada en disco (evidencia pgcrypto)
-- NOTA: Ejecutar conectado como superusuario 'postgres' (admin_clinica no tiene
--       SELECT directo sobre boveda_clinica; solo descifra vía ver_antecedente).
-- ----------------------------------------------------------------------------
SELECT
    paciente_id,
    encode(substring(antecedentes_cifrados FROM 1 FOR 20), 'hex') AS inicio_cifrado
FROM odonto.boveda_clinica
LIMIT 5;

-- ----------------------------------------------------------------------------
-- CONSULTA G — Enlace remoto FDW (insumos desde VM 2)
-- NOTA: Requiere haber ejecutado la fase FDW (scripts 07a y 07b).
-- ----------------------------------------------------------------------------
SELECT *
FROM odonto.insumos_remotos
LIMIT 10;

-- Verificación del USER MAPPING (ejecutar como postgres o dueño del server):
-- SELECT umid, srvname, umuser, usename, umoptions FROM pg_user_mappings;

-- ----------------------------------------------------------------------------
-- CONSULTA H — Evidencia de Auditoría (antes y después en JSONB)
-- ----------------------------------------------------------------------------
SELECT
    id,
    fecha::timestamp(0) AS fecha_hora,
    tabla,
    operacion,
    usuario_bd,
    aplicacion,
    ip_cliente,
    registro_id,
    datos_antes,
    datos_despues
FROM odonto.auditoria
ORDER BY id DESC
LIMIT 20;

-- ----------------------------------------------------------------------------
-- CONSULTA I — Monitoreo de sesiones en vivo (creadent_web vs pgAdmin 4)
-- ----------------------------------------------------------------------------
SELECT
    pid,
    usename,
    application_name,
    client_addr,
    state,
    query_start
FROM pg_stat_activity
WHERE datname = 'creadent'
ORDER BY query_start DESC;
