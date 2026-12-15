"""Helper de conexión PostgreSQL por usuario real y traducción SQLSTATE para CreaDent."""

from __future__ import annotations

import os
from typing import Any

import psycopg2
from psycopg2.extras import RealDictCursor

DB_HOST = os.environ.get("CREADENT_DB_HOST", "127.0.0.1")
DB_PORT = os.environ.get("CREADENT_DB_PORT", "5432")
DB_NAME = os.environ.get("CREADENT_DB_NAME", "creadent")
APP_NAME = os.environ.get("CREADENT_APP_NAME", "creadent_web")


def get_connection(db_user: str, db_password: str):
    """Abre una conexión real a PostgreSQL usando las credenciales del usuario autenticado."""
    conn = psycopg2.connect(
        host=DB_HOST,
        port=DB_PORT,
        dbname=DB_NAME,
        user=db_user,
        password=db_password,
        application_name=APP_NAME,
        connect_timeout=5,
    )
    conn.autocommit = False
    return conn


def get_user_context(conn) -> dict[str, Any]:
    """Obtiene identidad y roles reales directamente desde PostgreSQL mediante pg_has_role()."""
    sql = """
        SELECT
            current_user AS usuario_bd,
            pg_has_role(current_user, 'rol_admin', 'MEMBER') AS es_admin,
            pg_has_role(current_user, 'rol_odontologo', 'MEMBER') AS es_odontologo,
            pg_has_role(current_user, 'rol_auditor', 'MEMBER') AS es_auditor,
            COALESCE(p.nombre, current_user) AS nombre_mostrar,
            COALESCE(p.especialidad, 'Sesión activa en PostgreSQL') AS especialidad,
            COALESCE(p.cargo, 'USUARIO') AS cargo,
            p.id AS personal_id
        FROM (SELECT 1) AS _ctx
        LEFT JOIN odonto.personal p ON p.id = odonto.id_personal_actual();
    """
    with conn.cursor(cursor_factory=RealDictCursor) as cur:
        cur.execute(sql)
        row = cur.fetchone()
    return dict(row) if row else {
        "usuario_bd": "desconocido",
        "es_admin": False,
        "es_odontologo": False,
        "es_auditor": False,
        "nombre_mostrar": "Usuario",
        "especialidad": "Sesión activa en PostgreSQL",
        "cargo": "USUARIO",
        "personal_id": None,
    }


def traducir_error_pg(exc: psycopg2.Error) -> tuple[str, str]:
    """Traduce un psycopg2.Error a (mensaje_amigable, detalle_tecnico) usando SQLSTATE."""
    pgcode = getattr(exc, "pgcode", None) or "PGERR"
    primary = ""
    if getattr(exc, "diag", None) is not None:
        primary = exc.diag.message_primary or ""
    if not primary:
        primary = str(exc).splitlines()[0] if str(exc) else "Error en el motor PostgreSQL."

    detalle = f"[{pgcode}] {primary}"

    if pgcode == "42501":
        mensaje = (
            "La base de datos DENEGÓ la acción: su rol no tiene permiso "
            "o fue bloqueado por RLS."
        )
    elif pgcode == "23505":
        mensaje = "Registro duplicado: ya existe un registro con ese CI, correo o identificador."
    elif pgcode == "23514":
        mensaje = "Validación rechazada por la base de datos (restricción CHECK)."
    elif pgcode == "23503":
        mensaje = "Error de integridad referencial (el registro relacionado no existe)."
    elif pgcode == "P0001":
        mensaje = primary
    elif pgcode == "42P01":
        mensaje = (
            "Recurso o tabla remota aún no disponible en la base de datos "
            "(enlace FDW pendiente de configuración)."
        )
    elif pgcode == "57014":
        mensaje = "La consulta excedió el tiempo máximo permitido por la política del rol."
    elif pgcode in {"08001", "08006", "08004"} or pgcode.startswith("HV"):
        mensaje = "No fue posible establecer comunicación con el servidor de base de datos."
    else:
        mensaje = "PostgreSQL rechazó la operación solicitada."

    return mensaje, detalle
