# Guion Completo del Video Demostrativo — CreaDent

> **Objetivo:** Cumplir estrictamente las 5 secciones obligatorias de la guía ([Guia_Proyecto.pdf](../../contexto/Guia_Proyecto.pdf) — Punto 3, **20 pts**), manteniendo la duración total en **~13 minutos** (por debajo del límite máximo de **14 minutos**).  
> **Entrega:** Subir a YouTube (puede ser **"No listado"**) o entregar como archivo.

---

## 1. Reparto de Exposición y Cronograma (Total: 13:05)

| Sección Obligatoria | Tiempo | Rango | Responsable | Qué se muestra en pantalla |
| :--- | :---: | :---: | :--- | :--- |
| **1. Presentación del Equipo** | 0:55 | `00:00 – 00:55` | **Carlos y Jazer** *(cámara encendida ambos)* | Diapositiva 1 (Portada) |
| **2. Problemática y Solución** | 2:00 | `00:55 – 02:55` | **Jazer Esteban Tarifa Vargas** | Diapositivas 2, 3 y 4 |
| **3. Exposición del Código SQL** | 4:20 | `02:55 – 07:15` | **Carlos Andrés Arroyo Espinoza** | Diapositivas 5–9 + archivos `sql/00b` al `07b` en VS Code / pgAdmin 4 |
| **4A. Demo en Vivo: UI + pgAdmin 4** | 3:30 | `07:15 – 10:45` | **Jazer Esteban Tarifa Vargas** | Diapositiva 10 + Flask (`:5050`) + pgAdmin 4 (`08c` y `08b`) |
| **4B. Demo en Vivo: FDW en 2 VMs** | 0:55 | `10:45 – 11:40` | **Carlos Andrés Arroyo Espinoza** | VM 1 (`192.168.178.132`) ↔ VM 2 (`192.168.178.134`): `/insumos` + Prueba 13 de `08b` |
| **5. Conclusiones y Experiencias** | 1:25 | `11:40 – 13:05` | **Carlos Andrés Arroyo Espinoza** | Diapositivas 11 y 12 |

---

## 2. Checklist Previa a Grabar

### Para ambos
- **Audio, cámara e iluminación:** Verificar micrófono claro y **cámara encendida para ambos** en la Sección 1.
- **Legibilidad del código:** Aumentar el tamaño de fuente (`Ctrl +` en VS Code y pgAdmin 4) y grabar en `1080p` para que el texto SQL y los errores `[42501]` se lean sin esfuerzo.
- **Regla clave de pgAdmin 4:** Antes de presionar **`F5`**, **seleccionar únicamente el bloque SQL de esa consulta/prueba**. Si ejecutan todo el archivo junto, el primer `ERROR [42501]` intencional detendrá el resto.
- **Capturas opcionales:** Las diapositivas `CreaDent_Presentacion.pptx` ya incluyen diagramas nativos y código SQL real; si lo desean, pueden añadir capturas propias de la interfaz en la Diapositiva 10 o mostrarlas directo en vivo en la Sección 4.

### Preparación de Jazer (Windows local)
1. Tener PowerShell abierto con `.\iniciar_creadent.ps1` corriendo en `http://127.0.0.1:5050` (y ventana del navegador en `/login` lista).
2. Tener abierto PowerPoint / Google Slides en las Diapositivas 1–4 y 10.
3. Tener **pgAdmin 4** abierto con dos conexiones ya listas hacia `creadent`:
   - `CreaDent - admin_clinica` (con `sql/08c_consultas_admin.sql` abierto en Query Tool).
   - `CreaDent - dr_perez` (con `sql/08b_pruebas_atacante.sql` abierto en Query Tool).
4. **Credenciales a mano:**
   - `admin_clinica` / `Admin#2026`
   - `dr_perez` / `Odonto#2026`

### Preparación de Carlos (Entorno con 2 VMs)
1. Tener encendidas **ambas VMs**: **VM 1** (`srv-odonto` — `192.168.178.132`) y **VM 2** (`srv-lab-remoto` — `192.168.178.134`), con PostgreSQL activo en ambas y `app.py` corriendo en `:5050` apuntando a VM 1 (y FDW hacia `192.168.178.134`).
2. Tener abiertos en VS Code (con fuente grande) los scripts: `00b_roles.sql`, `03_privilegios.sql`, `04_rls.sql`, `05_enmascaramiento_cifrado.sql`, `06_auditoria.sql`, `07a_vm2_laboratorio.sql` y `07b_vm1_fdw.sql`.
3. Tener listo el navegador en `/insumos` (logueado como `dr_perez` o `admin_clinica`) y pgAdmin 4 en `08b_pruebas_atacante.sql` (Prueba 13) para mostrar la arquitectura distribuida real de 2 máquinas virtuales.
4. Tener listas las Diapositivas 5–9 y 11–12.

---

## 3. Guion Paso a Paso

### SECCIÓN 1 — Presentación del Equipo (`00:00 – 00:55`)

- **[EN PANTALLA]:** **Diapositiva 1 (Portada CreaDent)** + **cámaras web encendidas de ambos integrantes**.
- **[QUIÉN HABLA]: Carlos (`00:00 – 00:28`)**
  > *"Muy buenas tardes, ingeniero Alejandro Apaza y compañeros. Somos estudiantes de la Carrera de Informática de la UMSA, en la materia de Seguridad en Base de Datos. Mi nombre es **Carlos Andrés Arroyo Espinoza**. Junto con mi compañero desarrollamos de manera integral el proyecto **CreaDent**, un sistema de gestión para clínicas dentales diseñado bajo la Regla de Oro de que toda la seguridad reside directamente en el motor de PostgreSQL. En esta presentación estaré a cargo de exponer el código SQL, la integración remota entre nuestras dos máquinas virtuales mediante FDW y las conclusiones finales."*
- **[QUIÉN HABLA]: Jazer (`00:28 – 00:55`)**
  > *"¿Qué tal, ingeniero? Mi nombre es **Jazer Esteban Tarifa Vargas**. Como mencionó Carlos, trabajamos conjuntamente en el modelado de la base de datos, las políticas de protección en PostgreSQL y la aplicación web en Flask. Por mi parte voy a presentar la problemática clínica, nuestra arquitectura de solución y realizaré la demostración en vivo de la interfaz funcionando junto con las pruebas en pgAdmin 4. Comenzamos con el punto dos."*

---

### SECCIÓN 2 — Problemática y Solución (`00:55 – 02:55`)

- **[QUIÉN HABLA]: Jazer**
- **[EN PANTALLA]: Diapositiva 2 — Problemática (`00:55 – 01:55`)**
  > *"En una clínica dental tradicional se manejan datos sumamente sensibles, y sin controles en la base de datos aparecen cuatro riesgos críticos:*
  > *1. **Exposición de datos personales (PII):** cédulas de identidad, teléfonos y correos quedan visibles para cualquier usuario del sistema.*
  > *2. **Falta de aislamiento entre odontólogos:** un doctor podría consultar o alterar citas e historiales de pacientes que no le pertenecen.*
  > *3. **Falsa seguridad en la interfaz:** muchas aplicaciones solo ocultan botones en HTML o filtran con un `WHERE` en código; si un atacante evade la web y se conecta con pgAdmin o `psql`, ve absolutamente toda la tabla.*
  > *4. **Pérdida de integridad y secreto médico:** sin bitácoras inmutables ni cifrado, se podrían borrar historiales o leer antecedentes clínicos sin autorización. Además, al consultar insumos en un laboratorio externo existe el riesgo de **Confused Deputy**, donde alguien intente modificar inventario remoto aprovechando el enlace."*

- **[EN PANTALLA]: Diapositiva 3 — Solución y Arquitectura (`01:55 – 02:30`)**
  > *"Para resolverlo diseñamos **CreaDent** aplicando Defensa en Profundidad y cumpliendo estrictamente la **Regla de Oro**:*
  > - *Nuestra interfaz en **Flask, Jinja2 y Tailwind CSS** no usa un superusuario ni un usuario genérico; cada login abre su propia sesión en PostgreSQL con su cuenta real y `application_name = 'creadent_web'`.*
  > - *Toda la seguridad vive en **VM 1 (`creadent` en PostgreSQL 18)**: autenticación SCRAM-SHA-256, roles de mínimo privilegio por columna, Row Level Security forzado, vista dinámica `v_pacientes`, bóveda cifrada con `pgcrypto` bajo secreto médico y triggers de auditoría inmutable.*
  > - *Por último, **VM 2 (`db_laboratorio`)** se comunica mediante `postgres_fdw` usando un usuario remoto exclusivo de solo lectura (`SELECT`)."*

- **[EN PANTALLA]: Diapositiva 4 — Diseño Relacional y Poblado (`02:30 – 02:55`)**
  > *"A nivel de esquema (`odonto`), todos los objetos pertenecen a un rol sin login (`odonto_owner`). Superamos el mínimo de 4 tablas con 6 tablas operativas más la llave interna: `personal` (4 miembros), `tratamientos` (10), `pacientes` (120 generados con `generate_series`, 60 por doctor), `citas_historiales` (200 citas, 100 por doctor), `boveda_clinica` (120 antecedentes cifrados en `BYTEA`) y `auditoria` en `JSONB`, respaldadas por restricciones `CHECK`, `UNIQUE` y llaves foráneas `ON DELETE RESTRICT`. Le cedo el paso a Carlos para el código SQL."*

---

### SECCIÓN 3 — Exposición del Código SQL (`02:55 – 07:15`)

- **[QUIÉN HABLA]: Carlos**
- *(Nota: Puedes alternar rápidamente entre las Diapositivas 5–9 y los archivos reales en VS Code para que el docente vea el código completo y legible).*

#### 3.1 Roles y Mínimo Privilegio (`02:55 – 04:10`)
- **[EN PANTALLA]: Diapositiva 5** → cambiar a **`sql/00b_roles.sql`** (líneas 6–91) y **`sql/03_privilegios.sql`** (líneas 6–81).
  > *"Comenzamos en `00b_roles.sql`. Forzamos cifrado de contraseñas con `scram-sha-256` y creamos cuatro roles base `NOLOGIN`: `odonto_owner`, que será el dueño de todas las tablas para que ningún usuario conectado pueda desactivar RLS, y los grupos `rol_admin`, `rol_odontologo` y `rol_auditor`. Luego creamos los usuarios de login (`admin_clinica`, `dr_perez`, `dra_lopez` y `auditor`), todos con `NOSUPERUSER` y `NOBYPASSRLS`, además de límites de conexión, expiración y `statement_timeout = '5s'` para odontólogos.*
  > *En `03_privilegios.sql` aplicamos **hardening inicial** revocando todo a `PUBLIC`. Luego asignamos **Mínimo Privilegio**:*
  > - *A `rol_odontologo` y `rol_auditor` les damos `SELECT` únicamente sobre columnas no sensibles de `pacientes` (`id, nombre, odontologo_id, creado_en`), nunca sobre `ci`, `telefono` ni `email`.*
  > - *A `rol_admin` le permitimos gestionar pacientes y tratamientos, y en `citas_historiales` solo `UPDATE` sobre columnas administrativas (`fecha_cita, estado, tratamiento_id, costo_final`), sin permiso para alterar el `diagnostico` médico.*
  > - *Y revocamos `DELETE` sobre `citas_historiales` para **todos los roles**, incluido el administrador.*
  > *¿**Por qué usamos Mínimo Privilegio**? Para garantizar **separación de deberes** y contención de daños: si una cuenta administrativa es comprometida, no puede falsificar diagnósticos ni descifrar historiales médicos; si se compromete un doctor, no puede extraer el padrón completo de teléfonos ni borrar citas."*

#### 3.2 Row Level Security (`04:10 – 05:10`)
- **[EN PANTALLA]: Diapositiva 6** → cambiar a **`sql/04_rls.sql`** (líneas 12–138).
  > *"En `04_rls.sql` implementamos Control de Acceso Granular en **dos tablas**: `odonto.pacientes` y `odonto.citas_historiales`, usando tanto `ENABLE` como `FORCE ROW LEVEL SECURITY`.*
  > *Un detalle técnico importante es la función `odonto.id_personal_actual()`: como es `SECURITY DEFINER`, dentro de ella `current_user` cambia a `odonto_owner`; por eso consultamos `session_user`, que conserva la identidad real del usuario autenticado.*
  > *En las políticas de `rol_odontologo` diferenciamos `USING` (que filtra las filas visibles al leer o editar para que `dr_perez` solo vea sus 60 pacientes y 100 citas) y `WITH CHECK` en `INSERT` y `UPDATE` (que valida mediante un `EXISTS` que el doctor tampoco pueda insertar ni reasignar una cita a un paciente de otro colega, lanzando `42501` si lo intenta)."*

#### 3.3 Enmascaramiento Dinámico y Bóveda `pgcrypto` (`05:10 – 06:00`)
- **[EN PANTALLA]: Diapositiva 7** → cambiar a **`sql/05_enmascaramiento_cifrado.sql`** (líneas 11–215).
  > *"En `05_enmascaramiento_cifrado.sql` construimos la vista `odonto.v_pacientes` con `WITH (security_invoker = true)`, clave en PostgreSQL moderno para que la vista respete el RLS de la tabla subyacente según quien consulta. Mediante `fn_enmascarar_pii()` con lógica `CASE`, `admin_clinica` ve los datos en claro, mientras que `dr_perez` y `auditor` ven `ci`, `telefono` y `email` enmascarados.*
  > *Como extra de seguridad, agregamos la **bóveda cifrada con `pgcrypto`**: los antecedentes médicos se almacenan en `BYTEA` con `pgp_sym_encrypt()`. Revocamos todo acceso directo a `boveda_clinica` y aplicamos **secreto médico** estricto: solo el odontólogo asignado al paciente tiene permiso `EXECUTE` sobre `ver_antecedente()` y `guardar_antecedente()`; incluso `admin_clinica` y `auditor` reciben `42501`, y cada descifrado deja huella en la auditoría sin exponer el texto médico."*

#### 3.4 Auditoría Automática e Inmutabilidad (`06:00 – 06:45`)
- **[EN PANTALLA]: Diapositiva 8** → cambiar a **`sql/06_auditoria.sql`** (líneas 10–135).
  > *"En `06_auditoria.sql` la función trigger `fn_auditar_cambios()` se dispara `AFTER INSERT OR UPDATE OR DELETE` en `pacientes`, `citas_historiales` y `tratamientos`. Registra `session_user`, `application_name` (distinguiendo si vino de `creadent_web` o `pgAdmin 4`), `inet_client_addr()` y el detalle completo `JSONB` de `datos_antes` y `datos_despues`. Además, para que el auditor no lea teléfonos ni correos en claro indirectamente en la bitácora, la función `_sanitizar_json_paciente()` enmascara esa PII antes de guardarla.*
  > *Finalmente, dos triggers `BEFORE UPDATE OR DELETE` y `BEFORE TRUNCATE` ejecutan `fn_proteger_auditoria()`, lanzando `ERRCODE = 'P0001'` para que la bitácora sea **totalmente inmutable**."*

#### 3.5 Enlace Remoto `postgres_fdw` (`06:45 – 07:15`)
- **[EN PANTALLA]: Diapositiva 9** → mostrar **`sql/07a_vm2_laboratorio.sql`** (líneas 32–82) y **`sql/07b_vm1_fdw.sql`** (líneas 11–66).
  > *"Para el módulo opcional de comunicación BD a BD, en VM 2 (`07a_vm2_laboratorio.sql`) creamos `db_laboratorio` con 20 insumos dentales y un rol de enlace `usr_enlace_fdw` que recibe **exclusivamente `GRANT SELECT`**. En VM 1 (`07b_vm1_fdw.sql`) configuramos `postgres_fdw` con `USER MAPPING` explícito por usuario —nunca `FOR PUBLIC`— mapeado hacia ese rol de solo lectura. Así prevenimos el ataque de **Confused Deputy**. Paso ahora el control a Jazer para la demostración en vivo del sistema."*

---

### SECCIÓN 4 — Demostración en Vivo del Sistema (`07:15 – 11:40`)

#### Parte 4A — Interfaz Web Flask + Auditoría y Regla de Oro en pgAdmin 4 (`07:15 – 10:45`, Jazer)

- **[QUIÉN HABLA]: Jazer**
- **[EN PANTALLA]:** Breve vistazo a **Diapositiva 10** (`07:15 – 07:25`) y pasar de inmediato al **navegador en `http://127.0.0.1:5050/login`**.

1. **Login como Administrador (`07:25 – 08:15`):**
   - **[ACCIÓN]:** Ingresar `admin_clinica` / `Admin#2026`.
   - **[QUÉ MOSTRAR Y DECIR]:**
     - En `/` (*Inicio*): señalar los KPIs (**120 pacientes**, **200 citas**) y el menú completo incluyendo *Auditoría*.
     - Ir a `/pacientes`: mostrar que `admin_clinica` ve los **120 pacientes** con CI, teléfono y correo **completos sin enmascarar** y los botones de *Registrar* / *Editar*.
     - Entrar brevemente a la ficha de un paciente (`/pacientes/1`): mostrar que en la sección de bóveda/antecedentes médicos, por secreto médico, el administrador **no puede descifrar** ni ver antecedentes clínicos.
     - Cerrar sesión (`Salir`).

2. **Login como Odontólogo `dr_perez` (`08:15 – 09:20`):**
   - **[ACCIÓN]:** Ingresar `dr_perez` / `Odonto#2026`.
   - **[QUÉ MOSTRAR Y DECIR]:**
     - En `/`: señalar que el menú ocultó *Auditoría* y los KPIs bajaron automáticamente a **60 pacientes** y **100 citas** gracias al RLS de PostgreSQL.
     - Ir a `/pacientes`: mostrar las 60 filas con **CI, teléfono y correo enmascarados** (`*****`, `XXXXXX`, `**@creadent.bo`) provenientes de `odonto.v_pacientes`.
     - Hacer clic en *Ver ficha* de su paciente #1 (`/pacientes/1`) y pulsar **"Descifrar antecedentes"**: mostrar el texto médico real recuperado vía `pgcrypto`.
     - Opcional rápido: escribir `/auditoria` manualmente en la barra del navegador para mostrar que Flask envía la consulta a PostgreSQL y muestra la **alerta roja amigable con `[SQLSTATE 42501]`**.

3. **Modificación en vivo + evidencia en pgAdmin 4 (`09:20 – 10:05`):**
   - **[ACCIÓN]:** Ir a `/citas`, pulsar **"Atender / Editar"** en la primera cita pendiente de `dr_perez`, cambiar el diagnóstico a `"Revisión en vivo CreaDent"` (y estado a `ATENDIDA`), y guardar.
   - **[ACCIÓN]:** Cambiar la pantalla a **pgAdmin 4** conectado como `admin_clinica` en `08c_consultas_admin.sql`, **seleccionar únicamente la Consulta H** y presionar **`F5`**.
   - **[QUÉ DECIR]:**
     > *"Aquí abrimos pgAdmin 4 y ejecutamos la Consulta H sobre `odonto.auditoria`: vemos en la fila superior el `UPDATE` que acabamos de hacer desde la web, con `usuario_bd = 'dr_perez'`, `aplicacion = 'creadent_web'`, la IP del cliente y el `JSONB` con `datos_antes` y `datos_despues`, además del evento `DESCIFRADO` de hace un momento."*

4. **Demostración de la Regla de Oro en pgAdmin 4 (`10:05 – 10:45`):**
   - **[ACCIÓN]:** Cambiar a la pestaña de **pgAdmin 4 conectado directamente como `dr_perez`** con `sql/08b_pruebas_atacante.sql`.
   - Seleccionar **un bloque a la vez** y presionar **`F5`**:
     - **Prueba 2** (`SELECT id, nombre, ci ... FROM odonto.pacientes`): muestra `ERROR: permission denied for table pacientes [42501]`.
     - **Prueba 6** (`DELETE FROM odonto.citas_historiales`): muestra `ERROR: permission denied [42501]`.
     - **Prueba 9** (`SELECT odonto.ver_antecedente(61)` — paciente de `dra_lopez`): muestra `ERROR: Acceso denegado... [42501]`.
   - **[QUÉ DECIR]:**
     > *"Con esto demostramos la Regla de Oro: aunque el doctor intente saltarse la interfaz web conectándose directo por pgAdmin 4, PostgreSQL bloquea la lectura sin máscara, el borrado de historiales y el descifrado de pacientes ajenos. Ahora le paso la pantalla a Carlos para ver el enlace FDW entre sus dos máquinas virtuales."*

---

#### Parte 4B — Enlace Remoto FDW entre las 2 VMs (`10:45 – 11:40`, Carlos)

- **[QUIÉN HABLA]: Carlos**
- **[EN PANTALLA]:** Entorno real de **2 VMs** (`192.168.178.132` ↔ `192.168.178.134`): navegador en `http://127.0.0.1:5050/insumos` (logueado como `dr_perez`) + pgAdmin 4 / terminal mostrando el host remoto.
- **[ACCIÓN]:**
  1. Mostrar la tabla de **20 insumos dentales** en `/insumos` cargada en vivo desde VM 2 (`srv-lab-remoto`, `192.168.178.134`) vía `odonto.insumos_remotos`.
  2. Hacer clic en **"Solicitar ajuste"** sobre un insumo (envía `UPDATE odonto.insumos_remotos SET stock = ...`).
  3. Mostrar la alerta amigable con el error devuelto por el servidor remoto (`[SQLSTATE 42501]: permission denied for table insumos_dentales`) — y si da tiempo, corroborar con la **Prueba 13** en `08b_pruebas_atacante.sql`.
- **[QUÉ DECIR]:**
  > *"Aquí estamos en nuestras dos máquinas virtuales en red local: VM 1 (`192.168.178.132`) consulta en tiempo real los 20 insumos almacenados en `db_laboratorio` dentro de VM 2 (`192.168.178.134`) mediante `postgres_fdw`. Como pueden ver, la lectura funciona perfectamente; sin embargo, si intentamos alterar el stock presionando 'Solicitar ajuste', la orden viaja hasta VM 2 pero `usr_enlace_fdw` solo tiene `GRANT SELECT`, por lo que el servidor remoto la rechaza con `SQLSTATE 42501` y Flask lo traduce en una alerta clara. Cero riesgo de Confused Deputy."*

---

### SECCIÓN 5 — Conclusiones y Experiencias (`11:40 – 13:05`)

- **[QUIÉN HABLA]: Carlos**
- **[EN PANTALLA]: Diapositiva 11 — Conclusiones y Lecciones Aprendidas (`11:40 – 12:40`)**
  > *"Para concluir, respondemos las dos preguntas clave del proyecto:*
  > *1. **¿Qué fue lo más difícil de implementar?** Sin duda, hacer convivir `FORCE ROW LEVEL SECURITY` con funciones `SECURITY DEFINER`, vistas con `security_invoker = true` y permisos por columna. Descubrimos que dentro de `SECURITY DEFINER`, `current_user` cambia al dueño de la función (`odonto_owner`), lo que rompía nuestro RLS hasta que migramos la lógica a `session_user` y definimos políticas internas controladas. También fue desafiante equilibrar la separación de deberes para que el administrador gestione citas sin tocar diagnósticos ni secretos médicos, y configurar el enlace `postgres_fdw` entre dos máquinas virtuales distintas con SCRAM-SHA-256.*
  > *2. **¿Qué aprendimos sobre no confiar solo en la interfaz gráfica?** Comprobamos en la práctica que la interfaz es únicamente una capa de usabilidad: ocultar un enlace o desactivar un botón no detiene a nadie que abra pgAdmin 4, `psql` o envíe un `POST` directo. Al programar toda la seguridad en PostgreSQL —roles, RLS, enmascaramiento, cifrado `pgcrypto` y triggers inmutables—, las reglas aplican de forma idéntica sin importar desde qué cliente se conecte el usuario. Y manejando bien los códigos `SQLSTATE` en Flask, esa seguridad estricta convive con mensajes claros y amigables."*

- **[EN PANTALLA]: Diapositiva 12 — Resumen y Cierre (`12:40 – 13:05`)**
  > *"En resumen, **CreaDent** cumple con el diseño relacional, poblado masivo de 120 pacientes y 200 citas, mínimo privilegio, RLS en dos tablas, enmascaramiento dinámico, auditoría inmutable, aplicación Flask conectada con usuarios reales y los extras de bóveda `pgcrypto` y enlace FDW en dos máquinas virtuales. Muchas gracias por su atención, ingeniero."*
