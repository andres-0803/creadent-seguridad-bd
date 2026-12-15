# Lógica de Seguridad y Reglas por Rol — CreaDent

> Explicación técnica y funcional de las reglas de seguridad implementadas en PostgreSQL (`creadent`) y su correspondencia en la aplicación web (`app/`), incluyendo el porqué de cada restricción y qué criterio de la rúbrica satisface.

---

## 1. Principios de Diseño (Por qué está construido así)

1. **Regla de Oro ("Defensa en el motor"):** La interfaz web es solo un cliente. Si un usuario o atacante abre `psql` o `pgAdmin 4` saltándose Flask, PostgreSQL aplica exactamente las mismas barreras (RLS, enmascaramiento, mínimo privilegio, bóveda `pgcrypto` y triggers inmutables).
2. **Cada persona, su rol:** Prohibido usar un superusuario o usuario único en Flask. Cada sesión abre su propia conexión `psycopg2` con las credenciales reales del usuario (`admin_clinica`, `dr_perez`, `dra_lopez`, `auditor`) y `application_name = 'creadent_web'`.
3. **Principio de Mínimo Privilegio y Separación de Funciones (*Separation of Duties*):** Quien administra tarifas y datos de contacto (`admin_clinica`) no tiene acceso al secreto médico clínico (`boveda_clinica` ni `diagnostico`); quien atiende pacientes (`dr_perez`, `dra_lopez`) no altera datos administrativos PII ni precios del tarifario; quien audita (`auditor`) solo lee evidencia sin modificar nada ni ver PII en claro; y ninguno es dueño de las tablas (`odonto_owner` es `NOLOGIN`).
4. **Ocultar en UI es solo UX:** Esconder pestañas o botones evita ruido visual para el usuario legítimo, pero Flask **nunca** bloquea rutas por rol en Python. Si alguien fuerza una URL (`/auditoria`) o un `POST` (`/pacientes/crear`, `/tratamientos/crear`, `/pacientes/1/descifrar`), PostgreSQL ejecuta la verificación real y devuelve `SQLSTATE 42501`.

---

## 2. Matriz Definitiva de Permisos por Rol

| Recurso / Acción | `odonto_owner` (`NOLOGIN`) | `admin_clinica` (`rol_admin`) | `dr_perez` / `dra_lopez` (`rol_odontologo`) | `auditor` (`rol_auditor`) |
| :--- | :---: | :---: | :---: | :---: |
| **DDL (crear/borrar tablas, apagar RLS)** | ✅ Dueño | ❌ `42501` | ❌ `42501` | ❌ `42501` |
| **Tabla base `odonto.pacientes` (SELECT PII)** | ✅ Interno | ✅ 120 filas | ❌ `42501` (solo cols no-PII) | ❌ `42501` (solo cols no-PII) |
| **Registrar / Editar `odonto.pacientes`** | ✅ | ✅ | ❌ `42501` *(Opción A)* | ❌ `42501` |
| **Vista `odonto.v_pacientes` (`security_invoker`)** | — | ✅ 120 **sin máscara** | ✅ Solo **sus 60** **enmascarados** | ✅ 120 **enmascarados** |
| **Catálogo `odonto.tratamientos`** | ✅ | ✅ Leer / Crear / Editar | ✅ Solo lectura (`UPDATE` → `42501`) | ✅ Solo lectura (`42501`) |
| **Citas `odonto.citas_historiales` (SELECT)** | ✅ Interno | ✅ 200 filas | ✅ Solo **sus 100** (RLS) | ✅ 200 filas |
| **Citas — Agendar (`INSERT`)** | ✅ | ✅ Para cualquier doctor | ✅ Solo para sus pacientes (`WITH CHECK`) | ❌ `42501` |
| **Citas — Editar estado y costo (`UPDATE`)** | ✅ | ✅ Administrativo | ✅ Solo sus citas (RLS) | ❌ `42501` |
| **Citas — Editar `diagnostico` médico** | ✅ | ❌ `42501` (solo lectura) | ✅ Solo sus citas (RLS) | ❌ `42501` |
| **Citas — Borrado físico (`DELETE`)** | ✅ | ❌ `42501` (prohibido) | ❌ `42501` (prohibido) | ❌ `42501` (prohibido) |
| **Bóveda `odonto.boveda_clinica` (`SELECT *`)** | ✅ Interno | ❌ `42501` | ❌ `42501` | ❌ `42501` |
| **`ver_antecedente()` / `guardar_antecedente()`** | ✅ Dueño | ❌ `42501` (secreto médico) | ✅ **Solo sus propios pacientes** (`42501` si es ajeno) | ❌ `42501` |
| **Bitácora `odonto.auditoria` (`SELECT`)** | ✅ | ✅ Solo lectura | ❌ `42501` | ✅ Solo lectura |
| **Bitácora `odonto.auditoria` (`UPDATE/DELETE/TRUNCATE`)** | ❌ Trigger `P0001` | ❌ `42501` (+ `P0001`) | ❌ `42501` (+ `P0001`) | ❌ `42501` (+ `P0001`) |
| **Insumos FDW `odonto.insumos_remotos`** | ✅ | ✅ Lectura (`UPDATE` → `42501` VM 2) | ✅ Lectura (`UPDATE` → `42501` VM 2) | ✅ Lectura |

---

## 3. Explicación de Cada Regla y Qué Punto de la Rúbrica Cumple

### A. Dueño sin Login (`odonto_owner NOLOGIN`) y Hardening `PUBLIC`
* **Lógica:** Ningún usuario que inicia sesión (`admin_clinica`, doctores, `auditor`) posee las tablas ni las funciones. Además, se revoca todo permiso implícito de `PUBLIC` sobre la BD `creadent` y los esquemas `public` y `odonto`.
* **Por qué importa:** Si un atacante compromete la cuenta de `admin_clinica`, no puede ejecutar `DROP TABLE`, `ALTER TABLE ... DISABLE ROW LEVEL SECURITY` ni alterar triggers porque PostgreSQL responde `ERROR [42501]: must be owner`.
* **Rúbrica:** *Sección 2 (Identidades y Mínimo Privilegio — 10 pts)* y *Regla de Oro*.

### B. Autenticación `SCRAM-SHA-256` y Límites de Cuenta
* **Lógica:** `pg_hba.conf` exige `scram-sha-256` para `creadent` **antes** de cualquier regla `peer`/`trust`. Los odontólogos tienen `CONNECTION LIMIT 5`, fecha de expiración (`VALID UNTIL '2027-12-31'`) y `statement_timeout = '5s'`; el auditor tiene `CONNECTION LIMIT 3`.
* **Por qué importa:** Evita credenciales en texto plano en red, mitiga ataques de denegación de servicio con consultas pesadas y acota la vigencia de cuentas clínicas.
* **Rúbrica:** *Sección 2 (Identidades — 10 pts)*.

### C. Row Level Security forzado (`ENABLE` + `FORCE RLS`) en 2 Tablas
* **Lógica:** Tanto `odonto.pacientes` como `odonto.citas_historiales` tienen `FORCE ROW LEVEL SECURITY`. La función `odonto.id_personal_actual()` usa `session_user` (porque dentro de funciones `SECURITY DEFINER`, `current_user` cambia al dueño `odonto_owner`). Al crear o editar una cita, `WITH CHECK` valida que tanto `odontologo_id` como el `paciente_id` elegido pertenezcan al doctor conectado.
* **Por qué importa:** `dr_perez` solo ve sus 60 pacientes y 100 citas, y no puede suplantar a `dra_lopez` ni crear citas para pacientes de otro odontólogo.
* **Rúbrica:** *Sección 3 (RLS en al menos 2 tablas — 15 pts)*.

### D. Enmascaramiento Dinámico en `odonto.v_pacientes` + Restricción de PII en `pacientes`
* **Lógica:** La vista `odonto.v_pacientes` se crea con `WITH (security_invoker = true)` para heredar el RLS de `odonto.pacientes`. A `rol_odontologo` y `rol_auditor` solo se les concede `SELECT` sobre columnas no sensibles (`id, nombre, odontologo_id, creado_en`), mientras `odonto.fn_enmascarar_pii()` devuelve `ci`, `telefono` y `email` en claro únicamente cuando `pg_has_role(session_user, 'rol_admin', 'MEMBER')` es verdadero.
* **Por qué importa:**
  1. `SELECT * FROM odonto.pacientes` falla con `42501` para doctores y auditor (no pueden saltarse la vista en pgAdmin 4).
  2. Bajo la **Opción A**, solo `admin_clinica` registra y edita datos personales (PII) en `pacientes`: así un doctor nunca ve ni sobrescribe accidentalmente valores enmascarados (`***** LP` o `XXXXXX37`).
* **Rúbrica:** *Sección 3 (Enmascaramiento dinámico y `security_invoker` — 15 pts)*.

### E. Bóveda Cifrada `pgcrypto` con Secreto Médico (Solo Odontólogo Tratante)
* **Lógica:** `odonto.boveda_clinica` y `odonto._secretos_boveda` tienen `REVOKE ALL` para todos los roles de aplicación. La llave maestra aleatoria vive solo dentro de PostgreSQL (`_secretos_boveda`). Las funciones `odonto.ver_antecedente(id)` y `odonto.guardar_antecedente(id, texto)` son `SECURITY DEFINER`, concedidas únicamente a `rol_odontologo`, y validan internamente que el paciente pertenezca al odontólogo conectado (`odontologo_id = odonto.id_personal_actual()`).
* **Por qué importa:** Materializa el principio *Need-to-Know* y el secreto médico:
  * `admin_clinica` (recepción) y `auditor` reciben `42501` si intentan descifrar antecedentes médicos.
  * `dr_perez` puede descifrar y actualizar los antecedentes de sus pacientes, pero recibe `42501` si intenta descifrar a un paciente de `dra_lopez` (`ver_antecedente(61)`).
  * Cada lectura o actualización registra `'DESCIFRADO'` o `'CIFRADO'` en `odonto.auditoria` sin exponer el texto médico en la bitácora.
* **Rúbrica:** *Extra Opcional (`pgcrypto`)* + *Sección 4 (Auditoría)*.

### F. Separación Administrativa vs. Clínica en `citas_historiales` y Cero `DELETE`
* **Lógica:**
  * Se revocó `DELETE` sobre `odonto.citas_historiales` para **todos** los roles (incluido `admin_clinica`): en un historial clínico real las citas se marcan como `CANCELADA`, nunca se destruyen físicamente.
  * `rol_admin` tiene `UPDATE (fecha_cita, estado, tratamiento_id, costo_final)` (sin `diagnostico`), mientras `rol_odontologo` tiene `UPDATE` completo en sus citas para registrar el diagnóstico clínico.
* **Por qué importa:** Impide que un rol administrativo altere diagnósticos médicos o borre evidencia de atenciones realizadas.
* **Rúbrica:** *Sección 2 (Mínimo privilegio — 10 pts)*.

### G. Auditoría Inmutable y Sanitización de PII en JSONB
* **Lógica:** `odonto.auditoria` tiene triggers `BEFORE UPDATE OR DELETE` y `BEFORE TRUNCATE` que lanzan `RAISE EXCEPTION ... USING ERRCODE = 'P0001'`. Los triggers DML auditan `pacientes`, `citas_historiales` y `tratamientos`, capturando `session_user`, `application_name`, `inet_client_addr()`, `datos_antes` y `datos_despues`. Cuando la tabla auditada es `pacientes`, `odonto._sanitizar_json_paciente()` enmascara `ci`, `telefono` y `email` dentro del `JSONB`.
* **Por qué importa:** Garantiza que ni `admin_clinica` ni `odonto_owner` puedan borrar rastros, detecta cambios de precios en `tratamientos`, distingue tráfico web (`creadent_web`) de conexiones directas (`pgAdmin 4`), y evita que `auditor` lea datos personales en claro por vía indirecta a través del historial JSON.
* **Rúbrica:** *Sección 4 (Auditoría con Triggers — 10 pts)*.

### H. Controles Web en Flask (`app/`)
* **Lógica:** Credenciales en RAM del servidor (fuera de la cookie), cookies `HttpOnly` + `SameSite='Lax'`, token CSRF validado con `hmac.compare_digest` en todo `POST`, bloqueo de 5 minutos tras 5 fallos de login por IP real, consultas 100% parametrizadas (`%s`), buscador instantáneo de pacientes en citas (sin exponer IDs internos ni permitir a un odontólogo elegir otro doctor) y catálogo cerrado `ORDENES` en `/pruebas`.
* **Rúbrica:** *Sección 5 (Interfaz Gráfica — 15 pts)* + *Regla de Oro*.

### I. Enlace Remoto FDW (`postgres_fdw`) y Defensa contra *Confused Deputy*
* **Lógica:** La clínica (`creadent` en VM 1 `srv-odonto`) y el proveedor de laboratorio (`db_laboratorio` en VM 2 `srv-lab-remoto`) son dominios administrativos distintos. El enlace `srv_laboratorio` usa `USER MAPPING` explícitos por cada rol de aplicación (nunca `FOR PUBLIC`) apuntando a `usr_enlace_fdw` en VM 2, el cual posee **únicamente `GRANT SELECT`** sobre `public.insumos_dentales` (propiedad de `lab_owner NOLOGIN`).
* **Por qué importa:** Aunque un atacante comprometiera `admin_clinica` o `dr_perez` en VM 1 y enviara `UPDATE odonto.insumos_remotos SET stock = 0`, el servidor remoto VM 2 rechaza la operación directamente con `ERROR [42501]: permission denied for table insumos_dentales` (*Confused Deputy*).
* **Rúbrica:** *Sección 6 (Comunicación BD a BD — FDW — 10 pts)*.
