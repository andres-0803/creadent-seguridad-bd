# Cumplimiento de Rúbrica — CreaDent (Seguridad en Base de Datos)

> Mapeo exacto entre cada criterio de evaluación de la rúbrica del proyecto y su implementación real en PostgreSQL (`sql/`) y en la interfaz web (`app/`).

---

## Resumen de Cobertura Actual

| Sección de la Rúbrica | Puntaje | Estado | Cobertura |
| :--- | :---: | :---: | :--- |
| **Reglas Transversales (Regla de Oro)** | Obligatorio | ✅ Cumplido | 100% en PostgreSQL (`sql/`) + Flask (`app/`) |
| **1. Diseño de Base de Datos y Poblado** | 10 pts | ✅ Cumplido | 6 tablas de negocio + `_secretos_boveda`, 120 pacientes, 200 citas, 120 bóvedas |
| **2. Gestión de Identidades: Roles y Privilegios** | 10 pts | ✅ Cumplido | 4 grupos (`NOLOGIN`) + 4 usuarios (`SCRAM-SHA-256`), mínimo privilegio por columnas |
| **3. Control de Acceso Granular (RLS) y Enmascaramiento** | 15 pts | ✅ Cumplido | `ENABLE` + `FORCE RLS` en 2 tablas + `v_pacientes` (`security_invoker = true`) |
| **4. Auditoría con Triggers** | 10 pts | ✅ Cumplido | Tabla inmutable (`P0001`), triggers en 3 tablas + `CIFRADO`/`DESCIFRADO` + JSON sin PII |
| **5. Desarrollo de la Interfaz Gráfica — UI** | 15 pts | ✅ Cumplido | Flask + Jinja2 + Tailwind CDN, login real por rol, manejo `SQLSTATE`, CSRF, bloqueo |
| **6. Comunicación BD a BD — FDW** | 10 pts | ✅ Cumplido | VM 1 ↔ VM 2 (`192.168.178.134`), `db_laboratorio` (20 insumos), `usr_enlace_fdw` solo `SELECT` |
| **7. Informe Escrito** | 10 pts | 📝 Documental | Insumos listos en `docs/` ([guia_pruebas.md](guia_pruebas.md), [referencia_flask.md](referencia_flask.md), [logica_seguridad.md](logica_seguridad.md), [cumplimiento_rubrica.md](cumplimiento_rubrica.md)) |
| **8. Video Demostrativo** | 20 pts | 🎬 Entregable | Scripts listos (`08b_pruebas_atacante.sql`, `08c_consultas_admin.sql`) |
| **Extras Opcionales** | Bonus | ✅ / ⏳ | `pgcrypto` con secreto médico ✅ · Backups `chmod 444` y Wazuh/Fail2ban ⏳ |

---

## Detalle Punto por Punto

### Reglas Transversales (Regla de Oro)
* **Scripts SQL numerados y funcionales:** `sql/00a_borrar_bd.sql`, `00b_roles.sql`, `00c_crear_bd.sql`, `01_esquema_tablas.sql`, `02_poblado_masivo.sql`, `03_privilegios.sql`, `04_rls.sql`, `05_enmascaramiento_cifrado.sql`, `06_auditoria.sql`, `07a_vm2_laboratorio.sql`, `07b_vm1_fdw.sql`, `08b_pruebas_atacante.sql` y `08c_consultas_admin.sql`.
* **Toda la seguridad vive en PostgreSQL:** `app/app.py` **no** filtra filas por rol con `WHERE` ni enmascara texto en Python/Jinja2. Ocultar pestañas o botones en `base.html` y las plantillas es solo UX; si un usuario manipula una URL o `POST` (ej. `/auditoria`, `/pacientes/crear`, `/pacientes/61/descifrar`), Flask envía la orden a PostgreSQL y el motor devuelve `SQLSTATE 42501`.
* **Resistencia ante conexión directa (`psql` / pgAdmin 4):** Verificado en vivo con `dr_perez`, `auditor` y `admin_clinica` tanto por `psql` como por pgAdmin 4 desde Windows.

---

### 1. Diseño de Base de Datos y Poblado (10 pts) — ✅ Cumplido
* **Diseño relacional (`sql/01_esquema_tablas.sql`):**
  * 6 tablas clínicas/operativas en esquema `odonto`: `personal`, `tratamientos`, `pacientes`, `citas_historiales`, `boveda_clinica`, `auditoria`, más la tabla interna `odonto._secretos_boveda` (llave aleatoria `gen_random_bytes(32)`).
  * Todas con `PRIMARY KEY`, `FOREIGN KEY` (`ON UPDATE RESTRICT ON DELETE RESTRICT` en relaciones clínicas, `ON DELETE CASCADE` solo en `boveda_clinica`), e índices sobre llaves foráneas y fecha de auditoría.
* **Restricciones de integridad:**
  * `UNIQUE` en `personal(usuario_bd)`, `tratamientos(nombre)`, `pacientes(ci)`, `pacientes(email)`.
  * `CHECK` en `personal(cargo)`, `tratamientos(costo > 0, duracion_min > 0)`, `citas_historiales(estado, costo_final >= 0)`, `auditoria(operacion)`, `_secretos_boveda(id = 1)`.
  * `NOT NULL` en todos los campos obligatorios.
* **Poblado masivo (`sql/02_poblado_masivo.sql`):**
  * 4 miembros de `personal` (`admin_clinica`, `dr_perez`, `dra_lopez`, `auditor`), 10 tratamientos, **120 pacientes** vía `generate_series(1, 120)` (60 de `dr_perez` y 60 de `dra_lopez`), **200 citas/historiales** vía `generate_series(1, 200)` (100 por odontólogo con catálogo de diagnósticos variados según estado y pieza dental FDI) y **120 registros cifrados** en `boveda_clinica`.
  * **Dónde se ve en la app:** tarjetas KPI en `dashboard.html` (`GET /`), tabla en `tratamientos.html` (`GET /tratamientos`), `pacientes.html` (`GET /pacientes`) y `citas.html` (`GET /citas`).

---

### 2. Gestión de Identidades: Roles y Privilegios (10 pts) — ✅ Cumplido
* **Roles y contraseñas `SCRAM-SHA-256` (`sql/00b_roles.sql` y `pg_hba.conf`):**
  * Grupos (`NOLOGIN`): `odonto_owner` (dueño de todos los objetos), `rol_admin`, `rol_odontologo` (`statement_timeout = '5s'`), `rol_auditor`.
  * Usuarios (`LOGIN`): `admin_clinica`, `dr_perez` (`CONNECTION LIMIT 5`, `VALID UNTIL '2027-12-31'`), `dra_lopez` (`CONNECTION LIMIT 5`, `VALID UNTIL '2027-12-31'`), `auditor` (`CONNECTION LIMIT 3`). Ninguno es `SUPERUSER` ni tiene `BYPASSRLS`.
* **Mínimo privilegio (`sql/03_privilegios.sql`):**
  * `REVOKE ALL` en base de datos `creadent`, esquema `public` y esquema `odonto` para `PUBLIC`.
  * Privilegios por columna (`GRANT SELECT (id, nombre, odontologo_id, creado_en) ON odonto.pacientes` a odontólogos y auditor para impedir lectura directa de PII; `GRANT UPDATE (fecha_cita, estado, tratamiento_id, costo_final) ON odonto.citas_historiales` a `rol_admin` para impedir alteración de `diagnostico`; cero `DELETE` sobre `citas_historiales` para todos los roles).
  * **Dónde se ve en la app:** login en `app/app.py` (`/login`) + `app/db.py` (`get_connection()`), badge de rol en `base.html`, y rechazos `42501` en `/pruebas`, `/tratamientos`, `/pacientes` y `/auditoria`.

---

### 3. Control de Acceso Granular (RLS) y Enmascaramiento (15 pts) — ✅ Cumplido
* **RLS habilitado y forzado (`sql/04_rls.sql`):**
  * `ENABLE ROW LEVEL SECURITY` y `FORCE ROW LEVEL SECURITY` en **`odonto.pacientes`** y **`odonto.citas_historiales`**.
  * Función `odonto.id_personal_actual()` (`SECURITY DEFINER`, `SET search_path = pg_catalog, odonto`) usando `session_user`.
  * Políticas diferenciadas: `rol_odontologo` solo lee sus pacientes y lee/inserta/edita sus propias citas (con `WITH CHECK` verificando que el paciente también le pertenezca); `rol_admin` y `rol_auditor` leen todas las filas; `odonto_owner` mantiene política `SELECT` interna para `SECURITY DEFINER`.
* **Vista con enmascaramiento dinámico (`sql/05_enmascaramiento_cifrado.sql`):**
  * Vista `odonto.v_pacientes` creada con **`WITH (security_invoker = true)`** y función `odonto.fn_enmascarar_pii()` con `CASE` según `pg_has_role(session_user, 'rol_admin', 'MEMBER')`.
  * `admin_clinica` ve CI, teléfono y correo en claro; `dr_perez`, `dra_lopez` y `auditor` los ven enmascarados (`***** LP`, `XXXXXX37`, `pa****@creadent.bo`).
* **Dónde se ve en la app:**
  * `dashboard.html` (`GET /`): KPI cambia automáticamente (`60` para `dr_perez` vs `120` para `admin_clinica` y `auditor`).
  * `pacientes.html` (`GET /pacientes`) y `ficha_paciente.html` (`GET /pacientes/<id>`): consultan directamente `odonto.v_pacientes` sin enmascarar ni filtrar en Python.
  * `citas.html` (`GET /citas`): muestra `100` citas para cada odontólogo y `200` para admin/auditor.

---

### 4. Auditoría con Triggers (10 pts) — ✅ Cumplido
* **Tabla inmutable (`sql/01_esquema_tablas.sql` y `sql/06_auditoria.sql`):**
  * `odonto.auditoria` protegida con `trg_auditoria_inmutable_dml` (`BEFORE UPDATE OR DELETE`) y `trg_auditoria_inmutable_truncate` (`BEFORE TRUNCATE`), ambos disparando `RAISE EXCEPTION 'La bitácora de auditoría es inmutable.' USING ERRCODE = 'P0001'`.
* **Captura automática:**
  * Triggers `AFTER INSERT OR UPDATE OR DELETE` en `odonto.pacientes`, `odonto.citas_historiales` y `odonto.tratamientos` mediante `odonto.fn_auditar_cambios()`.
  * Registra `session_user`, `application_name` (`creadent_web` vs `pgAdmin 4` vs `psql`), `inet_client_addr()`, `tabla`, `operacion`, `registro_id`, `datos_antes` y `datos_despues` en `JSONB`.
  * En `pacientes`, `odonto._sanitizar_json_paciente()` enmascara PII dentro del `JSONB` para evitar fugas indirectas hacia `auditor`.
  * Las funciones de bóveda registran además eventos `'DESCIFRADO'` y `'CIFRADO'` sin exponer texto clínico en la bitácora.
* **Dónde se ve en la app:** `auditoria.html` (`GET /auditoria`) con filtros parametrizados (`usuario_bd`, `operacion`, `tabla`), y en vivo al editar una cita, un tratamiento, un paciente o descifrar la bóveda.

---

### 5. Desarrollo de la Interfaz Gráfica — UI (15 pts) — ✅ Cumplido
* **Stack y diseño (`app/`):** Python 3 + Flask + Jinja2 + `psycopg2-binary` + Tailwind CSS CDN con diseño clínico responsive.
* **Login real y seguridad web (`app/app.py`, `app/db.py`, `app/templates/login.html`):**
  * Valida credenciales abriendo conexión real a PostgreSQL (`creadent`, `application_name = 'creadent_web'`).
  * Credenciales almacenadas en RAM del servidor (`ACTIVE_SESSIONS`), cookies `HttpOnly` + `SameSite='Lax'`, protección CSRF en todos los `POST` (`hmac.compare_digest`), bloqueo temporal de 5 minutos tras 5 intentos fallidos por IP (`CF-Connecting-IP` / `X-Forwarded-For` / `remote_addr`).
* **Pantallas operativas:**
  * `base.html`: barra fija con menú dinámico mediante `pg_has_role()` y bloque global de alertas.
  * `dashboard.html` (`/`), `pacientes.html` (`/pacientes`), `ficha_paciente.html` (`/pacientes/<id>`), `citas.html` (`/citas` con buscador instantáneo de pacientes), `tratamientos.html` (`/tratamientos`), `auditoria.html` (`/auditoria`), `insumos_fdw.html` (`/insumos`) y `pruebas_seguridad.html` (`/pruebas` con catálogo cerrado `ORDENES`).
* **Manejo amigable de errores (`traducir_error_pg` en `app/db.py`):**
  * Captura `psycopg2.Error`, ejecuta `conn.rollback()` y muestra alerta roja amigable con el `[SQLSTATE]` técnico debajo (`42501`, `23505`, `23514`, `23503`, `P0001`, `42P01`).

---

### 6. Comunicación BD a BD — FDW (10 pts) — ✅ Cumplido
* **VM 2 (`srv-lab-remoto` — `192.168.178.134`, `sql/07a_vm2_laboratorio.sql`):**
  * Base de datos `db_laboratorio` propiedad de `lab_owner` (`NOLOGIN`) con tabla `public.insumos_dentales` poblada con **20 insumos/prótesis** (`LAB-01` a `LAB-20`, incluyendo ítems de stock bajo `<= 5`).
  * Usuario de enlace remoto **`usr_enlace_fdw`** con `SCRAM-SHA-256`, `CONNECTION LIMIT 10` y **únicamente `GRANT SELECT`** sobre `public.insumos_dentales` (cero `INSERT`/`UPDATE`/`DELETE` para prevenir *Confused Deputy*).
* **VM 1 (`srv-odonto` — `192.168.178.132`, `sql/07b_vm1_fdw.sql`):**
  * Extensión `postgres_fdw`, servidor foráneo `srv_laboratorio` (`OWNER TO odonto_owner`), mapeos explícitos por usuario (`postgres`, `odonto_owner`, `admin_clinica`, `dr_perez`, `dra_lopez`, `auditor` — nunca `FOR PUBLIC`) y tabla foránea `odonto.insumos_remotos`.
* **Verificación en vivo:** Lectura de los **20 insumos** desde `psql` y desde `/insumos` en Flask ([insumos_fdw.html](../app/templates/insumos_fdw.html)); los intentos de `UPDATE` (`Solicitar ajuste` o `sabotaje_fdw` en `/pruebas`) cruzan a VM 2 y son rechazados remotamente con **`42501: permission denied for table insumos_dentales`**.

---

### Extras Opcionales
* **Bóveda cifrada `pgcrypto` (✅ Cumplido y mejorado con secreto médico):** tabla `odonto.boveda_clinica` sin permisos directos (`REVOKE ALL`), cifrado simétrico con llave generada en motor (`_secretos_boveda`), y acceso exclusivo por función `SECURITY DEFINER` (`ver_antecedente` / `guardar_antecedente`) solo para el **odontólogo asignado** al paciente (en `ficha_paciente.html` → tarjeta *Antecedentes Clínicos Reservados*).
* **Backups inmutables (`pg_dump` + `chmod 444`) y Logging SIEM para Wazuh/Fail2ban (⏳ Pendientes):** pendientes para la fase final del proyecto.
