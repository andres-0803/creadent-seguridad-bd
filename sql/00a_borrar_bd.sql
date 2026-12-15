-- ============================================================================
-- CreaDent — Script 00a: Eliminación limpia de la base de datos
-- Ejecutar conectado a la base de datos 'postgres' como superusuario (postgres).
-- ============================================================================

-- Eliminación limpia de la BD actual (creadent) y de la versión anterior (odonto_segura)
DROP DATABASE IF EXISTS odonto_segura WITH (FORCE);
DROP DATABASE IF EXISTS creadent WITH (FORCE);
