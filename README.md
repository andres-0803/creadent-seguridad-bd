# CreaDent — Sistema de Gestión Clínica con Defensa en Profundidad en PostgreSQL

Proyecto de la materia **Seguridad en Base de Datos (UMSA)**.  
Toda la seguridad vive directamente en el motor **PostgreSQL** (`SCRAM-SHA-256`, `FORCE ROW LEVEL SECURITY` en 2 tablas, vista con `security_invoker = true`, enmascaramiento dinámico, bóveda cifrada `pgcrypto` con secreto médico, auditoría inmutable por triggers y enlace remoto `postgres_fdw`), demostrada mediante una interfaz web en **Python + Flask + Jinja2 + Tailwind CSS**.

---

## Inicio Rápido en Laptop Windows (1 sola PC, sin VMs)

Requisitos: **Git**, **PostgreSQL 15+** (con pgAdmin 4) y **Python 3.10+** (*Add to PATH* marcado).

```powershell
git clone <URL_DEL_REPOSITORIO>
cd proyecto

# 1. Cargar BD 'creadent' + BD laboratorio FDW local y crear entorno virtual
powershell -ExecutionPolicy Bypass -File .\setup_windows.ps1

# 2. Levantar la aplicación web en http://127.0.0.1:5050
powershell -ExecutionPolicy Bypass -File .\iniciar_creadent.ps1
```

> ¿Tu PostgreSQL usa otro puerto (ej. `5433`) o quieres correrlo en Linux local? Revisa [docs/guia_instalacion_local.md](docs/guia_instalacion_local.md).

---

## Usuarios de Prueba

| Usuario | Contraseña | Rol | Alcance principal |
| :--- | :--- | :--- | :--- |
| `admin_clinica` | `Admin#2026` | Administrador | 120 pacientes sin máscara, alta/edición de pacientes y tratamientos, gestión administrativa de citas, lectura de auditoría. Sin acceso a bóveda médica ni `diagnostico`. |
| `dr_perez` | `Odonto#2026` | Odontólogo | Solo sus **60 pacientes** enmascarados y **100 citas** (RLS). Edita diagnósticos y descifra/actualiza la bóveda clínica **solo de sus pacientes**. |
| `dra_lopez` | `Odonto#2026` | Odontóloga | Sus **60 pacientes** enmascarados y **100 citas** (aislados por RLS). |
| `auditor` | `Audit#2026` | Auditor | Solo lectura sobre 120 pacientes enmascarados, 200 citas y `odonto.auditoria` (PII sanitizada en JSONB). |

---

## Estructura del Repositorio

* `sql/` — Scripts numerados (`00a`–`06` BD principal, `07a` BD laboratorio, `07b_vm1_fdw.sql` para entorno 2 VMs, `07b_fdw_local.sql` para 1 sola PC, `08b_pruebas_atacante.sql` y `08c_consultas_admin.sql` para pgAdmin 4).
* `app/` — Aplicación web Flask (`app.py`, `db.py`, `requirements.txt`, `templates/`).
* `docs/` — Documentación técnica y guías de uso.
* `setup_windows.ps1` / `iniciar_creadent.ps1` — Automatización en un clic para Windows local.

---

## Documentación

* [Guía de Instalación Local (Windows / 1 PC)](docs/guia_instalacion_local.md)
* [Guía de Pruebas (`psql`, pgAdmin 4 y Web)](docs/guia_pruebas.md)
* [Referencia Técnica Flask ↔ PostgreSQL](docs/referencia_flask.md)
* [Lógica de Seguridad y Reglas por Rol](docs/logica_seguridad.md)
* [Cumplimiento de Rúbrica](docs/cumplimiento_rubrica.md)
