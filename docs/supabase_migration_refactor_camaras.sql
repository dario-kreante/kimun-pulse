
-- =================================================================
-- MIGRACIÓN: REFACTORIZACIÓN DE CÁMARAS Y PALLETS - KimunPulse
-- =================================================================
-- Fecha: 2025-07-19
-- Descripción: Alinea el esquema de la base de datos con las reglas de negocio
--              para la trazabilidad post-paletizado. La trazabilidad continúa
--              a nivel de PALLET, no de LOTE.
--
-- Pasos:
-- 1. Crear la nueva tabla `pallets`.
-- 2. Crear la nueva tabla de inventario `pallets_en_camara`.
-- 3. Crear nuevas funciones para manejar la lógica de pallets.
-- 4. Actualizar vistas para reflejar el inventario de pallets.
-- 5. Eliminar la tabla obsoleta `lotes_en_camara` y sus funciones.
-- =================================================================

BEGIN;

-- ================================
-- 1. CREAR TABLA `pallets`
-- ================================
CREATE TABLE IF NOT EXISTS pallets (
    id VARCHAR(50) PRIMARY KEY, -- Formato: PAL-YYYY-PROD-NNNNN
    lote_id VARCHAR(50) NOT NULL REFERENCES lotes(id) ON DELETE RESTRICT,
    numero_pallet INTEGER NOT NULL, -- Ej: 1 de 5
    total_pallets_lote INTEGER NOT NULL, -- Ej: 5
    
    -- Información de Trazabilidad
    estado VARCHAR(50) NOT NULL DEFAULT 'Creado',
    ubicacion_actual VARCHAR(100) DEFAULT 'Packing', -- Ej: 'Packing', 'Cámara 1', 'Bodega A-1'
    camara_id VARCHAR(20) REFERENCES camaras_frigorificas(id),
    
    -- Detalles de Peso
    peso_bruto_kg DECIMAL(10, 2) NOT NULL,
    peso_neto_kg DECIMAL(10, 2) NOT NULL,
    peso_pallet_kg DECIMAL(10, 2) NOT NULL, -- Tara del pallet físico
    peso_envases_kg DECIMAL(10, 2) NOT NULL, -- Tara de cajas, clamshells, etc.
    tara_total_kg DECIMAL(10, 2) GENERATED ALWAYS AS (peso_pallet_kg + peso_envases_kg) STORED,

    -- Detalles de Contenido
    tipo_caja VARCHAR(100),
    cantidad_cajas INTEGER NOT NULL,
    
    -- Metadatos
    datos_adicionales JSONB,
    created_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT chk_pesos CHECK (peso_bruto_kg = peso_neto_kg + peso_pallet_kg + peso_envases_kg)
);

CREATE INDEX IF NOT EXISTS idx_pallets_lote_id ON pallets(lote_id);
CREATE INDEX IF NOT EXISTS idx_pallets_estado ON pallets(estado);
CREATE INDEX IF NOT EXISTS idx_pallets_camara_id ON pallets(camara_id);

COMMENT ON TABLE pallets IS 'Tabla para la trazabilidad de pallets individuales, generados a partir de un lote post-paletizado.';
COMMENT ON COLUMN pallets.estado IS 'Estado del pallet en el flujo: Creado, En Cámara, En Bodega, Consolidado, Despachado.';


-- ================================
-- 2. CREAR TABLA `pallets_en_camara`
-- ================================
CREATE TABLE IF NOT EXISTS pallets_en_camara (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    pallet_id VARCHAR(50) NOT NULL REFERENCES pallets(id) ON DELETE CASCADE,
    camara_id VARCHAR(20) NOT NULL REFERENCES camaras_frigorificas(id) ON DELETE CASCADE,
    
    fecha_ingreso TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    fecha_salida TIMESTAMP WITH TIME ZONE,
    
    temperatura_ingreso DECIMAL(4,2),
    temperatura_objetivo DECIMAL(4,2),
    
    estado_calidad_ingreso VARCHAR(50),
    observaciones TEXT,
    
    -- Metadatos del evento de enfriado
    datos_evento_ingreso JSONB,

    created_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
    updated_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,

    -- Un pallet no puede estar en dos lugares al mismo tiempo
    CONSTRAINT unique_pallet_activo_en_camara
        EXCLUDE (pallet_id WITH =) WHERE (fecha_salida IS NULL)
);

CREATE INDEX IF NOT EXISTS idx_pallets_en_camara_pallet_id ON pallets_en_camara(pallet_id);
CREATE INDEX IF NOT EXISTS idx_pallets_en_camara_camara_id ON pallets_en_camara(camara_id);
CREATE INDEX IF NOT EXISTS idx_pallets_en_camara_activo ON pallets_en_camara(pallet_id) WHERE fecha_salida IS NULL;

COMMENT ON TABLE pallets_en_camara IS 'Historial de estancia de pallets en cámaras frigoríficas. Reemplaza a la obsoleta `lotes_en_camara`.';


-- ================================
-- 3. ELIMINAR OBJETOS OBSOLETOS
-- ================================

-- Primero, eliminar funciones que dependen de la tabla `lotes_en_camara`
DROP FUNCTION IF EXISTS procesar_ingreso_lote_camara(VARCHAR, VARCHAR, INTEGER, DECIMAL, DECIMAL, JSONB);
DROP FUNCTION IF EXISTS procesar_salida_lote_camara(VARCHAR, VARCHAR, TEXT);
DROP FUNCTION IF EXISTS obtener_inventario_camara(VARCHAR);

-- Ahora sí, eliminar la tabla obsoleta
DROP TABLE IF EXISTS lotes_en_camara;


-- ================================
-- 4. CREAR NUEVAS FUNCIONES
-- ================================

-- Función para registrar los pallets generados de un lote
CREATE OR REPLACE FUNCTION registrar_pallets_para_lote(
    p_lote_id VARCHAR(50),
    p_pallets JSONB -- Array de objetos pallet
)
RETURNS SETOF pallets AS $$
DECLARE
    pallet_data JSONB;
    nuevo_pallet pallets;
BEGIN
    -- Validar que el lote existe y está en estado 'Paletizado'
    IF NOT EXISTS (SELECT 1 FROM lotes WHERE id = p_lote_id AND estado = 'Paletizado') THEN
        RAISE EXCEPTION 'Lote % no encontrado o no está en estado "Paletizado".', p_lote_id;
    END IF;

    FOR pallet_data IN SELECT * FROM jsonb_array_elements(p_pallets)
    LOOP
        INSERT INTO pallets (
            id,
            lote_id,
            numero_pallet,
            total_pallets_lote,
            estado,
            ubicacion_actual,
            peso_bruto_kg,
            peso_neto_kg,
            peso_pallet_kg,
            peso_envases_kg,
            tipo_caja,
            cantidad_cajas,
            datos_adicionales
        )
        VALUES (
            pallet_data->>'id',
            p_lote_id,
            (pallet_data->>'numero_pallet')::INTEGER,
            (pallet_data->>'total_pallets_lote')::INTEGER,
            'Creado',
            'Packing',
            (pallet_data->>'peso_bruto_kg')::DECIMAL,
            (pallet_data->>'peso_neto_kg')::DECIMAL,
            (pallet_data->>'peso_pallet_kg')::DECIMAL,
            (pallet_data->>'peso_envases_kg')::DECIMAL,
            pallet_data->>'tipo_caja',
            (pallet_data->>'cantidad_cajas')::INTEGER,
            pallet_data->'datos_adicionales'
        )
        RETURNING * INTO nuevo_pallet;
        RETURN NEXT nuevo_pallet;
    END LOOP;

    -- Opcional: Marcar el lote como 'Completado' o similar
    -- UPDATE lotes SET estado = 'Trazabilidad por Pallet' WHERE id = p_lote_id;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;
COMMENT ON FUNCTION registrar_pallets_para_lote IS 'Registra los pallets generados a partir de un lote que ha sido paletizado.';


-- Función para procesar el ingreso de un PALLET a una cámara
CREATE OR REPLACE FUNCTION procesar_ingreso_pallet_camara(
    p_pallet_id VARCHAR(50),
    p_camara_id VARCHAR(20),
    p_datos_evento JSONB -- Datos del formulario "Enfriado"
)
RETURNS UUID AS $$
DECLARE
    registro_id UUID;
    capacidad_maxima INTEGER;
    peso_actual_camara INTEGER;
    peso_pallet DECIMAL;
BEGIN
    -- Validar que la cámara existe y está activa
    SELECT capacidad_maxima_kg INTO capacidad_maxima
    FROM camaras_frigorificas WHERE id = p_camara_id AND activo = true AND estado_operativo = 'activa';
    
    IF capacidad_maxima IS NULL THEN
        RAISE EXCEPTION 'Cámara % no encontrada o no disponible.', p_camara_id;
    END IF;

    -- Obtener peso del pallet
    SELECT peso_bruto_kg INTO peso_pallet FROM pallets WHERE id = p_pallet_id;
    IF peso_pallet IS NULL THEN
        RAISE EXCEPTION 'Pallet % no encontrado.', p_pallet_id;
    END IF;

    -- Verificar capacidad de la cámara
    SELECT COALESCE(SUM(p.peso_bruto_kg), 0) INTO peso_actual_camara
    FROM pallets p
    WHERE p.camara_id = p_camara_id AND p.estado = 'En Cámara';

    IF (peso_actual_camara + peso_pallet) > capacidad_maxima THEN
        RAISE EXCEPTION 'Capacidad de la cámara % excedida. No se puede agregar el pallet %.', p_camara_id, p_pallet_id;
    END IF;

    -- Registrar ingreso en la tabla histórica
    INSERT INTO pallets_en_camara (
        pallet_id, camara_id, temperatura_ingreso, temperatura_objetivo, datos_evento_ingreso
    )
    VALUES (
        p_pallet_id, p_camara_id, 
        (p_datos_evento->>'temperatura_inicial')::DECIMAL,
        (p_datos_evento->>'temperatura_objetivo')::DECIMAL,
        p_datos_evento
    )
    RETURNING id INTO registro_id;

    -- Actualizar estado y ubicación del pallet
    UPDATE pallets 
    SET 
        estado = 'En Cámara',
        ubicacion_actual = (SELECT nombre FROM camaras_frigorificas WHERE id = p_camara_id),
        camara_id = p_camara_id,
        updated_at = CURRENT_TIMESTAMP
    WHERE id = p_pallet_id;

    RETURN registro_id;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;
COMMENT ON FUNCTION procesar_ingreso_pallet_camara IS 'Procesa el ingreso de un PALLET a una cámara, actualizando su estado y registrando el evento.';


-- Función para procesar la salida de un PALLET de una cámara
CREATE OR REPLACE FUNCTION procesar_salida_pallet_camara(
    p_pallet_id VARCHAR(50),
    p_nuevo_estado VARCHAR(50),
    p_nueva_ubicacion VARCHAR(100),
    p_motivo TEXT
)
RETURNS BOOLEAN AS $$
DECLARE
    registro_camara_id UUID;
BEGIN
    -- Encontrar el registro activo del pallet en la cámara
    SELECT id INTO registro_camara_id
    FROM pallets_en_camara
    WHERE pallet_id = p_pallet_id AND fecha_salida IS NULL;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Pallet % no se encuentra actualmente en ninguna cámara.', p_pallet_id;
    END IF;

    -- Registrar la fecha de salida en el historial
    UPDATE pallets_en_camara
    SET 
        fecha_salida = CURRENT_TIMESTAMP,
        observaciones = COALESCE(observaciones, '') || ' | Motivo salida: ' || p_motivo
    WHERE id = registro_camara_id;

    -- Actualizar el estado y ubicación del pallet
    UPDATE pallets
    SET
        estado = p_nuevo_estado,
        ubicacion_actual = p_nueva_ubicacion,
        camara_id = NULL, -- Desvincular de la cámara
        updated_at = CURRENT_TIMESTAMP
    WHERE id = p_pallet_id;

    RETURN TRUE;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;
COMMENT ON FUNCTION procesar_salida_pallet_camara IS 'Procesa la salida de un PALLET de una cámara, actualizando su estado y ubicación.';


-- ================================
-- 5. ACTUALIZAR VISTAS
-- ================================

-- Actualizar la vista de inventario para usar pallets
CREATE OR REPLACE VIEW v_inventario_camaras AS
SELECT 
    cf.id as camara_id,
    cf.nombre as camara_nombre,
    cf.capacidad_maxima_kg,
    cf.estado_operativo,
    cf.ubicacion,
    cf.responsable,
    
    -- Métricas de inventario basadas en PALLETS
    COALESCE(SUM(p.peso_bruto_kg), 0.00) as peso_actual_kg,
    ROUND((COALESCE(SUM(p.peso_bruto_kg), 0.00) * 100.0) / cf.capacidad_maxima_kg, 2) as capacidad_utilizada_porcentaje,
    COUNT(p.id) as total_pallets_activos,
    
    -- Últimas métricas de sensores (sin cambios)
    (SELECT temperatura FROM metricas_camaras WHERE camara_id = cf.id ORDER BY fecha_lectura DESC LIMIT 1) as temperatura_actual,
    (SELECT humedad FROM metricas_camaras WHERE camara_id = cf.id ORDER BY fecha_lectura DESC LIMIT 1) as humedad_actual,
    
    -- Alertas activas (sin cambios)
    (SELECT COUNT(*) FROM alertas_camaras WHERE camara_id = cf.id AND resuelto = false) as alertas_activas,
    
    cf.updated_at as fecha_actualizacion
    
FROM camaras_frigorificas cf
LEFT JOIN pallets p ON cf.id = p.camara_id AND p.estado = 'En Cámara'
WHERE cf.activo = true
GROUP BY cf.id;

COMMENT ON VIEW v_inventario_camaras IS 'Vista de inventario de cámaras, ahora basada en los pallets que contienen.';


-- Nueva vista para ver el detalle del inventario de una cámara
CREATE OR REPLACE VIEW v_detalle_inventario_camara AS
SELECT
    pc.camara_id,
    cf.nombre as camara_nombre,
    p.id as pallet_id,
    p.lote_id,
    p.estado as estado_pallet,
    p.peso_bruto_kg,
    p.cantidad_cajas,
    p.tipo_caja,
    pc.fecha_ingreso,
    EXTRACT(day FROM (CURRENT_TIMESTAMP - pc.fecha_ingreso)) as dias_en_camara,
    pc.temperatura_objetivo
FROM pallets_en_camara pc
JOIN pallets p ON pc.pallet_id = p.id
JOIN camaras_frigorificas cf ON pc.camara_id = cf.id
WHERE pc.fecha_salida IS NULL;

COMMENT ON VIEW v_detalle_inventario_camara IS 'Vista detallada del inventario de pallets activos en cada cámara.';


-- ================================
-- 6. TRIGGERS Y PERMISOS
-- ================================

-- Triggers para actualizar 'updated_at' en las nuevas tablas
CREATE OR REPLACE FUNCTION update_pallets_updated_at()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = CURRENT_TIMESTAMP;
    RETURN NEW;
END;
$$ language 'plpgsql';

DROP TRIGGER IF EXISTS trigger_pallets_updated_at ON pallets;
CREATE TRIGGER trigger_pallets_updated_at
    BEFORE UPDATE ON pallets
    FOR EACH ROW
    EXECUTE FUNCTION update_pallets_updated_at();

DROP TRIGGER IF EXISTS trigger_pallets_en_camara_updated_at ON pallets_en_camara;
CREATE TRIGGER trigger_pallets_en_camara_updated_at
    BEFORE UPDATE ON pallets_en_camara
    FOR EACH ROW
    EXECUTE FUNCTION update_pallets_updated_at();

-- Aquí se deberían re-aplicar los permisos a las nuevas tablas y funciones para el rol de la aplicación.
-- Ejemplo:
-- GRANT SELECT, INSERT, UPDATE ON pallets TO kimun_pulse_app;
-- GRANT SELECT, INSERT, UPDATE ON pallets_en_camara TO kimun_pulse_app;
-- GRANT EXECUTE ON FUNCTION registrar_pallets_para_lote TO kimun_pulse_app;
-- GRANT EXECUTE ON FUNCTION procesar_ingreso_pallet_camara TO kimun_pulse_app;
-- GRANT EXECUTE ON FUNCTION procesar_salida_pallet_camara TO kimun_pulse_app;

COMMIT;

-- ================================
-- FIN DE LA MIGRACIÓN
-- ================================
