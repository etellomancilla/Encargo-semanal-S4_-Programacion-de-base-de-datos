-- CASO 1: Programa de Puntos 

ALTER SESSION SET NLS_DATE_FORMAT='DD/MM/YYYY';


-- Definicion de VARIABLES BIND 
-- Tramo 1: Hasta $600.000 => 500 puntos extras por cada $100.000
VARIABLE b_tramo1_sup NUMBER;
EXEC :b_tramo1_sup := 600000;
-- Tramo 2: Desde $600.001 hasta $1.000.000 => 750 puntos extras por cada $100.000
VARIABLE b_tramo2_inf NUMBER;
EXEC :b_tramo2_inf := 600001;
VARIABLE b_tramo2_sup NUMBER;
EXEC :b_tramo2_sup := 1000000;
-- Tramo 3: Mas de $1.000.000 => 900 puntos extras por cada $100.000
VARIABLE b_tramo3_inf NUMBER;
EXEC :b_tramo3_inf := 1000001;

-- BLOQUE PL/SQL ANONIMO 

DECLARE
    -- DEFINICION DEL VARRAY: Almacena los valores de puntos.
    TYPE t_puntos_array IS VARRAY(4) OF NUMBER;
    v_puntos t_puntos_array := t_puntos_array(320, 500, 750, 900);


    -- Variable para almacenar el año anterior al de ejecucion del proceso.
    v_anno_anterior NUMBER := EXTRACT(YEAR FROM SYSDATE) - 1;

    -- CURSOR 1 (c_resumen): Obtiene el resumen mensual de transacciones agrupadas por mes y año del año anterior.
 
    CURSOR c_resumen IS
        SELECT 
         
            LPAD(EXTRACT(MONTH FROM t.fecha_transaccion), 2, '0') || 
            TO_CHAR(EXTRACT(YEAR FROM t.fecha_transaccion)) AS mes_anno,
           
            NVL(SUM(CASE WHEN t.cod_tptran_tarjeta = 101 THEN t.monto_transaccion ELSE 0 END), 0) AS monto_compras,   
            NVL(SUM(CASE WHEN t.cod_tptran_tarjeta = 102 THEN t.monto_transaccion ELSE 0 END), 0) AS monto_avances,
            NVL(SUM(CASE WHEN t.cod_tptran_tarjeta = 103 THEN t.monto_transaccion ELSE 0 END), 0) AS monto_savances
        FROM TRANSACCION_TARJETA_CLIENTE t
     
        WHERE EXTRACT(YEAR FROM t.fecha_transaccion) = EXTRACT(YEAR FROM SYSDATE) - 1

        GROUP BY 
            LPAD(EXTRACT(MONTH FROM t.fecha_transaccion), 2, '0') || 
            TO_CHAR(EXTRACT(YEAR FROM t.fecha_transaccion))
        ORDER BY mes_anno ASC;

    -- CURSOR 2 (c_detalle): Cursor CON PARAMETRO que obtiene el detalle de transacciones de un mes/año especifico.
    CURSOR c_detalle(p_mes_anno VARCHAR2) IS
        SELECT 
            c.numrun,
            c.dvrun,
            t.nro_tarjeta,
            t.nro_transaccion,
            t.fecha_transaccion,
            tp.nombre_tptran_tarjeta AS tipo_transaccion,
            t.monto_transaccion,
            t.cod_tptran_tarjeta,
            c.cod_tipo_cliente
        FROM TRANSACCION_TARJETA_CLIENTE t
        JOIN TARJETA_CLIENTE tc ON t.nro_tarjeta = tc.nro_tarjeta
        JOIN CLIENTE c ON tc.numrun = c.numrun
        JOIN TIPO_TRANSACCION_TARJETA tp ON t.cod_tptran_tarjeta = tp.cod_tptran_tarjeta
        WHERE LPAD(EXTRACT(MONTH FROM t.fecha_transaccion), 2, '0') || 
              TO_CHAR(EXTRACT(YEAR FROM t.fecha_transaccion)) = p_mes_anno
        ORDER BY t.fecha_transaccion ASC, c.numrun ASC, t.nro_transaccion ASC;

    -- Puntos normales calculados para cada transaccion
    v_puntos_normales   NUMBER := 0;
    -- Puntos extras calculados para dueñas de casa y pensionados
    v_puntos_extras     NUMBER := 0;
    -- Total de puntos para cada transaccion
    v_total_puntos      NUMBER := 0;

    -- Acumulador de puntos de compras por mes
    v_total_puntos_compras   NUMBER := 0;
    -- Acumulador de puntos de avances por mes
    v_total_puntos_avances   NUMBER := 0;
    -- Acumulador de puntos de super avances por mes
    v_total_puntos_savances  NUMBER := 0;

    v_monto_anual_cliente NUMBER := 0;

BEGIN
    -- TRUNCAR las tablas de resultado en tiempo de ejecucion.
    EXECUTE IMMEDIATE 'TRUNCATE TABLE DETALLE_PUNTOS_TARJETA_CPOL';
    EXECUTE IMMEDIATE 'TRUNCATE TABLE RESUMEN_PUNTOS_TARJETA_CPOL';

    -- RECORRER EL CURSOR c_resumen
    FOR reg_resumen IN c_resumen LOOP

        v_total_puntos_compras  := 0;
        v_total_puntos_avances  := 0;
        v_total_puntos_savances := 0;

        -- RECORRER EL CURSOR c_detalle del cursor c_resumen
        FOR reg_detalle IN c_detalle(reg_resumen.mes_anno) LOOP
        -- CALCULO DE PUNTOS NORMALES
            v_puntos_normales := TRUNC(reg_detalle.monto_transaccion / 100000) * v_puntos(1);

        -- CALCULO DE PUNTOS EXTRAS:
            v_puntos_extras := 0;

            IF reg_detalle.cod_tipo_cliente IN (30, 40) THEN

 -- Obtener el monto total anual de transacciones del cliente para determinar en que tramo de puntos extras se encuentra.

                SELECT NVL(SUM(ttc.monto_transaccion), 0)
                INTO v_monto_anual_cliente
                FROM TRANSACCION_TARJETA_CLIENTE ttc
                JOIN TARJETA_CLIENTE tcc ON ttc.nro_tarjeta = tcc.nro_tarjeta
                WHERE tcc.numrun = reg_detalle.numrun
                AND EXTRACT(YEAR FROM ttc.fecha_transaccion) = v_anno_anterior;

                IF v_monto_anual_cliente <= :b_tramo1_sup THEN
                    -- Tramo 1: Hasta $600.000 => 500 puntos extras por cada $100.000
                    v_puntos_extras := TRUNC(reg_detalle.monto_transaccion / 100000) * v_puntos(2);

                ELSIF v_monto_anual_cliente >= :b_tramo2_inf AND v_monto_anual_cliente <= :b_tramo2_sup THEN
                    -- Tramo 2: $600.001 a $1.000.000 => 750 puntos extras por cada $100.000
                    v_puntos_extras := TRUNC(reg_detalle.monto_transaccion / 100000) * v_puntos(3);

                ELSIF v_monto_anual_cliente >= :b_tramo3_inf THEN
                    -- Tramo 3: Mas de $1.000.000 => 900 puntos extras por cada $100.000
                    v_puntos_extras := TRUNC(reg_detalle.monto_transaccion / 100000) * v_puntos(4);

                END IF;

            END IF;

            v_total_puntos := v_puntos_normales + v_puntos_extras;

            INSERT INTO DETALLE_PUNTOS_TARJETA_CPOL (
                numrun,
                dvrun,
                nro_tarjeta,
                nro_transaccion,
                fecha_transaccion,
                tipo_transaccion,
                monto_transaccion,
                puntos_polarest
            ) VALUES (
                reg_detalle.numrun,
                reg_detalle.dvrun,
                reg_detalle.nro_tarjeta,
                reg_detalle.nro_transaccion,
                reg_detalle.fecha_transaccion,
                reg_detalle.tipo_transaccion,
                reg_detalle.monto_transaccion,
                v_total_puntos
            );

            IF reg_detalle.cod_tptran_tarjeta = 101 THEN
                -- Acumular puntos de compras
                v_total_puntos_compras := v_total_puntos_compras + v_total_puntos;

            ELSIF reg_detalle.cod_tptran_tarjeta = 102 THEN
                -- Acumular puntos de avances en efectivo
                v_total_puntos_avances := v_total_puntos_avances + v_total_puntos;

            ELSIF reg_detalle.cod_tptran_tarjeta = 103 THEN
                -- Acumular puntos de super avances en efectivo
                v_total_puntos_savances := v_total_puntos_savances + v_total_puntos;

            END IF;

        END LOOP; 

        INSERT INTO RESUMEN_PUNTOS_TARJETA_CPOL (
            mes_anno,
            monto_total_compras,
            total_puntos_compras,
            monto_total_avances,
            total_puntos_avances,
            monto_total_savances,
            total_puntos_savances
        ) VALUES (
            reg_resumen.mes_anno,
            reg_resumen.monto_compras,
            v_total_puntos_compras,
            reg_resumen.monto_avances,
            v_total_puntos_avances,
            reg_resumen.monto_savances,
            v_total_puntos_savances
        );

    END LOOP; -- Fin del cursor c_resumen

    COMMIT;


    DBMS_OUTPUT.PUT_LINE('============================================================');
    DBMS_OUTPUT.PUT_LINE('PROCESO CIRCULO POLAREST - CASO 1 ejecutado exitosamente.');
    DBMS_OUTPUT.PUT_LINE('Año procesado: ' || v_anno_anterior);
    DBMS_OUTPUT.PUT_LINE('============================================================');

EXCEPTION
    WHEN OTHERS THEN
        DBMS_OUTPUT.PUT_LINE('Error en el proceso: ' || SQLERRM);
        ROLLBACK;
END;
/

-- Verificacion de resultados


SELECT * FROM DETALLE_PUNTOS_TARJETA_CPOL
ORDER BY fecha_transaccion, numrun, nro_transaccion;


SELECT * FROM RESUMEN_PUNTOS_TARJETA_CPOL
ORDER BY mes_anno;






-- CASO 2: Ley de Operaciones de Avances y Super Avances 

DECLARE
    v_anno_actual NUMBER := EXTRACT(YEAR FROM SYSDATE);

    -- CURSOR 1: Resumen mensual de avances y super avances del año actual
    CURSOR c_resumen IS
        SELECT 
            LPAD(EXTRACT(MONTH FROM t.fecha_transaccion), 2, '0') || 
            TO_CHAR(EXTRACT(YEAR FROM t.fecha_transaccion)) AS mes_anno,
            tp.nombre_tptran_tarjeta AS tipo_transaccion,
            SUM(t.monto_total_transaccion) AS monto_total_transacciones
        FROM TRANSACCION_TARJETA_CLIENTE t
        JOIN TIPO_TRANSACCION_TARJETA tp ON t.cod_tptran_tarjeta = tp.cod_tptran_tarjeta
        -- Solo Avances (102) y Super Avances (103)
        WHERE t.cod_tptran_tarjeta IN (102, 103)
        AND EXTRACT(YEAR FROM t.fecha_transaccion) = EXTRACT(YEAR FROM SYSDATE)
        GROUP BY 
            LPAD(EXTRACT(MONTH FROM t.fecha_transaccion), 2, '0') || 
            TO_CHAR(EXTRACT(YEAR FROM t.fecha_transaccion)),
            tp.nombre_tptran_tarjeta
        ORDER BY tp.nombre_tptran_tarjeta ASC, mes_anno ASC;

    -- CURSOR 2: Detalle de transacciones por mes/año y tipo
    CURSOR c_detalle(p_mes_anno VARCHAR2, p_tipo VARCHAR2) IS
        SELECT 
            c.numrun, c.dvrun,
            t.nro_tarjeta, t.nro_transaccion, t.fecha_transaccion,
            tp.nombre_tptran_tarjeta AS tipo_transaccion,
            t.monto_total_transaccion
        FROM TRANSACCION_TARJETA_CLIENTE t
        JOIN TARJETA_CLIENTE tc ON t.nro_tarjeta = tc.nro_tarjeta
        JOIN CLIENTE c ON tc.numrun = c.numrun
        JOIN TIPO_TRANSACCION_TARJETA tp ON t.cod_tptran_tarjeta = tp.cod_tptran_tarjeta
        WHERE LPAD(EXTRACT(MONTH FROM t.fecha_transaccion), 2, '0') || 
              TO_CHAR(EXTRACT(YEAR FROM t.fecha_transaccion)) = p_mes_anno
        AND tp.nombre_tptran_tarjeta = p_tipo
        ORDER BY t.fecha_transaccion ASC, c.numrun ASC;

    -- Variables para registros de cursores explicitos
    v_reg_resumen c_resumen%ROWTYPE;
    v_reg_detalle c_detalle%ROWTYPE;

    -- Variables para calculo del aporte SBIF
    v_porcentaje_aporte NUMBER := 0;
    v_aporte_sbif       NUMBER := 0;
    v_aporte_total      NUMBER := 0;

BEGIN
    -- Truncar tablas de resultado
    EXECUTE IMMEDIATE 'TRUNCATE TABLE DETALLE_APORTE_SBIF';
    EXECUTE IMMEDIATE 'TRUNCATE TABLE RESUMEN_APORTE_SBIF';

    OPEN c_resumen;
    FETCH c_resumen INTO v_reg_resumen;

    WHILE c_resumen%FOUND LOOP
        v_aporte_total := 0;

        OPEN c_detalle(v_reg_resumen.mes_anno, v_reg_resumen.tipo_transaccion);
        FETCH c_detalle INTO v_reg_detalle;

        WHILE c_detalle%FOUND LOOP
            v_porcentaje_aporte := 0;

            BEGIN
                SELECT porc_aporte_sbif
                INTO v_porcentaje_aporte
                FROM TRAMO_APORTE_SBIF
                WHERE v_reg_detalle.monto_total_transaccion >= tramo_inf_av_sav
                AND v_reg_detalle.monto_total_transaccion <= tramo_sup_av_sav;
            EXCEPTION
                WHEN NO_DATA_FOUND THEN
                    v_porcentaje_aporte := 0;
            END;

            -- Calcular aporte
            v_aporte_sbif := TRUNC(v_reg_detalle.monto_total_transaccion * v_porcentaje_aporte / 100);

            INSERT INTO DETALLE_APORTE_SBIF (
                numrun, dvrun, nro_tarjeta, nro_transaccion,
                fecha_transaccion, tipo_transaccion,
                monto_transaccion, aporte_sbif
            ) VALUES (
                v_reg_detalle.numrun, v_reg_detalle.dvrun,
                v_reg_detalle.nro_tarjeta, v_reg_detalle.nro_transaccion,
                v_reg_detalle.fecha_transaccion, v_reg_detalle.tipo_transaccion,
                v_reg_detalle.monto_total_transaccion, v_aporte_sbif
            );

            -- Acumular aporte para el resumen mensual
            v_aporte_total := v_aporte_total + v_aporte_sbif;

            FETCH c_detalle INTO v_reg_detalle;
        END LOOP;

        CLOSE c_detalle;

        -- Insertar resumen por mes/año y tipo de transaccion
        INSERT INTO RESUMEN_APORTE_SBIF (
            mes_anno, tipo_transaccion,
            monto_total_transacciones, aporte_total_abif
        ) VALUES (
            v_reg_resumen.mes_anno, v_reg_resumen.tipo_transaccion,
            v_reg_resumen.monto_total_transacciones, v_aporte_total
        );

        FETCH c_resumen INTO v_reg_resumen;
    END LOOP;

    CLOSE c_resumen;

    COMMIT;

    DBMS_OUTPUT.PUT_LINE('CASO 2 ejecutado exitosamente. Año procesado: ' || v_anno_actual);

EXCEPTION
    WHEN OTHERS THEN
        DBMS_OUTPUT.PUT_LINE('Error en el proceso: ' || SQLERRM);
        IF c_detalle%ISOPEN THEN CLOSE c_detalle; END IF;
        IF c_resumen%ISOPEN THEN CLOSE c_resumen; END IF;
        ROLLBACK;
END;
/

-- Verificacion de resultados
SELECT * FROM DETALLE_APORTE_SBIF ORDER BY fecha_transaccion, numrun;
SELECT * FROM RESUMEN_APORTE_SBIF ORDER BY tipo_transaccion, mes_anno;

