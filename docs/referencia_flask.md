# Referencia Técnica Web — CreaDent (Flask + Jinja2 + PostgreSQL)

> Documento de referencia rápida para entender sin contexto previo cómo se conectan las plantillas Jinja2 (`app/templates/`), las rutas de Flask (`app/app.py`) y los objetos reales de la base de datos **`creadent`** en PostgreSQL.

---

## 1. Arquitectura y Regla de Oro

- **Stack:** Python 3 + Flask + Jinja2 + `psycopg2` (`psycopg2-binary`) + Tailwind CSS vía CDN. Sin Node.js, React ni Vue.
- **Puerto web:** `5050` (`http://<IP_VM>:5050`).
- **Base de datos:** `creadent` (esquema `odonto`).
- **Identificador de conexión:** `application_name = 'creadent_web'` (visible en `pg_stat_activity` y registrado en `odonto.auditoria`).
- **Patrón "Cada persona, su rol":** No existe un usuario único de aplicación. Cada usuario inicia sesión con su propio rol real de PostgreSQL (`admin_clinica`, `dr_perez`, `dra_lopez`, `auditor`), y cada petición abre su conexión `psycopg2` con esas credenciales en sesión.
- **Cero seguridad en Python:** Flask **no** filtra filas por rol con `WHERE` ni enmascara datos personales en Python/Jinja2. Toda protección (RLS, enmascaramiento, mínimo privilegio, bóveda `pgcrypto`, triggers de auditoría) se ejecuta dentro de PostgreSQL.
- **100% SQL parametrizado:** Todas las consultas con entradas de usuario usan placeholders `%s` de `psycopg2` (cero `f-strings` ni concatenación).

---

## 2. Tabla de Referencia: `app/templates/` → Flask → PostgreSQL (`creadent`)

| Plantilla (`app/templates/`) | Rutas Flask (`app/app.py`) | Origen real en PostgreSQL (`creadent`) | Comportamiento por rol (`admin_clinica`, `dr_perez`/`dra_lopez`, `auditor`) |
| :--- | :--- | :--- | :--- |
| `base.html` *(layout base)* | *(heredada por todas las vistas excepto `login.html`)* | `current_user`, `pg_has_role(current_user, ...)`, `odonto.personal`, `odonto.id_personal_actual()` | Consulta `pg_has_role()` en vivo: muestra menú completo con **Auditoría** a Admin/Auditor; oculta **Auditoría** a Odontólogos (y oculta `/pruebas` del menú). |
| `login.html` *(independiente)* | `GET /login`, `POST /login`, `POST /logout` | Conexión directa `psycopg2.connect(dbname='creadent', user=..., password=..., application_name='creadent_web')` | Valida usuario y contraseña reales contra PostgreSQL (`SCRAM-SHA-256`). Bloquea la IP durante 5 min tras **5 intentos fallidos** consecutivos. |
| `dashboard.html` | `GET /` | `COUNT(*)` en `odonto.v_pacientes`, `odonto.citas_historiales`, `odonto.tratamientos` + últimas/próximas citas (`citas_historiales` JOIN `v_pacientes` JOIN `tratamientos`) | **Admin:** 120 pacientes, todas las citas.<br>**Odontólogo:** 60 pacientes, 100 citas (filtrado automático por RLS).<br>**Auditor:** 120 pacientes, 200 citas. |
| `pacientes.html` *(incluye modales Registrar y Editar solo para Admin)* | `GET /pacientes`<br>`POST /pacientes/crear`<br>`POST /pacientes/<id>/editar` | Lectura: `SELECT ... FROM odonto.v_pacientes` (`WHERE nombre ILIKE %s OR ci ILIKE %s`)<br>Escritura: `INSERT`/`UPDATE` en `odonto.pacientes` | **Admin:** 120 pacientes **sin máscara**; único rol que registra/edita PII *(Opción A)*.<br>**Odontólogo:** solo sus 60 pacientes **enmascarados**; solo lectura (`POST` → `42501`).<br>**Auditor:** 120 pacientes **enmascarados**; solo lectura (`POST` → `42501`). |
| `ficha_paciente.html` *(bóveda solo visible para Odontólogo; Editar contacto solo para Admin)* | `GET /pacientes/<id>`<br>`POST /pacientes/<id>/descifrar`<br>`POST /pacientes/<id>/boveda` | `odonto.v_pacientes`, `odonto.citas_historiales`, `odonto.ver_antecedente(%s)`, `odonto.guardar_antecedente(%s, %s)` | **Odontólogo tratante:** ve la tarjeta de **Antecedentes Clínicos (Bóveda Cifrada)**, descifra (`'DESCIFRADO'`) y actualiza (`'CIFRADO'`) solo sus pacientes (`42501` en ajenos).<br>**Admin / Auditor:** no ven la bóveda por secreto médico (si fuerzan `POST` → `42501`). |
| `citas.html` *(incluye buscador de pacientes en vivo y modales Agendar / Atender)* | `GET /citas`<br>`POST /citas/crear`<br>`POST /citas/<id>/editar` | Lectura: `odonto.citas_historiales` JOIN `odonto.v_pacientes` JOIN `odonto.tratamientos` (filtros `%s` por `estado` y `q`)<br>Escritura: `INSERT`/`UPDATE` en `odonto.citas_historiales` | **Admin:** 200 citas; agenda y gestiona `estado`/`costo_final` (`diagnostico` en solo lectura; `UPDATE` a `diagnostico` o `DELETE` → `42501`).<br>**Odontólogo:** sus 100 citas (RLS); agenda fijo para sí mismo y edita `diagnostico` (dispara trigger de `auditoria`).<br>**Auditor:** 200 citas en solo lectura (`POST` → `42501`). |
| `tratamientos.html` *(incluye modales Nuevo y Editar)* | `GET /tratamientos`<br>`POST /tratamientos/crear`<br>`POST /tratamientos/<id>/editar` | `odonto.tratamientos` (`SELECT`, `INSERT`, `UPDATE`) | **Todos:** leen el tarifario oficial.<br>**Admin:** puede crear/editar tratamientos.<br>**Odontólogo/Auditor:** intentar crear/editar es rechazado por PostgreSQL con `42501`. |
| `auditoria.html` | `GET /auditoria` | `SELECT ... FROM odonto.auditoria` con filtros parametrizados (`usuario_bd`, `operacion`, `tabla`) `ORDER BY id DESC LIMIT 100` | **Admin y Auditor:** ven los eventos con `datos_antes` / `datos_despues` en JSON.<br>**Odontólogo (si escribe `/auditoria` manualmente):** Flask envía la consulta a PostgreSQL y muestra la alerta amigable `42501`. |
| `insumos_fdw.html` | `GET /insumos`<br>`POST /insumos/<id>/ajustar` | `SELECT * FROM odonto.insumos_remotos ORDER BY id` y `UPDATE odonto.insumos_remotos SET stock = stock + 1 WHERE id = %s` | **Todos:** consultan en vivo los **20 insumos** desde VM 2 (`192.168.178.134`, `db_laboratorio`) vía `postgres_fdw`. Para Admin y Odontólogos, pulsar **Solicitar ajuste** dispara un `UPDATE` real rechazado por VM 2 (`42501: permission denied for table insumos_dentales`, defensa *Confused Deputy*); Auditor ve solo lectura. |
| `pruebas_seguridad.html` *(oculta del menú; accesible por URL `/pruebas`)* | `GET /pruebas`<br>`POST /pruebas` | Diccionario cerrado `ORDENES` en Python (9 pruebas SQL fijas contra `pacientes`, `boveda_clinica`, `ver_antecedente(61)`, `auditoria`, `DISABLE ROW LEVEL SECURITY`, `DELETE`/`diagnostico` en `citas_historiales`, `GRANT`, `insumos_remotos`) | **Todos los roles al escribir `/pruebas`:** ejecuta la orden elegida directamente en PostgreSQL con el rol de sesión y muestra el resultado o la alerta roja `[SQLSTATE]` devuelta por el motor. |

---

## 3. Reglas de Navegación por Rol vs. Seguridad Real

1. **Ocultar una pestaña es solo UX (experiencia de usuario):**
   - `base.html` consulta `pg_has_role()` en PostgreSQL para saber si `current_user` es `rol_admin`, `rol_odontologo` o `rol_auditor`.
   - Un odontólogo (`dr_perez`, `dra_lopez`) ve únicamente: **Inicio**, **Pacientes**, **Citas e Historiales**, **Tratamientos** e **Insumos (Laboratorio)**.
   - Solo `admin_clinica` y `auditor` ven **Auditoría**.
   - `/pruebas` no aparece en la barra de navegación, pero permanece accesible escribiendo `/pruebas` en el navegador.
2. **Prohibido bloquear rutas en Python por rol:**
   - Si un odontólogo navega manualmente a `http://<IP>:5050/auditoria` o envía un `POST` a `/tratamientos/crear`, Flask ejecuta la consulta SQL contra PostgreSQL usando la conexión real de `dr_perez`, hace `conn.rollback()` al recibir `psycopg2.Error` (`42501`) y renderiza la alerta amigable roja con el código técnico debajo.

---

## 4. Traducción de Errores de PostgreSQL (`app/db.py`)

| `SQLSTATE` | Causa en PostgreSQL | Mensaje amigable mostrado al usuario |
| :---: | :--- | :--- |
| **`42501`** | `insufficient_privilege` / política RLS (`USING` o `WITH CHECK`) / no es dueño (`odonto_owner`) | *"La base de datos DENEGÓ la acción: su rol no tiene permiso o fue bloqueado por RLS."* |
| **`23505`** | `unique_violation` (CI, correo, usuario o tratamiento repetido) | *"Registro duplicado: ya existe un registro con ese CI, correo o identificador."* |
| **`23514`** | `check_violation` (`costo > 0`, `duracion_min > 0`, `costo_final >= 0`, `estado` inválido) | *"Validación rechazada por la base de datos (restricción CHECK)."* |
| **`23503`** | `foreign_key_violation` (paciente, odontólogo o tratamiento inexistente) | *"Error de integridad referencial (el registro relacionado no existe)."* |
| **`P0001`** | `raise_exception` desde trigger (ej. `fn_proteger_auditoria` al intentar modificar `odonto.auditoria`) | Muestra directamente el mensaje de negocio lanzado por el trigger en PostgreSQL. |
| **`42P01`** | `undefined_table` (p. ej. `odonto.insumos_remotos` antes de configurar VM 2 FDW) | *"Recurso o enlace remoto aún no configurado en la base de datos (Fase FDW pendiente)."* |

---

## 5. Controles de Seguridad Web Implementados en `app/app.py`

- **Credenciales fuera de la cookie del cliente:** La cookie de sesión solo guarda un identificador aleatorio (`sid`) y `csrf_token`; las credenciales de PostgreSQL (`db_user`, `db_password`) se almacenan en memoria del servidor (`ACTIVE_SESSIONS`).
- **Cookies seguras:** `SESSION_COOKIE_HTTPONLY = True` y `SESSION_COOKIE_SAMESITE = 'Lax'`.
- **Protección CSRF:** Todo formulario `POST` incluye `<input type="hidden" name="csrf_token" value="{{ csrf_token }}">` y se valida en el servidor con `hmac.compare_digest`.
- **Bloqueo temporal contra fuerza bruta:** Tras **5 intentos fallidos consecutivos** en `/login` desde una misma IP (evaluando `CF-Connecting-IP`, `X-Forwarded-For` o `request.remote_addr`), se bloquea temporalmente el acceso durante 5 minutos.
- **Catálogo cerrado en `/pruebas`:** Nunca se ejecuta SQL libre enviado desde el navegador; el botón solo envía una clave (`orden_id`) que se busca en el diccionario `ORDENES` del servidor.

---

## 6. Cómo Levantar la Aplicación (`venv` en puerto `5050`)

```bash
cd /home/andres/proyecto/app
python3 -m venv venv
source venv/bin/activate
pip install -r requirements.txt
python app.py
```

Luego abre en tu navegador:
- Local en la VM: `http://127.0.0.1:5050`
- Desde Windows en la red local: `http://192.168.178.132:5050` *(si `ufw` está activo, permitir `5050/tcp` desde redes privadas)*.
