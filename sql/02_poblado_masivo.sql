-- ============================================================================
-- CreaDent — Script 02: Poblado masivo (120 pacientes, 200 citas, bóveda)
-- Ejecutar conectado a 'creadent' como superusuario (postgres).
-- ============================================================================

SET ROLE odonto_owner;

-- 1. Llave maestra aleatoria generada en el motor (sin secretos quemados en app)
INSERT INTO odonto._secretos_boveda (id, llave_maestra)
VALUES (1, encode(public.gen_random_bytes(32), 'hex'))
ON CONFLICT (id) DO NOTHING;

-- 2. Personal de la clínica (coincide con los roles LOGIN de PostgreSQL)
INSERT INTO odonto.personal (usuario_bd, nombre, especialidad, cargo, activo)
VALUES
    ('admin_clinica', 'Lic. Valeria Mendoza', 'Administración Clínica',        'ADMIN',      TRUE),
    ('dr_perez',      'Dr. Carlos Pérez',     'Endodoncia y Rehabilitación',   'ODONTOLOGO', TRUE),
    ('dra_lopez',     'Dra. Sofía López',     'Ortodoncia y Estética Dental',  'ODONTOLOGO', TRUE),
    ('auditor',       'Ing. Marco Quispe',    'Auditoría y Cumplimiento',      'AUDITOR',    TRUE)
ON CONFLICT (usuario_bd) DO NOTHING;

-- 3. Catálogo de tratamientos dentales
INSERT INTO odonto.tratamientos (nombre, costo, duracion_min)
VALUES
    ('Consulta y Diagnóstico General',  120.00, 30),
    ('Limpieza Dental Ultrasónica',     180.00, 40),
    ('Obturación con Resina Fotocurada',220.00, 45),
    ('Endodoncia Unirradicular',        650.00, 75),
    ('Endodoncia Multirradicular',      950.00, 90),
    ('Extracción Dental Simple',        200.00, 35),
    ('Extracción de Tercer Molar',      480.00, 60),
    ('Corona de Porcelana sobre Metal', 1400.00, 90),
    ('Blanqueamiento Dental LED',       700.00, 60),
    ('Control Mensual de Ortodoncia',   250.00, 30)
ON CONFLICT (nombre) DO NOTHING;

-- 4. Poblado masivo de 120 pacientes (60 para dr_perez y 60 para dra_lopez)
WITH roles_odonto AS (
    SELECT
        (SELECT id FROM odonto.personal WHERE usuario_bd = 'dr_perez')  AS id_perez,
        (SELECT id FROM odonto.personal WHERE usuario_bd = 'dra_lopez') AS id_lopez
),
nombres_base AS (
    SELECT
        ARRAY['Mateo','Lucía','Santiago','Valentina','Sebastián','Camila','Nicolás','Sofía','Alejandro','Mariana',
              'Daniel','Paula','Gabriel','Andrea','Adrián','Fernanda','Diego','Valeria','Emiliano','Renata'] AS nombres,
        ARRAY['Mamani','Quispe','Flores','Rojas','Vargas','Choque','Mendoza','Salazar','Condori','Castro',
              'Torrez','Paredes','Gutiérrez','Miranda','Morales','Pérez','López','Nina','Apaza','Álvarez'] AS apellidos
)
INSERT INTO odonto.pacientes (nombre, ci, telefono, email, odontologo_id)
SELECT
    n.nombres[((g - 1) % array_length(n.nombres, 1)) + 1] || ' ' ||
    n.apellidos[(((g - 1) / 3) % array_length(n.apellidos, 1)) + 1] || ' ' ||
    n.apellidos[((g * 7) % array_length(n.apellidos, 1)) + 1] AS nombre,
    (6000000 + g)::TEXT || ' LP'                              AS ci,
    '7' || LPAD((1000000 + g * 137)::TEXT, 7, '0')            AS telefono,
    'paciente' || g::TEXT || '@creadent.bo'                   AS email,
    CASE WHEN g <= 60 THEN r.id_perez ELSE r.id_lopez END     AS odontologo_id
FROM generate_series(1, 120) AS g
CROSS JOIN roles_odonto r
CROSS JOIN nombres_base n
ON CONFLICT (ci) DO NOTHING;

-- 5. Poblado masivo de 200 citas e historiales clínicos (100 por odontólogo)
WITH roles_odonto AS (
    SELECT
        (SELECT id FROM odonto.personal WHERE usuario_bd = 'dr_perez')  AS id_perez,
        (SELECT id FROM odonto.personal WHERE usuario_bd = 'dra_lopez') AS id_lopez
),
pac_perez AS (
    SELECT id, ROW_NUMBER() OVER (ORDER BY id) AS rn
    FROM odonto.pacientes
    WHERE odontologo_id = (SELECT id_perez FROM roles_odonto)
),
pac_lopez AS (
    SELECT id, ROW_NUMBER() OVER (ORDER BY id) AS rn
    FROM odonto.pacientes
    WHERE odontologo_id = (SELECT id_lopez FROM roles_odonto)
),
tratamientos_num AS (
    SELECT id, costo, ROW_NUMBER() OVER (ORDER BY id) AS rn,
           COUNT(*) OVER () AS total_t
    FROM odonto.tratamientos
),
diag_catalogo AS (
    SELECT
        ARRAY['11','14','16','21','24','26','35','36','37','38','45','46','47','48'] AS piezas,
        ARRAY[
            'Cancelación anticipada solicitada por el paciente por motivo laboral.',
            'Reprogramación solicitada por cuadro gripal febril del paciente.',
            'Inasistencia sin aviso previo; se deja constancia para reagendamiento.',
            'Paciente pospone procedimiento por viaje imprevisto.',
            'Cita cancelada tras ajuste de horario con recepción clínica.'
        ] AS diag_cancelada,
        ARRAY[
            'Evaluación inicial por sensibilidad térmica al frío en pieza ',
            'Control radiográfico periapical programado para pieza ',
            'Preparación preoperatoria y valoración periodontal en pieza ',
            'Seguimiento de ajuste oclusal pendiente en pieza ',
            'Revisión de cementado provisional y adaptación marginal en pieza ',
            'Control postoperatorio a los 7 días de intervención en pieza ',
            'Valoración de apiñamiento anterior y arco inferior desde pieza ',
            'Planificación de rehabilitación coronaria sobre pieza '
        ] AS diag_pendiente,
        ARRAY[
            'Profilaxis ultrasónica y pulido coronal completo; encía sin sangrado en sector de pieza ',
            'Caries dentinaria profunda removida y restaurada con resina fotocurada en pieza ',
            'Pulpitis irreversible tratada; instrumentación biomecánica y obturación en pieza ',
            'Retiro de cálculo subgingival e instrucción de técnica de Bass modificada junto a pieza ',
            'Exodoncia atraumática completada con hemostasia adecuada en zona de pieza ',
            'Tallado y toma de impresión definitiva con silicona de adición para corona en pieza ',
            'Cambio de arco NiTi 0.016 y ligaduras elásticas; evolución ortodóncica favorable en pieza ',
            'Sellado oclusal preventivo aplicado sin interferencias de mordida en pieza ',
            'Desensibilización con barniz fluorado al 5%; disminución notable de molestia en pieza ',
            'Drenaje y medicación intraconducto con hidróxido de calcio completados en pieza ',
            'Cementación definitiva con ionómero modificado verificando contactos proximales en pieza ',
            'Desgaste selectivo y alivio oclusal realizados con buena respuesta clínica en pieza '
        ] AS diag_atendida
)
INSERT INTO odonto.citas_historiales (
    paciente_id, odontologo_id, tratamiento_id, fecha_cita, estado, diagnostico, costo_final
)
SELECT
    CASE
        WHEN g <= 100 THEN (SELECT id FROM pac_perez WHERE rn = ((g - 1) % 60) + 1)
        ELSE               (SELECT id FROM pac_lopez WHERE rn = ((g - 101) % 60) + 1)
    END AS paciente_id,
    CASE
        WHEN g <= 100 THEN (SELECT id_perez FROM roles_odonto)
        ELSE               (SELECT id_lopez FROM roles_odonto)
    END AS odontologo_id,
    t.id AS tratamiento_id,
    TIMESTAMP '2026-08-01 08:30:00' + ((g % 90) * INTERVAL '1 day') + ((g % 8) * INTERVAL '1 hour') AS fecha_cita,
    CASE (g % 5)
        WHEN 0 THEN 'CANCELADA'
        WHEN 1 THEN 'PENDIENTE'
        ELSE 'ATENDIDA'
    END AS estado,
    CASE (g % 5)
        WHEN 0 THEN d.diag_cancelada[((g - 1) % array_length(d.diag_cancelada, 1)) + 1]
        WHEN 1 THEN d.diag_pendiente[((g - 1) % array_length(d.diag_pendiente, 1)) + 1]
                    || d.piezas[((g * 3) % array_length(d.piezas, 1)) + 1] || '.'
        ELSE        d.diag_atendida[((g - 1) % array_length(d.diag_atendida, 1)) + 1]
                    || d.piezas[((g * 5) % array_length(d.piezas, 1)) + 1] || '.'
    END AS diagnostico,
    CASE WHEN (g % 5) = 0 THEN 0.00 ELSE t.costo END AS costo_final
FROM generate_series(1, 200) AS g
JOIN tratamientos_num t ON t.rn = ((g - 1) % t.total_t) + 1
CROSS JOIN diag_catalogo d
WHERE NOT EXISTS (SELECT 1 FROM odonto.citas_historiales);

-- 6. Poblado de la bóveda clínica cifrada (120 antecedentes médicos sensibles)
WITH secreto AS (
    SELECT llave_maestra FROM odonto._secretos_boveda WHERE id = 1
)
INSERT INTO odonto.boveda_clinica (paciente_id, antecedentes_cifrados)
SELECT
    p.id,
    public.pgp_sym_encrypt(
        CASE (p.id % 5)
            WHEN 0 THEN 'Alergia severa a la penicilina y lidocaína con epinefrina. Requiere anestesia alternativa.'
            WHEN 1 THEN 'Hipertensión arterial controlada con losartán 50 mg/día. Monitorear presión antes de cirugía.'
            WHEN 2 THEN 'Diabetes mellitus tipo 2 compensada. Precaución en cicatrización post-extracción.'
            WHEN 3 THEN 'Tratamiento anticoagulante con aspirina 100 mg. Evaluar tiempo de coagulación.'
            ELSE        'Sin alergias medicamentosas reportadas; antecedente de asma leve en infancia.'
        END,
        s.llave_maestra
    )
FROM odonto.pacientes p
CROSS JOIN secreto s
ON CONFLICT (paciente_id) DO NOTHING;

RESET ROLE;
