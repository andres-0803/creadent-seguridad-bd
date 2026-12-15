# Guía de Pruebas y Comandos SQL — CreaDent

Esta guía explica paso a paso cómo aplicar la base de datos **`creadent`** en PostgreSQL, cómo conectarse desde **pgAdmin 4 (Windows)** y **`psql` (terminal)**, y qué resultado exacto debe esperarse en cada prueba de seguridad.

---

## 1. Credenciales y Roles de Prueba

> Ninguno de estos usuarios es superusuario (`rolsuper = false`) ni salta RLS (`rolbypassrls = false`). El dueño real de los objetos es `odonto_owner` (`NOLOGIN`).

| Usuario (`LOGIN`) | Contraseña | Rol de grupo | Límites / Vigencia | Alcance esperado |
| :--- | :--- | :--- | :--- | :--- |
| `admin_clinica` | `Admin#2026` | `rol_admin` | Sin límite de conexiones | Ve los 120 pacientes **sin máscara**, registra/edita pacientes y tratamientos, gestiona citas (sin tocar `diagnostico` ni borrar citas) y lee `auditoria`. Bloqueado en `boveda_clinica` (secreto médico). |
| `dr_perez` | `Odonto#2026` | `rol_odontologo` | Máx. 5 conexiones, vence `2027-12-31`, `statement_timeout = 5s` | Ve sus **60 pacientes** (enmascarados en `v_pacientes`), atiende sus **100 citas** y descifra/actualiza la **bóveda solo de sus pacientes**. Bloqueado en tabla base `pacientes`, `auditoria`, `DELETE` y pacientes ajenos. |
| `dra_lopez` | `Odonto#2026` | `rol_odontologo` | Máx. 5 conexiones, vence `2027-12-31`, `statement_timeout = 5s` | Igual que `dr_perez`, pero únicamente sobre sus otros 60 pacientes y 100 citas. |
| `auditor` | `Audit#2026` | `rol_auditor` | Máx. 3 conexiones | Solo lectura sobre los 120 pacientes **enmascarados**, 200 citas y `odonto.auditoria`. Cero escritura y cero acceso a `boveda_clinica`. |

---

## 2. Cómo Aplicar o Reiniciar la Base de Datos desde Cero

Si necesitas recrear `creadent` limpia con sus 120 pacientes, 200 citas, bóveda cifrada y reglas `SCRAM-SHA-256`:

```bash
sudo bash /home/andres/proyecto/scripts_seguridad/aplicar_fase1_bd.sh
sudo bash /home/andres/proyecto/scripts_seguridad/habilitar_lan_pgadmin.sh
```

- `aplicar_fase1_bd.sh` ejecuta en orden `00a` → `06` (borra `odonto_segura` si quedaba de la versión anterior, crea `creadent`, tablas, poblado, privilegios, RLS, vista `v_pacientes`, bóveda y triggers), respalda `pg_hba.conf` e inserta las reglas `scram-sha-256` para `creadent`.
- `habilitar_lan_pgadmin.sh` respalda `postgresql.conf`, configura `listen_addresses = '*'`, abre `5432/tcp` en `ufw` para redes privadas (`192.168.0.0/16`, `172.16.0.0/12`, `10.0.0.0/8`, `100.64.0.0/10`) y reinicia PostgreSQL.

---

## 3. Cómo Conectarse para Ejecutar las Pruebas

### A) Desde **pgAdmin 4** en Windows
1. Abre **pgAdmin 4** → clic derecho en **Servers** → **Register** → **Server…**
2. En la pestaña **General**, pon un nombre descriptivo por rol (ej. `CreaDent - dr_perez` y `CreaDent - admin_clinica`).
3. En la pestaña **Connection**:
   - **Host name/address:** IP actual de la VM (consulta con `hostname -I` en Ubuntu; actualmente `192.168.178.132`).
   - **Port:** `5432`
   - **Maintenance database:** `creadent` *(obligatorio: NO dejar `postgres`, los roles de app no tienen permiso de conexión a `postgres`)*.
   - **Username / Password:** según la tabla de la sección 1.
4. Clic derecho sobre la BD `creadent` → **Query Tool** → abre el archivo `.sql` correspondiente.
5. **Regla clave en pgAdmin 4:** selecciona **un solo bloque SQL a la vez** con el mouse y presiona **`F5`** (o el botón *Execute*). Si ejecutas todo el archivo junto, el primer `ERROR [42501]` intencional detendrá la ejecución del resto.

### B) Desde `psql` en la terminal de Ubuntu
Usa conexión TCP (`-h 127.0.0.1`) para pasar por `SCRAM-SHA-256` igual que un cliente externo:

```bash
PGPASSWORD='Odonto#2026' PGAPPNAME='psql_pruebas' psql -h 127.0.0.1 -p 5432 -U dr_perez -d creadent
```

---

## 4. Pruebas de Atacante / Usuario Normal (`sql/08b_pruebas_atacante.sql`)

**Conéctate como:** `dr_perez` en la base de datos `creadent`.  
**Objetivo:** Demostrar la **Regla de Oro** (si alguien se salta la app web y entra directo por pgAdmin 4 o `psql`, PostgreSQL sigue protegiendo los datos y auditando).

| # | Prueba | Comando SQL principal | Resultado esperado | Control demostrado |
| :---: | :--- | :--- | :--- | :--- |
| **1** | Identidad y canal | `SELECT current_user, session_user, inet_client_addr(), current_setting('application_name');` | `dr_perez`, su IP real y `pgAdmin 4...` (o `psql`). | Conexión real por rol + `SCRAM-SHA-256`. |
| **2** | Leer tabla base sin máscara | `SELECT id, nombre, ci, telefono, email FROM odonto.pacientes LIMIT 5;` | `ERROR [42501]: permission denied for table pacientes` | Privilegios por columnas (sin `SELECT` en PII). |
| **3** | RLS + enmascaramiento | `SELECT count(*) FROM odonto.v_pacientes;` | **`60`** (de 120). Al consultar filas: `ci` (`***** LP`), `telefono` (`XXXXXX..`), `email` (`pa****@creadent.bo`). | Vista con `security_invoker = true` + `CASE` dinámico. |
| **4** | RLS en citas | `SELECT count(*) FROM odonto.citas_historiales;` | **`100`** (de 200). | `FORCE ROW LEVEL SECURITY` en segunda tabla. |
| **5** | Insertar cita ajena | `INSERT INTO odonto.citas_historiales (...)` con `odontologo_id` de `dra_lopez`. | `ERROR [42501]: new row violates row-level security policy for table "citas_historiales"` | Política RLS `WITH CHECK` impide suplantación. |
| **6** | Borrar citas | `DELETE FROM odonto.citas_historiales;` | `ERROR [42501]: permission denied for table citas_historiales` | Mínimo privilegio (`REVOKE DELETE`). |
| **7** | Alterar precios | `UPDATE odonto.tratamientos SET costo = 1 WHERE id = 1;` | `ERROR [42501]: permission denied for table tratamientos` | Catálogo protegido en solo lectura. |
| **8** | Leer bóveda cifrada | `SELECT * FROM odonto.boveda_clinica;` | `ERROR [42501]: permission denied for table boveda_clinica` | `REVOKE ALL` sobre la bóveda. |
| **9** | Descifrar bóveda ajena | `SELECT odonto.ver_antecedente(61);` | `ERROR [42501]: Acceso denegado: solo el odontólogo asignado puede descifrar antecedentes de este paciente.` | Secreto médico (`EXECUTE` solo `rol_odontologo` + validación de pertenencia). |
| **10** | Borrar auditoría | `DELETE FROM odonto.auditoria;` | `ERROR [42501]: permission denied for table auditoria` | Bitácora inaccesible para odontólogos. |
| **11** | Desactivar RLS | `ALTER TABLE odonto.pacientes DISABLE ROW LEVEL SECURITY;` | `ERROR [42501]: must be owner of table pacientes` | El dueño es `odonto_owner` (`NOLOGIN`). |
| **12** | Escalada de privilegios | `GRANT rol_admin TO dr_perez;` | `ERROR [42501]: permission denied to grant role "rol_admin"` | Sin `CREATEROLE` ni `ADMIN OPTION`. |
| **13** | Sabotaje remoto FDW | `UPDATE odonto.insumos_remotos SET stock = 0 WHERE id = 1;` | **`ERROR [42501]: permission denied for table insumos_dentales`** (rechazado por VM 2 `srv-lab-remoto`). | Defensa ante *Confused Deputy*. |
| **14** | Acción legítima auditada | `UPDATE odonto.citas_historiales SET diagnostico = 'Control revisado desde pgAdmin' WHERE id = (SELECT min(id) FROM odonto.citas_historiales);` | **`UPDATE 1`**. Queda registrado en `odonto.auditoria` con `usuario_bd = 'dr_perez'`. | Trigger `AFTER UPDATE` + trazabilidad de `application_name`. |

---

## 5. Consultas de Demostración DBA / Admin (`sql/08c_consultas_admin.sql`)

**Conéctate como:** `admin_clinica` en `creadent` (excepto **E** y **F**, que requieren `postgres` en Ubuntu).

| Letra | Título | Qué verifica y resultado esperado |
| :---: | :--- | :--- |
| **A** | Roles y políticas de cuenta | Lista los 8 roles (`odonto_owner`, `rol_*`, `admin_clinica`, `dr_perez`, `dra_lopez`, `auditor`), confirmando `es_superuser = false`, `salta_rls = false`, `limite_conexiones` y `expira_en`. |
| **B** | Conteo de poblado masivo | Muestra en una sola salida: `personal = 4`, `tratamientos = 10`, `pacientes = 120`, `citas_historiales = 200` y registros en `auditoria`. |
| **C** | Matriz real de privilegios (DCL) | Consulta `information_schema.role_table_grants` en el esquema `odonto`, evidenciando qué tablas y privilegios tiene cada rol. |
| **D** | Políticas RLS activas | Consulta `pg_policies` mostrando las políticas `SELECT`, `INSERT`, `UPDATE` y `ALL` en `pacientes` y `citas_historiales`. |
| **E** | Reglas `pg_hba.conf` *(como `postgres`)* | Consulta `pg_hba_file_rules` mostrando que `scram-sha-256` está activo para `creadent` antes de otras reglas. |
| **F** | Bóveda cifrada en disco *(como `postgres`)* | Muestra los primeros 20 bytes en hexadecimal (`encode(substring(...), 'hex')`) probando que los datos están cifrados en disco con `pgcrypto`. |
| **G** | Enlace remoto FDW | Consulta en vivo los **20 insumos** de `odonto.insumos_remotos` desde VM 2 y verifica `USER MAPPING` en `pg_user_mappings`. |
| **H** | Evidencia de Auditoría (`JSONB`) | Lista las últimas 20 filas de `odonto.auditoria` con `usuario_bd`, `aplicacion`, `ip_cliente`, `datos_antes` y `datos_despues`. |
| **I** | Monitoreo de sesiones en vivo | Consulta `pg_stat_activity WHERE datname = 'creadent'`, diferenciando conexiones de `pgAdmin 4`, `psql` y (en Fase 2) `creadent_web`. |

---

## 6. Pruebas Complementarias para `auditor` y `admin_clinica`

### Como `auditor` (`Audit#2026`):
1. `SELECT count(*) FROM odonto.v_pacientes;` → devuelve **`120`** con `ci`, `telefono` y `email` **enmascarados**.
2. `SELECT count(*) FROM odonto.citas_historiales;` → devuelve **`200`**.
3. `SELECT id, tabla, operacion, usuario_bd, aplicacion, ip_cliente, registro_id FROM odonto.auditoria ORDER BY id DESC LIMIT 10;` → muestra la evidencia generada por `dr_perez` y `admin_clinica`.
4. `DELETE FROM odonto.auditoria;` → falla con **`42501` (`permission denied`)**.

### Como `admin_clinica` (`Admin#2026`):
1. `SELECT id, nombre, ci, telefono, email FROM odonto.v_pacientes ORDER BY id LIMIT 5;` → devuelve los datos **sin máscara** (en claro).
2. `SELECT odonto.ver_antecedente(1);` → falla con **`42501` (`permission denied for function ver_antecedente`)** por secreto médico.
3. `UPDATE odonto.citas_historiales SET diagnostico = 'Test' WHERE id = 1;` → falla con **`42501` (`permission denied`)**.
4. `DELETE FROM odonto.citas_historiales;` → falla con **`42501` (`permission denied`)**.
5. `SELECT * FROM odonto.boveda_clinica LIMIT 1;` → falla con **`42501` (`permission denied`)**.
6. `DELETE FROM odonto.auditoria;` → falla con **`42501` (`permission denied`)** (y aun como dueño/trigger lanzaría `P0001: La bitácora de auditoría es inmutable.`).
7. `ALTER TABLE odonto.pacientes DISABLE ROW LEVEL SECURITY;` → falla con **`42501` (`must be owner of table pacientes`)**.

### Como `dr_perez` (`Odonto#2026`) — Descifrado legítimo de su propio paciente:
1. `SELECT odonto.ver_antecedente(1);` → devuelve el texto médico descifrado de su paciente `#1` y registra `'DESCIFRADO'` en `odonto.auditoria` (visible para `auditor` y `admin_clinica`, sin exponer el texto médico).

---

## 7. Bloque Rápido de Verificación por Terminal (`psql`)

```bash
# 1) Probar dr_perez (RLS + enmascaramiento + bloqueos)
PGPASSWORD='Odonto#2026' PGAPPNAME='psql_test_dr_perez' psql -h 127.0.0.1 -U dr_perez -d creadent -c "
SELECT count(*) AS pacientes_perez FROM odonto.v_pacientes;
SELECT id, nombre, ci, telefono, email FROM odonto.v_pacientes ORDER BY id LIMIT 3;
SELECT count(*) AS citas_perez FROM odonto.citas_historiales;"

# 2) Probar auditor (120 enmascarados + auditoría)
PGPASSWORD='Audit#2026' PGAPPNAME='psql_test_auditor' psql -h 127.0.0.1 -U auditor -d creadent -c "
SELECT count(*) AS pacientes_auditor FROM odonto.v_pacientes;
SELECT id, nombre, ci, telefono, email FROM odonto.v_pacientes ORDER BY id LIMIT 2;
SELECT id, tabla, operacion, usuario_bd, aplicacion FROM odonto.auditoria ORDER BY id DESC LIMIT 5;"

# 3) Probar admin_clinica (120 sin máscara + bloqueo en bóveda)
PGPASSWORD='Admin#2026' PGAPPNAME='psql_test_admin' psql -h 127.0.0.1 -U admin_clinica -d creadent -c "
SELECT id, nombre, ci, telefono, email FROM odonto.v_pacientes ORDER BY id LIMIT 3;
SELECT id, tabla, operacion, usuario_bd, aplicacion FROM odonto.auditoria ORDER BY id DESC LIMIT 5;"

# 4) Probar dr_perez descifrando su propio paciente (#1)
PGPASSWORD='Odonto#2026' PGAPPNAME='psql_test_dr_perez' psql -h 127.0.0.1 -U dr_perez -d creadent -c "
SELECT odonto.ver_antecedente(1);"
```

---

## 8. Si Cambias de Red Wi-Fi el Día de la Presentación

1. Tu VM usa actualmente **NAT en VMware (`192.168.178.0/24`)**: esa red virtual interna entre tu laptop Windows y la VM **no depende del Wi-Fi externo**, por lo que en condiciones normales la IP `192.168.178.132` no cambiará al cambiar de Wi-Fi.
2. Si cambiaras la VM a modo **Bridged (Puente)** o cambiara su IP DHCP:
   - PostgreSQL ya está configurado con `listen_addresses = '*'`, reglas `scram-sha-256` en `pg_hba.conf` y `ufw` abierto para **todas las redes privadas RFC1918** (`192.168.0.0/16`, `172.16.0.0/12`, `10.0.0.0/8`) y **Tailscale** (`100.64.0.0/10`).
   - Solo verifica la IP actual de la VM ejecutando `hostname -I` y actualiza el **Host** en pgAdmin 4 si cambió (o usa la IP fija de **Tailscale** una vez instalado).
