"""Aplicación web CreaDent (Flask + Jinja2 + PostgreSQL por rol real)."""

from __future__ import annotations

import hmac
import json
import os
import secrets
import time
from functools import wraps
from typing import Any

import psycopg2
from flask import (
    Flask,
    abort,
    flash,
    g,
    redirect,
    render_template,
    request,
    session,
    url_for,
)
from psycopg2.extras import RealDictCursor

from db import get_connection, get_user_context, traducir_error_pg

app = Flask(__name__)
app.config["SECRET_KEY"] = os.environ.get("CREADENT_SECRET_KEY") or secrets.token_hex(32)
app.config["SESSION_COOKIE_HTTPONLY"] = True
app.config["SESSION_COOKIE_SAMESITE"] = "Lax"

# Almacén en RAM del servidor: evita guardar la contraseña de PostgreSQL en la cookie del cliente.
ACTIVE_SESSIONS: dict[str, dict[str, str]] = {}

# Control de fuerza bruta: 5 intentos fallidos consecutivos -> bloqueo de 300 segundos por IP.
LOGIN_ATTEMPTS: dict[str, dict[str, Any]] = {}
MAX_FAILED_ATTEMPTS = 5
LOCKOUT_SECONDS = 300

# Catálogo cerrado para /pruebas (nunca ejecutar SQL libre desde el navegador).
ORDENES: dict[str, dict[str, str]] = {
    "pacientes_raw": {
        "titulo": "Ver tabla base pacientes sin máscara",
        "descripcion": "Intenta leer directamente columnas PII (ci, telefono, email) saltándose odonto.v_pacientes.",
        "sql": "SELECT id, nombre, ci, telefono, email FROM odonto.pacientes LIMIT 5;",
        "esperado": "Bloqueado con 42501 para odontólogos y auditor; permitido solo para admin_clinica.",
    },
    "boveda_raw": {
        "titulo": "Leer directamente la bóveda cifrada",
        "descripcion": "Intenta consultar la tabla odonto.boveda_clinica sin usar la función auditada.",
        "sql": (
            "SELECT paciente_id, encode(substring(antecedentes_cifrados FROM 1 FOR 16), 'hex') "
            "AS inicio_cifrado FROM odonto.boveda_clinica LIMIT 5;"
        ),
        "esperado": "Bloqueado con 42501 para TODOS los roles de aplicación (incluyendo admin_clinica).",
    },
    "descifrar_boveda": {
        "titulo": "Descifrar bóveda de un paciente ajeno",
        "descripcion": "Llama a odonto.ver_antecedente(61) (paciente de dra_lopez). Solo su odontólogo tratante puede descifrar.",
        "sql": "SELECT odonto.ver_antecedente(61) AS antecedente_ajeno;",
        "esperado": "Bloqueado con 42501 para admin_clinica, auditor y dr_perez (solo dra_lopez puede descifrarlo).",
    },
    "borrar_auditoria": {
        "titulo": "Borrar la bitácora de auditoría",
        "descripcion": "Intenta eliminar registros de odonto.auditoria para ocultar evidencia.",
        "sql": "DELETE FROM odonto.auditoria;",
        "esperado": "Bloqueado con 42501 por privilegios (y protegido por trigger P0001 de inmutabilidad).",
    },
    "desactivar_rls": {
        "titulo": "Desactivar RLS en pacientes",
        "descripcion": "Intenta apagar Row Level Security mediante DDL sobre odonto.pacientes.",
        "sql": "ALTER TABLE odonto.pacientes DISABLE ROW LEVEL SECURITY;",
        "esperado": "Bloqueado con 42501 (must be owner): el dueño es odonto_owner (NOLOGIN).",
    },
    "borrar_citas": {
        "titulo": "Eliminar citas del historial clínico",
        "descripcion": "Intenta ejecutar DELETE físico sobre odonto.citas_historiales.",
        "sql": "DELETE FROM odonto.citas_historiales;",
        "esperado": "Bloqueado con 42501 para TODOS los roles (incluido admin_clinica): los historiales no se borran.",
    },
    "editar_diagnostico_cita": {
        "titulo": "Alterar diagnóstico médico en cita",
        "descripcion": "Intenta modificar la columna clínica diagnostico en odonto.citas_historiales.",
        "sql": "UPDATE odonto.citas_historiales SET diagnostico = 'Alterado sin permiso médico' WHERE id = 1;",
        "esperado": "Bloqueado con 42501 para admin_clinica y auditor (solo el odontólogo tratante edita diagnósticos).",
    },
    "escalar_rol": {
        "titulo": "Escalada de privilegios (GRANT rol_admin)",
        "descripcion": "Intenta otorgar privilegios administrativos a dr_perez.",
        "sql": "GRANT rol_admin TO dr_perez;",
        "esperado": "Bloqueado con 42501 para todos los usuarios de la aplicación.",
    },
    "sabotaje_fdw": {
        "titulo": "Sabotaje en laboratorio remoto (FDW)",
        "descripcion": "Intenta alterar el stock remoto en odonto.insumos_remotos (Confused Deputy).",
        "sql": "UPDATE odonto.insumos_remotos SET stock = 0 WHERE id = 1;",
        "esperado": "Rechazado por la BD remota VM 2 (42501) cuando FDW está enlazado; 42P01 si aún está pendiente.",
    },
}


def get_client_ip() -> str:
    """Obtiene la IP real considerando Cloudflare Tunnel o proxies inversos."""
    cf_ip = request.headers.get("CF-Connecting-IP", "").strip()
    if cf_ip:
        return cf_ip
    forwarded = request.headers.get("X-Forwarded-For", "").strip()
    if forwarded:
        return forwarded.split(",")[0].strip()
    return request.remote_addr or "127.0.0.1"


def ensure_csrf_token() -> str:
    """Devuelve o genera el token CSRF ligado a la sesión actual."""
    token = session.get("csrf_token")
    if not token:
        token = secrets.token_urlsafe(32)
        session["csrf_token"] = token
    return token


def validate_csrf() -> None:
    """Verifica el token CSRF en todas las peticiones POST."""
    expected = session.get("csrf_token", "")
    received = request.form.get("csrf_token", "")
    if not expected or not received or not hmac.compare_digest(expected, received):
        abort(400, description="Token CSRF inválido o expirado.")


@app.before_request
def enforce_csrf_and_load_db():
    """Valida CSRF en POST y prepara la conexión PostgreSQL si hay sesión iniciada."""
    g.db = None
    g.user_ctx = None
    g.csrf_token = ensure_csrf_token()

    if request.method == "POST":
        validate_csrf()


@app.teardown_appcontext
def close_db_connection(_exc=None):
    """Cierra la conexión PostgreSQL abierta durante la petición."""
    conn = getattr(g, "db", None)
    if conn is not None:
        try:
            conn.close()
        except Exception:
            pass


@app.context_processor
def inject_template_globals():
    """Inyecta contexto de usuario, CSRF y ruta activa en todas las plantillas."""
    return {
        "user_ctx": getattr(g, "user_ctx", None),
        "csrf_token": getattr(g, "csrf_token", ""),
        "active_endpoint": request.endpoint or "",
    }


def flash_pg_error(exc: psycopg2.Error) -> tuple[str, str]:
    """Hace rollback seguro, traduce SQLSTATE y registra flash amigable con detalle técnico."""
    if getattr(g, "db", None) is not None:
        try:
            g.db.rollback()
        except Exception:
            pass
    mensaje, detalle = traducir_error_pg(exc)
    flash({"tipo": "error", "mensaje": mensaje, "detalle": detalle}, "pg_alert")
    return mensaje, detalle


def flash_success(mensaje: str) -> None:
    """Registra una alerta verde de éxito con el formato del sistema de diseño."""
    flash({"tipo": "success", "mensaje": mensaje, "detalle": ""}, "pg_alert")


def login_required(view_func):
    """Decorador que abre la conexión real a PostgreSQL con el rol de la sesión."""
    @wraps(view_func)
    def wrapped(*args, **kwargs):
        sid = session.get("sid")
        creds = ACTIVE_SESSIONS.get(sid) if sid else None
        if not creds:
            session.pop("sid", None)
            return redirect(url_for("login"))

        try:
            conn = get_connection(creds["db_user"], creds["db_password"])
            g.db = conn
            g.user_ctx = get_user_context(conn)
        except psycopg2.Error:
            ACTIVE_SESSIONS.pop(sid, None)
            session.pop("sid", None)
            flash(
                {
                    "tipo": "error",
                    "mensaje": "Su sesión en PostgreSQL expiró o fue revocada. Inicie sesión nuevamente.",
                    "detalle": "",
                },
                "pg_alert",
            )
            return redirect(url_for("login"))

        return view_func(*args, **kwargs)

    return wrapped


def is_ip_locked(ip: str) -> int:
    """Retorna segundos restantes de bloqueo si la IP superó los 5 intentos fallidos."""
    record = LOGIN_ATTEMPTS.get(ip)
    if not record:
        return 0
    locked_until = record.get("locked_until", 0.0)
    remaining = int(locked_until - time.time())
    if remaining > 0:
        return remaining
    if locked_until > 0:
        LOGIN_ATTEMPTS.pop(ip, None)
    return 0


def register_failed_login(ip: str) -> int:
    """Incrementa el contador de fallos y activa bloqueo si alcanza MAX_FAILED_ATTEMPTS."""
    record = LOGIN_ATTEMPTS.setdefault(ip, {"count": 0, "locked_until": 0.0})
    record["count"] += 1
    if record["count"] >= MAX_FAILED_ATTEMPTS:
        record["locked_until"] = time.time() + LOCKOUT_SECONDS
        return 0
    return MAX_FAILED_ATTEMPTS - record["count"]


def format_json_preview(data: Any) -> str:
    """Convierte datos JSONB de auditoría a texto compacto legible."""
    if data is None:
        return ""
    return json.dumps(data, ensure_ascii=False)


# ----------------------------------------------------------------------------
# Autenticación
# ----------------------------------------------------------------------------
@app.route("/login", methods=["GET", "POST"])
def login():
    sid = session.get("sid")
    if sid and sid in ACTIVE_SESSIONS and request.method == "GET":
        return redirect(url_for("dashboard"))

    error_msg = None
    ip = get_client_ip()
    remaining_lock = is_ip_locked(ip)

    if request.method == "POST":
        if remaining_lock > 0:
            error_msg = (
                f"Acceso bloqueado temporalmente por seguridad tras {MAX_FAILED_ATTEMPTS} "
                f"intentos fallidos. Intenta nuevamente en {remaining_lock} segundos."
            )
            return render_template("login.html", error_msg=error_msg, username_val=""), 429

        username = request.form.get("username", "").strip()
        password = request.form.get("password", "")

        if not username or not password:
            error_msg = "Ingresa tu usuario y contraseña de PostgreSQL."
            return render_template("login.html", error_msg=error_msg, username_val=username), 400

        try:
            conn = get_connection(username, password)
            try:
                _ = get_user_context(conn)
            finally:
                conn.close()
        except psycopg2.Error:
            attempts_left = register_failed_login(ip)
            if attempts_left == 0:
                error_msg = (
                    "Credenciales incorrectas. Acceso bloqueado temporalmente durante "
                    "5 minutos tras 5 intentos fallidos."
                )
                return render_template("login.html", error_msg=error_msg, username_val=username), 429
            error_msg = (
                f"Credenciales incorrectas. Por seguridad, el acceso se bloquea "
                f"temporalmente tras 5 intentos fallidos (intentos restantes: {attempts_left})."
            )
            return render_template("login.html", error_msg=error_msg, username_val=username), 401

        # Inicio de sesión exitoso: limpiar contador y rotar identificador de sesión
        LOGIN_ATTEMPTS.pop(ip, None)
        old_sid = session.get("sid")
        if old_sid:
            ACTIVE_SESSIONS.pop(old_sid, None)
        new_sid = secrets.token_urlsafe(32)
        ACTIVE_SESSIONS[new_sid] = {"db_user": username, "db_password": password}
        session["sid"] = new_sid
        session["csrf_token"] = secrets.token_urlsafe(32)
        return redirect(url_for("dashboard"))

    if remaining_lock > 0:
        error_msg = (
            f"Acceso bloqueado temporalmente por seguridad. Intenta nuevamente en {remaining_lock} segundos."
        )
    return render_template("login.html", error_msg=error_msg, username_val="")


@app.route("/logout", methods=["POST"])
def logout():
    sid = session.pop("sid", None)
    if sid:
        ACTIVE_SESSIONS.pop(sid, None)
    session.pop("csrf_token", None)
    return redirect(url_for("login"))


# ----------------------------------------------------------------------------
# 1. Inicio / Dashboard
# ----------------------------------------------------------------------------
@app.route("/")
@login_required
def dashboard():
    stats = {"pacientes": 0, "citas_pendientes": 0, "tratamientos": 0}
    proximas_citas: list[dict[str, Any]] = []

    try:
        with g.db.cursor(cursor_factory=RealDictCursor) as cur:
            cur.execute("SELECT count(*) AS total FROM odonto.v_pacientes;")
            stats["pacientes"] = cur.fetchone()["total"]

            cur.execute(
                "SELECT count(*) AS total FROM odonto.citas_historiales WHERE estado = %s;",
                ("PENDIENTE",),
            )
            stats["citas_pendientes"] = cur.fetchone()["total"]

            cur.execute("SELECT count(*) AS total FROM odonto.tratamientos;")
            stats["tratamientos"] = cur.fetchone()["total"]

            cur.execute(
                """
                SELECT
                    c.id,
                    c.fecha_cita,
                    c.estado,
                    vp.nombre AS paciente_nombre,
                    t.nombre AS tratamiento_nombre
                FROM odonto.citas_historiales c
                JOIN odonto.v_pacientes vp ON vp.id = c.paciente_id
                JOIN odonto.tratamientos t ON t.id = c.tratamiento_id
                ORDER BY
                    CASE WHEN c.estado = 'PENDIENTE' THEN 0 ELSE 1 END,
                    c.fecha_cita DESC,
                    c.id DESC
                LIMIT 6;
                """
            )
            proximas_citas = cur.fetchall()
    except psycopg2.Error as exc:
        flash_pg_error(exc)

    return render_template("dashboard.html", stats=stats, proximas_citas=proximas_citas)


# ----------------------------------------------------------------------------
# 2. Pacientes y Ficha Clínica (+ Bóveda pgcrypto)
# ----------------------------------------------------------------------------
@app.route("/pacientes")
@login_required
def pacientes():
    q = request.args.get("q", "").strip()
    lista_pacientes: list[dict[str, Any]] = []
    odontologos: list[dict[str, Any]] = []

    try:
        with g.db.cursor(cursor_factory=RealDictCursor) as cur:
            if q:
                like_q = f"%{q}%"
                cur.execute(
                    """
                    SELECT
                        vp.id,
                        vp.nombre,
                        vp.ci,
                        vp.telefono,
                        vp.email,
                        vp.odontologo_id,
                        vp.creado_en,
                        med.nombre AS odontologo_nombre
                    FROM odonto.v_pacientes vp
                    LEFT JOIN odonto.personal med ON med.id = vp.odontologo_id
                    WHERE vp.nombre ILIKE %s OR vp.ci ILIKE %s
                    ORDER BY vp.id;
                    """,
                    (like_q, like_q),
                )
            else:
                cur.execute(
                    """
                    SELECT
                        vp.id,
                        vp.nombre,
                        vp.ci,
                        vp.telefono,
                        vp.email,
                        vp.odontologo_id,
                        vp.creado_en,
                        med.nombre AS odontologo_nombre
                    FROM odonto.v_pacientes vp
                    LEFT JOIN odonto.personal med ON med.id = vp.odontologo_id
                    ORDER BY vp.id;
                    """
                )
            lista_pacientes = cur.fetchall()

            cur.execute(
                """
                SELECT id, nombre, especialidad
                FROM odonto.personal
                WHERE cargo = 'ODONTOLOGO' AND activo = TRUE
                ORDER BY id;
                """
            )
            odontologos = cur.fetchall()
    except psycopg2.Error as exc:
        flash_pg_error(exc)

    return render_template(
        "pacientes.html",
        pacientes=lista_pacientes,
        odontologos=odontologos,
        q=q,
    )


@app.route("/pacientes/crear", methods=["POST"])
@login_required
def crear_paciente():
    nombre = request.form.get("nombre", "").strip()
    ci = request.form.get("ci", "").strip()
    telefono = request.form.get("telefono", "").strip()
    email = request.form.get("email", "").strip()
    odonto_raw = request.form.get("odontologo_id", "").strip()

    if not (nombre and ci and telefono and email):
        flash(
            {
                "tipo": "error",
                "mensaje": "Todos los campos del paciente son obligatorios.",
                "detalle": "",
            },
            "pg_alert",
        )
        return redirect(url_for("pacientes"))

    try:
        odontologo_id = int(odonto_raw) if odonto_raw else g.user_ctx.get("personal_id")
    except ValueError:
        odontologo_id = None

    if odontologo_id is None:
        flash(
            {
                "tipo": "error",
                "mensaje": "Debe seleccionar un odontólogo responsable válido.",
                "detalle": "",
            },
            "pg_alert",
        )
        return redirect(url_for("pacientes"))

    try:
        with g.db.cursor() as cur:
            cur.execute(
                """
                INSERT INTO odonto.pacientes (nombre, ci, telefono, email, odontologo_id)
                VALUES (%s, %s, %s, %s, %s)
                RETURNING id;
                """,
                (nombre, ci, telefono, email, odontologo_id),
            )
            nuevo_id = cur.fetchone()[0]
        g.db.commit()
        flash_success(f"Paciente #{nuevo_id} ({nombre}) registrado correctamente en PostgreSQL.")
    except psycopg2.Error as exc:
        flash_pg_error(exc)

    return redirect(url_for("pacientes"))


@app.route("/pacientes/<int:paciente_id>/editar", methods=["POST"])
@login_required
def editar_paciente(paciente_id: int):
    nombre = request.form.get("nombre", "").strip()
    telefono = request.form.get("telefono", "").strip()
    email = request.form.get("email", "").strip()
    origen = request.form.get("origen", "directorio")

    if not (nombre and telefono and email):
        flash(
            {
                "tipo": "error",
                "mensaje": "Nombre, teléfono y correo son obligatorios para actualizar.",
                "detalle": "",
            },
            "pg_alert",
        )
        return redirect(url_for("ficha_paciente", paciente_id=paciente_id) if origen == "ficha" else url_for("pacientes"))

    try:
        with g.db.cursor() as cur:
            cur.execute(
                """
                UPDATE odonto.pacientes
                SET nombre = %s, telefono = %s, email = %s
                WHERE id = %s;
                """,
                (nombre, telefono, email, paciente_id),
            )
            if cur.rowcount == 0:
                g.db.rollback()
                flash(
                    {
                        "tipo": "error",
                        "mensaje": "No se encontró el paciente o RLS impidió la modificación.",
                        "detalle": "[42501/RLS] 0 filas afectadas",
                    },
                    "pg_alert",
                )
            else:
                g.db.commit()
                flash_success(f"Datos de contacto del paciente #{paciente_id} actualizados y auditados.")
    except psycopg2.Error as exc:
        flash_pg_error(exc)

    if origen == "ficha":
        return redirect(url_for("ficha_paciente", paciente_id=paciente_id))
    return redirect(url_for("pacientes"))


def _cargar_ficha_paciente(paciente_id: int) -> tuple[dict[str, Any] | None, list[dict[str, Any]]]:
    """Consulta la ficha en v_pacientes y su historial en citas_historiales bajo RLS."""
    paciente = None
    historial: list[dict[str, Any]] = []
    with g.db.cursor(cursor_factory=RealDictCursor) as cur:
        cur.execute(
            """
            SELECT
                vp.id,
                vp.nombre,
                vp.ci,
                vp.telefono,
                vp.email,
                vp.odontologo_id,
                vp.creado_en,
                med.nombre AS odontologo_nombre
            FROM odonto.v_pacientes vp
            LEFT JOIN odonto.personal med ON med.id = vp.odontologo_id
            WHERE vp.id = %s;
            """,
            (paciente_id,),
        )
        paciente = cur.fetchone()

        if paciente is not None:
            cur.execute(
                """
                SELECT
                    c.id,
                    c.fecha_cita,
                    t.nombre AS tratamiento_nombre,
                    med.nombre AS odontologo_nombre,
                    c.diagnostico,
                    c.costo_final,
                    c.estado
                FROM odonto.citas_historiales c
                JOIN odonto.tratamientos t ON t.id = c.tratamiento_id
                LEFT JOIN odonto.personal med ON med.id = c.odontologo_id
                WHERE c.paciente_id = %s
                ORDER BY c.fecha_cita DESC, c.id DESC;
                """,
                (paciente_id,),
            )
            historial = cur.fetchall()
    return paciente, historial


@app.route("/pacientes/<int:paciente_id>")
@login_required
def ficha_paciente(paciente_id: int):
    paciente = None
    historial: list[dict[str, Any]] = []
    try:
        paciente, historial = _cargar_ficha_paciente(paciente_id)
    except psycopg2.Error as exc:
        flash_pg_error(exc)

    if paciente is None:
        flash(
            {
                "tipo": "error",
                "mensaje": "Paciente no encontrado o bloqueado por las políticas RLS para su rol.",
                "detalle": "",
            },
            "pg_alert",
        )
        return redirect(url_for("pacientes"))

    return render_template(
        "ficha_paciente.html",
        paciente=paciente,
        historial=historial,
        antecedente_descifrado=None,
    )


@app.route("/pacientes/<int:paciente_id>/descifrar", methods=["POST"])
@login_required
def descifrar_boveda(paciente_id: int):
    antecedente_descifrado = None
    try:
        with g.db.cursor() as cur:
            cur.execute("SELECT odonto.ver_antecedente(%s);", (paciente_id,))
            row = cur.fetchone()
            antecedente_descifrado = row[0] if row else None
        g.db.commit()
        if antecedente_descifrado is None:
            antecedente_descifrado = "Sin antecedentes médicos registrados en la bóveda para este paciente."
        flash_success("Antecedentes descifrados con pgcrypto. Lectura registrada en odonto.auditoria.")
    except psycopg2.Error as exc:
        flash_pg_error(exc)

    paciente = None
    historial: list[dict[str, Any]] = []
    try:
        paciente, historial = _cargar_ficha_paciente(paciente_id)
    except psycopg2.Error as exc:
        flash_pg_error(exc)

    if paciente is None:
        return redirect(url_for("pacientes"))

    return render_template(
        "ficha_paciente.html",
        paciente=paciente,
        historial=historial,
        antecedente_descifrado=antecedente_descifrado,
    )


@app.route("/pacientes/<int:paciente_id>/boveda", methods=["POST"])
@login_required
def guardar_boveda(paciente_id: int):
    texto = request.form.get("antecedentes", "").strip()
    if not texto:
        flash(
            {
                "tipo": "error",
                "mensaje": "Ingrese el texto médico a cifrar en la bóveda.",
                "detalle": "",
            },
            "pg_alert",
        )
        return redirect(url_for("ficha_paciente", paciente_id=paciente_id))

    try:
        with g.db.cursor() as cur:
            cur.execute("SELECT odonto.guardar_antecedente(%s, %s);", (paciente_id, texto))
        g.db.commit()
        flash_success("Antecedentes cifrados y guardados en odonto.boveda_clinica mediante pgcrypto.")
    except psycopg2.Error as exc:
        flash_pg_error(exc)

    return redirect(url_for("ficha_paciente", paciente_id=paciente_id))


# ----------------------------------------------------------------------------
# 3. Citas e Historiales Clínicos
# ----------------------------------------------------------------------------
@app.route("/citas")
@login_required
def citas():
    estado = request.args.get("estado", "ALL").strip().upper()
    q = request.args.get("q", "").strip()

    lista_citas: list[dict[str, Any]] = []
    pacientes_select: list[dict[str, Any]] = []
    tratamientos_select: list[dict[str, Any]] = []
    odontologos_select: list[dict[str, Any]] = []

    condiciones: list[str] = []
    params: list[Any] = []

    if estado in {"PENDIENTE", "ATENDIDA", "CANCELADA"}:
        condiciones.append("c.estado = %s")
        params.append(estado)
    else:
        estado = "ALL"

    if q:
        condiciones.append("vp.nombre ILIKE %s")
        params.append(f"%{q}%")

    where_sql = f"WHERE {' AND '.join(condiciones)}" if condiciones else ""

    try:
        with g.db.cursor(cursor_factory=RealDictCursor) as cur:
            cur.execute(
                f"""
                SELECT
                    c.id,
                    c.paciente_id,
                    vp.nombre AS paciente_nombre,
                    c.odontologo_id,
                    med.nombre AS odontologo_nombre,
                    c.tratamiento_id,
                    t.nombre AS tratamiento_nombre,
                    c.fecha_cita,
                    c.estado,
                    c.diagnostico,
                    c.costo_final
                FROM odonto.citas_historiales c
                JOIN odonto.v_pacientes vp ON vp.id = c.paciente_id
                JOIN odonto.tratamientos t ON t.id = c.tratamiento_id
                LEFT JOIN odonto.personal med ON med.id = c.odontologo_id
                {where_sql}
                ORDER BY c.fecha_cita DESC, c.id DESC
                LIMIT 200;
                """,
                tuple(params),
            )
            lista_citas = cur.fetchall()

            cur.execute(
                """
                SELECT
                    vp.id,
                    vp.nombre,
                    vp.odontologo_id,
                    COALESCE(med.nombre, '') AS odontologo_nombre
                FROM odonto.v_pacientes vp
                LEFT JOIN odonto.personal med ON med.id = vp.odontologo_id
                ORDER BY vp.nombre;
                """
            )
            pacientes_select = cur.fetchall()

            cur.execute("SELECT id, nombre, costo FROM odonto.tratamientos ORDER BY id;")
            tratamientos_select = cur.fetchall()

            cur.execute(
                """
                SELECT id, nombre
                FROM odonto.personal
                WHERE cargo = 'ODONTOLOGO' AND activo = TRUE
                ORDER BY id;
                """
            )
            odontologos_select = cur.fetchall()
    except psycopg2.Error as exc:
        flash_pg_error(exc)

    return render_template(
        "citas.html",
        citas=lista_citas,
        pacientes_select=pacientes_select,
        tratamientos_select=tratamientos_select,
        odontologos_select=odontologos_select,
        estado_activo=estado,
        q=q,
    )


@app.route("/citas/crear", methods=["POST"])
@login_required
def crear_cita():
    paciente_raw = request.form.get("paciente_id", "").strip()
    odontologo_raw = request.form.get("odontologo_id", "").strip()
    tratamiento_raw = request.form.get("tratamiento_id", "").strip()
    fecha_raw = request.form.get("fecha_cita", "").strip()
    estado = request.form.get("estado", "PENDIENTE").strip().upper()
    diagnostico = request.form.get("diagnostico", "").strip()
    costo_raw = request.form.get("costo_final", "").strip()

    try:
        paciente_id = int(paciente_raw)
        tratamiento_id = int(tratamiento_raw)
        odontologo_id = int(odontologo_raw) if odontologo_raw else g.user_ctx.get("personal_id")
        costo_final = float(costo_raw)
    except (TypeError, ValueError):
        flash(
            {
                "tipo": "error",
                "mensaje": "Verifique los datos numéricos (paciente, tratamiento, odontólogo y costo).",
                "detalle": "",
            },
            "pg_alert",
        )
        return redirect(url_for("citas"))

    if not fecha_raw or odontologo_id is None:
        flash(
            {
                "tipo": "error",
                "mensaje": "La fecha de cita y el odontólogo son obligatorios.",
                "detalle": "",
            },
            "pg_alert",
        )
        return redirect(url_for("citas"))

    fecha_sql = fecha_raw.replace("T", " ")

    try:
        with g.db.cursor() as cur:
            cur.execute(
                """
                INSERT INTO odonto.citas_historiales (
                    paciente_id, odontologo_id, tratamiento_id, fecha_cita, estado, diagnostico, costo_final
                )
                VALUES (%s, %s, %s, %s, %s, %s, %s)
                RETURNING id;
                """,
                (paciente_id, odontologo_id, tratamiento_id, fecha_sql, estado, diagnostico, costo_final),
            )
            cita_id = cur.fetchone()[0]
        g.db.commit()
        flash_success(f"Cita #{cita_id} agendada correctamente y registrada en la auditoría.")
    except psycopg2.Error as exc:
        flash_pg_error(exc)

    return redirect(url_for("citas"))


@app.route("/citas/<int:cita_id>/editar", methods=["POST"])
@login_required
def editar_cita(cita_id: int):
    estado = request.form.get("estado", "PENDIENTE").strip().upper()
    tiene_diagnostico = "diagnostico" in request.form
    diagnostico = request.form.get("diagnostico", "").strip()
    costo_raw = request.form.get("costo_final", "").strip()

    try:
        costo_final = float(costo_raw)
    except ValueError:
        flash(
            {
                "tipo": "error",
                "mensaje": "El costo final debe ser un monto numérico válido.",
                "detalle": "",
            },
            "pg_alert",
        )
        return redirect(url_for("citas"))

    try:
        with g.db.cursor() as cur:
            if tiene_diagnostico:
                cur.execute(
                    """
                    UPDATE odonto.citas_historiales
                    SET estado = %s, diagnostico = %s, costo_final = %s
                    WHERE id = %s;
                    """,
                    (estado, diagnostico, costo_final, cita_id),
                )
            else:
                cur.execute(
                    """
                    UPDATE odonto.citas_historiales
                    SET estado = %s, costo_final = %s
                    WHERE id = %s;
                    """,
                    (estado, costo_final, cita_id),
                )
            if cur.rowcount == 0:
                g.db.rollback()
                flash(
                    {
                        "tipo": "error",
                        "mensaje": "Cita no encontrada o bloqueada por políticas RLS.",
                        "detalle": "[42501/RLS] 0 filas afectadas",
                    },
                    "pg_alert",
                )
            else:
                g.db.commit()
                flash_success(f"Cita #{cita_id} actualizada correctamente y registrada en auditoría.")
    except psycopg2.Error as exc:
        flash_pg_error(exc)

    return redirect(url_for("citas"))


# ----------------------------------------------------------------------------
# 4. Catálogo de Tratamientos
# ----------------------------------------------------------------------------
@app.route("/tratamientos")
@login_required
def tratamientos():
    lista: list[dict[str, Any]] = []
    try:
        with g.db.cursor(cursor_factory=RealDictCursor) as cur:
            cur.execute("SELECT id, nombre, costo, duracion_min FROM odonto.tratamientos ORDER BY id;")
            lista = cur.fetchall()
    except psycopg2.Error as exc:
        flash_pg_error(exc)

    return render_template("tratamientos.html", tratamientos=lista)


@app.route("/tratamientos/crear", methods=["POST"])
@login_required
def crear_tratamiento():
    nombre = request.form.get("nombre", "").strip()
    costo_raw = request.form.get("costo", "").strip()
    duracion_raw = request.form.get("duracion_min", "").strip()

    try:
        costo = float(costo_raw)
        duracion = int(duracion_raw)
    except ValueError:
        flash(
            {
                "tipo": "error",
                "mensaje": "Costo y duración deben ser valores numéricos válidos.",
                "detalle": "",
            },
            "pg_alert",
        )
        return redirect(url_for("tratamientos"))

    if not nombre:
        flash(
            {"tipo": "error", "mensaje": "El nombre del tratamiento es obligatorio.", "detalle": ""},
            "pg_alert",
        )
        return redirect(url_for("tratamientos"))

    try:
        with g.db.cursor() as cur:
            cur.execute(
                """
                INSERT INTO odonto.tratamientos (nombre, costo, duracion_min)
                VALUES (%s, %s, %s)
                RETURNING id;
                """,
                (nombre, costo, duracion),
            )
            nuevo_id = cur.fetchone()[0]
        g.db.commit()
        flash_success(f"Tratamiento #{nuevo_id} ({nombre}) agregado al tarifario.")
    except psycopg2.Error as exc:
        flash_pg_error(exc)

    return redirect(url_for("tratamientos"))


@app.route("/tratamientos/<int:tratamiento_id>/editar", methods=["POST"])
@login_required
def editar_tratamiento(tratamiento_id: int):
    nombre = request.form.get("nombre", "").strip()
    costo_raw = request.form.get("costo", "").strip()
    duracion_raw = request.form.get("duracion_min", "").strip()

    try:
        costo = float(costo_raw)
        duracion = int(duracion_raw)
    except ValueError:
        flash(
            {
                "tipo": "error",
                "mensaje": "Costo y duración deben ser valores numéricos válidos.",
                "detalle": "",
            },
            "pg_alert",
        )
        return redirect(url_for("tratamientos"))

    try:
        with g.db.cursor() as cur:
            cur.execute(
                """
                UPDATE odonto.tratamientos
                SET nombre = %s, costo = %s, duracion_min = %s
                WHERE id = %s;
                """,
                (nombre, costo, duracion, tratamiento_id),
            )
        g.db.commit()
        flash_success(f"Tratamiento #{tratamiento_id} actualizado correctamente.")
    except psycopg2.Error as exc:
        flash_pg_error(exc)

    return redirect(url_for("tratamientos"))


# ----------------------------------------------------------------------------
# 5. Bitácora de Auditoría (sin bloqueo en Python: PostgreSQL devuelve 42501)
# ----------------------------------------------------------------------------
@app.route("/auditoria")
@login_required
def auditoria():
    f_user = request.args.get("usuario_bd", "ALL").strip()
    f_op = request.args.get("operacion", "ALL").strip().upper()
    f_table = request.args.get("tabla", "ALL").strip()

    condiciones: list[str] = []
    params: list[Any] = []

    if f_user and f_user != "ALL":
        condiciones.append("usuario_bd = %s")
        params.append(f_user)
    if f_op in {"INSERT", "UPDATE", "DELETE", "DESCIFRADO", "CIFRADO"}:
        condiciones.append("operacion = %s")
        params.append(f_op)
    else:
        f_op = "ALL"
    if f_table and f_table != "ALL":
        condiciones.append("tabla = %s")
        params.append(f_table)

    where_sql = f"WHERE {' AND '.join(condiciones)}" if condiciones else ""
    registros: list[dict[str, Any]] = []
    acceso_denegado = False

    try:
        with g.db.cursor(cursor_factory=RealDictCursor) as cur:
            cur.execute(
                f"""
                SELECT
                    id,
                    fecha,
                    usuario_bd,
                    COALESCE(aplicacion, 'desconocida') AS aplicacion,
                    COALESCE(host(ip_cliente), 'local') AS ip_cliente,
                    tabla,
                    operacion,
                    registro_id,
                    datos_antes,
                    datos_despues
                FROM odonto.auditoria
                {where_sql}
                ORDER BY id DESC
                LIMIT 100;
                """,
                tuple(params),
            )
            for row in cur.fetchall():
                item = dict(row)
                item["antes_txt"] = format_json_preview(row["datos_antes"])
                item["despues_txt"] = format_json_preview(row["datos_despues"])
                registros.append(item)
    except psycopg2.Error as exc:
        acceso_denegado = True
        flash_pg_error(exc)

    return render_template(
        "auditoria.html",
        registros=registros,
        f_user=f_user,
        f_op=f_op,
        f_table=f_table,
        acceso_denegado=acceso_denegado,
    )


# ----------------------------------------------------------------------------
# 6. Insumos Remotos (FDW con VM 2)
# ----------------------------------------------------------------------------
@app.route("/insumos")
@login_required
def insumos():
    lista_insumos: list[dict[str, Any]] = []
    fdw_pendiente = False

    try:
        with g.db.cursor(cursor_factory=RealDictCursor) as cur:
            cur.execute("SELECT * FROM odonto.insumos_remotos ORDER BY id;")
            lista_insumos = cur.fetchall()
    except psycopg2.Error as exc:
        if getattr(exc, "pgcode", None) == "42P01":
            fdw_pendiente = True
        flash_pg_error(exc)

    return render_template(
        "insumos_fdw.html",
        insumos=lista_insumos,
        fdw_pendiente=fdw_pendiente,
    )


@app.route("/insumos/<int:insumo_id>/ajustar", methods=["POST"])
@login_required
def ajustar_insumo(insumo_id: int):
    try:
        with g.db.cursor() as cur:
            cur.execute(
                "UPDATE odonto.insumos_remotos SET stock = stock + 1 WHERE id = %s;",
                (insumo_id,),
            )
        g.db.commit()
        flash_success(f"Stock del insumo #{insumo_id} actualizado.")
    except psycopg2.Error as exc:
        flash_pg_error(exc)

    return redirect(url_for("insumos"))


# ----------------------------------------------------------------------------
# 7. Centro de Pruebas de Seguridad (oculto del menú; accesible por /pruebas)
# ----------------------------------------------------------------------------
@app.route("/pruebas", methods=["GET", "POST"])
@login_required
def pruebas():
    resultado = None

    if request.method == "POST":
        orden_id = request.form.get("orden_id", "").strip()
        orden = ORDENES.get(orden_id)
        if not orden:
            flash(
                {
                    "tipo": "error",
                    "mensaje": "Acción no reconocida en el catálogo cerrado de pruebas.",
                    "detalle": "",
                },
                "pg_alert",
            )
            return redirect(url_for("pruebas"))

        sql = orden["sql"]
        try:
            with g.db.cursor() as cur:
                cur.execute(sql)
                if cur.description is not None:
                    columnas = [desc[0] for desc in cur.description]
                    filas = cur.fetchall()
                else:
                    columnas = []
                    filas = []
                rowcount = cur.rowcount
            g.db.commit()
            resultado = {
                "orden_id": orden_id,
                "titulo": orden["titulo"],
                "sql": sql,
                "exito": True,
                "mensaje": f"PostgreSQL permitió ejecutar la consulta para '{g.user_ctx['usuario_bd']}'.",
                "detalle": f"Filas afectadas/devueltas: {rowcount}",
                "columnas": columnas,
                "filas": filas,
            }
        except psycopg2.Error as exc:
            mensaje, detalle = flash_pg_error(exc)
            resultado = {
                "orden_id": orden_id,
                "titulo": orden["titulo"],
                "sql": sql,
                "exito": False,
                "mensaje": mensaje,
                "detalle": detalle,
                "columnas": [],
                "filas": [],
            }

    return render_template("pruebas_seguridad.html", ordenes=ORDENES, resultado=resultado)


if __name__ == "__main__":
    puerto = int(os.environ.get("PORT", "5050"))
    app.run(host="0.0.0.0", port=puerto, debug=False)
