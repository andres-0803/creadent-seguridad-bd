# Guía de Instalación Local (1 sola PC — Windows o Linux)

Esta guía te permite ejecutar **todo el proyecto CreaDent en tu propia laptop** sin necesitar dos máquinas virtuales. La base de datos remota del laboratorio (`db_laboratorio`) se instala junto con `creadent` en tu mismo PostgreSQL local y se enlaza mediante **`postgres_fdw` a `127.0.0.1`**, conservando exactamente el mismo modelo de seguridad, roles, RLS, enmascaramiento, bóveda `pgcrypto`, triggers y rechazo remoto *Confused Deputy*.

---

## 1. Requisitos Previos en Windows

1. **Git:** [git-scm.com](https://git-scm.com/download/win)
2. **PostgreSQL (15 o superior, recomendado 16–18):** [postgresql.org/download/windows](https://www.postgresql.org/download/windows/)
   - Durante el instalador, anota la **contraseña de `postgres`** y el **puerto** (por defecto `5432`).
   - Deja marcada la opción para instalar **pgAdmin 4**.
3. **Python (3.10 o superior):** [python.org/downloads](https://www.python.org/downloads/)
   - **Importante:** en la primera pantalla del instalador marca la casilla **"Add python.exe to PATH"**.

---

## 2. Instalación Automática en Windows (Recomendada)

Abre **PowerShell** en la carpeta del proyecto (por ejemplo `cd C:\ruta\proyecto`) y ejecuta:

```powershell
# 1. Cargar toda la BD (creadent + db_laboratorio FDW) y crear el entorno virtual Python
powershell -ExecutionPolicy Bypass -File .\setup_windows.ps1

# 2. Iniciar la aplicación web en http://127.0.0.1:5050
powershell -ExecutionPolicy Bypass -File .\iniciar_creadent.ps1
```

* Si tu PostgreSQL quedó instalado en otro puerto (por ejemplo `5433`), pasa `-PgPort 5433`:
  ```powershell
  powershell -ExecutionPolicy Bypass -File .\setup_windows.ps1 -PgPort 5433
  powershell -ExecutionPolicy Bypass -File .\iniciar_creadent.ps1 -PgPort 5433
  ```

El script `setup_windows.ps1` detecta automáticamente `psql.exe` y Python, te pide de forma oculta la contraseña de `postgres`, ejecuta todos los scripts `sql/` en orden, valida `admin_clinica` y `dr_perez`, crea `app\venv` e instala `flask` y `psycopg2-binary`.

---

## 3. Instalación Manual en Windows (Paso a Paso, si prefieres hacerlo a mano)

Si prefieres ejecutar cada comando manualmente en **PowerShell**:

```powershell
# 1. Agregar PostgreSQL al PATH de esta sesión (ajusta el '17' o '18' a tu versión instalada)
$env:Path += ";C:\Program Files\PostgreSQL\18\bin"
$env:PGCLIENTENCODING = "UTF8"
$env:PGPASSWORD = "TU_PASSWORD_DE_POSTGRES"

# 2. Ejecutar los scripts SQL en orden exacto
psql -h 127.0.0.1 -p 5432 -U postgres -d postgres -v ON_ERROR_STOP=1 -f sql\00a_borrar_bd.sql
psql -h 127.0.0.1 -p 5432 -U postgres -d postgres -v ON_ERROR_STOP=1 -f sql\00b_roles.sql
psql -h 127.0.0.1 -p 5432 -U postgres -d postgres -v ON_ERROR_STOP=1 -f sql\00c_crear_bd.sql
psql -h 127.0.0.1 -p 5432 -U postgres -d creadent -v ON_ERROR_STOP=1 -f sql\01_esquema_tablas.sql
psql -h 127.0.0.1 -p 5432 -U postgres -d creadent -v ON_ERROR_STOP=1 -f sql\02_poblado_masivo.sql
psql -h 127.0.0.1 -p 5432 -U postgres -d creadent -v ON_ERROR_STOP=1 -f sql\03_privilegios.sql
psql -h 127.0.0.1 -p 5432 -U postgres -d creadent -v ON_ERROR_STOP=1 -f sql\04_rls.sql
psql -h 127.0.0.1 -p 5432 -U postgres -d creadent -v ON_ERROR_STOP=1 -f sql\05_enmascaramiento_cifrado.sql
psql -h 127.0.0.1 -p 5432 -U postgres -d creadent -v ON_ERROR_STOP=1 -f sql\06_auditoria.sql
psql -h 127.0.0.1 -p 5432 -U postgres -d postgres -v ON_ERROR_STOP=1 -f sql\07a_vm2_laboratorio.sql
psql -h 127.0.0.1 -p 5432 -U postgres -d creadent -v ON_ERROR_STOP=1 -f sql\07b_fdw_local.sql
Remove-Item Env:\PGPASSWORD

# 3. Crear entorno virtual Python e iniciar Flask
cd app
python -m venv venv
.\venv\Scripts\Activate.ps1
pip install -r requirements.txt
python app.py
```

---

## 4. Instalación Local en Linux (1 sola PC / 1 VM sin VM 2)

```bash
# 1. Cargar BD principal + laboratorio local FDW
for f in 00a_borrar_bd.sql 00b_roles.sql 00c_crear_bd.sql; do
  sudo -u postgres psql -v ON_ERROR_STOP=1 -d postgres < "sql/$f"
done
for f in 01_esquema_tablas.sql 02_poblado_masivo.sql 03_privilegios.sql 04_rls.sql 05_enmascaramiento_cifrado.sql 06_auditoria.sql; do
  sudo -u postgres psql -v ON_ERROR_STOP=1 -d creadent < "sql/$f"
done
sudo -u postgres psql -v ON_ERROR_STOP=1 -d postgres < sql/07a_vm2_laboratorio.sql
sudo -u postgres psql -v ON_ERROR_STOP=1 -d creadent < sql/07b_fdw_local.sql

# 2. Entorno virtual y Flask
cd app
python3 -m venv venv
source venv/bin/activate
pip install -r requirements.txt
python app.py
```

> **Nota en Linux:** verifica que `/etc/postgresql/<ver>/main/pg_hba.conf` tenga reglas `scram-sha-256` en `127.0.0.1/32` para `creadent` y `db_laboratorio`.

---

## 5. Cómo Probar el Sistema en el Navegador (`http://127.0.0.1:5050`)

### Credenciales de Prueba
| Usuario | Contraseña | Rol | Qué comprobar |
| :--- | :--- | :--- | :--- |
| **`admin_clinica`** | `Admin#2026` | Administrador | 120 pacientes **sin máscara**, registra/edita pacientes y tratamientos, gestiona citas (sin `diagnostico`), lee auditoría. **No ve** la bóveda clínica. |
| **`dr_perez`** | `Odonto#2026` | Odontólogo | Solo **60 pacientes** **enmascarados** (`***** LP`, `XXXXXX..`), **100 citas**, edita diagnósticos y **descifra/actualiza la bóveda** solo de sus pacientes (`#1`). Menú sin pestaña Auditoría. |
| **`dra_lopez`** | `Odonto#2026` | Odontóloga | Sus otros **60 pacientes** y **100 citas** (aislados por RLS frente a `dr_perez`). |
| **`auditor`** | `Audit#2026` | Auditor | Solo lectura: 120 pacientes **enmascarados**, 200 citas y bitácora completa `odonto.auditoria` (con PII sanitizada en JSONB). |

### 6 Pruebas Rápidas Imprescindibles
1. **RLS + Enmascaramiento:** Entra como `dr_perez` → `/pacientes` muestra **60** filas enmascaradas; luego entra como `admin_clinica` → **120** filas en claro.
2. **Inyección SQL en Buscador:** En `/pacientes`, busca `' OR 1=1 --` → devuelve **0** resultados (consultas parametrizadas `%s`).
3. **Secreto Médico (`pgcrypto`):** Como `dr_perez`, abre el primer paciente (`/pacientes/1`) y pulsa **Descifrar Antecedentes** → revela el texto médico y audita `'DESCIFRADO'`. Como `admin_clinica`, intenta abrir por URL/POST `/pacientes/1/descifrar` → PostgreSQL bloquea con **`[42501]`**.
4. **URL directa prohibida:** Como `dr_perez`, escribe `http://127.0.0.1:5050/auditoria` en la barra del navegador → alerta roja amigable **`[42501]`** desde PostgreSQL.
5. **Enlace FDW (*Confused Deputy*):** En `/insumos`, ves los 20 insumos desde `db_laboratorio`. Pulsa **Solicitar ajuste (UPDATE)** → alerta roja **`[42501] permission denied for table insumos_dentales`**.
6. **Centro de Pruebas (`/pruebas`):** Escribe `http://127.0.0.1:5050/pruebas` en el navegador y ejecuta botones como *Borrar bitácora*, *Desactivar RLS* o *Leer bóveda* → todos bloqueados por PostgreSQL.

---

## 6. Probar Directamente en pgAdmin 4 (Regla de Oro)

Para demostrar que si alguien se salta la web y entra directo a PostgreSQL la seguridad sigue intacta:
1. En **pgAdmin 4** → **Register → Server…**
   - **Host:** `127.0.0.1` | **Port:** `5432` (o tu puerto) | **Maintenance database:** `creadent`
   - Registra dos servidores: uno con **`dr_perez`** (`Odonto#2026`) y otro con **`admin_clinica`** (`Admin#2026`).
2. Abre **Query Tool** sobre `creadent`:
   - Con `dr_perez`: abre [sql/08b_pruebas_atacante.sql](../sql/08b_pruebas_atacante.sql) y ejecuta **un bloque a la vez** (seleccionar con el mouse + `F5`).
   - Con `admin_clinica`: abre [sql/08c_consultas_admin.sql](../sql/08c_consultas_admin.sql) y ejecuta las consultas **A–I** (recuerda que **E** y **F** requieren conexión como `postgres`).

Más detalle en [guia_pruebas.md](guia_pruebas.md).

---

## 7. Solución de Problemas Frecuentes en Windows

* **Error *"la ejecución de scripts está deshabilitada en este sistema"*:** ejecuta siempre con `-ExecutionPolicy Bypass`, tal como aparece en la sección 2.
* **PostgreSQL en puerto `5433` (común si ya había otra versión instalada):** pasa `-PgPort 5433` tanto a `setup_windows.ps1` como a `iniciar_creadent.ps1`.
* **Caracteres raros en tildes (`Ã³`, `Ã¡`):** antes de correr `psql` manualmente, ejecuta `$env:PGCLIENTENCODING = "UTF8"`. (`setup_windows.ps1` ya lo hace automáticamente.)
* **`psycopg2-binary` falla al instalar en Python muy reciente:** asegúrate de usar Python 3.11–3.14 estándar de 64 bits con `pip` actualizado (`python -m pip install --upgrade pip`).
* **Reiniciar la base de datos desde cero:** vuelve a correr `powershell -ExecutionPolicy Bypass -File .\setup_windows.ps1`; `00a_borrar_bd.sql` y `07a_vm2_laboratorio.sql` recrean `creadent` y `db_laboratorio` limpias automáticamente.
