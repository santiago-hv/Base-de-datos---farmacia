-- =====================================================================
--  CADENA DE FARMACIAS - Instalación completa de la base de datos
--  Taller de Base de Datos - UMSS - II/2026
--
--  Crea la base cadena_farmacias con TODO: tablas, datos, funciones,
--  triggers, bitácoras, permisos, políticas (RLS) y el ajuste 04.
--  Contenido: versión final del grupo (dump del 29/11/2026 21:24)
--             + database/04_ajustes_bitacoras.sql
--
--  CÓMO USARLO (pgAdmin 4):
--    1. Si ya existe una base cadena_farmacias, bórrala o renómbrala.
--    2. Selecciona la base "postgres" y abre Tools > PSQL Tool.
--    3. Escribe (con la ruta de tu carpeta y barras /):
--         \i 'C:/ruta/sistema-farmacias/database/00_instalar_base_completa.sql'
--    4. Al final debe mostrar: tablas 27 | triggers 9 | usuarios 13
--
--  No se ejecuta desde el Query Tool: usa \connect, que solo entiende psql.
-- =====================================================================

-- 1. Roles que usan los permisos y las políticas (se crean solo si faltan)
DO $$
DECLARE r text;
BEGIN
  FOREACH r IN ARRAY ARRAY['rol_administrador','rol_encargado','rol_cajero','rol_stock_ventas'] LOOP
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN
      EXECUTE format('CREATE ROLE %I NOLOGIN', r);
    END IF;
  END LOOP;
END $$;

-- 2. Base de datos (con el idioma por defecto del servidor, sirve en Windows y Linux)
CREATE DATABASE cadena_farmacias WITH ENCODING = 'UTF8' TEMPLATE = template0;

\connect cadena_farmacias

-- 3. Estructura, datos, funciones, triggers y bitácoras (dump final del grupo)

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- TOC entry 252 (class 1255 OID 16823)
-- Name: cant_productos(); Type: PROCEDURE; Schema: public; Owner: postgres
--

CREATE PROCEDURE public.cant_productos(OUT cant_productos integer)
    LANGUAGE plpgsql
    AS $$
begin
	select count(*) into cant_productos from producto;
	-- group by idproducto
end
$$;


ALTER PROCEDURE public.cant_productos(OUT cant_productos integer) OWNER TO postgres;

--
-- TOC entry 266 (class 1255 OID 16871)
-- Name: fn_actualizar_inventario(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_actualizar_inventario() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_id_farmacia INT;
    v_cantidad_restante INT := NEW.cantidad;
    r_lote RECORD;
BEGIN
    SELECT idFarmacia INTO v_id_farmacia FROM venta WHERE idVenta = NEW.idVenta;

    -- Recorrer los lotes de stock ordenados por fecha de vencimiento (los más próximos a vencer primero)
    FOR r_lote IN 
        SELECT fechaVencimiento, cantidad 
        FROM stock_existencia 
        WHERE idProducto = NEW.idProducto AND idFarmacia = v_id_farmacia AND cantidad > 0
        ORDER BY fechaVencimiento ASC
        FOR UPDATE -- Bloquea las filas temporalmente para evitar concurrencia
    LOOP
        IF v_cantidad_restante <= 0 THEN
            EXIT; -- Ya descontamos todo lo vendido
        END IF;

        IF r_lote.cantidad >= v_cantidad_restante THEN
            -- Este lote cubre lo que falta
            UPDATE stock_existencia 
            SET cantidad = cantidad - v_cantidad_restante 
            WHERE idProducto = NEW.idProducto AND idFarmacia = v_id_farmacia AND fechaVencimiento = r_lote.fechaVencimiento;
            v_cantidad_restante := 0;
        ELSE
            -- Este lote no alcanza, lo vaciamos y seguimos con el siguiente
            UPDATE stock_existencia 
            SET cantidad = 0 
            WHERE idProducto = NEW.idProducto AND idFarmacia = v_id_farmacia AND fechaVencimiento = r_lote.fechaVencimiento;
            v_cantidad_restante := v_cantidad_restante - r_lote.cantidad;
        END IF;
    END LOOP;

    RETURN NEW;
END;
$$;


ALTER FUNCTION public.fn_actualizar_inventario() OWNER TO postgres;

--
-- TOC entry 270 (class 1255 OID 16881)
-- Name: fn_bitacora_cambio_precio(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_bitacora_cambio_precio() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    -- Validar que el precio realmente haya sufrido una modificación
    IF OLD.precioVenta IS DISTINCT FROM NEW.precioVenta THEN
        INSERT INTO bitacora_precio (
            idProducto, nombreProducto, precioAnterior, precioNuevo, usuario
        ) VALUES (
            NEW.idProducto, 
            NEW.nombre, 
            OLD.precioVenta, 
            NEW.precioVenta, 
            session_user
        );
    END IF;
    
    RETURN NEW;
END;
$$;


ALTER FUNCTION public.fn_bitacora_cambio_precio() OWNER TO postgres;

--
-- TOC entry 271 (class 1255 OID 16883)
-- Name: fn_bitacora_cambio_stock(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_bitacora_cambio_stock() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_nombre_producto VARCHAR(150);
BEGIN
    IF OLD.cantidad IS DISTINCT FROM NEW.cantidad THEN
        -- Obtenemos el nombre del producto para cumplir con el requerimiento de la bitácora
        SELECT nombre INTO v_nombre_producto FROM producto WHERE idProducto = NEW.idProducto;

        INSERT INTO bitacora_stock (
            idFarmacia, idProducto, nombreProducto, cantidadAnterior, cantidadNueva, usuario
        ) VALUES (
            NEW.idFarmacia, 
            NEW.idProducto, 
            v_nombre_producto, 
            OLD.cantidad, 
            NEW.cantidad, 
            session_user
        );
    END IF;
    
    RETURN NEW;
END;
$$;


ALTER FUNCTION public.fn_bitacora_cambio_stock() OWNER TO postgres;

--
-- TOC entry 269 (class 1255 OID 16879)
-- Name: fn_bitacora_venta_total(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_bitacora_venta_total() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
   UPDATE bitacora_venta
   SET montoTotal = montoTotal + NEW.subtotal
   WHERE idVenta = NEW.idVenta;
   RETURN NEW;
END;
$$;


ALTER FUNCTION public.fn_bitacora_venta_total() OWNER TO postgres;

--
-- TOC entry 268 (class 1255 OID 16877)
-- Name: fn_bitacora_ventas(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_bitacora_ventas() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
    INSERT INTO bitacora_venta (usuario, accion, idVenta, montoTotal)
    VALUES (
        session_user, -- Función nativa de Postgres que obtiene el usuario conectado
        'REGISTRO NUEVA VENTA',
        NEW.idVenta,
        0.00 -- En este modelo, el total se consolida sumando detalle_venta posteriormente
    );
    RETURN NEW;
END;
$$;


ALTER FUNCTION public.fn_bitacora_ventas() OWNER TO postgres;

--
-- TOC entry 254 (class 1255 OID 16869)
-- Name: fn_control_stock_ventas(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_control_stock_ventas() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_id_farmacia INT;
    v_stock_total INT;
BEGIN
    -- Obtener la farmacia donde se está realizando la venta
    SELECT idFarmacia INTO v_id_farmacia FROM venta WHERE idVenta = NEW.idVenta;

    -- Sumar el stock de todos los lotes del producto en esa farmacia
    SELECT COALESCE(SUM(cantidad), 0) INTO v_stock_total
    FROM stock_existencia
    WHERE idProducto = NEW.idProducto AND idFarmacia = v_id_farmacia;

    -- Validar si hay suficiente
    IF NEW.cantidad > v_stock_total THEN
        RAISE EXCEPTION 'Stock insuficiente. Solicitado: %, Disponible: %', NEW.cantidad, v_stock_total;
    END IF;

    RETURN NEW;
END;
$$;


ALTER FUNCTION public.fn_control_stock_ventas() OWNER TO postgres;

--
-- TOC entry 253 (class 1255 OID 16887)
-- Name: fn_fecha_descuento(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_fecha_descuento() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
begin
	if new.fechafin < new.fechainicio then
		raise exception 'Fecha de finalizacion menor a la fecha de inicio';
	end if;
	RETURN NEW;
END;
$$;


ALTER FUNCTION public.fn_fecha_descuento() OWNER TO postgres;

--
-- TOC entry 267 (class 1255 OID 16873)
-- Name: fn_validar_precio_venta(); Type: FUNCTION; Schema: public; Owner: postgres
--

CREATE FUNCTION public.fn_validar_precio_venta() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
   IF NEW.precioVenta IS NULL OR NEW.precioVenta <= 0 THEN
        RAISE EXCEPTION 'Operación rechazada: El precio de venta (Bolivianos %) debe ser mayor a 0.', NEW.precioVenta;
    END IF;
    
    RETURN NEW;
END;
$$;


ALTER FUNCTION public.fn_validar_precio_venta() OWNER TO postgres;

--
-- TOC entry 249 (class 1255 OID 16813)
-- Name: hello(); Type: PROCEDURE; Schema: public; Owner: postgres
--

CREATE PROCEDURE public.hello()
    LANGUAGE plpgsql
    AS $$
BEGIN
    RAISE NOTICE 'Hello World!';
END;
$$;


ALTER PROCEDURE public.hello() OWNER TO postgres;

--
-- TOC entry 3734 (class 0 OID 0)
-- Dependencies: 249
-- Name: PROCEDURE hello(); Type: COMMENT; Schema: public; Owner: postgres
--

COMMENT ON PROCEDURE public.hello() IS 'a procedure';


--
-- TOC entry 250 (class 1255 OID 16814)
-- Name: proc_in(integer); Type: PROCEDURE; Schema: public; Owner: postgres
--

CREATE PROCEDURE public.proc_in(IN var1 integer)
    LANGUAGE plpgsql
    AS $$
begin 
	raise notice 'resultado = %', var1 + 2;
end
$$;


ALTER PROCEDURE public.proc_in(IN var1 integer) OWNER TO postgres;

--
-- TOC entry 251 (class 1255 OID 16816)
-- Name: proc_inout(integer); Type: PROCEDURE; Schema: public; Owner: postgres
--

CREATE PROCEDURE public.proc_inout(IN var1 integer, OUT var2 integer)
    LANGUAGE plpgsql
    AS $$
begin 
	var2 :=var1 *2;
end
$$;


ALTER PROCEDURE public.proc_inout(IN var1 integer, OUT var2 integer) OWNER TO postgres;

SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- TOC entry 242 (class 1259 OID 16579)
-- Name: auditoria_sistema; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.auditoria_sistema (
    idauditoria integer NOT NULL,
    idusuario integer NOT NULL,
    tablaafectada character varying NOT NULL,
    operacion character varying NOT NULL,
    idregistroafectado integer,
    fechahora timestamp without time zone NOT NULL,
    detalle character varying
);


ALTER TABLE public.auditoria_sistema OWNER TO postgres;

--
-- TOC entry 246 (class 1259 OID 16845)
-- Name: bitacora_precio; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.bitacora_precio (
    idbitacora integer NOT NULL,
    idproducto integer NOT NULL,
    nombreproducto character varying(150),
    precioanterior numeric(10,2),
    precionuevo numeric(10,2),
    fechahora timestamp without time zone DEFAULT CURRENT_TIMESTAMP,
    usuario character varying(100) NOT NULL
);


ALTER TABLE public.bitacora_precio OWNER TO postgres;

--
-- TOC entry 245 (class 1259 OID 16844)
-- Name: bitacora_precio_idbitacora_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.bitacora_precio_idbitacora_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.bitacora_precio_idbitacora_seq OWNER TO postgres;

--
-- TOC entry 3735 (class 0 OID 0)
-- Dependencies: 245
-- Name: bitacora_precio_idbitacora_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.bitacora_precio_idbitacora_seq OWNED BY public.bitacora_precio.idbitacora;


--
-- TOC entry 248 (class 1259 OID 16856)
-- Name: bitacora_stock; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.bitacora_stock (
    idbitacora integer NOT NULL,
    idfarmacia integer NOT NULL,
    idproducto integer NOT NULL,
    nombreproducto character varying(150),
    cantidadanterior integer,
    cantidadnueva integer,
    fechahora timestamp without time zone DEFAULT CURRENT_TIMESTAMP,
    usuario character varying(100) NOT NULL
);


ALTER TABLE public.bitacora_stock OWNER TO postgres;

--
-- TOC entry 247 (class 1259 OID 16855)
-- Name: bitacora_stock_idbitacora_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.bitacora_stock_idbitacora_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.bitacora_stock_idbitacora_seq OWNER TO postgres;

--
-- TOC entry 3736 (class 0 OID 0)
-- Dependencies: 247
-- Name: bitacora_stock_idbitacora_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.bitacora_stock_idbitacora_seq OWNED BY public.bitacora_stock.idbitacora;


--
-- TOC entry 244 (class 1259 OID 16832)
-- Name: bitacora_venta; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.bitacora_venta (
    idbitacora integer NOT NULL,
    usuario character varying(100) NOT NULL,
    fechahora timestamp without time zone DEFAULT CURRENT_TIMESTAMP,
    accion character varying(50) NOT NULL,
    idventa integer NOT NULL,
    montototal numeric(10,2) DEFAULT 0.00
);


ALTER TABLE public.bitacora_venta OWNER TO postgres;

--
-- TOC entry 243 (class 1259 OID 16831)
-- Name: bitacora_venta_idbitacora_seq; Type: SEQUENCE; Schema: public; Owner: postgres
--

CREATE SEQUENCE public.bitacora_venta_idbitacora_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


ALTER SEQUENCE public.bitacora_venta_idbitacora_seq OWNER TO postgres;

--
-- TOC entry 3737 (class 0 OID 0)
-- Dependencies: 243
-- Name: bitacora_venta_idbitacora_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: postgres
--

ALTER SEQUENCE public.bitacora_venta_idbitacora_seq OWNED BY public.bitacora_venta.idbitacora;


--
-- TOC entry 221 (class 1259 OID 16405)
-- Name: cargo; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.cargo (
    idcargo integer NOT NULL,
    nombre character varying,
    descripcion character varying,
    sueldobase numeric
);


ALTER TABLE public.cargo OWNER TO postgres;

--
-- TOC entry 227 (class 1259 OID 16451)
-- Name: categoria; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.categoria (
    idcategoria integer NOT NULL,
    nombre character varying,
    descripcion character varying
);


ALTER TABLE public.categoria OWNER TO postgres;

--
-- TOC entry 219 (class 1259 OID 16389)
-- Name: ciudad; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.ciudad (
    idciudad integer NOT NULL,
    nombre character varying
);


ALTER TABLE public.ciudad OWNER TO postgres;

--
-- TOC entry 235 (class 1259 OID 16514)
-- Name: cliente; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.cliente (
    idcliente integer NOT NULL,
    nombre character varying,
    apellido character varying,
    telefono integer,
    direccion character varying,
    ci character varying,
    nit character varying
);


ALTER TABLE public.cliente OWNER TO postgres;

--
-- TOC entry 233 (class 1259 OID 16499)
-- Name: composicion_medicamento; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.composicion_medicamento (
    idproducto integer NOT NULL,
    idmonodroga integer NOT NULL
);


ALTER TABLE public.composicion_medicamento OWNER TO postgres;

--
-- TOC entry 238 (class 1259 OID 16537)
-- Name: descuento; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.descuento (
    iddescuento integer NOT NULL,
    descripcion character varying,
    porcentaje numeric
);


ALTER TABLE public.descuento OWNER TO postgres;

--
-- TOC entry 239 (class 1259 OID 16545)
-- Name: descuento_producto; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.descuento_producto (
    iddescuento integer NOT NULL,
    idproducto integer NOT NULL,
    idciudad integer NOT NULL,
    fechainicio date NOT NULL,
    fechafin date
);


ALTER TABLE public.descuento_producto OWNER TO postgres;

--
-- TOC entry 237 (class 1259 OID 16528)
-- Name: detalle_venta; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.detalle_venta (
    idventa integer NOT NULL,
    idproducto integer NOT NULL,
    cantidad integer,
    precioventa numeric,
    descuentoaplicado numeric,
    subtotal numeric
);


ALTER TABLE public.detalle_venta OWNER TO postgres;

--
-- TOC entry 222 (class 1259 OID 16413)
-- Name: empleado; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.empleado (
    idempleado integer NOT NULL,
    nombre character varying,
    direccion character varying,
    fechanacimiento date,
    telefono integer,
    titulo character varying,
    fechaingreso date,
    idfarmacia integer,
    idcargo integer
);


ALTER TABLE public.empleado OWNER TO postgres;

--
-- TOC entry 226 (class 1259 OID 16444)
-- Name: empleado_turno; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.empleado_turno (
    idempleado integer NOT NULL,
    idturno integer NOT NULL,
    fechainicio date,
    fechafin date
);


ALTER TABLE public.empleado_turno OWNER TO postgres;

--
-- TOC entry 223 (class 1259 OID 16421)
-- Name: farmaceutico_ciudad; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.farmaceutico_ciudad (
    idciudad integer NOT NULL,
    idempleado integer NOT NULL
);


ALTER TABLE public.farmaceutico_ciudad OWNER TO postgres;

--
-- TOC entry 220 (class 1259 OID 16397)
-- Name: farmacia; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.farmacia (
    idfarmacia integer NOT NULL,
    nombre character varying,
    direccion character varying,
    telefono character varying,
    idciudad integer
);


ALTER TABLE public.farmacia OWNER TO postgres;

--
-- TOC entry 230 (class 1259 OID 16475)
-- Name: laboratorio; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.laboratorio (
    idlaboratorio integer NOT NULL,
    nombre character varying,
    telefono character varying,
    paisorigen character varying
);


ALTER TABLE public.laboratorio OWNER TO postgres;

--
-- TOC entry 231 (class 1259 OID 16483)
-- Name: medicamento; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.medicamento (
    idproducto integer NOT NULL,
    accionterapeutica character varying,
    idlaboratorio integer
);


ALTER TABLE public.medicamento OWNER TO postgres;

--
-- TOC entry 232 (class 1259 OID 16491)
-- Name: monodroga; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.monodroga (
    idmonodroga integer NOT NULL,
    nombre character varying,
    descripcion character varying
);


ALTER TABLE public.monodroga OWNER TO postgres;

--
-- TOC entry 228 (class 1259 OID 16459)
-- Name: presentacion; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.presentacion (
    idpresentacion integer NOT NULL,
    descripcion character varying,
    unidadmedida character varying,
    contenido character varying
);


ALTER TABLE public.presentacion OWNER TO postgres;

--
-- TOC entry 229 (class 1259 OID 16467)
-- Name: producto; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.producto (
    idproducto integer NOT NULL,
    codigo character varying,
    nombre character varying,
    descripcion character varying,
    preciocompra numeric,
    precioventa numeric,
    idcategoria integer,
    idpresentacion integer
);


ALTER TABLE public.producto OWNER TO postgres;

--
-- TOC entry 240 (class 1259 OID 16554)
-- Name: rol; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.rol (
    idrol integer NOT NULL,
    nombre character varying NOT NULL,
    descripcion character varying
);


ALTER TABLE public.rol OWNER TO postgres;

--
-- TOC entry 224 (class 1259 OID 16428)
-- Name: salario; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.salario (
    idsalario integer NOT NULL,
    periodo character varying,
    sueldobase numeric,
    montoantiguedad numeric,
    bonos numeric,
    descuentos numeric,
    totalcobrar numeric,
    fechaelaboracion date,
    fechacobro date,
    idempleado integer
);


ALTER TABLE public.salario OWNER TO postgres;

--
-- TOC entry 234 (class 1259 OID 16506)
-- Name: stock_existencia; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.stock_existencia (
    idfarmacia integer NOT NULL,
    idproducto integer NOT NULL,
    fechavencimiento date NOT NULL,
    cantidad integer,
    stockminimo integer,
    fechaactualizacion date
);


ALTER TABLE public.stock_existencia OWNER TO postgres;

--
-- TOC entry 225 (class 1259 OID 16436)
-- Name: turno; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.turno (
    idturno integer NOT NULL,
    nombre character varying,
    horainicio time without time zone,
    horafin time without time zone
);


ALTER TABLE public.turno OWNER TO postgres;

--
-- TOC entry 241 (class 1259 OID 16563)
-- Name: usuario; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.usuario (
    idusuario integer NOT NULL,
    nombreusuario character varying NOT NULL,
    contrasena character varying NOT NULL,
    estado character varying NOT NULL,
    idrol integer NOT NULL,
    idempleado integer
);


ALTER TABLE public.usuario OWNER TO postgres;

--
-- TOC entry 236 (class 1259 OID 16522)
-- Name: venta; Type: TABLE; Schema: public; Owner: postgres
--

CREATE TABLE public.venta (
    idventa integer NOT NULL,
    fecha date,
    idfarmacia integer,
    idempleado integer,
    idcliente integer
);


ALTER TABLE public.venta OWNER TO postgres;

--
-- TOC entry 3447 (class 2604 OID 16848)
-- Name: bitacora_precio idbitacora; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.bitacora_precio ALTER COLUMN idbitacora SET DEFAULT nextval('public.bitacora_precio_idbitacora_seq'::regclass);


--
-- TOC entry 3449 (class 2604 OID 16859)
-- Name: bitacora_stock idbitacora; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.bitacora_stock ALTER COLUMN idbitacora SET DEFAULT nextval('public.bitacora_stock_idbitacora_seq'::regclass);


--
-- TOC entry 3444 (class 2604 OID 16835)
-- Name: bitacora_venta idbitacora; Type: DEFAULT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.bitacora_venta ALTER COLUMN idbitacora SET DEFAULT nextval('public.bitacora_venta_idbitacora_seq'::regclass);


--
-- TOC entry 3721 (class 0 OID 16579)
-- Dependencies: 242
-- Data for Name: auditoria_sistema; Type: TABLE DATA; Schema: public; Owner: postgres
--

INSERT INTO public.auditoria_sistema VALUES (1, 1, 'usuario', 'INSERT', 1, '2026-01-02 08:00:00', 'Creación del usuario administrador');
INSERT INTO public.auditoria_sistema VALUES (2, 1, 'usuario', 'INSERT', 2, '2026-01-02 08:17:00', 'Alta del usuario mantonio');
INSERT INTO public.auditoria_sistema VALUES (3, 1, 'usuario', 'INSERT', 3, '2026-01-02 08:18:00', 'Alta del usuario dtorrico');
INSERT INTO public.auditoria_sistema VALUES (4, 1, 'usuario', 'INSERT', 4, '2026-01-02 08:19:00', 'Alta del usuario avillarroel');
INSERT INTO public.auditoria_sistema VALUES (5, 1, 'usuario', 'INSERT', 5, '2026-01-02 08:20:00', 'Alta del usuario gclaros');
INSERT INTO public.auditoria_sistema VALUES (6, 1, 'usuario', 'INSERT', 6, '2026-01-02 08:21:00', 'Alta del usuario fguzman');
INSERT INTO public.auditoria_sistema VALUES (7, 1, 'usuario', 'INSERT', 7, '2026-01-02 08:22:00', 'Alta del usuario wchoque');
INSERT INTO public.auditoria_sistema VALUES (8, 1, 'usuario', 'INSERT', 8, '2026-01-02 08:23:00', 'Alta del usuario pramos');
INSERT INTO public.auditoria_sistema VALUES (9, 1, 'usuario', 'INSERT', 9, '2026-01-02 08:24:00', 'Alta del usuario xparedes');
INSERT INTO public.auditoria_sistema VALUES (10, 1, 'usuario', 'INSERT', 10, '2026-01-02 08:25:00', 'Alta del usuario smelgar');
INSERT INTO public.auditoria_sistema VALUES (11, 1, 'usuario', 'INSERT', 11, '2026-01-02 08:26:00', 'Alta del usuario djustiniano');
INSERT INTO public.auditoria_sistema VALUES (12, 1, 'usuario', 'INSERT', 12, '2026-01-02 08:27:00', 'Alta del usuario nvaca');
INSERT INTO public.auditoria_sistema VALUES (13, 1, 'usuario', 'INSERT', 13, '2026-01-02 08:28:00', 'Alta del usuario keguez');
INSERT INTO public.auditoria_sistema VALUES (14, 1, 'rol', 'UPDATE', 2, '2026-01-03 09:30:00', 'Actualización de la descripción del rol Encargado de Farmacia');
INSERT INTO public.auditoria_sistema VALUES (15, 3, 'venta', 'INSERT', 1477, '2026-09-28 11:13:00', 'Registro de la venta 1477 en farmacia 1');
INSERT INTO public.auditoria_sistema VALUES (16, 5, 'venta', 'INSERT', 1478, '2026-09-28 15:23:00', 'Registro de la venta 1478 en farmacia 2');
INSERT INTO public.auditoria_sistema VALUES (17, 11, 'venta', 'INSERT', 1479, '2026-09-28 19:23:00', 'Registro de la venta 1479 en farmacia 5');
INSERT INTO public.auditoria_sistema VALUES (18, 11, 'venta', 'INSERT', 1480, '2026-09-28 13:25:00', 'Registro de la venta 1480 en farmacia 5');
INSERT INTO public.auditoria_sistema VALUES (19, 7, 'venta', 'INSERT', 1481, '2026-09-29 14:07:00', 'Registro de la venta 1481 en farmacia 3');
INSERT INTO public.auditoria_sistema VALUES (20, 9, 'venta', 'INSERT', 1482, '2026-09-29 08:17:00', 'Registro de la venta 1482 en farmacia 4');
INSERT INTO public.auditoria_sistema VALUES (21, 11, 'venta', 'INSERT', 1483, '2026-09-29 18:51:00', 'Registro de la venta 1483 en farmacia 5');
INSERT INTO public.auditoria_sistema VALUES (22, 11, 'venta', 'INSERT', 1484, '2026-09-29 09:26:00', 'Registro de la venta 1484 en farmacia 5');
INSERT INTO public.auditoria_sistema VALUES (23, 13, 'venta', 'INSERT', 1485, '2026-09-29 08:58:00', 'Registro de la venta 1485 en farmacia 6');
INSERT INTO public.auditoria_sistema VALUES (24, 13, 'venta', 'INSERT', 1486, '2026-09-29 20:42:00', 'Registro de la venta 1486 en farmacia 6');
INSERT INTO public.auditoria_sistema VALUES (25, 3, 'venta', 'INSERT', 1487, '2026-09-30 14:44:00', 'Registro de la venta 1487 en farmacia 1');
INSERT INTO public.auditoria_sistema VALUES (26, 5, 'venta', 'INSERT', 1488, '2026-09-30 11:05:00', 'Registro de la venta 1488 en farmacia 2');
INSERT INTO public.auditoria_sistema VALUES (27, 13, 'venta', 'INSERT', 1489, '2026-09-30 20:23:00', 'Registro de la venta 1489 en farmacia 6');
INSERT INTO public.auditoria_sistema VALUES (28, 3, 'venta', 'INSERT', 1490, '2026-10-01 14:39:00', 'Registro de la venta 1490 en farmacia 1');
INSERT INTO public.auditoria_sistema VALUES (29, 7, 'venta', 'INSERT', 1491, '2026-10-01 18:55:00', 'Registro de la venta 1491 en farmacia 3');
INSERT INTO public.auditoria_sistema VALUES (30, 11, 'venta', 'INSERT', 1492, '2026-10-01 10:00:00', 'Registro de la venta 1492 en farmacia 5');
INSERT INTO public.auditoria_sistema VALUES (31, 5, 'venta', 'INSERT', 1493, '2026-10-02 21:39:00', 'Registro de la venta 1493 en farmacia 2');
INSERT INTO public.auditoria_sistema VALUES (32, 11, 'venta', 'INSERT', 1494, '2026-10-02 19:10:00', 'Registro de la venta 1494 en farmacia 5');
INSERT INTO public.auditoria_sistema VALUES (33, 3, 'venta', 'INSERT', 1495, '2026-10-03 13:13:00', 'Registro de la venta 1495 en farmacia 1');
INSERT INTO public.auditoria_sistema VALUES (34, 3, 'venta', 'INSERT', 1496, '2026-10-03 16:33:00', 'Registro de la venta 1496 en farmacia 1');
INSERT INTO public.auditoria_sistema VALUES (35, 7, 'venta', 'INSERT', 1497, '2026-10-03 19:32:00', 'Registro de la venta 1497 en farmacia 3');
INSERT INTO public.auditoria_sistema VALUES (36, 9, 'venta', 'INSERT', 1498, '2026-10-03 21:20:00', 'Registro de la venta 1498 en farmacia 4');
INSERT INTO public.auditoria_sistema VALUES (37, 9, 'venta', 'INSERT', 1499, '2026-10-03 12:16:00', 'Registro de la venta 1499 en farmacia 4');
INSERT INTO public.auditoria_sistema VALUES (38, 3, 'venta', 'INSERT', 1500, '2026-10-04 14:30:00', 'Registro de la venta 1500 en farmacia 1');
INSERT INTO public.auditoria_sistema VALUES (39, 3, 'venta', 'INSERT', 1501, '2026-10-04 15:14:00', 'Registro de la venta 1501 en farmacia 1');
INSERT INTO public.auditoria_sistema VALUES (40, 5, 'venta', 'INSERT', 1502, '2026-10-04 09:28:00', 'Registro de la venta 1502 en farmacia 2');
INSERT INTO public.auditoria_sistema VALUES (41, 7, 'venta', 'INSERT', 1503, '2026-10-04 09:01:00', 'Registro de la venta 1503 en farmacia 3');
INSERT INTO public.auditoria_sistema VALUES (42, 7, 'venta', 'INSERT', 1504, '2026-10-04 21:30:00', 'Registro de la venta 1504 en farmacia 3');
INSERT INTO public.auditoria_sistema VALUES (43, 9, 'venta', 'INSERT', 1505, '2026-10-04 09:20:00', 'Registro de la venta 1505 en farmacia 4');
INSERT INTO public.auditoria_sistema VALUES (44, 9, 'venta', 'INSERT', 1506, '2026-10-04 18:31:00', 'Registro de la venta 1506 en farmacia 4');
INSERT INTO public.auditoria_sistema VALUES (45, 11, 'venta', 'INSERT', 1507, '2026-10-04 17:20:00', 'Registro de la venta 1507 en farmacia 5');
INSERT INTO public.auditoria_sistema VALUES (46, 13, 'venta', 'INSERT', 1508, '2026-10-04 20:57:00', 'Registro de la venta 1508 en farmacia 6');
INSERT INTO public.auditoria_sistema VALUES (47, 3, 'venta', 'INSERT', 1509, '2026-10-05 13:00:00', 'Registro de la venta 1509 en farmacia 1');
INSERT INTO public.auditoria_sistema VALUES (48, 5, 'venta', 'INSERT', 1510, '2026-10-05 21:09:00', 'Registro de la venta 1510 en farmacia 2');
INSERT INTO public.auditoria_sistema VALUES (49, 9, 'venta', 'INSERT', 1511, '2026-10-05 17:09:00', 'Registro de la venta 1511 en farmacia 4');
INSERT INTO public.auditoria_sistema VALUES (50, 9, 'venta', 'INSERT', 1512, '2026-10-05 19:54:00', 'Registro de la venta 1512 en farmacia 4');
INSERT INTO public.auditoria_sistema VALUES (51, 2, 'stock_existencia', 'UPDATE', 1, '2026-10-05 18:11:00', 'Actualización de existencias de Paracetamol 500 mg en farmacia 1');
INSERT INTO public.auditoria_sistema VALUES (52, 6, 'stock_existencia', 'UPDATE', 1, '2026-10-05 18:13:00', 'Actualización de existencias de Paracetamol 500 mg en farmacia 3');
INSERT INTO public.auditoria_sistema VALUES (53, 10, 'stock_existencia', 'UPDATE', 1, '2026-10-05 18:15:00', 'Actualización de existencias de Paracetamol 500 mg en farmacia 5');
INSERT INTO public.auditoria_sistema VALUES (54, 4, 'producto', 'UPDATE', 22, '2026-09-02 10:05:00', 'Cambio de precio de venta de Protector solar FPS 50');
INSERT INTO public.auditoria_sistema VALUES (55, 1, 'usuario', 'UPDATE', 12, '2026-09-20 11:00:00', 'Usuario desactivado por cambio de funciones');


--
-- TOC entry 3725 (class 0 OID 16845)
-- Dependencies: 246
-- Data for Name: bitacora_precio; Type: TABLE DATA; Schema: public; Owner: postgres
--

INSERT INTO public.bitacora_precio VALUES (1, 4, 'Amoxicilina + Ácido clavulánico 875/125 mg', 68.00, 45.00, '2026-11-10 22:55:18.963524', 'postgres');


--
-- TOC entry 3727 (class 0 OID 16856)
-- Dependencies: 248
-- Data for Name: bitacora_stock; Type: TABLE DATA; Schema: public; Owner: postgres
--

INSERT INTO public.bitacora_stock VALUES (1, 1, 7, 'Omeprazol 20 mg', 117, 110, '2026-11-10 23:16:41.555719', 'postgres');
INSERT INTO public.bitacora_stock VALUES (2, 4, 1, 'Paracetamol 500 mg', 142, 122, '2026-11-11 13:03:01.693083', 'postgres');
INSERT INTO public.bitacora_stock VALUES (3, 1, 3, 'Amoxicilina 500 mg', 177, 110, '2026-11-11 13:14:20.379941', 'postgres');


--
-- TOC entry 3723 (class 0 OID 16832)
-- Dependencies: 244
-- Data for Name: bitacora_venta; Type: TABLE DATA; Schema: public; Owner: postgres
--

INSERT INTO public.bitacora_venta VALUES (1, 'postgres', '2026-11-10 22:51:26.305279', 'REGISTRO NUEVA VENTA', 1513, 0.00);
INSERT INTO public.bitacora_venta VALUES (2, 'postgres', '2026-11-11 13:08:45.951481', 'REGISTRO NUEVA VENTA', 1514, 0.00);


--
-- TOC entry 3700 (class 0 OID 16405)
-- Dependencies: 221
-- Data for Name: cargo; Type: TABLE DATA; Schema: public; Owner: postgres
--

INSERT INTO public.cargo VALUES (1, 'Farmacéutico', 'Profesional responsable de la dispensación de medicamentos en todas las farmacias de su ciudad', 7200.00);
INSERT INTO public.cargo VALUES (2, 'Empleado de base', 'Atención al cliente, ventas en caja y reposición de productos', 3500.00);


--
-- TOC entry 3706 (class 0 OID 16451)
-- Dependencies: 227
-- Data for Name: categoria; Type: TABLE DATA; Schema: public; Owner: postgres
--

INSERT INTO public.categoria VALUES (1, 'Medicamentos', 'Productos farmacéuticos de venta libre y bajo receta');
INSERT INTO public.categoria VALUES (2, 'Higiene y cuidado personal', 'Artículos de aseo e higiene personal');
INSERT INTO public.categoria VALUES (3, 'Belleza', 'Cosméticos y productos para el cuidado de la piel');
INSERT INTO public.categoria VALUES (4, 'Bebés', 'Productos para el cuidado y la alimentación del bebé');
INSERT INTO public.categoria VALUES (5, 'Bebidas', 'Aguas, bebidas hidratantes y jugos');
INSERT INTO public.categoria VALUES (6, 'Alimentos', 'Alimentos envasados y suplementos alimenticios');
INSERT INTO public.categoria VALUES (7, 'Hogar', 'Productos de limpieza y cuidado del hogar');


--
-- TOC entry 3698 (class 0 OID 16389)
-- Dependencies: 219
-- Data for Name: ciudad; Type: TABLE DATA; Schema: public; Owner: postgres
--

INSERT INTO public.ciudad VALUES (1, 'Cochabamba');
INSERT INTO public.ciudad VALUES (2, 'La Paz');
INSERT INTO public.ciudad VALUES (3, 'Santa Cruz');


--
-- TOC entry 3714 (class 0 OID 16514)
-- Dependencies: 235
-- Data for Name: cliente; Type: TABLE DATA; Schema: public; Owner: postgres
--

INSERT INTO public.cliente VALUES (1, 'María Fernanda', 'Rojas Salazar', 70651234, 'Calle Sucre N° 812, Cochabamba', '6458721', '6458721015');
INSERT INTO public.cliente VALUES (2, 'Juan Carlos', 'Gutiérrez Pozo', 71234567, 'Av. Blanco Galindo km 2, Cochabamba', '5123498', NULL);
INSERT INTO public.cliente VALUES (3, 'Ana Lucía', 'Céspedes Torrez', 72345012, 'Calle Colombia N° 345, Cochabamba', '7012456', NULL);
INSERT INTO public.cliente VALUES (4, 'Pedro', 'Zurita Montaño', 73456120, 'Av. Petrolera km 3, Cochabamba', '4892310', '4892310017');
INSERT INTO public.cliente VALUES (5, 'Silvia', 'Ortuño Camacho', 74561230, 'Calle Bolívar N° 120, Cochabamba', '6987412', NULL);
INSERT INTO public.cliente VALUES (6, 'Ricardo', 'Vargas Pereira', 75672341, 'Av. Circunvalación N° 455, Cochabamba', '5874123', NULL);
INSERT INTO public.cliente VALUES (7, 'Claudia', 'Méndez Ugarte', 76783452, 'Calle Ecuador N° 980, Cochabamba', '8012345', NULL);
INSERT INTO public.cliente VALUES (8, 'Hugo', 'Antezana Ríos', 77894563, 'Av. Libertador N° 1500, Cochabamba', '3965412', '3965412013');
INSERT INTO public.cliente VALUES (9, 'Rosa', 'Quisbert Limachi', 70112233, 'Calle Sagárnaga N° 210, La Paz', '4785123', NULL);
INSERT INTO public.cliente VALUES (10, 'Miguel Ángel', 'Flores Tarqui', 71223344, 'Av. Ballivián N° 1020, Calacoto, La Paz', '6012478', '6012478018');
INSERT INTO public.cliente VALUES (11, 'Verónica', 'Aliaga Gemio', 72334455, 'Calle 8 de Achumani N° 45, La Paz', '5547812', NULL);
INSERT INTO public.cliente VALUES (12, 'Javier', 'Mendoza Copa', 73445566, 'Av. Camacho N° 1350, La Paz', '4120987', NULL);
INSERT INTO public.cliente VALUES (13, 'Lorena', 'Patiño Blanco', 74556677, 'Calle Potosí N° 780, La Paz', '7745123', NULL);
INSERT INTO public.cliente VALUES (14, 'Óscar', 'Huarachi Mamani', 75667788, 'Av. Montes N° 655, La Paz', '3698521', NULL);
INSERT INTO public.cliente VALUES (15, 'Daniela', 'Prado Velasco', 76778899, 'Calle Sánchez Lima N° 2210, Sopocachi, La Paz', '8456123', '8456123011');
INSERT INTO public.cliente VALUES (16, 'Ernesto', 'Ibáñez Torrico', 77889900, 'Av. Busch N° 900, Miraflores, La Paz', '2987456', NULL);
INSERT INTO public.cliente VALUES (17, 'Carolina', 'Suárez Antelo', 78123456, 'Av. Banzer 3er anillo, Santa Cruz', '6874512', '6874512016');
INSERT INTO public.cliente VALUES (18, 'Mauricio', 'Roca Paz', 78234567, 'Calle Independencia N° 450, Santa Cruz', '5698741', NULL);
INSERT INTO public.cliente VALUES (19, 'Fabiola', 'Chávez Rivero', 78345678, 'Av. Alemana 4to anillo, Santa Cruz', '7412589', NULL);
INSERT INTO public.cliente VALUES (20, 'Gustavo', 'Moreno Ardaya', 78456789, 'Calle Sara N° 120, Santa Cruz', '4523698', NULL);
INSERT INTO public.cliente VALUES (21, 'Liliana', 'Terrazas Gil', 78567890, 'Av. Cristo Redentor 5to anillo, Santa Cruz', '6325874', NULL);
INSERT INTO public.cliente VALUES (22, 'Rubén', 'Aguilera Méndez', 78678901, 'Barrio Las Palmas, Calle 3, Santa Cruz', '3854126', '3854126014');
INSERT INTO public.cliente VALUES (23, 'Teresa', 'Ribera Coimbra', 78789012, 'Av. Piraí N° 980, Santa Cruz', '9012458', NULL);
INSERT INTO public.cliente VALUES (24, 'Iván', 'Pinto Lazcano', 69012345, 'Plan 3000, Calle 12 N° 34, Santa Cruz', '7896541', NULL);
INSERT INTO public.cliente VALUES (25, 'Natalia', 'Cuéllar Justiniano', 69123456, 'Av. Grigotá N° 1450, Santa Cruz', '8523697', NULL);
INSERT INTO public.cliente VALUES (26, 'Franz', 'Siles Herbas', 69234567, 'Calle Junín N° 330, Cochabamba', '5236987', NULL);
INSERT INTO public.cliente VALUES (27, 'Mónica', 'Gamarra Choque', 69345678, 'Av. Arce N° 1980, La Paz', '6589741', NULL);
INSERT INTO public.cliente VALUES (28, 'Alejandro', 'Saavedra Lima', 69456789, 'Av. Santos Dumont 3er anillo, Santa Cruz', '4789652', '4789652019');
INSERT INTO public.cliente VALUES (29, 'Beatriz', 'Romero Escóbar', 69567890, 'Calle Hamiraya N° 610, Cochabamba', '6123785', NULL);
INSERT INTO public.cliente VALUES (30, 'Cristian', 'Nina Poma', 69678901, 'Av. 6 de Agosto N° 2400, La Paz', '7963258', NULL);


--
-- TOC entry 3712 (class 0 OID 16499)
-- Dependencies: 233
-- Data for Name: composicion_medicamento; Type: TABLE DATA; Schema: public; Owner: postgres
--

INSERT INTO public.composicion_medicamento VALUES (1, 1);
INSERT INTO public.composicion_medicamento VALUES (2, 2);
INSERT INTO public.composicion_medicamento VALUES (3, 3);
INSERT INTO public.composicion_medicamento VALUES (4, 3);
INSERT INTO public.composicion_medicamento VALUES (4, 4);
INSERT INTO public.composicion_medicamento VALUES (5, 5);
INSERT INTO public.composicion_medicamento VALUES (6, 6);
INSERT INTO public.composicion_medicamento VALUES (7, 7);
INSERT INTO public.composicion_medicamento VALUES (8, 8);
INSERT INTO public.composicion_medicamento VALUES (9, 1);
INSERT INTO public.composicion_medicamento VALUES (9, 9);
INSERT INTO public.composicion_medicamento VALUES (10, 10);
INSERT INTO public.composicion_medicamento VALUES (11, 11);
INSERT INTO public.composicion_medicamento VALUES (12, 12);
INSERT INTO public.composicion_medicamento VALUES (13, 13);
INSERT INTO public.composicion_medicamento VALUES (14, 14);
INSERT INTO public.composicion_medicamento VALUES (15, 15);
INSERT INTO public.composicion_medicamento VALUES (16, 5);
INSERT INTO public.composicion_medicamento VALUES (17, 2);
INSERT INTO public.composicion_medicamento VALUES (18, 16);
INSERT INTO public.composicion_medicamento VALUES (18, 17);
INSERT INTO public.composicion_medicamento VALUES (18, 18);


--
-- TOC entry 3717 (class 0 OID 16537)
-- Dependencies: 238
-- Data for Name: descuento; Type: TABLE DATA; Schema: public; Owner: postgres
--

INSERT INTO public.descuento VALUES (1, 'Promoción invierno: antigripales y analgésicos', 15.00);
INSERT INTO public.descuento VALUES (2, 'Semana del bebé', 10.00);
INSERT INTO public.descuento VALUES (3, 'Campaña de protección solar', 20.00);
INSERT INTO public.descuento VALUES (4, 'Descuento adulto mayor en tratamientos crónicos', 12.00);


--
-- TOC entry 3718 (class 0 OID 16545)
-- Dependencies: 239
-- Data for Name: descuento_producto; Type: TABLE DATA; Schema: public; Owner: postgres
--

INSERT INTO public.descuento_producto VALUES (1, 1, 1, '2026-06-01', '2026-07-31');
INSERT INTO public.descuento_producto VALUES (1, 9, 1, '2026-06-01', '2026-07-31');
INSERT INTO public.descuento_producto VALUES (1, 17, 1, '2026-06-01', '2026-07-31');
INSERT INTO public.descuento_producto VALUES (1, 1, 2, '2026-06-01', '2026-07-31');
INSERT INTO public.descuento_producto VALUES (1, 9, 2, '2026-06-01', '2026-07-31');
INSERT INTO public.descuento_producto VALUES (1, 17, 2, '2026-06-01', '2026-07-31');
INSERT INTO public.descuento_producto VALUES (1, 1, 3, '2026-06-01', '2026-07-31');
INSERT INTO public.descuento_producto VALUES (1, 9, 3, '2026-06-01', '2026-07-31');
INSERT INTO public.descuento_producto VALUES (1, 17, 3, '2026-06-01', '2026-07-31');
INSERT INTO public.descuento_producto VALUES (2, 25, 1, '2026-08-10', '2026-08-20');
INSERT INTO public.descuento_producto VALUES (2, 26, 1, '2026-08-10', '2026-08-20');
INSERT INTO public.descuento_producto VALUES (2, 27, 1, '2026-08-10', '2026-08-20');
INSERT INTO public.descuento_producto VALUES (2, 25, 3, '2026-08-10', '2026-08-20');
INSERT INTO public.descuento_producto VALUES (2, 26, 3, '2026-08-10', '2026-08-20');
INSERT INTO public.descuento_producto VALUES (2, 27, 3, '2026-08-10', '2026-08-20');
INSERT INTO public.descuento_producto VALUES (3, 22, 3, '2026-01-05', '2026-02-28');
INSERT INTO public.descuento_producto VALUES (3, 24, 3, '2026-01-05', '2026-02-28');
INSERT INTO public.descuento_producto VALUES (4, 8, 1, '2026-09-01', '2026-12-31');
INSERT INTO public.descuento_producto VALUES (4, 14, 1, '2026-09-01', '2026-12-31');
INSERT INTO public.descuento_producto VALUES (4, 8, 2, '2026-09-01', '2026-12-31');
INSERT INTO public.descuento_producto VALUES (4, 14, 2, '2026-09-01', '2026-12-31');
INSERT INTO public.descuento_producto VALUES (4, 8, 3, '2026-09-01', '2026-12-31');
INSERT INTO public.descuento_producto VALUES (4, 14, 3, '2026-09-01', '2026-12-31');


--
-- TOC entry 3716 (class 0 OID 16528)
-- Dependencies: 237
-- Data for Name: detalle_venta; Type: TABLE DATA; Schema: public; Owner: postgres
--

INSERT INTO public.detalle_venta VALUES (1, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (1, 13, 4, 26.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (2, 12, 1, 22.00, 0.00, 22.00);
INSERT INTO public.detalle_venta VALUES (2, 22, 3, 69.00, 0.00, 207.00);
INSERT INTO public.detalle_venta VALUES (3, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (3, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (4, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (4, 24, 4, 12.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (4, 27, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (4, 30, 1, 4.50, 0.00, 4.50);
INSERT INTO public.detalle_venta VALUES (5, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (5, 4, 1, 68.00, 0.00, 68.00);
INSERT INTO public.detalle_venta VALUES (5, 34, 1, 33.00, 0.00, 33.00);
INSERT INTO public.detalle_venta VALUES (6, 3, 4, 28.00, 0.00, 112.00);
INSERT INTO public.detalle_venta VALUES (6, 9, 4, 18.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (6, 12, 4, 22.00, 0.00, 88.00);
INSERT INTO public.detalle_venta VALUES (6, 33, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (7, 16, 4, 24.00, 0.00, 96.00);
INSERT INTO public.detalle_venta VALUES (8, 1, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (9, 16, 3, 24.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (9, 18, 3, 38.00, 0.00, 114.00);
INSERT INTO public.detalle_venta VALUES (9, 20, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (9, 28, 1, 7.00, 0.00, 7.00);
INSERT INTO public.detalle_venta VALUES (10, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (10, 30, 3, 4.50, 0.00, 13.50);
INSERT INTO public.detalle_venta VALUES (10, 31, 2, 98.00, 0.00, 196.00);
INSERT INTO public.detalle_venta VALUES (11, 10, 4, 35.00, 0.00, 140.00);
INSERT INTO public.detalle_venta VALUES (12, 22, 3, 69.00, 0.00, 207.00);
INSERT INTO public.detalle_venta VALUES (12, 29, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (13, 20, 1, 13.00, 0.00, 13.00);
INSERT INTO public.detalle_venta VALUES (13, 23, 3, 52.00, 0.00, 156.00);
INSERT INTO public.detalle_venta VALUES (13, 28, 3, 7.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (14, 1, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (14, 6, 1, 13.00, 0.00, 13.00);
INSERT INTO public.detalle_venta VALUES (14, 25, 4, 79.00, 0.00, 316.00);
INSERT INTO public.detalle_venta VALUES (14, 34, 4, 33.00, 0.00, 132.00);
INSERT INTO public.detalle_venta VALUES (15, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (15, 3, 3, 28.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (15, 21, 3, 15.00, 0.00, 45.00);
INSERT INTO public.detalle_venta VALUES (15, 33, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (16, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (17, 33, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (18, 6, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (18, 8, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (19, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (19, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (20, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (21, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (21, 9, 2, 18.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (21, 26, 2, 118.00, 0.00, 236.00);
INSERT INTO public.detalle_venta VALUES (21, 28, 1, 7.00, 0.00, 7.00);
INSERT INTO public.detalle_venta VALUES (22, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (23, 9, 4, 18.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (24, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (24, 9, 4, 18.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (24, 28, 3, 7.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (24, 30, 3, 4.50, 0.00, 13.50);
INSERT INTO public.detalle_venta VALUES (25, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (26, 5, 2, 12.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (26, 11, 3, 8.50, 0.00, 25.50);
INSERT INTO public.detalle_venta VALUES (26, 28, 3, 7.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (26, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (27, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (27, 12, 3, 22.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (27, 17, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (27, 25, 4, 79.00, 0.00, 316.00);
INSERT INTO public.detalle_venta VALUES (28, 7, 1, 16.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (28, 33, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (29, 11, 3, 8.50, 0.00, 25.50);
INSERT INTO public.detalle_venta VALUES (29, 16, 4, 24.00, 0.00, 96.00);
INSERT INTO public.detalle_venta VALUES (30, 6, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (30, 16, 3, 24.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (30, 21, 1, 15.00, 0.00, 15.00);
INSERT INTO public.detalle_venta VALUES (30, 32, 4, 8.00, 0.00, 32.00);
INSERT INTO public.detalle_venta VALUES (31, 9, 4, 18.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (32, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (32, 26, 3, 118.00, 0.00, 354.00);
INSERT INTO public.detalle_venta VALUES (33, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (33, 8, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (33, 19, 1, 27.00, 0.00, 27.00);
INSERT INTO public.detalle_venta VALUES (34, 18, 2, 38.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (35, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (35, 17, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (35, 22, 1, 69.00, 0.00, 69.00);
INSERT INTO public.detalle_venta VALUES (36, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (36, 21, 3, 15.00, 0.00, 45.00);
INSERT INTO public.detalle_venta VALUES (37, 28, 1, 7.00, 0.00, 7.00);
INSERT INTO public.detalle_venta VALUES (37, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (38, 5, 4, 12.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (38, 8, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (39, 21, 3, 15.00, 0.00, 45.00);
INSERT INTO public.detalle_venta VALUES (39, 22, 4, 69.00, 0.00, 276.00);
INSERT INTO public.detalle_venta VALUES (39, 24, 1, 12.00, 0.00, 12.00);
INSERT INTO public.detalle_venta VALUES (39, 26, 3, 118.00, 0.00, 354.00);
INSERT INTO public.detalle_venta VALUES (40, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (41, 19, 2, 27.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (41, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (41, 31, 4, 98.00, 0.00, 392.00);
INSERT INTO public.detalle_venta VALUES (42, 15, 3, 46.00, 0.00, 138.00);
INSERT INTO public.detalle_venta VALUES (43, 4, 2, 68.00, 0.00, 136.00);
INSERT INTO public.detalle_venta VALUES (43, 11, 2, 8.50, 0.00, 17.00);
INSERT INTO public.detalle_venta VALUES (43, 16, 2, 24.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (43, 19, 1, 27.00, 0.00, 27.00);
INSERT INTO public.detalle_venta VALUES (44, 8, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (45, 4, 1, 68.00, 0.00, 68.00);
INSERT INTO public.detalle_venta VALUES (45, 14, 3, 21.00, 0.00, 63.00);
INSERT INTO public.detalle_venta VALUES (45, 16, 2, 24.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (45, 20, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (46, 4, 4, 68.00, 0.00, 272.00);
INSERT INTO public.detalle_venta VALUES (46, 15, 1, 46.00, 0.00, 46.00);
INSERT INTO public.detalle_venta VALUES (47, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (47, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (47, 23, 4, 52.00, 0.00, 208.00);
INSERT INTO public.detalle_venta VALUES (47, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (48, 13, 3, 26.00, 0.00, 78.00);
INSERT INTO public.detalle_venta VALUES (48, 24, 2, 12.00, 4.80, 19.20);
INSERT INTO public.detalle_venta VALUES (49, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (49, 18, 1, 38.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (49, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (50, 4, 4, 68.00, 0.00, 272.00);
INSERT INTO public.detalle_venta VALUES (50, 5, 1, 12.00, 0.00, 12.00);
INSERT INTO public.detalle_venta VALUES (50, 20, 2, 13.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (50, 32, 3, 8.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (51, 14, 4, 21.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (52, 17, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (53, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (54, 18, 3, 38.00, 0.00, 114.00);
INSERT INTO public.detalle_venta VALUES (54, 31, 3, 98.00, 0.00, 294.00);
INSERT INTO public.detalle_venta VALUES (55, 14, 1, 21.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (55, 16, 3, 24.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (56, 16, 4, 24.00, 0.00, 96.00);
INSERT INTO public.detalle_venta VALUES (57, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (57, 14, 1, 21.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (57, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (58, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (58, 33, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (59, 14, 2, 21.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (59, 24, 4, 12.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (60, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (60, 7, 4, 16.00, 0.00, 64.00);
INSERT INTO public.detalle_venta VALUES (61, 14, 1, 21.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (61, 18, 4, 38.00, 0.00, 152.00);
INSERT INTO public.detalle_venta VALUES (62, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (62, 27, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (63, 10, 2, 35.00, 0.00, 70.00);
INSERT INTO public.detalle_venta VALUES (64, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (64, 4, 1, 68.00, 0.00, 68.00);
INSERT INTO public.detalle_venta VALUES (64, 11, 4, 8.50, 0.00, 34.00);
INSERT INTO public.detalle_venta VALUES (65, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (66, 4, 2, 68.00, 0.00, 136.00);
INSERT INTO public.detalle_venta VALUES (66, 30, 1, 4.50, 0.00, 4.50);
INSERT INTO public.detalle_venta VALUES (67, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (67, 23, 2, 52.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (67, 32, 4, 8.00, 0.00, 32.00);
INSERT INTO public.detalle_venta VALUES (67, 33, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (68, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (69, 4, 2, 68.00, 0.00, 136.00);
INSERT INTO public.detalle_venta VALUES (69, 18, 4, 38.00, 0.00, 152.00);
INSERT INTO public.detalle_venta VALUES (69, 20, 1, 13.00, 0.00, 13.00);
INSERT INTO public.detalle_venta VALUES (69, 24, 3, 12.00, 7.20, 28.80);
INSERT INTO public.detalle_venta VALUES (70, 1, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (71, 4, 4, 68.00, 0.00, 272.00);
INSERT INTO public.detalle_venta VALUES (71, 5, 3, 12.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (71, 19, 2, 27.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (71, 26, 4, 118.00, 0.00, 472.00);
INSERT INTO public.detalle_venta VALUES (72, 14, 2, 21.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (72, 27, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (72, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (73, 28, 1, 7.00, 0.00, 7.00);
INSERT INTO public.detalle_venta VALUES (74, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (74, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (74, 32, 2, 8.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (75, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (75, 17, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (75, 22, 3, 69.00, 0.00, 207.00);
INSERT INTO public.detalle_venta VALUES (76, 14, 4, 21.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (76, 15, 1, 46.00, 0.00, 46.00);
INSERT INTO public.detalle_venta VALUES (76, 18, 1, 38.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (76, 32, 2, 8.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (77, 1, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (77, 31, 2, 98.00, 0.00, 196.00);
INSERT INTO public.detalle_venta VALUES (78, 3, 1, 28.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (78, 6, 4, 13.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (78, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (79, 7, 4, 16.00, 0.00, 64.00);
INSERT INTO public.detalle_venta VALUES (79, 25, 4, 79.00, 0.00, 316.00);
INSERT INTO public.detalle_venta VALUES (80, 19, 1, 27.00, 0.00, 27.00);
INSERT INTO public.detalle_venta VALUES (81, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (82, 9, 4, 18.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (82, 11, 3, 8.50, 0.00, 25.50);
INSERT INTO public.detalle_venta VALUES (82, 19, 3, 27.00, 0.00, 81.00);
INSERT INTO public.detalle_venta VALUES (83, 25, 2, 79.00, 0.00, 158.00);
INSERT INTO public.detalle_venta VALUES (84, 3, 1, 28.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (84, 20, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (84, 34, 1, 33.00, 0.00, 33.00);
INSERT INTO public.detalle_venta VALUES (85, 6, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (85, 28, 3, 7.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (86, 1, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (86, 16, 4, 24.00, 0.00, 96.00);
INSERT INTO public.detalle_venta VALUES (87, 17, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (88, 6, 4, 13.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (89, 19, 1, 27.00, 0.00, 27.00);
INSERT INTO public.detalle_venta VALUES (89, 22, 4, 69.00, 0.00, 276.00);
INSERT INTO public.detalle_venta VALUES (90, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (90, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (90, 5, 2, 12.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (91, 20, 1, 13.00, 0.00, 13.00);
INSERT INTO public.detalle_venta VALUES (91, 34, 4, 33.00, 0.00, 132.00);
INSERT INTO public.detalle_venta VALUES (92, 26, 2, 118.00, 0.00, 236.00);
INSERT INTO public.detalle_venta VALUES (93, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (93, 17, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (93, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (93, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (94, 30, 4, 4.50, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (95, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (95, 14, 1, 21.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (96, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (96, 7, 2, 16.00, 0.00, 32.00);
INSERT INTO public.detalle_venta VALUES (96, 16, 3, 24.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (96, 32, 3, 8.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (97, 10, 1, 35.00, 0.00, 35.00);
INSERT INTO public.detalle_venta VALUES (98, 8, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (98, 12, 2, 22.00, 0.00, 44.00);
INSERT INTO public.detalle_venta VALUES (98, 27, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (99, 7, 3, 16.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (99, 12, 2, 22.00, 0.00, 44.00);
INSERT INTO public.detalle_venta VALUES (99, 13, 4, 26.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (100, 9, 2, 18.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (100, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (101, 24, 1, 12.00, 2.40, 9.60);
INSERT INTO public.detalle_venta VALUES (101, 32, 3, 8.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (102, 18, 3, 38.00, 0.00, 114.00);
INSERT INTO public.detalle_venta VALUES (102, 22, 4, 69.00, 55.20, 220.80);
INSERT INTO public.detalle_venta VALUES (103, 10, 4, 35.00, 0.00, 140.00);
INSERT INTO public.detalle_venta VALUES (103, 26, 3, 118.00, 0.00, 354.00);
INSERT INTO public.detalle_venta VALUES (104, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (104, 12, 3, 22.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (105, 27, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (106, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (106, 6, 2, 13.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (107, 13, 1, 26.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (107, 16, 3, 24.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (107, 22, 2, 69.00, 27.60, 110.40);
INSERT INTO public.detalle_venta VALUES (108, 34, 4, 33.00, 0.00, 132.00);
INSERT INTO public.detalle_venta VALUES (109, 1, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (109, 8, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (109, 27, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (109, 30, 4, 4.50, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (110, 1, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (110, 11, 4, 8.50, 0.00, 34.00);
INSERT INTO public.detalle_venta VALUES (110, 13, 4, 26.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (111, 12, 3, 22.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (112, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (113, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (114, 5, 3, 12.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (114, 16, 1, 24.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (115, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (115, 6, 2, 13.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (115, 17, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (116, 14, 2, 21.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (116, 18, 2, 38.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (117, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (117, 20, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (118, 24, 4, 12.00, 9.60, 38.40);
INSERT INTO public.detalle_venta VALUES (119, 4, 1, 68.00, 0.00, 68.00);
INSERT INTO public.detalle_venta VALUES (119, 13, 2, 26.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (120, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (120, 33, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (121, 4, 3, 68.00, 0.00, 204.00);
INSERT INTO public.detalle_venta VALUES (122, 21, 1, 15.00, 0.00, 15.00);
INSERT INTO public.detalle_venta VALUES (123, 12, 3, 22.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (123, 15, 2, 46.00, 0.00, 92.00);
INSERT INTO public.detalle_venta VALUES (124, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (124, 14, 3, 21.00, 0.00, 63.00);
INSERT INTO public.detalle_venta VALUES (124, 22, 2, 69.00, 27.60, 110.40);
INSERT INTO public.detalle_venta VALUES (124, 23, 3, 52.00, 0.00, 156.00);
INSERT INTO public.detalle_venta VALUES (125, 16, 1, 24.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (125, 26, 4, 118.00, 0.00, 472.00);
INSERT INTO public.detalle_venta VALUES (126, 1, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (126, 4, 1, 68.00, 0.00, 68.00);
INSERT INTO public.detalle_venta VALUES (126, 21, 3, 15.00, 0.00, 45.00);
INSERT INTO public.detalle_venta VALUES (127, 6, 1, 13.00, 0.00, 13.00);
INSERT INTO public.detalle_venta VALUES (127, 13, 1, 26.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (127, 22, 4, 69.00, 0.00, 276.00);
INSERT INTO public.detalle_venta VALUES (127, 34, 3, 33.00, 0.00, 99.00);
INSERT INTO public.detalle_venta VALUES (128, 28, 3, 7.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (129, 17, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (129, 28, 1, 7.00, 0.00, 7.00);
INSERT INTO public.detalle_venta VALUES (130, 16, 4, 24.00, 0.00, 96.00);
INSERT INTO public.detalle_venta VALUES (130, 18, 3, 38.00, 0.00, 114.00);
INSERT INTO public.detalle_venta VALUES (130, 27, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (131, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (131, 5, 3, 12.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (131, 8, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (131, 24, 4, 12.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (132, 19, 3, 27.00, 0.00, 81.00);
INSERT INTO public.detalle_venta VALUES (132, 23, 4, 52.00, 0.00, 208.00);
INSERT INTO public.detalle_venta VALUES (133, 15, 3, 46.00, 0.00, 138.00);
INSERT INTO public.detalle_venta VALUES (133, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (134, 26, 1, 118.00, 0.00, 118.00);
INSERT INTO public.detalle_venta VALUES (135, 7, 3, 16.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (136, 8, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (136, 19, 2, 27.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (137, 8, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (137, 34, 2, 33.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (138, 5, 1, 12.00, 0.00, 12.00);
INSERT INTO public.detalle_venta VALUES (139, 25, 1, 79.00, 0.00, 79.00);
INSERT INTO public.detalle_venta VALUES (140, 19, 2, 27.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (141, 13, 1, 26.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (142, 10, 1, 35.00, 0.00, 35.00);
INSERT INTO public.detalle_venta VALUES (143, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (143, 14, 4, 21.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (143, 23, 1, 52.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (144, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (145, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (145, 6, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (146, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (147, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (147, 7, 4, 16.00, 0.00, 64.00);
INSERT INTO public.detalle_venta VALUES (147, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (148, 1, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (148, 13, 4, 26.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (148, 29, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (149, 5, 1, 12.00, 0.00, 12.00);
INSERT INTO public.detalle_venta VALUES (150, 3, 1, 28.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (150, 15, 2, 46.00, 0.00, 92.00);
INSERT INTO public.detalle_venta VALUES (150, 17, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (150, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (151, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (151, 14, 3, 21.00, 0.00, 63.00);
INSERT INTO public.detalle_venta VALUES (152, 11, 4, 8.50, 0.00, 34.00);
INSERT INTO public.detalle_venta VALUES (153, 5, 1, 12.00, 0.00, 12.00);
INSERT INTO public.detalle_venta VALUES (153, 16, 2, 24.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (154, 6, 4, 13.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (154, 10, 4, 35.00, 0.00, 140.00);
INSERT INTO public.detalle_venta VALUES (154, 23, 2, 52.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (154, 34, 2, 33.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (155, 22, 1, 69.00, 0.00, 69.00);
INSERT INTO public.detalle_venta VALUES (155, 30, 4, 4.50, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (156, 16, 2, 24.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (157, 20, 1, 13.00, 0.00, 13.00);
INSERT INTO public.detalle_venta VALUES (158, 32, 1, 8.00, 0.00, 8.00);
INSERT INTO public.detalle_venta VALUES (159, 11, 1, 8.50, 0.00, 8.50);
INSERT INTO public.detalle_venta VALUES (160, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (160, 13, 1, 26.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (160, 22, 4, 69.00, 55.20, 220.80);
INSERT INTO public.detalle_venta VALUES (161, 26, 2, 118.00, 0.00, 236.00);
INSERT INTO public.detalle_venta VALUES (162, 5, 4, 12.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (162, 10, 2, 35.00, 0.00, 70.00);
INSERT INTO public.detalle_venta VALUES (162, 25, 4, 79.00, 0.00, 316.00);
INSERT INTO public.detalle_venta VALUES (163, 3, 1, 28.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (163, 18, 2, 38.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (163, 22, 1, 69.00, 0.00, 69.00);
INSERT INTO public.detalle_venta VALUES (164, 13, 1, 26.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (165, 23, 4, 52.00, 0.00, 208.00);
INSERT INTO public.detalle_venta VALUES (165, 34, 3, 33.00, 0.00, 99.00);
INSERT INTO public.detalle_venta VALUES (166, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (166, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (167, 14, 1, 21.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (167, 24, 2, 12.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (167, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (167, 32, 2, 8.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (168, 1, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (168, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (169, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (170, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (171, 21, 3, 15.00, 0.00, 45.00);
INSERT INTO public.detalle_venta VALUES (171, 28, 1, 7.00, 0.00, 7.00);
INSERT INTO public.detalle_venta VALUES (171, 34, 1, 33.00, 0.00, 33.00);
INSERT INTO public.detalle_venta VALUES (172, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (172, 25, 3, 79.00, 0.00, 237.00);
INSERT INTO public.detalle_venta VALUES (173, 30, 2, 4.50, 0.00, 9.00);
INSERT INTO public.detalle_venta VALUES (174, 6, 4, 13.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (174, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (175, 10, 2, 35.00, 0.00, 70.00);
INSERT INTO public.detalle_venta VALUES (176, 7, 4, 16.00, 0.00, 64.00);
INSERT INTO public.detalle_venta VALUES (176, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (176, 22, 1, 69.00, 13.80, 55.20);
INSERT INTO public.detalle_venta VALUES (176, 26, 2, 118.00, 0.00, 236.00);
INSERT INTO public.detalle_venta VALUES (177, 9, 4, 18.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (177, 25, 4, 79.00, 0.00, 316.00);
INSERT INTO public.detalle_venta VALUES (178, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (178, 19, 1, 27.00, 0.00, 27.00);
INSERT INTO public.detalle_venta VALUES (179, 10, 4, 35.00, 0.00, 140.00);
INSERT INTO public.detalle_venta VALUES (179, 13, 1, 26.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (180, 15, 2, 46.00, 0.00, 92.00);
INSERT INTO public.detalle_venta VALUES (181, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (181, 19, 3, 27.00, 0.00, 81.00);
INSERT INTO public.detalle_venta VALUES (182, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (183, 11, 1, 8.50, 0.00, 8.50);
INSERT INTO public.detalle_venta VALUES (183, 22, 4, 69.00, 0.00, 276.00);
INSERT INTO public.detalle_venta VALUES (184, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (184, 24, 4, 12.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (185, 7, 1, 16.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (185, 12, 4, 22.00, 0.00, 88.00);
INSERT INTO public.detalle_venta VALUES (185, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (185, 32, 3, 8.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (186, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (187, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (187, 21, 2, 15.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (188, 32, 4, 8.00, 0.00, 32.00);
INSERT INTO public.detalle_venta VALUES (189, 9, 2, 18.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (189, 34, 1, 33.00, 0.00, 33.00);
INSERT INTO public.detalle_venta VALUES (190, 8, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (191, 18, 1, 38.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (191, 24, 1, 12.00, 0.00, 12.00);
INSERT INTO public.detalle_venta VALUES (191, 27, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (192, 11, 2, 8.50, 0.00, 17.00);
INSERT INTO public.detalle_venta VALUES (192, 31, 2, 98.00, 0.00, 196.00);
INSERT INTO public.detalle_venta VALUES (193, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (193, 18, 3, 38.00, 0.00, 114.00);
INSERT INTO public.detalle_venta VALUES (194, 13, 2, 26.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (194, 20, 1, 13.00, 0.00, 13.00);
INSERT INTO public.detalle_venta VALUES (195, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (196, 15, 2, 46.00, 0.00, 92.00);
INSERT INTO public.detalle_venta VALUES (196, 23, 2, 52.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (197, 4, 3, 68.00, 0.00, 204.00);
INSERT INTO public.detalle_venta VALUES (197, 5, 4, 12.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (197, 27, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (198, 20, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (199, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (200, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (200, 23, 3, 52.00, 0.00, 156.00);
INSERT INTO public.detalle_venta VALUES (201, 7, 1, 16.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (201, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (202, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (203, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (203, 26, 1, 118.00, 0.00, 118.00);
INSERT INTO public.detalle_venta VALUES (204, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (204, 16, 1, 24.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (204, 30, 2, 4.50, 0.00, 9.00);
INSERT INTO public.detalle_venta VALUES (205, 17, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (206, 9, 4, 18.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (206, 20, 1, 13.00, 0.00, 13.00);
INSERT INTO public.detalle_venta VALUES (206, 23, 1, 52.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (207, 8, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (207, 10, 4, 35.00, 0.00, 140.00);
INSERT INTO public.detalle_venta VALUES (207, 11, 3, 8.50, 0.00, 25.50);
INSERT INTO public.detalle_venta VALUES (207, 29, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (208, 26, 1, 118.00, 0.00, 118.00);
INSERT INTO public.detalle_venta VALUES (209, 4, 1, 68.00, 0.00, 68.00);
INSERT INTO public.detalle_venta VALUES (209, 21, 1, 15.00, 0.00, 15.00);
INSERT INTO public.detalle_venta VALUES (209, 28, 3, 7.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (210, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (211, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (211, 11, 4, 8.50, 0.00, 34.00);
INSERT INTO public.detalle_venta VALUES (211, 13, 3, 26.00, 0.00, 78.00);
INSERT INTO public.detalle_venta VALUES (211, 17, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (212, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (212, 17, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (212, 34, 3, 33.00, 0.00, 99.00);
INSERT INTO public.detalle_venta VALUES (213, 26, 3, 118.00, 0.00, 354.00);
INSERT INTO public.detalle_venta VALUES (213, 27, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (214, 6, 1, 13.00, 0.00, 13.00);
INSERT INTO public.detalle_venta VALUES (214, 12, 3, 22.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (214, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (215, 1, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (215, 18, 2, 38.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (216, 3, 2, 28.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (216, 9, 2, 18.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (216, 16, 1, 24.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (217, 1, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (217, 6, 4, 13.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (218, 11, 1, 8.50, 0.00, 8.50);
INSERT INTO public.detalle_venta VALUES (218, 15, 3, 46.00, 0.00, 138.00);
INSERT INTO public.detalle_venta VALUES (218, 17, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (219, 7, 3, 16.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (219, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (219, 33, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (219, 34, 1, 33.00, 0.00, 33.00);
INSERT INTO public.detalle_venta VALUES (220, 22, 4, 69.00, 0.00, 276.00);
INSERT INTO public.detalle_venta VALUES (220, 28, 1, 7.00, 0.00, 7.00);
INSERT INTO public.detalle_venta VALUES (220, 32, 1, 8.00, 0.00, 8.00);
INSERT INTO public.detalle_venta VALUES (221, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (221, 13, 2, 26.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (222, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (222, 29, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (223, 3, 1, 28.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (223, 34, 2, 33.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (224, 26, 4, 118.00, 0.00, 472.00);
INSERT INTO public.detalle_venta VALUES (224, 28, 1, 7.00, 0.00, 7.00);
INSERT INTO public.detalle_venta VALUES (225, 7, 1, 16.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (225, 17, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (225, 33, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (226, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (226, 12, 3, 22.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (227, 16, 4, 24.00, 0.00, 96.00);
INSERT INTO public.detalle_venta VALUES (227, 21, 4, 15.00, 0.00, 60.00);
INSERT INTO public.detalle_venta VALUES (227, 24, 1, 12.00, 0.00, 12.00);
INSERT INTO public.detalle_venta VALUES (227, 30, 4, 4.50, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (228, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (229, 7, 3, 16.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (230, 14, 3, 21.00, 0.00, 63.00);
INSERT INTO public.detalle_venta VALUES (231, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (231, 20, 2, 13.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (232, 3, 1, 28.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (232, 4, 2, 68.00, 0.00, 136.00);
INSERT INTO public.detalle_venta VALUES (233, 1, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (233, 14, 3, 21.00, 0.00, 63.00);
INSERT INTO public.detalle_venta VALUES (233, 28, 3, 7.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (234, 33, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (235, 6, 2, 13.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (235, 16, 4, 24.00, 0.00, 96.00);
INSERT INTO public.detalle_venta VALUES (235, 25, 1, 79.00, 0.00, 79.00);
INSERT INTO public.detalle_venta VALUES (236, 27, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (236, 34, 2, 33.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (237, 15, 4, 46.00, 0.00, 184.00);
INSERT INTO public.detalle_venta VALUES (237, 17, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (238, 9, 4, 18.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (239, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (239, 4, 3, 68.00, 0.00, 204.00);
INSERT INTO public.detalle_venta VALUES (240, 1, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (240, 6, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (241, 5, 1, 12.00, 0.00, 12.00);
INSERT INTO public.detalle_venta VALUES (241, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (242, 8, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (242, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (242, 14, 3, 21.00, 0.00, 63.00);
INSERT INTO public.detalle_venta VALUES (242, 19, 4, 27.00, 0.00, 108.00);
INSERT INTO public.detalle_venta VALUES (243, 10, 2, 35.00, 0.00, 70.00);
INSERT INTO public.detalle_venta VALUES (244, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (244, 29, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (245, 10, 1, 35.00, 0.00, 35.00);
INSERT INTO public.detalle_venta VALUES (245, 16, 2, 24.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (246, 10, 4, 35.00, 0.00, 140.00);
INSERT INTO public.detalle_venta VALUES (246, 16, 1, 24.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (246, 17, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (246, 27, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (247, 13, 3, 26.00, 0.00, 78.00);
INSERT INTO public.detalle_venta VALUES (248, 13, 2, 26.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (248, 33, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (249, 6, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (250, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (251, 6, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (251, 15, 2, 46.00, 0.00, 92.00);
INSERT INTO public.detalle_venta VALUES (251, 28, 1, 7.00, 0.00, 7.00);
INSERT INTO public.detalle_venta VALUES (252, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (252, 19, 4, 27.00, 0.00, 108.00);
INSERT INTO public.detalle_venta VALUES (252, 23, 3, 52.00, 0.00, 156.00);
INSERT INTO public.detalle_venta VALUES (252, 27, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (253, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (253, 15, 1, 46.00, 0.00, 46.00);
INSERT INTO public.detalle_venta VALUES (254, 28, 3, 7.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (254, 29, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (255, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (255, 29, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (255, 32, 4, 8.00, 0.00, 32.00);
INSERT INTO public.detalle_venta VALUES (256, 13, 2, 26.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (257, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (257, 14, 3, 21.00, 0.00, 63.00);
INSERT INTO public.detalle_venta VALUES (257, 26, 1, 118.00, 0.00, 118.00);
INSERT INTO public.detalle_venta VALUES (258, 3, 2, 28.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (259, 1, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (259, 5, 2, 12.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (259, 7, 1, 16.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (259, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (260, 3, 3, 28.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (260, 14, 3, 21.00, 0.00, 63.00);
INSERT INTO public.detalle_venta VALUES (261, 12, 1, 22.00, 0.00, 22.00);
INSERT INTO public.detalle_venta VALUES (262, 8, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (262, 11, 2, 8.50, 0.00, 17.00);
INSERT INTO public.detalle_venta VALUES (262, 14, 3, 21.00, 0.00, 63.00);
INSERT INTO public.detalle_venta VALUES (262, 23, 1, 52.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (263, 9, 2, 18.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (263, 10, 4, 35.00, 0.00, 140.00);
INSERT INTO public.detalle_venta VALUES (263, 11, 1, 8.50, 0.00, 8.50);
INSERT INTO public.detalle_venta VALUES (263, 25, 3, 79.00, 0.00, 237.00);
INSERT INTO public.detalle_venta VALUES (264, 16, 3, 24.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (265, 15, 2, 46.00, 0.00, 92.00);
INSERT INTO public.detalle_venta VALUES (266, 14, 2, 21.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (266, 18, 1, 38.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (267, 1, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (267, 11, 4, 8.50, 0.00, 34.00);
INSERT INTO public.detalle_venta VALUES (268, 13, 1, 26.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (268, 15, 4, 46.00, 0.00, 184.00);
INSERT INTO public.detalle_venta VALUES (268, 21, 4, 15.00, 0.00, 60.00);
INSERT INTO public.detalle_venta VALUES (269, 5, 3, 12.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (269, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (270, 7, 4, 16.00, 0.00, 64.00);
INSERT INTO public.detalle_venta VALUES (270, 8, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (270, 13, 1, 26.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (271, 3, 2, 28.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (271, 5, 2, 12.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (271, 13, 2, 26.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (271, 16, 3, 24.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (272, 6, 2, 13.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (272, 21, 4, 15.00, 0.00, 60.00);
INSERT INTO public.detalle_venta VALUES (273, 11, 2, 8.50, 0.00, 17.00);
INSERT INTO public.detalle_venta VALUES (273, 32, 1, 8.00, 0.00, 8.00);
INSERT INTO public.detalle_venta VALUES (274, 3, 2, 28.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (275, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (275, 21, 1, 15.00, 0.00, 15.00);
INSERT INTO public.detalle_venta VALUES (276, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (276, 8, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (276, 15, 4, 46.00, 0.00, 184.00);
INSERT INTO public.detalle_venta VALUES (276, 26, 2, 118.00, 0.00, 236.00);
INSERT INTO public.detalle_venta VALUES (277, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (278, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (278, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (278, 12, 1, 22.00, 0.00, 22.00);
INSERT INTO public.detalle_venta VALUES (278, 15, 1, 46.00, 0.00, 46.00);
INSERT INTO public.detalle_venta VALUES (279, 12, 4, 22.00, 0.00, 88.00);
INSERT INTO public.detalle_venta VALUES (279, 13, 4, 26.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (279, 21, 4, 15.00, 0.00, 60.00);
INSERT INTO public.detalle_venta VALUES (280, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (281, 8, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (281, 15, 4, 46.00, 0.00, 184.00);
INSERT INTO public.detalle_venta VALUES (281, 31, 4, 98.00, 0.00, 392.00);
INSERT INTO public.detalle_venta VALUES (282, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (283, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (283, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (283, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (283, 31, 3, 98.00, 0.00, 294.00);
INSERT INTO public.detalle_venta VALUES (284, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (284, 4, 1, 68.00, 0.00, 68.00);
INSERT INTO public.detalle_venta VALUES (285, 16, 4, 24.00, 0.00, 96.00);
INSERT INTO public.detalle_venta VALUES (286, 1, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (286, 14, 4, 21.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (286, 16, 1, 24.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (286, 18, 2, 38.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (287, 11, 2, 8.50, 0.00, 17.00);
INSERT INTO public.detalle_venta VALUES (287, 17, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (287, 18, 2, 38.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (287, 23, 3, 52.00, 0.00, 156.00);
INSERT INTO public.detalle_venta VALUES (288, 13, 4, 26.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (289, 16, 3, 24.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (289, 25, 3, 79.00, 0.00, 237.00);
INSERT INTO public.detalle_venta VALUES (289, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (289, 30, 2, 4.50, 0.00, 9.00);
INSERT INTO public.detalle_venta VALUES (290, 26, 1, 118.00, 0.00, 118.00);
INSERT INTO public.detalle_venta VALUES (290, 33, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (291, 8, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (292, 5, 1, 12.00, 0.00, 12.00);
INSERT INTO public.detalle_venta VALUES (292, 9, 4, 18.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (292, 19, 2, 27.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (293, 30, 2, 4.50, 0.00, 9.00);
INSERT INTO public.detalle_venta VALUES (294, 1, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (295, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (295, 16, 1, 24.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (296, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (296, 3, 2, 28.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (296, 5, 1, 12.00, 0.00, 12.00);
INSERT INTO public.detalle_venta VALUES (297, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (297, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (298, 1, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (299, 11, 1, 8.50, 0.00, 8.50);
INSERT INTO public.detalle_venta VALUES (300, 5, 4, 12.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (301, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (301, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (302, 28, 3, 7.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (303, 23, 2, 52.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (304, 22, 1, 69.00, 0.00, 69.00);
INSERT INTO public.detalle_venta VALUES (304, 27, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (305, 32, 4, 8.00, 0.00, 32.00);
INSERT INTO public.detalle_venta VALUES (306, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (306, 16, 3, 24.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (306, 21, 4, 15.00, 0.00, 60.00);
INSERT INTO public.detalle_venta VALUES (307, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (307, 3, 2, 28.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (307, 7, 2, 16.00, 0.00, 32.00);
INSERT INTO public.detalle_venta VALUES (308, 17, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (309, 34, 3, 33.00, 0.00, 99.00);
INSERT INTO public.detalle_venta VALUES (310, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (310, 4, 3, 68.00, 0.00, 204.00);
INSERT INTO public.detalle_venta VALUES (311, 3, 3, 28.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (311, 18, 2, 38.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (311, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (312, 34, 1, 33.00, 0.00, 33.00);
INSERT INTO public.detalle_venta VALUES (313, 15, 3, 46.00, 0.00, 138.00);
INSERT INTO public.detalle_venta VALUES (313, 23, 3, 52.00, 0.00, 156.00);
INSERT INTO public.detalle_venta VALUES (314, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (315, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (315, 19, 1, 27.00, 0.00, 27.00);
INSERT INTO public.detalle_venta VALUES (316, 8, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (317, 6, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (317, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (317, 30, 1, 4.50, 0.00, 4.50);
INSERT INTO public.detalle_venta VALUES (317, 33, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (318, 7, 1, 16.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (318, 21, 3, 15.00, 0.00, 45.00);
INSERT INTO public.detalle_venta VALUES (318, 28, 1, 7.00, 0.00, 7.00);
INSERT INTO public.detalle_venta VALUES (319, 33, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (320, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (320, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (321, 4, 3, 68.00, 0.00, 204.00);
INSERT INTO public.detalle_venta VALUES (321, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (321, 16, 4, 24.00, 0.00, 96.00);
INSERT INTO public.detalle_venta VALUES (321, 30, 4, 4.50, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (322, 9, 2, 18.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (322, 13, 4, 26.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (322, 14, 3, 21.00, 0.00, 63.00);
INSERT INTO public.detalle_venta VALUES (323, 34, 1, 33.00, 0.00, 33.00);
INSERT INTO public.detalle_venta VALUES (324, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (325, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (325, 15, 1, 46.00, 0.00, 46.00);
INSERT INTO public.detalle_venta VALUES (325, 23, 1, 52.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (325, 34, 4, 33.00, 0.00, 132.00);
INSERT INTO public.detalle_venta VALUES (326, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (327, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (327, 10, 1, 35.00, 0.00, 35.00);
INSERT INTO public.detalle_venta VALUES (327, 29, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (328, 23, 2, 52.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (329, 15, 4, 46.00, 0.00, 184.00);
INSERT INTO public.detalle_venta VALUES (329, 17, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (329, 18, 4, 38.00, 0.00, 152.00);
INSERT INTO public.detalle_venta VALUES (329, 20, 4, 13.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (330, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (330, 24, 3, 12.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (330, 26, 2, 118.00, 0.00, 236.00);
INSERT INTO public.detalle_venta VALUES (330, 27, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (331, 10, 4, 35.00, 0.00, 140.00);
INSERT INTO public.detalle_venta VALUES (331, 12, 3, 22.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (331, 22, 1, 69.00, 0.00, 69.00);
INSERT INTO public.detalle_venta VALUES (331, 23, 4, 52.00, 0.00, 208.00);
INSERT INTO public.detalle_venta VALUES (332, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (333, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (333, 10, 1, 35.00, 0.00, 35.00);
INSERT INTO public.detalle_venta VALUES (333, 22, 2, 69.00, 0.00, 138.00);
INSERT INTO public.detalle_venta VALUES (333, 28, 1, 7.00, 0.00, 7.00);
INSERT INTO public.detalle_venta VALUES (334, 4, 4, 68.00, 0.00, 272.00);
INSERT INTO public.detalle_venta VALUES (334, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (335, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (335, 8, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (336, 25, 1, 79.00, 0.00, 79.00);
INSERT INTO public.detalle_venta VALUES (336, 32, 2, 8.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (337, 14, 1, 21.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (338, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (338, 9, 2, 18.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (338, 19, 3, 27.00, 0.00, 81.00);
INSERT INTO public.detalle_venta VALUES (338, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (339, 15, 4, 46.00, 0.00, 184.00);
INSERT INTO public.detalle_venta VALUES (339, 33, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (340, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (340, 10, 2, 35.00, 0.00, 70.00);
INSERT INTO public.detalle_venta VALUES (341, 1, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (341, 7, 4, 16.00, 0.00, 64.00);
INSERT INTO public.detalle_venta VALUES (342, 3, 3, 28.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (342, 12, 2, 22.00, 0.00, 44.00);
INSERT INTO public.detalle_venta VALUES (342, 14, 3, 21.00, 0.00, 63.00);
INSERT INTO public.detalle_venta VALUES (343, 27, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (344, 31, 2, 98.00, 0.00, 196.00);
INSERT INTO public.detalle_venta VALUES (345, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (345, 16, 1, 24.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (345, 18, 1, 38.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (345, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (346, 8, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (346, 9, 2, 18.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (346, 16, 3, 24.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (347, 31, 2, 98.00, 0.00, 196.00);
INSERT INTO public.detalle_venta VALUES (348, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (349, 3, 1, 28.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (349, 9, 4, 18.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (349, 14, 2, 21.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (349, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (350, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (350, 8, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (351, 4, 3, 68.00, 0.00, 204.00);
INSERT INTO public.detalle_venta VALUES (351, 33, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (352, 9, 2, 18.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (352, 12, 2, 22.00, 0.00, 44.00);
INSERT INTO public.detalle_venta VALUES (352, 26, 2, 118.00, 0.00, 236.00);
INSERT INTO public.detalle_venta VALUES (353, 9, 4, 18.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (354, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (354, 9, 2, 18.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (354, 13, 3, 26.00, 0.00, 78.00);
INSERT INTO public.detalle_venta VALUES (354, 18, 2, 38.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (355, 11, 4, 8.50, 0.00, 34.00);
INSERT INTO public.detalle_venta VALUES (355, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (356, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (356, 13, 4, 26.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (357, 16, 1, 24.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (357, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (358, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (358, 14, 3, 21.00, 0.00, 63.00);
INSERT INTO public.detalle_venta VALUES (358, 27, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (359, 3, 2, 28.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (359, 9, 2, 18.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (360, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (360, 4, 3, 68.00, 0.00, 204.00);
INSERT INTO public.detalle_venta VALUES (361, 17, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (362, 8, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (362, 21, 1, 15.00, 0.00, 15.00);
INSERT INTO public.detalle_venta VALUES (363, 11, 2, 8.50, 0.00, 17.00);
INSERT INTO public.detalle_venta VALUES (363, 15, 1, 46.00, 0.00, 46.00);
INSERT INTO public.detalle_venta VALUES (363, 28, 3, 7.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (364, 1, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (364, 6, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (365, 14, 3, 21.00, 0.00, 63.00);
INSERT INTO public.detalle_venta VALUES (366, 1, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (366, 4, 1, 68.00, 0.00, 68.00);
INSERT INTO public.detalle_venta VALUES (366, 12, 1, 22.00, 0.00, 22.00);
INSERT INTO public.detalle_venta VALUES (367, 19, 3, 27.00, 0.00, 81.00);
INSERT INTO public.detalle_venta VALUES (367, 20, 4, 13.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (367, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (368, 7, 1, 16.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (368, 34, 4, 33.00, 0.00, 132.00);
INSERT INTO public.detalle_venta VALUES (369, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (369, 12, 4, 22.00, 0.00, 88.00);
INSERT INTO public.detalle_venta VALUES (369, 25, 3, 79.00, 0.00, 237.00);
INSERT INTO public.detalle_venta VALUES (370, 18, 3, 38.00, 0.00, 114.00);
INSERT INTO public.detalle_venta VALUES (371, 28, 3, 7.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (371, 31, 4, 98.00, 0.00, 392.00);
INSERT INTO public.detalle_venta VALUES (371, 34, 1, 33.00, 0.00, 33.00);
INSERT INTO public.detalle_venta VALUES (372, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (372, 3, 2, 28.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (372, 15, 1, 46.00, 0.00, 46.00);
INSERT INTO public.detalle_venta VALUES (373, 8, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (373, 30, 4, 4.50, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (374, 3, 3, 28.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (374, 34, 4, 33.00, 0.00, 132.00);
INSERT INTO public.detalle_venta VALUES (375, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (375, 12, 1, 22.00, 0.00, 22.00);
INSERT INTO public.detalle_venta VALUES (375, 22, 3, 69.00, 0.00, 207.00);
INSERT INTO public.detalle_venta VALUES (376, 6, 4, 13.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (376, 14, 2, 21.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (376, 18, 3, 38.00, 0.00, 114.00);
INSERT INTO public.detalle_venta VALUES (376, 28, 1, 7.00, 0.00, 7.00);
INSERT INTO public.detalle_venta VALUES (377, 18, 4, 38.00, 0.00, 152.00);
INSERT INTO public.detalle_venta VALUES (378, 4, 4, 68.00, 0.00, 272.00);
INSERT INTO public.detalle_venta VALUES (378, 15, 4, 46.00, 0.00, 184.00);
INSERT INTO public.detalle_venta VALUES (378, 19, 4, 27.00, 0.00, 108.00);
INSERT INTO public.detalle_venta VALUES (378, 34, 1, 33.00, 0.00, 33.00);
INSERT INTO public.detalle_venta VALUES (379, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (379, 14, 1, 21.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (380, 15, 2, 46.00, 0.00, 92.00);
INSERT INTO public.detalle_venta VALUES (380, 31, 2, 98.00, 0.00, 196.00);
INSERT INTO public.detalle_venta VALUES (381, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (382, 14, 1, 21.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (382, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (383, 3, 3, 28.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (384, 22, 1, 69.00, 0.00, 69.00);
INSERT INTO public.detalle_venta VALUES (384, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (385, 16, 2, 24.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (386, 4, 4, 68.00, 0.00, 272.00);
INSERT INTO public.detalle_venta VALUES (386, 6, 4, 13.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (386, 9, 2, 18.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (386, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (387, 23, 3, 52.00, 0.00, 156.00);
INSERT INTO public.detalle_venta VALUES (387, 28, 3, 7.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (388, 23, 2, 52.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (389, 16, 4, 24.00, 0.00, 96.00);
INSERT INTO public.detalle_venta VALUES (390, 30, 3, 4.50, 0.00, 13.50);
INSERT INTO public.detalle_venta VALUES (391, 16, 2, 24.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (391, 20, 2, 13.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (391, 21, 2, 15.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (391, 31, 2, 98.00, 0.00, 196.00);
INSERT INTO public.detalle_venta VALUES (392, 9, 2, 18.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (393, 26, 2, 118.00, 0.00, 236.00);
INSERT INTO public.detalle_venta VALUES (394, 18, 2, 38.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (395, 1, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (395, 23, 3, 52.00, 0.00, 156.00);
INSERT INTO public.detalle_venta VALUES (395, 28, 3, 7.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (396, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (397, 4, 4, 68.00, 0.00, 272.00);
INSERT INTO public.detalle_venta VALUES (397, 25, 4, 79.00, 0.00, 316.00);
INSERT INTO public.detalle_venta VALUES (397, 31, 3, 98.00, 0.00, 294.00);
INSERT INTO public.detalle_venta VALUES (397, 32, 3, 8.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (398, 15, 2, 46.00, 0.00, 92.00);
INSERT INTO public.detalle_venta VALUES (399, 6, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (399, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (400, 6, 1, 13.00, 0.00, 13.00);
INSERT INTO public.detalle_venta VALUES (401, 8, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (401, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (402, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (402, 7, 4, 16.00, 0.00, 64.00);
INSERT INTO public.detalle_venta VALUES (402, 18, 3, 38.00, 0.00, 114.00);
INSERT INTO public.detalle_venta VALUES (402, 28, 3, 7.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (403, 9, 4, 18.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (403, 11, 1, 8.50, 0.00, 8.50);
INSERT INTO public.detalle_venta VALUES (404, 28, 3, 7.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (405, 30, 3, 4.50, 0.00, 13.50);
INSERT INTO public.detalle_venta VALUES (406, 23, 2, 52.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (407, 17, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (407, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (408, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (409, 24, 4, 12.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (409, 26, 1, 118.00, 0.00, 118.00);
INSERT INTO public.detalle_venta VALUES (410, 6, 4, 13.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (411, 4, 3, 68.00, 0.00, 204.00);
INSERT INTO public.detalle_venta VALUES (412, 14, 3, 21.00, 0.00, 63.00);
INSERT INTO public.detalle_venta VALUES (413, 17, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (414, 1, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (414, 9, 2, 18.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (414, 25, 2, 79.00, 0.00, 158.00);
INSERT INTO public.detalle_venta VALUES (414, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (415, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (415, 11, 4, 8.50, 0.00, 34.00);
INSERT INTO public.detalle_venta VALUES (415, 16, 4, 24.00, 0.00, 96.00);
INSERT INTO public.detalle_venta VALUES (415, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (416, 8, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (416, 21, 3, 15.00, 0.00, 45.00);
INSERT INTO public.detalle_venta VALUES (416, 33, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (416, 34, 2, 33.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (417, 12, 4, 22.00, 0.00, 88.00);
INSERT INTO public.detalle_venta VALUES (417, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (418, 3, 2, 28.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (418, 15, 2, 46.00, 0.00, 92.00);
INSERT INTO public.detalle_venta VALUES (419, 12, 3, 22.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (419, 20, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (419, 24, 4, 12.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (419, 28, 3, 7.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (420, 17, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (421, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (422, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (422, 3, 4, 28.00, 0.00, 112.00);
INSERT INTO public.detalle_venta VALUES (422, 4, 2, 68.00, 0.00, 136.00);
INSERT INTO public.detalle_venta VALUES (422, 31, 4, 98.00, 0.00, 392.00);
INSERT INTO public.detalle_venta VALUES (423, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (423, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (423, 11, 2, 8.50, 0.00, 17.00);
INSERT INTO public.detalle_venta VALUES (423, 17, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (424, 9, 2, 18.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (424, 12, 4, 22.00, 0.00, 88.00);
INSERT INTO public.detalle_venta VALUES (424, 16, 2, 24.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (424, 27, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (425, 1, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (425, 16, 2, 24.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (426, 25, 2, 79.00, 0.00, 158.00);
INSERT INTO public.detalle_venta VALUES (426, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (427, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (428, 16, 1, 24.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (428, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (428, 33, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (429, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (429, 33, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (430, 4, 2, 68.00, 0.00, 136.00);
INSERT INTO public.detalle_venta VALUES (430, 21, 2, 15.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (431, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (432, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (432, 7, 1, 16.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (432, 8, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (432, 19, 4, 27.00, 0.00, 108.00);
INSERT INTO public.detalle_venta VALUES (433, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (434, 10, 3, 35.00, 0.00, 105.00);
INSERT INTO public.detalle_venta VALUES (435, 10, 3, 35.00, 0.00, 105.00);
INSERT INTO public.detalle_venta VALUES (436, 26, 4, 118.00, 0.00, 472.00);
INSERT INTO public.detalle_venta VALUES (437, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (437, 19, 2, 27.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (438, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (438, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (439, 8, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (439, 11, 3, 8.50, 0.00, 25.50);
INSERT INTO public.detalle_venta VALUES (440, 6, 2, 13.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (440, 7, 4, 16.00, 0.00, 64.00);
INSERT INTO public.detalle_venta VALUES (441, 18, 1, 38.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (442, 9, 4, 18.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (443, 1, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (443, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (443, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (443, 26, 4, 118.00, 0.00, 472.00);
INSERT INTO public.detalle_venta VALUES (444, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (444, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (445, 9, 4, 18.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (445, 29, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (446, 1, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (446, 12, 2, 22.00, 0.00, 44.00);
INSERT INTO public.detalle_venta VALUES (447, 1, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (447, 7, 3, 16.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (447, 14, 2, 21.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (447, 16, 1, 24.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (448, 8, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (449, 18, 2, 38.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (449, 34, 4, 33.00, 0.00, 132.00);
INSERT INTO public.detalle_venta VALUES (450, 17, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (451, 10, 4, 35.00, 0.00, 140.00);
INSERT INTO public.detalle_venta VALUES (451, 15, 1, 46.00, 0.00, 46.00);
INSERT INTO public.detalle_venta VALUES (452, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (452, 4, 1, 68.00, 0.00, 68.00);
INSERT INTO public.detalle_venta VALUES (452, 15, 4, 46.00, 0.00, 184.00);
INSERT INTO public.detalle_venta VALUES (452, 31, 2, 98.00, 0.00, 196.00);
INSERT INTO public.detalle_venta VALUES (453, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (454, 5, 3, 12.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (454, 15, 3, 46.00, 0.00, 138.00);
INSERT INTO public.detalle_venta VALUES (455, 1, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (455, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (456, 8, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (456, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (456, 14, 1, 21.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (457, 24, 4, 12.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (458, 1, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (458, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (458, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (459, 3, 2, 28.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (459, 16, 4, 24.00, 0.00, 96.00);
INSERT INTO public.detalle_venta VALUES (460, 19, 2, 27.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (460, 25, 3, 79.00, 0.00, 237.00);
INSERT INTO public.detalle_venta VALUES (460, 31, 4, 98.00, 0.00, 392.00);
INSERT INTO public.detalle_venta VALUES (461, 9, 4, 18.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (461, 17, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (461, 30, 2, 4.50, 0.00, 9.00);
INSERT INTO public.detalle_venta VALUES (462, 7, 1, 16.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (463, 18, 3, 38.00, 0.00, 114.00);
INSERT INTO public.detalle_venta VALUES (463, 30, 2, 4.50, 0.00, 9.00);
INSERT INTO public.detalle_venta VALUES (464, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (464, 3, 3, 28.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (465, 16, 2, 24.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (465, 22, 2, 69.00, 0.00, 138.00);
INSERT INTO public.detalle_venta VALUES (466, 21, 2, 15.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (467, 30, 4, 4.50, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (468, 3, 3, 28.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (469, 5, 2, 12.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (470, 11, 3, 8.50, 0.00, 25.50);
INSERT INTO public.detalle_venta VALUES (470, 17, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (470, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (470, 30, 2, 4.50, 0.00, 9.00);
INSERT INTO public.detalle_venta VALUES (471, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (471, 13, 1, 26.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (471, 15, 2, 46.00, 0.00, 92.00);
INSERT INTO public.detalle_venta VALUES (471, 20, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (472, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (472, 5, 3, 12.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (472, 14, 3, 21.00, 0.00, 63.00);
INSERT INTO public.detalle_venta VALUES (472, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (473, 16, 2, 24.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (474, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (474, 17, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (474, 24, 2, 12.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (475, 19, 2, 27.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (476, 10, 4, 35.00, 0.00, 140.00);
INSERT INTO public.detalle_venta VALUES (476, 16, 1, 24.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (477, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (477, 9, 4, 18.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (478, 28, 1, 7.00, 0.00, 7.00);
INSERT INTO public.detalle_venta VALUES (478, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (478, 30, 3, 4.50, 0.00, 13.50);
INSERT INTO public.detalle_venta VALUES (479, 15, 3, 46.00, 0.00, 138.00);
INSERT INTO public.detalle_venta VALUES (480, 7, 2, 16.00, 0.00, 32.00);
INSERT INTO public.detalle_venta VALUES (481, 8, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (482, 11, 3, 8.50, 0.00, 25.50);
INSERT INTO public.detalle_venta VALUES (482, 12, 3, 22.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (483, 10, 4, 35.00, 0.00, 140.00);
INSERT INTO public.detalle_venta VALUES (483, 15, 3, 46.00, 0.00, 138.00);
INSERT INTO public.detalle_venta VALUES (484, 17, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (484, 18, 2, 38.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (485, 3, 3, 28.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (485, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (485, 14, 4, 21.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (485, 18, 3, 38.00, 0.00, 114.00);
INSERT INTO public.detalle_venta VALUES (486, 5, 4, 12.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (486, 12, 4, 22.00, 0.00, 88.00);
INSERT INTO public.detalle_venta VALUES (487, 1, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (487, 14, 4, 21.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (487, 15, 4, 46.00, 0.00, 184.00);
INSERT INTO public.detalle_venta VALUES (487, 17, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (488, 4, 4, 68.00, 0.00, 272.00);
INSERT INTO public.detalle_venta VALUES (488, 11, 4, 8.50, 0.00, 34.00);
INSERT INTO public.detalle_venta VALUES (488, 20, 4, 13.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (488, 32, 2, 8.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (489, 6, 2, 13.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (489, 7, 4, 16.00, 0.00, 64.00);
INSERT INTO public.detalle_venta VALUES (490, 3, 4, 28.00, 0.00, 112.00);
INSERT INTO public.detalle_venta VALUES (491, 1, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (491, 5, 4, 12.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (491, 9, 2, 18.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (491, 15, 2, 46.00, 0.00, 92.00);
INSERT INTO public.detalle_venta VALUES (492, 18, 3, 38.00, 0.00, 114.00);
INSERT INTO public.detalle_venta VALUES (492, 31, 4, 98.00, 0.00, 392.00);
INSERT INTO public.detalle_venta VALUES (493, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (493, 3, 1, 28.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (493, 25, 2, 79.00, 0.00, 158.00);
INSERT INTO public.detalle_venta VALUES (493, 32, 1, 8.00, 0.00, 8.00);
INSERT INTO public.detalle_venta VALUES (494, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (494, 3, 2, 28.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (495, 7, 1, 16.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (495, 25, 4, 79.00, 0.00, 316.00);
INSERT INTO public.detalle_venta VALUES (495, 28, 3, 7.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (495, 33, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (496, 11, 4, 8.50, 0.00, 34.00);
INSERT INTO public.detalle_venta VALUES (497, 1, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (497, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (497, 10, 1, 35.00, 0.00, 35.00);
INSERT INTO public.detalle_venta VALUES (497, 21, 3, 15.00, 0.00, 45.00);
INSERT INTO public.detalle_venta VALUES (498, 10, 1, 35.00, 0.00, 35.00);
INSERT INTO public.detalle_venta VALUES (498, 24, 2, 12.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (498, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (498, 34, 2, 33.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (499, 16, 4, 24.00, 0.00, 96.00);
INSERT INTO public.detalle_venta VALUES (500, 3, 1, 28.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (500, 17, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (501, 4, 1, 68.00, 0.00, 68.00);
INSERT INTO public.detalle_venta VALUES (501, 11, 3, 8.50, 0.00, 25.50);
INSERT INTO public.detalle_venta VALUES (501, 15, 2, 46.00, 0.00, 92.00);
INSERT INTO public.detalle_venta VALUES (502, 22, 1, 69.00, 0.00, 69.00);
INSERT INTO public.detalle_venta VALUES (503, 1, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (503, 23, 3, 52.00, 0.00, 156.00);
INSERT INTO public.detalle_venta VALUES (504, 26, 2, 118.00, 0.00, 236.00);
INSERT INTO public.detalle_venta VALUES (505, 1, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (505, 20, 1, 13.00, 0.00, 13.00);
INSERT INTO public.detalle_venta VALUES (506, 1, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (506, 4, 1, 68.00, 0.00, 68.00);
INSERT INTO public.detalle_venta VALUES (507, 5, 4, 12.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (507, 25, 4, 79.00, 0.00, 316.00);
INSERT INTO public.detalle_venta VALUES (507, 30, 4, 4.50, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (508, 33, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (509, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (509, 3, 3, 28.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (509, 19, 4, 27.00, 0.00, 108.00);
INSERT INTO public.detalle_venta VALUES (509, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (510, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (510, 26, 3, 118.00, 0.00, 354.00);
INSERT INTO public.detalle_venta VALUES (510, 27, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (511, 14, 1, 21.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (512, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (513, 12, 1, 22.00, 0.00, 22.00);
INSERT INTO public.detalle_venta VALUES (514, 16, 1, 24.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (515, 3, 2, 28.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (515, 25, 4, 79.00, 0.00, 316.00);
INSERT INTO public.detalle_venta VALUES (515, 33, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (516, 7, 3, 16.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (516, 9, 4, 18.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (516, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (516, 30, 4, 4.50, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (517, 28, 3, 7.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (518, 1, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (518, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (518, 28, 1, 7.00, 0.00, 7.00);
INSERT INTO public.detalle_venta VALUES (518, 32, 1, 8.00, 0.00, 8.00);
INSERT INTO public.detalle_venta VALUES (519, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (519, 5, 3, 12.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (520, 4, 3, 68.00, 0.00, 204.00);
INSERT INTO public.detalle_venta VALUES (521, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (521, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (522, 7, 1, 16.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (523, 11, 4, 8.50, 0.00, 34.00);
INSERT INTO public.detalle_venta VALUES (523, 24, 3, 12.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (524, 13, 1, 26.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (525, 10, 3, 35.00, 0.00, 105.00);
INSERT INTO public.detalle_venta VALUES (525, 11, 3, 8.50, 0.00, 25.50);
INSERT INTO public.detalle_venta VALUES (526, 9, 2, 18.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (526, 15, 4, 46.00, 0.00, 184.00);
INSERT INTO public.detalle_venta VALUES (526, 18, 3, 38.00, 0.00, 114.00);
INSERT INTO public.detalle_venta VALUES (526, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (527, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (528, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (529, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (530, 12, 3, 22.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (530, 20, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (530, 23, 4, 52.00, 0.00, 208.00);
INSERT INTO public.detalle_venta VALUES (530, 30, 1, 4.50, 0.00, 4.50);
INSERT INTO public.detalle_venta VALUES (531, 14, 3, 21.00, 0.00, 63.00);
INSERT INTO public.detalle_venta VALUES (532, 20, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (532, 23, 4, 52.00, 0.00, 208.00);
INSERT INTO public.detalle_venta VALUES (532, 29, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (533, 15, 3, 46.00, 0.00, 138.00);
INSERT INTO public.detalle_venta VALUES (534, 10, 4, 35.00, 0.00, 140.00);
INSERT INTO public.detalle_venta VALUES (535, 8, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (535, 12, 2, 22.00, 0.00, 44.00);
INSERT INTO public.detalle_venta VALUES (535, 25, 1, 79.00, 0.00, 79.00);
INSERT INTO public.detalle_venta VALUES (536, 28, 1, 7.00, 0.00, 7.00);
INSERT INTO public.detalle_venta VALUES (537, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (537, 16, 3, 24.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (538, 14, 1, 21.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (538, 24, 2, 12.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (538, 33, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (538, 34, 1, 33.00, 0.00, 33.00);
INSERT INTO public.detalle_venta VALUES (539, 6, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (539, 12, 3, 22.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (539, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (539, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (540, 21, 3, 15.00, 0.00, 45.00);
INSERT INTO public.detalle_venta VALUES (540, 34, 3, 33.00, 0.00, 99.00);
INSERT INTO public.detalle_venta VALUES (541, 17, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (541, 23, 3, 52.00, 0.00, 156.00);
INSERT INTO public.detalle_venta VALUES (542, 25, 3, 79.00, 0.00, 237.00);
INSERT INTO public.detalle_venta VALUES (542, 29, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (543, 4, 1, 68.00, 0.00, 68.00);
INSERT INTO public.detalle_venta VALUES (543, 12, 2, 22.00, 0.00, 44.00);
INSERT INTO public.detalle_venta VALUES (543, 17, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (544, 10, 4, 35.00, 0.00, 140.00);
INSERT INTO public.detalle_venta VALUES (545, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (545, 16, 1, 24.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (545, 17, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (545, 28, 3, 7.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (546, 1, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (546, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (546, 31, 3, 98.00, 0.00, 294.00);
INSERT INTO public.detalle_venta VALUES (546, 33, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (547, 9, 2, 18.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (548, 22, 3, 69.00, 0.00, 207.00);
INSERT INTO public.detalle_venta VALUES (549, 10, 2, 35.00, 0.00, 70.00);
INSERT INTO public.detalle_venta VALUES (550, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (551, 23, 2, 52.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (552, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (552, 22, 3, 69.00, 0.00, 207.00);
INSERT INTO public.detalle_venta VALUES (553, 7, 3, 16.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (553, 13, 3, 26.00, 0.00, 78.00);
INSERT INTO public.detalle_venta VALUES (553, 24, 4, 12.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (554, 14, 2, 21.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (554, 21, 1, 15.00, 0.00, 15.00);
INSERT INTO public.detalle_venta VALUES (554, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (555, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (556, 34, 3, 33.00, 0.00, 99.00);
INSERT INTO public.detalle_venta VALUES (557, 14, 3, 21.00, 0.00, 63.00);
INSERT INTO public.detalle_venta VALUES (558, 3, 3, 28.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (558, 20, 1, 13.00, 0.00, 13.00);
INSERT INTO public.detalle_venta VALUES (558, 32, 2, 8.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (559, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (559, 7, 1, 16.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (559, 19, 3, 27.00, 0.00, 81.00);
INSERT INTO public.detalle_venta VALUES (559, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (560, 1, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (560, 27, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (561, 7, 4, 16.00, 0.00, 64.00);
INSERT INTO public.detalle_venta VALUES (561, 20, 2, 13.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (561, 25, 2, 79.00, 0.00, 158.00);
INSERT INTO public.detalle_venta VALUES (561, 28, 1, 7.00, 0.00, 7.00);
INSERT INTO public.detalle_venta VALUES (562, 14, 3, 21.00, 0.00, 63.00);
INSERT INTO public.detalle_venta VALUES (563, 14, 4, 21.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (564, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (564, 19, 3, 27.00, 0.00, 81.00);
INSERT INTO public.detalle_venta VALUES (564, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (565, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (565, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (565, 30, 2, 4.50, 0.00, 9.00);
INSERT INTO public.detalle_venta VALUES (566, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (566, 20, 2, 13.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (567, 11, 1, 8.50, 0.00, 8.50);
INSERT INTO public.detalle_venta VALUES (567, 30, 3, 4.50, 0.00, 13.50);
INSERT INTO public.detalle_venta VALUES (568, 31, 4, 98.00, 0.00, 392.00);
INSERT INTO public.detalle_venta VALUES (569, 24, 1, 12.00, 0.00, 12.00);
INSERT INTO public.detalle_venta VALUES (570, 17, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (570, 34, 3, 33.00, 0.00, 99.00);
INSERT INTO public.detalle_venta VALUES (571, 1, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (571, 13, 3, 26.00, 0.00, 78.00);
INSERT INTO public.detalle_venta VALUES (571, 24, 1, 12.00, 0.00, 12.00);
INSERT INTO public.detalle_venta VALUES (571, 33, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (572, 7, 2, 16.00, 0.00, 32.00);
INSERT INTO public.detalle_venta VALUES (572, 31, 2, 98.00, 0.00, 196.00);
INSERT INTO public.detalle_venta VALUES (572, 32, 3, 8.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (573, 19, 1, 27.00, 0.00, 27.00);
INSERT INTO public.detalle_venta VALUES (573, 23, 1, 52.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (574, 18, 1, 38.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (574, 23, 3, 52.00, 0.00, 156.00);
INSERT INTO public.detalle_venta VALUES (575, 32, 3, 8.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (576, 6, 2, 13.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (576, 7, 2, 16.00, 0.00, 32.00);
INSERT INTO public.detalle_venta VALUES (576, 8, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (576, 13, 3, 26.00, 0.00, 78.00);
INSERT INTO public.detalle_venta VALUES (577, 20, 4, 13.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (578, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (579, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (579, 8, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (579, 12, 1, 22.00, 0.00, 22.00);
INSERT INTO public.detalle_venta VALUES (579, 15, 1, 46.00, 0.00, 46.00);
INSERT INTO public.detalle_venta VALUES (580, 4, 1, 68.00, 0.00, 68.00);
INSERT INTO public.detalle_venta VALUES (580, 27, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (580, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (581, 3, 1, 28.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (581, 16, 3, 24.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (582, 10, 3, 35.00, 0.00, 105.00);
INSERT INTO public.detalle_venta VALUES (582, 19, 3, 27.00, 0.00, 81.00);
INSERT INTO public.detalle_venta VALUES (582, 25, 3, 79.00, 0.00, 237.00);
INSERT INTO public.detalle_venta VALUES (583, 23, 4, 52.00, 0.00, 208.00);
INSERT INTO public.detalle_venta VALUES (584, 32, 2, 8.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (585, 15, 2, 46.00, 0.00, 92.00);
INSERT INTO public.detalle_venta VALUES (585, 21, 4, 15.00, 0.00, 60.00);
INSERT INTO public.detalle_venta VALUES (585, 23, 4, 52.00, 0.00, 208.00);
INSERT INTO public.detalle_venta VALUES (585, 25, 1, 79.00, 0.00, 79.00);
INSERT INTO public.detalle_venta VALUES (586, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (587, 18, 2, 38.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (588, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (588, 20, 4, 13.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (589, 25, 3, 79.00, 0.00, 237.00);
INSERT INTO public.detalle_venta VALUES (590, 7, 4, 16.00, 0.00, 64.00);
INSERT INTO public.detalle_venta VALUES (590, 13, 4, 26.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (591, 10, 1, 35.00, 0.00, 35.00);
INSERT INTO public.detalle_venta VALUES (591, 13, 3, 26.00, 0.00, 78.00);
INSERT INTO public.detalle_venta VALUES (592, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (593, 33, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (594, 27, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (594, 33, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (595, 15, 4, 46.00, 0.00, 184.00);
INSERT INTO public.detalle_venta VALUES (595, 19, 2, 27.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (596, 4, 2, 68.00, 0.00, 136.00);
INSERT INTO public.detalle_venta VALUES (596, 11, 2, 8.50, 0.00, 17.00);
INSERT INTO public.detalle_venta VALUES (596, 17, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (596, 25, 3, 79.00, 0.00, 237.00);
INSERT INTO public.detalle_venta VALUES (597, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (597, 7, 2, 16.00, 0.00, 32.00);
INSERT INTO public.detalle_venta VALUES (598, 6, 2, 13.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (598, 34, 3, 33.00, 0.00, 99.00);
INSERT INTO public.detalle_venta VALUES (599, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (599, 14, 2, 21.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (599, 28, 1, 7.00, 0.00, 7.00);
INSERT INTO public.detalle_venta VALUES (599, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (600, 10, 4, 35.00, 0.00, 140.00);
INSERT INTO public.detalle_venta VALUES (600, 13, 3, 26.00, 0.00, 78.00);
INSERT INTO public.detalle_venta VALUES (601, 1, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (601, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (602, 6, 4, 13.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (602, 11, 2, 8.50, 0.00, 17.00);
INSERT INTO public.detalle_venta VALUES (602, 14, 1, 21.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (603, 26, 1, 118.00, 0.00, 118.00);
INSERT INTO public.detalle_venta VALUES (603, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (604, 4, 3, 68.00, 0.00, 204.00);
INSERT INTO public.detalle_venta VALUES (604, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (604, 21, 2, 15.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (605, 1, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (605, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (606, 1, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (606, 3, 2, 28.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (606, 8, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (606, 23, 3, 52.00, 0.00, 156.00);
INSERT INTO public.detalle_venta VALUES (607, 7, 3, 16.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (607, 22, 2, 69.00, 0.00, 138.00);
INSERT INTO public.detalle_venta VALUES (608, 3, 1, 28.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (608, 14, 3, 21.00, 0.00, 63.00);
INSERT INTO public.detalle_venta VALUES (608, 24, 3, 12.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (608, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (609, 28, 3, 7.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (609, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (610, 21, 1, 15.00, 0.00, 15.00);
INSERT INTO public.detalle_venta VALUES (611, 1, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (611, 18, 3, 38.00, 0.00, 114.00);
INSERT INTO public.detalle_venta VALUES (612, 6, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (612, 32, 3, 8.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (613, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (613, 15, 2, 46.00, 0.00, 92.00);
INSERT INTO public.detalle_venta VALUES (613, 19, 3, 27.00, 0.00, 81.00);
INSERT INTO public.detalle_venta VALUES (613, 24, 1, 12.00, 0.00, 12.00);
INSERT INTO public.detalle_venta VALUES (614, 10, 4, 35.00, 0.00, 140.00);
INSERT INTO public.detalle_venta VALUES (614, 11, 2, 8.50, 0.00, 17.00);
INSERT INTO public.detalle_venta VALUES (614, 29, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (614, 34, 4, 33.00, 0.00, 132.00);
INSERT INTO public.detalle_venta VALUES (615, 34, 2, 33.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (616, 19, 2, 27.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (617, 6, 1, 13.00, 0.00, 13.00);
INSERT INTO public.detalle_venta VALUES (617, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (617, 11, 2, 8.50, 0.00, 17.00);
INSERT INTO public.detalle_venta VALUES (617, 34, 2, 33.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (618, 16, 4, 24.00, 0.00, 96.00);
INSERT INTO public.detalle_venta VALUES (618, 27, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (618, 33, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (619, 27, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (619, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (620, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (621, 20, 1, 13.00, 0.00, 13.00);
INSERT INTO public.detalle_venta VALUES (621, 27, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (621, 33, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (622, 25, 1, 79.00, 0.00, 79.00);
INSERT INTO public.detalle_venta VALUES (622, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (623, 10, 1, 35.00, 0.00, 35.00);
INSERT INTO public.detalle_venta VALUES (623, 32, 2, 8.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (623, 33, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (624, 9, 2, 18.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (624, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (625, 22, 1, 69.00, 0.00, 69.00);
INSERT INTO public.detalle_venta VALUES (626, 5, 2, 12.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (626, 10, 2, 35.00, 0.00, 70.00);
INSERT INTO public.detalle_venta VALUES (627, 23, 4, 52.00, 0.00, 208.00);
INSERT INTO public.detalle_venta VALUES (628, 14, 2, 21.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (629, 13, 1, 26.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (629, 28, 3, 7.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (630, 7, 4, 16.00, 0.00, 64.00);
INSERT INTO public.detalle_venta VALUES (631, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (632, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (632, 17, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (632, 19, 3, 27.00, 0.00, 81.00);
INSERT INTO public.detalle_venta VALUES (633, 28, 3, 7.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (633, 34, 1, 33.00, 0.00, 33.00);
INSERT INTO public.detalle_venta VALUES (634, 5, 1, 12.00, 0.00, 12.00);
INSERT INTO public.detalle_venta VALUES (634, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (634, 32, 3, 8.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (635, 16, 2, 24.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (636, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (636, 10, 4, 35.00, 0.00, 140.00);
INSERT INTO public.detalle_venta VALUES (636, 14, 2, 21.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (636, 30, 2, 4.50, 0.00, 9.00);
INSERT INTO public.detalle_venta VALUES (637, 7, 3, 16.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (638, 6, 1, 13.00, 0.00, 13.00);
INSERT INTO public.detalle_venta VALUES (638, 13, 1, 26.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (638, 18, 4, 38.00, 0.00, 152.00);
INSERT INTO public.detalle_venta VALUES (639, 8, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (640, 6, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (640, 13, 1, 26.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (641, 12, 1, 22.00, 0.00, 22.00);
INSERT INTO public.detalle_venta VALUES (642, 7, 3, 16.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (642, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (643, 4, 2, 68.00, 0.00, 136.00);
INSERT INTO public.detalle_venta VALUES (643, 10, 3, 35.00, 0.00, 105.00);
INSERT INTO public.detalle_venta VALUES (643, 27, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (644, 10, 4, 35.00, 0.00, 140.00);
INSERT INTO public.detalle_venta VALUES (644, 21, 2, 15.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (645, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (645, 12, 4, 22.00, 0.00, 88.00);
INSERT INTO public.detalle_venta VALUES (645, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (646, 33, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (647, 3, 1, 28.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (647, 13, 3, 26.00, 0.00, 78.00);
INSERT INTO public.detalle_venta VALUES (647, 26, 3, 118.00, 0.00, 354.00);
INSERT INTO public.detalle_venta VALUES (648, 12, 4, 22.00, 0.00, 88.00);
INSERT INTO public.detalle_venta VALUES (648, 16, 1, 24.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (649, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (649, 32, 1, 8.00, 0.00, 8.00);
INSERT INTO public.detalle_venta VALUES (650, 5, 1, 12.00, 0.00, 12.00);
INSERT INTO public.detalle_venta VALUES (650, 18, 4, 38.00, 0.00, 152.00);
INSERT INTO public.detalle_venta VALUES (651, 13, 4, 26.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (652, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (652, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (653, 4, 2, 68.00, 0.00, 136.00);
INSERT INTO public.detalle_venta VALUES (653, 15, 1, 46.00, 0.00, 46.00);
INSERT INTO public.detalle_venta VALUES (654, 4, 2, 68.00, 0.00, 136.00);
INSERT INTO public.detalle_venta VALUES (655, 17, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (656, 4, 4, 68.00, 0.00, 272.00);
INSERT INTO public.detalle_venta VALUES (656, 12, 4, 22.00, 0.00, 88.00);
INSERT INTO public.detalle_venta VALUES (656, 21, 2, 15.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (656, 34, 2, 33.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (657, 29, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (658, 6, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (659, 25, 2, 79.00, 0.00, 158.00);
INSERT INTO public.detalle_venta VALUES (660, 1, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (660, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (661, 9, 2, 18.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (661, 14, 1, 21.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (662, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (662, 14, 3, 21.00, 0.00, 63.00);
INSERT INTO public.detalle_venta VALUES (662, 17, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (662, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (663, 15, 3, 46.00, 0.00, 138.00);
INSERT INTO public.detalle_venta VALUES (663, 32, 1, 8.00, 0.00, 8.00);
INSERT INTO public.detalle_venta VALUES (664, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (664, 13, 4, 26.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (665, 9, 4, 18.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (665, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (666, 30, 3, 4.50, 0.00, 13.50);
INSERT INTO public.detalle_venta VALUES (667, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (667, 16, 3, 24.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (667, 18, 3, 38.00, 0.00, 114.00);
INSERT INTO public.detalle_venta VALUES (668, 7, 4, 16.00, 0.00, 64.00);
INSERT INTO public.detalle_venta VALUES (668, 9, 2, 18.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (668, 26, 3, 118.00, 0.00, 354.00);
INSERT INTO public.detalle_venta VALUES (668, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (669, 22, 4, 69.00, 0.00, 276.00);
INSERT INTO public.detalle_venta VALUES (670, 1, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (670, 4, 4, 68.00, 0.00, 272.00);
INSERT INTO public.detalle_venta VALUES (671, 4, 3, 68.00, 0.00, 204.00);
INSERT INTO public.detalle_venta VALUES (671, 7, 2, 16.00, 0.00, 32.00);
INSERT INTO public.detalle_venta VALUES (671, 8, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (671, 25, 2, 79.00, 0.00, 158.00);
INSERT INTO public.detalle_venta VALUES (672, 33, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (673, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (673, 4, 4, 68.00, 0.00, 272.00);
INSERT INTO public.detalle_venta VALUES (673, 9, 4, 18.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (674, 6, 1, 13.00, 0.00, 13.00);
INSERT INTO public.detalle_venta VALUES (674, 26, 3, 118.00, 0.00, 354.00);
INSERT INTO public.detalle_venta VALUES (675, 3, 2, 28.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (675, 6, 4, 13.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (675, 7, 4, 16.00, 0.00, 64.00);
INSERT INTO public.detalle_venta VALUES (675, 11, 4, 8.50, 0.00, 34.00);
INSERT INTO public.detalle_venta VALUES (676, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (676, 3, 4, 28.00, 0.00, 112.00);
INSERT INTO public.detalle_venta VALUES (676, 4, 1, 68.00, 0.00, 68.00);
INSERT INTO public.detalle_venta VALUES (676, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (677, 8, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (677, 16, 2, 24.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (678, 13, 2, 26.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (678, 22, 1, 69.00, 0.00, 69.00);
INSERT INTO public.detalle_venta VALUES (678, 34, 3, 33.00, 0.00, 99.00);
INSERT INTO public.detalle_venta VALUES (679, 8, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (680, 8, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (681, 10, 2, 35.00, 0.00, 70.00);
INSERT INTO public.detalle_venta VALUES (682, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (683, 9, 4, 18.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (684, 12, 2, 22.00, 0.00, 44.00);
INSERT INTO public.detalle_venta VALUES (685, 8, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (685, 24, 3, 12.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (686, 4, 4, 68.00, 0.00, 272.00);
INSERT INTO public.detalle_venta VALUES (686, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (687, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (687, 3, 4, 28.00, 0.00, 112.00);
INSERT INTO public.detalle_venta VALUES (687, 5, 1, 12.00, 0.00, 12.00);
INSERT INTO public.detalle_venta VALUES (687, 18, 4, 38.00, 0.00, 152.00);
INSERT INTO public.detalle_venta VALUES (688, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (689, 1, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (689, 6, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (689, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (689, 15, 2, 46.00, 0.00, 92.00);
INSERT INTO public.detalle_venta VALUES (690, 9, 4, 18.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (690, 12, 2, 22.00, 0.00, 44.00);
INSERT INTO public.detalle_venta VALUES (690, 20, 1, 13.00, 0.00, 13.00);
INSERT INTO public.detalle_venta VALUES (690, 22, 2, 69.00, 0.00, 138.00);
INSERT INTO public.detalle_venta VALUES (691, 1, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (691, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (692, 15, 4, 46.00, 0.00, 184.00);
INSERT INTO public.detalle_venta VALUES (692, 18, 4, 38.00, 0.00, 152.00);
INSERT INTO public.detalle_venta VALUES (693, 27, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (694, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (694, 16, 4, 24.00, 0.00, 96.00);
INSERT INTO public.detalle_venta VALUES (694, 27, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (694, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (695, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (696, 24, 4, 12.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (697, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (697, 14, 2, 21.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (697, 23, 4, 52.00, 0.00, 208.00);
INSERT INTO public.detalle_venta VALUES (697, 33, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (698, 10, 2, 35.00, 0.00, 70.00);
INSERT INTO public.detalle_venta VALUES (698, 22, 2, 69.00, 0.00, 138.00);
INSERT INTO public.detalle_venta VALUES (698, 23, 4, 52.00, 0.00, 208.00);
INSERT INTO public.detalle_venta VALUES (698, 27, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (699, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (699, 6, 4, 13.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (699, 12, 3, 22.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (700, 5, 1, 12.00, 0.00, 12.00);
INSERT INTO public.detalle_venta VALUES (700, 21, 3, 15.00, 0.00, 45.00);
INSERT INTO public.detalle_venta VALUES (701, 1, 4, 10.00, 6.00, 34.00);
INSERT INTO public.detalle_venta VALUES (701, 4, 1, 68.00, 0.00, 68.00);
INSERT INTO public.detalle_venta VALUES (701, 5, 3, 12.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (701, 30, 1, 4.50, 0.00, 4.50);
INSERT INTO public.detalle_venta VALUES (702, 3, 3, 28.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (702, 18, 4, 38.00, 0.00, 152.00);
INSERT INTO public.detalle_venta VALUES (703, 9, 3, 18.00, 8.10, 45.90);
INSERT INTO public.detalle_venta VALUES (703, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (704, 6, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (704, 15, 4, 46.00, 0.00, 184.00);
INSERT INTO public.detalle_venta VALUES (705, 5, 2, 12.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (705, 9, 3, 18.00, 8.10, 45.90);
INSERT INTO public.detalle_venta VALUES (705, 10, 3, 35.00, 0.00, 105.00);
INSERT INTO public.detalle_venta VALUES (706, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (706, 8, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (706, 16, 4, 24.00, 0.00, 96.00);
INSERT INTO public.detalle_venta VALUES (706, 24, 1, 12.00, 0.00, 12.00);
INSERT INTO public.detalle_venta VALUES (707, 1, 4, 10.00, 6.00, 34.00);
INSERT INTO public.detalle_venta VALUES (707, 7, 4, 16.00, 0.00, 64.00);
INSERT INTO public.detalle_venta VALUES (707, 10, 1, 35.00, 0.00, 35.00);
INSERT INTO public.detalle_venta VALUES (707, 12, 3, 22.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (708, 10, 2, 35.00, 0.00, 70.00);
INSERT INTO public.detalle_venta VALUES (708, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (708, 31, 4, 98.00, 0.00, 392.00);
INSERT INTO public.detalle_venta VALUES (708, 34, 4, 33.00, 0.00, 132.00);
INSERT INTO public.detalle_venta VALUES (709, 20, 4, 13.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (710, 28, 1, 7.00, 0.00, 7.00);
INSERT INTO public.detalle_venta VALUES (711, 10, 3, 35.00, 0.00, 105.00);
INSERT INTO public.detalle_venta VALUES (712, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (712, 9, 2, 18.00, 5.40, 30.60);
INSERT INTO public.detalle_venta VALUES (712, 10, 1, 35.00, 0.00, 35.00);
INSERT INTO public.detalle_venta VALUES (712, 26, 4, 118.00, 0.00, 472.00);
INSERT INTO public.detalle_venta VALUES (713, 15, 4, 46.00, 0.00, 184.00);
INSERT INTO public.detalle_venta VALUES (713, 17, 2, 19.00, 5.70, 32.30);
INSERT INTO public.detalle_venta VALUES (714, 1, 1, 10.00, 1.50, 8.50);
INSERT INTO public.detalle_venta VALUES (714, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (715, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (715, 3, 3, 28.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (715, 4, 2, 68.00, 0.00, 136.00);
INSERT INTO public.detalle_venta VALUES (715, 9, 4, 18.00, 10.80, 61.20);
INSERT INTO public.detalle_venta VALUES (716, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (716, 5, 3, 12.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (716, 6, 2, 13.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (716, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (717, 9, 2, 18.00, 5.40, 30.60);
INSERT INTO public.detalle_venta VALUES (717, 16, 4, 24.00, 0.00, 96.00);
INSERT INTO public.detalle_venta VALUES (718, 6, 1, 13.00, 0.00, 13.00);
INSERT INTO public.detalle_venta VALUES (719, 4, 2, 68.00, 0.00, 136.00);
INSERT INTO public.detalle_venta VALUES (719, 11, 2, 8.50, 0.00, 17.00);
INSERT INTO public.detalle_venta VALUES (719, 17, 3, 19.00, 8.55, 48.45);
INSERT INTO public.detalle_venta VALUES (719, 29, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (720, 10, 2, 35.00, 0.00, 70.00);
INSERT INTO public.detalle_venta VALUES (721, 11, 4, 8.50, 0.00, 34.00);
INSERT INTO public.detalle_venta VALUES (721, 24, 4, 12.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (721, 33, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (722, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (723, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (724, 4, 2, 68.00, 0.00, 136.00);
INSERT INTO public.detalle_venta VALUES (725, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (726, 12, 1, 22.00, 0.00, 22.00);
INSERT INTO public.detalle_venta VALUES (727, 26, 2, 118.00, 0.00, 236.00);
INSERT INTO public.detalle_venta VALUES (728, 6, 1, 13.00, 0.00, 13.00);
INSERT INTO public.detalle_venta VALUES (728, 20, 2, 13.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (728, 21, 2, 15.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (728, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (729, 14, 3, 21.00, 0.00, 63.00);
INSERT INTO public.detalle_venta VALUES (730, 4, 4, 68.00, 0.00, 272.00);
INSERT INTO public.detalle_venta VALUES (731, 1, 3, 10.00, 4.50, 25.50);
INSERT INTO public.detalle_venta VALUES (732, 9, 2, 18.00, 5.40, 30.60);
INSERT INTO public.detalle_venta VALUES (732, 34, 2, 33.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (733, 1, 1, 10.00, 1.50, 8.50);
INSERT INTO public.detalle_venta VALUES (733, 8, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (733, 9, 2, 18.00, 5.40, 30.60);
INSERT INTO public.detalle_venta VALUES (733, 18, 4, 38.00, 0.00, 152.00);
INSERT INTO public.detalle_venta VALUES (734, 18, 2, 38.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (735, 4, 4, 68.00, 0.00, 272.00);
INSERT INTO public.detalle_venta VALUES (735, 9, 4, 18.00, 10.80, 61.20);
INSERT INTO public.detalle_venta VALUES (735, 21, 4, 15.00, 0.00, 60.00);
INSERT INTO public.detalle_venta VALUES (736, 3, 4, 28.00, 0.00, 112.00);
INSERT INTO public.detalle_venta VALUES (736, 12, 4, 22.00, 0.00, 88.00);
INSERT INTO public.detalle_venta VALUES (736, 18, 2, 38.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (736, 21, 1, 15.00, 0.00, 15.00);
INSERT INTO public.detalle_venta VALUES (737, 8, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (737, 15, 2, 46.00, 0.00, 92.00);
INSERT INTO public.detalle_venta VALUES (737, 16, 3, 24.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (737, 27, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (738, 16, 3, 24.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (738, 19, 1, 27.00, 0.00, 27.00);
INSERT INTO public.detalle_venta VALUES (738, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (738, 32, 1, 8.00, 0.00, 8.00);
INSERT INTO public.detalle_venta VALUES (739, 12, 3, 22.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (740, 5, 3, 12.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (740, 16, 3, 24.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (740, 28, 3, 7.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (741, 3, 2, 28.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (742, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (742, 9, 2, 18.00, 5.40, 30.60);
INSERT INTO public.detalle_venta VALUES (743, 1, 2, 10.00, 3.00, 17.00);
INSERT INTO public.detalle_venta VALUES (743, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (743, 34, 3, 33.00, 0.00, 99.00);
INSERT INTO public.detalle_venta VALUES (744, 1, 4, 10.00, 6.00, 34.00);
INSERT INTO public.detalle_venta VALUES (744, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (744, 3, 4, 28.00, 0.00, 112.00);
INSERT INTO public.detalle_venta VALUES (744, 5, 2, 12.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (745, 10, 4, 35.00, 0.00, 140.00);
INSERT INTO public.detalle_venta VALUES (745, 19, 1, 27.00, 0.00, 27.00);
INSERT INTO public.detalle_venta VALUES (746, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (746, 5, 2, 12.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (747, 10, 4, 35.00, 0.00, 140.00);
INSERT INTO public.detalle_venta VALUES (748, 1, 2, 10.00, 3.00, 17.00);
INSERT INTO public.detalle_venta VALUES (749, 15, 2, 46.00, 0.00, 92.00);
INSERT INTO public.detalle_venta VALUES (749, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (750, 18, 3, 38.00, 0.00, 114.00);
INSERT INTO public.detalle_venta VALUES (750, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (751, 1, 2, 10.00, 3.00, 17.00);
INSERT INTO public.detalle_venta VALUES (751, 17, 1, 19.00, 2.85, 16.15);
INSERT INTO public.detalle_venta VALUES (752, 9, 3, 18.00, 8.10, 45.90);
INSERT INTO public.detalle_venta VALUES (753, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (754, 12, 3, 22.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (754, 16, 1, 24.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (755, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (755, 20, 4, 13.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (756, 24, 2, 12.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (756, 28, 1, 7.00, 0.00, 7.00);
INSERT INTO public.detalle_venta VALUES (757, 1, 1, 10.00, 1.50, 8.50);
INSERT INTO public.detalle_venta VALUES (757, 5, 3, 12.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (757, 20, 1, 13.00, 0.00, 13.00);
INSERT INTO public.detalle_venta VALUES (758, 1, 4, 10.00, 6.00, 34.00);
INSERT INTO public.detalle_venta VALUES (759, 14, 1, 21.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (759, 20, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (760, 31, 3, 98.00, 0.00, 294.00);
INSERT INTO public.detalle_venta VALUES (761, 21, 2, 15.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (761, 34, 1, 33.00, 0.00, 33.00);
INSERT INTO public.detalle_venta VALUES (762, 1, 3, 10.00, 4.50, 25.50);
INSERT INTO public.detalle_venta VALUES (762, 25, 3, 79.00, 0.00, 237.00);
INSERT INTO public.detalle_venta VALUES (763, 11, 2, 8.50, 0.00, 17.00);
INSERT INTO public.detalle_venta VALUES (763, 21, 1, 15.00, 0.00, 15.00);
INSERT INTO public.detalle_venta VALUES (764, 6, 4, 13.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (764, 8, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (765, 9, 1, 18.00, 2.70, 15.30);
INSERT INTO public.detalle_venta VALUES (765, 14, 1, 21.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (765, 21, 2, 15.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (766, 1, 1, 10.00, 1.50, 8.50);
INSERT INTO public.detalle_venta VALUES (766, 5, 1, 12.00, 0.00, 12.00);
INSERT INTO public.detalle_venta VALUES (766, 9, 2, 18.00, 5.40, 30.60);
INSERT INTO public.detalle_venta VALUES (766, 13, 3, 26.00, 0.00, 78.00);
INSERT INTO public.detalle_venta VALUES (767, 11, 3, 8.50, 0.00, 25.50);
INSERT INTO public.detalle_venta VALUES (768, 8, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (768, 18, 3, 38.00, 0.00, 114.00);
INSERT INTO public.detalle_venta VALUES (769, 5, 4, 12.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (769, 8, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (769, 15, 1, 46.00, 0.00, 46.00);
INSERT INTO public.detalle_venta VALUES (769, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (770, 7, 1, 16.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (771, 3, 2, 28.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (771, 12, 2, 22.00, 0.00, 44.00);
INSERT INTO public.detalle_venta VALUES (772, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (772, 4, 3, 68.00, 0.00, 204.00);
INSERT INTO public.detalle_venta VALUES (773, 10, 2, 35.00, 0.00, 70.00);
INSERT INTO public.detalle_venta VALUES (774, 13, 4, 26.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (775, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (775, 8, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (775, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (776, 18, 2, 38.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (776, 22, 4, 69.00, 0.00, 276.00);
INSERT INTO public.detalle_venta VALUES (776, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (777, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (777, 8, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (777, 16, 3, 24.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (777, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (778, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (778, 14, 2, 21.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (778, 17, 4, 19.00, 11.40, 64.60);
INSERT INTO public.detalle_venta VALUES (778, 29, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (779, 1, 1, 10.00, 1.50, 8.50);
INSERT INTO public.detalle_venta VALUES (779, 23, 1, 52.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (779, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (780, 12, 4, 22.00, 0.00, 88.00);
INSERT INTO public.detalle_venta VALUES (780, 24, 1, 12.00, 0.00, 12.00);
INSERT INTO public.detalle_venta VALUES (780, 25, 3, 79.00, 0.00, 237.00);
INSERT INTO public.detalle_venta VALUES (781, 1, 1, 10.00, 1.50, 8.50);
INSERT INTO public.detalle_venta VALUES (781, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (781, 4, 4, 68.00, 0.00, 272.00);
INSERT INTO public.detalle_venta VALUES (781, 14, 4, 21.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (782, 10, 4, 35.00, 0.00, 140.00);
INSERT INTO public.detalle_venta VALUES (783, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (784, 18, 3, 38.00, 0.00, 114.00);
INSERT INTO public.detalle_venta VALUES (784, 33, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (785, 1, 2, 10.00, 3.00, 17.00);
INSERT INTO public.detalle_venta VALUES (785, 14, 2, 21.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (786, 21, 4, 15.00, 0.00, 60.00);
INSERT INTO public.detalle_venta VALUES (787, 1, 1, 10.00, 1.50, 8.50);
INSERT INTO public.detalle_venta VALUES (787, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (787, 16, 4, 24.00, 0.00, 96.00);
INSERT INTO public.detalle_venta VALUES (787, 18, 2, 38.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (788, 6, 2, 13.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (788, 10, 1, 35.00, 0.00, 35.00);
INSERT INTO public.detalle_venta VALUES (788, 11, 3, 8.50, 0.00, 25.50);
INSERT INTO public.detalle_venta VALUES (789, 20, 1, 13.00, 0.00, 13.00);
INSERT INTO public.detalle_venta VALUES (789, 23, 1, 52.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (790, 23, 1, 52.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (790, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (791, 3, 3, 28.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (791, 9, 4, 18.00, 10.80, 61.20);
INSERT INTO public.detalle_venta VALUES (791, 11, 4, 8.50, 0.00, 34.00);
INSERT INTO public.detalle_venta VALUES (791, 29, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (792, 28, 3, 7.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (793, 7, 3, 16.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (793, 11, 2, 8.50, 0.00, 17.00);
INSERT INTO public.detalle_venta VALUES (793, 15, 4, 46.00, 0.00, 184.00);
INSERT INTO public.detalle_venta VALUES (793, 32, 1, 8.00, 0.00, 8.00);
INSERT INTO public.detalle_venta VALUES (794, 13, 2, 26.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (795, 12, 2, 22.00, 0.00, 44.00);
INSERT INTO public.detalle_venta VALUES (795, 34, 1, 33.00, 0.00, 33.00);
INSERT INTO public.detalle_venta VALUES (796, 6, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (796, 13, 4, 26.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (796, 17, 1, 19.00, 2.85, 16.15);
INSERT INTO public.detalle_venta VALUES (796, 25, 1, 79.00, 0.00, 79.00);
INSERT INTO public.detalle_venta VALUES (797, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (797, 5, 3, 12.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (797, 11, 1, 8.50, 0.00, 8.50);
INSERT INTO public.detalle_venta VALUES (797, 16, 3, 24.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (798, 9, 4, 18.00, 10.80, 61.20);
INSERT INTO public.detalle_venta VALUES (799, 1, 3, 10.00, 4.50, 25.50);
INSERT INTO public.detalle_venta VALUES (800, 10, 1, 35.00, 0.00, 35.00);
INSERT INTO public.detalle_venta VALUES (800, 23, 2, 52.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (801, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (801, 17, 1, 19.00, 2.85, 16.15);
INSERT INTO public.detalle_venta VALUES (802, 10, 1, 35.00, 0.00, 35.00);
INSERT INTO public.detalle_venta VALUES (802, 11, 1, 8.50, 0.00, 8.50);
INSERT INTO public.detalle_venta VALUES (802, 33, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (803, 12, 3, 22.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (803, 30, 2, 4.50, 0.00, 9.00);
INSERT INTO public.detalle_venta VALUES (804, 7, 3, 16.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (804, 27, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (805, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (805, 8, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (805, 9, 1, 18.00, 2.70, 15.30);
INSERT INTO public.detalle_venta VALUES (805, 14, 4, 21.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (806, 23, 1, 52.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (806, 24, 4, 12.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (806, 31, 2, 98.00, 0.00, 196.00);
INSERT INTO public.detalle_venta VALUES (807, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (808, 18, 3, 38.00, 0.00, 114.00);
INSERT INTO public.detalle_venta VALUES (809, 9, 3, 18.00, 8.10, 45.90);
INSERT INTO public.detalle_venta VALUES (809, 11, 4, 8.50, 0.00, 34.00);
INSERT INTO public.detalle_venta VALUES (809, 20, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (810, 3, 2, 28.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (810, 25, 3, 79.00, 0.00, 237.00);
INSERT INTO public.detalle_venta VALUES (811, 9, 4, 18.00, 10.80, 61.20);
INSERT INTO public.detalle_venta VALUES (811, 22, 2, 69.00, 0.00, 138.00);
INSERT INTO public.detalle_venta VALUES (812, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (812, 20, 1, 13.00, 0.00, 13.00);
INSERT INTO public.detalle_venta VALUES (813, 29, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (814, 4, 4, 68.00, 0.00, 272.00);
INSERT INTO public.detalle_venta VALUES (814, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (815, 6, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (815, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (816, 3, 1, 28.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (817, 1, 3, 10.00, 4.50, 25.50);
INSERT INTO public.detalle_venta VALUES (817, 9, 2, 18.00, 5.40, 30.60);
INSERT INTO public.detalle_venta VALUES (818, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (818, 9, 4, 18.00, 10.80, 61.20);
INSERT INTO public.detalle_venta VALUES (819, 1, 2, 10.00, 3.00, 17.00);
INSERT INTO public.detalle_venta VALUES (819, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (819, 23, 4, 52.00, 0.00, 208.00);
INSERT INTO public.detalle_venta VALUES (820, 22, 4, 69.00, 0.00, 276.00);
INSERT INTO public.detalle_venta VALUES (820, 23, 4, 52.00, 0.00, 208.00);
INSERT INTO public.detalle_venta VALUES (820, 27, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (821, 6, 4, 13.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (821, 11, 3, 8.50, 0.00, 25.50);
INSERT INTO public.detalle_venta VALUES (821, 23, 1, 52.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (821, 24, 2, 12.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (822, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (823, 1, 3, 10.00, 4.50, 25.50);
INSERT INTO public.detalle_venta VALUES (823, 33, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (824, 1, 2, 10.00, 3.00, 17.00);
INSERT INTO public.detalle_venta VALUES (824, 12, 3, 22.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (825, 18, 4, 38.00, 0.00, 152.00);
INSERT INTO public.detalle_venta VALUES (825, 32, 3, 8.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (826, 25, 2, 79.00, 0.00, 158.00);
INSERT INTO public.detalle_venta VALUES (826, 33, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (827, 13, 4, 26.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (827, 23, 4, 52.00, 0.00, 208.00);
INSERT INTO public.detalle_venta VALUES (828, 7, 1, 16.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (828, 9, 2, 18.00, 5.40, 30.60);
INSERT INTO public.detalle_venta VALUES (828, 11, 4, 8.50, 0.00, 34.00);
INSERT INTO public.detalle_venta VALUES (829, 15, 2, 46.00, 0.00, 92.00);
INSERT INTO public.detalle_venta VALUES (830, 1, 3, 10.00, 4.50, 25.50);
INSERT INTO public.detalle_venta VALUES (831, 25, 4, 79.00, 0.00, 316.00);
INSERT INTO public.detalle_venta VALUES (832, 13, 1, 26.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (832, 29, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (833, 15, 2, 46.00, 0.00, 92.00);
INSERT INTO public.detalle_venta VALUES (833, 16, 1, 24.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (834, 9, 4, 18.00, 10.80, 61.20);
INSERT INTO public.detalle_venta VALUES (835, 11, 4, 8.50, 0.00, 34.00);
INSERT INTO public.detalle_venta VALUES (835, 32, 4, 8.00, 0.00, 32.00);
INSERT INTO public.detalle_venta VALUES (836, 13, 4, 26.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (836, 18, 3, 38.00, 0.00, 114.00);
INSERT INTO public.detalle_venta VALUES (837, 5, 3, 12.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (838, 20, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (838, 22, 2, 69.00, 0.00, 138.00);
INSERT INTO public.detalle_venta VALUES (839, 13, 3, 26.00, 0.00, 78.00);
INSERT INTO public.detalle_venta VALUES (839, 27, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (840, 9, 3, 18.00, 8.10, 45.90);
INSERT INTO public.detalle_venta VALUES (841, 7, 1, 16.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (842, 31, 2, 98.00, 0.00, 196.00);
INSERT INTO public.detalle_venta VALUES (843, 20, 2, 13.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (844, 5, 2, 12.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (844, 10, 2, 35.00, 0.00, 70.00);
INSERT INTO public.detalle_venta VALUES (845, 15, 3, 46.00, 0.00, 138.00);
INSERT INTO public.detalle_venta VALUES (846, 21, 4, 15.00, 0.00, 60.00);
INSERT INTO public.detalle_venta VALUES (846, 22, 3, 69.00, 0.00, 207.00);
INSERT INTO public.detalle_venta VALUES (846, 23, 3, 52.00, 0.00, 156.00);
INSERT INTO public.detalle_venta VALUES (847, 5, 2, 12.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (848, 22, 2, 69.00, 0.00, 138.00);
INSERT INTO public.detalle_venta VALUES (849, 15, 3, 46.00, 0.00, 138.00);
INSERT INTO public.detalle_venta VALUES (849, 21, 4, 15.00, 0.00, 60.00);
INSERT INTO public.detalle_venta VALUES (850, 34, 2, 33.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (851, 31, 3, 98.00, 0.00, 294.00);
INSERT INTO public.detalle_venta VALUES (852, 3, 3, 28.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (853, 5, 1, 12.00, 0.00, 12.00);
INSERT INTO public.detalle_venta VALUES (853, 6, 4, 13.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (853, 12, 3, 22.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (853, 13, 4, 26.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (854, 1, 3, 10.00, 4.50, 25.50);
INSERT INTO public.detalle_venta VALUES (854, 12, 3, 22.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (854, 33, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (855, 4, 1, 68.00, 0.00, 68.00);
INSERT INTO public.detalle_venta VALUES (855, 6, 4, 13.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (856, 4, 3, 68.00, 0.00, 204.00);
INSERT INTO public.detalle_venta VALUES (856, 10, 4, 35.00, 0.00, 140.00);
INSERT INTO public.detalle_venta VALUES (856, 19, 1, 27.00, 0.00, 27.00);
INSERT INTO public.detalle_venta VALUES (857, 27, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (858, 19, 4, 27.00, 0.00, 108.00);
INSERT INTO public.detalle_venta VALUES (859, 6, 1, 13.00, 0.00, 13.00);
INSERT INTO public.detalle_venta VALUES (859, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (860, 8, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (860, 16, 3, 24.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (861, 21, 3, 15.00, 0.00, 45.00);
INSERT INTO public.detalle_venta VALUES (861, 33, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (862, 28, 1, 7.00, 0.00, 7.00);
INSERT INTO public.detalle_venta VALUES (863, 7, 4, 16.00, 0.00, 64.00);
INSERT INTO public.detalle_venta VALUES (864, 22, 4, 69.00, 0.00, 276.00);
INSERT INTO public.detalle_venta VALUES (865, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (865, 6, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (865, 15, 2, 46.00, 0.00, 92.00);
INSERT INTO public.detalle_venta VALUES (865, 30, 2, 4.50, 0.00, 9.00);
INSERT INTO public.detalle_venta VALUES (866, 6, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (866, 13, 3, 26.00, 0.00, 78.00);
INSERT INTO public.detalle_venta VALUES (867, 21, 2, 15.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (868, 25, 3, 79.00, 0.00, 237.00);
INSERT INTO public.detalle_venta VALUES (868, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (868, 32, 2, 8.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (869, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (869, 7, 2, 16.00, 0.00, 32.00);
INSERT INTO public.detalle_venta VALUES (869, 8, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (869, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (870, 8, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (870, 9, 3, 18.00, 8.10, 45.90);
INSERT INTO public.detalle_venta VALUES (870, 26, 2, 118.00, 0.00, 236.00);
INSERT INTO public.detalle_venta VALUES (871, 10, 4, 35.00, 0.00, 140.00);
INSERT INTO public.detalle_venta VALUES (871, 26, 1, 118.00, 0.00, 118.00);
INSERT INTO public.detalle_venta VALUES (872, 12, 1, 22.00, 0.00, 22.00);
INSERT INTO public.detalle_venta VALUES (873, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (873, 32, 2, 8.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (874, 3, 4, 28.00, 0.00, 112.00);
INSERT INTO public.detalle_venta VALUES (874, 12, 1, 22.00, 0.00, 22.00);
INSERT INTO public.detalle_venta VALUES (874, 22, 1, 69.00, 0.00, 69.00);
INSERT INTO public.detalle_venta VALUES (875, 6, 1, 13.00, 0.00, 13.00);
INSERT INTO public.detalle_venta VALUES (875, 8, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (875, 15, 3, 46.00, 0.00, 138.00);
INSERT INTO public.detalle_venta VALUES (876, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (876, 25, 4, 79.00, 0.00, 316.00);
INSERT INTO public.detalle_venta VALUES (876, 27, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (877, 6, 1, 13.00, 0.00, 13.00);
INSERT INTO public.detalle_venta VALUES (878, 11, 3, 8.50, 0.00, 25.50);
INSERT INTO public.detalle_venta VALUES (879, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (879, 28, 3, 7.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (880, 5, 4, 12.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (881, 24, 2, 12.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (881, 34, 1, 33.00, 0.00, 33.00);
INSERT INTO public.detalle_venta VALUES (882, 7, 4, 16.00, 0.00, 64.00);
INSERT INTO public.detalle_venta VALUES (882, 19, 1, 27.00, 0.00, 27.00);
INSERT INTO public.detalle_venta VALUES (883, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (883, 13, 2, 26.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (883, 17, 3, 19.00, 8.55, 48.45);
INSERT INTO public.detalle_venta VALUES (884, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (885, 7, 4, 16.00, 0.00, 64.00);
INSERT INTO public.detalle_venta VALUES (885, 9, 2, 18.00, 5.40, 30.60);
INSERT INTO public.detalle_venta VALUES (885, 14, 2, 21.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (885, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (886, 23, 2, 52.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (886, 28, 3, 7.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (887, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (887, 8, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (887, 18, 3, 38.00, 0.00, 114.00);
INSERT INTO public.detalle_venta VALUES (887, 28, 1, 7.00, 0.00, 7.00);
INSERT INTO public.detalle_venta VALUES (888, 9, 4, 18.00, 10.80, 61.20);
INSERT INTO public.detalle_venta VALUES (888, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (889, 14, 1, 21.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (890, 22, 1, 69.00, 0.00, 69.00);
INSERT INTO public.detalle_venta VALUES (890, 34, 4, 33.00, 0.00, 132.00);
INSERT INTO public.detalle_venta VALUES (891, 13, 3, 26.00, 0.00, 78.00);
INSERT INTO public.detalle_venta VALUES (891, 18, 4, 38.00, 0.00, 152.00);
INSERT INTO public.detalle_venta VALUES (891, 25, 4, 79.00, 0.00, 316.00);
INSERT INTO public.detalle_venta VALUES (892, 9, 3, 18.00, 8.10, 45.90);
INSERT INTO public.detalle_venta VALUES (893, 21, 2, 15.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (893, 23, 1, 52.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (894, 8, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (894, 9, 2, 18.00, 5.40, 30.60);
INSERT INTO public.detalle_venta VALUES (895, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (895, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (896, 16, 4, 24.00, 0.00, 96.00);
INSERT INTO public.detalle_venta VALUES (897, 17, 2, 19.00, 5.70, 32.30);
INSERT INTO public.detalle_venta VALUES (897, 19, 2, 27.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (898, 9, 2, 18.00, 5.40, 30.60);
INSERT INTO public.detalle_venta VALUES (898, 34, 2, 33.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (899, 7, 4, 16.00, 0.00, 64.00);
INSERT INTO public.detalle_venta VALUES (899, 21, 2, 15.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (900, 25, 2, 79.00, 0.00, 158.00);
INSERT INTO public.detalle_venta VALUES (900, 27, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (901, 5, 1, 12.00, 0.00, 12.00);
INSERT INTO public.detalle_venta VALUES (901, 17, 3, 19.00, 8.55, 48.45);
INSERT INTO public.detalle_venta VALUES (902, 1, 4, 10.00, 6.00, 34.00);
INSERT INTO public.detalle_venta VALUES (902, 13, 4, 26.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (902, 30, 1, 4.50, 0.00, 4.50);
INSERT INTO public.detalle_venta VALUES (903, 13, 2, 26.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (903, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (904, 1, 3, 10.00, 4.50, 25.50);
INSERT INTO public.detalle_venta VALUES (905, 6, 1, 13.00, 0.00, 13.00);
INSERT INTO public.detalle_venta VALUES (906, 32, 3, 8.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (907, 1, 4, 10.00, 6.00, 34.00);
INSERT INTO public.detalle_venta VALUES (907, 6, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (907, 8, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (907, 30, 1, 4.50, 0.00, 4.50);
INSERT INTO public.detalle_venta VALUES (908, 11, 1, 8.50, 0.00, 8.50);
INSERT INTO public.detalle_venta VALUES (908, 23, 4, 52.00, 0.00, 208.00);
INSERT INTO public.detalle_venta VALUES (909, 6, 4, 13.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (909, 14, 2, 21.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (910, 1, 4, 10.00, 6.00, 34.00);
INSERT INTO public.detalle_venta VALUES (911, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (911, 16, 2, 24.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (911, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (912, 24, 2, 12.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (913, 8, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (913, 19, 3, 27.00, 0.00, 81.00);
INSERT INTO public.detalle_venta VALUES (913, 34, 3, 33.00, 0.00, 99.00);
INSERT INTO public.detalle_venta VALUES (914, 14, 1, 21.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (914, 18, 2, 38.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (914, 22, 2, 69.00, 0.00, 138.00);
INSERT INTO public.detalle_venta VALUES (915, 6, 1, 13.00, 0.00, 13.00);
INSERT INTO public.detalle_venta VALUES (915, 18, 3, 38.00, 0.00, 114.00);
INSERT INTO public.detalle_venta VALUES (915, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (916, 20, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (917, 22, 4, 69.00, 0.00, 276.00);
INSERT INTO public.detalle_venta VALUES (917, 28, 1, 7.00, 0.00, 7.00);
INSERT INTO public.detalle_venta VALUES (918, 1, 4, 10.00, 6.00, 34.00);
INSERT INTO public.detalle_venta VALUES (918, 9, 3, 18.00, 8.10, 45.90);
INSERT INTO public.detalle_venta VALUES (918, 12, 3, 22.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (919, 12, 4, 22.00, 0.00, 88.00);
INSERT INTO public.detalle_venta VALUES (919, 17, 3, 19.00, 8.55, 48.45);
INSERT INTO public.detalle_venta VALUES (920, 1, 1, 10.00, 1.50, 8.50);
INSERT INTO public.detalle_venta VALUES (920, 6, 1, 13.00, 0.00, 13.00);
INSERT INTO public.detalle_venta VALUES (920, 16, 2, 24.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (920, 34, 3, 33.00, 0.00, 99.00);
INSERT INTO public.detalle_venta VALUES (921, 12, 2, 22.00, 0.00, 44.00);
INSERT INTO public.detalle_venta VALUES (921, 14, 4, 21.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (922, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (922, 7, 2, 16.00, 0.00, 32.00);
INSERT INTO public.detalle_venta VALUES (922, 12, 2, 22.00, 0.00, 44.00);
INSERT INTO public.detalle_venta VALUES (922, 15, 2, 46.00, 0.00, 92.00);
INSERT INTO public.detalle_venta VALUES (923, 34, 3, 33.00, 0.00, 99.00);
INSERT INTO public.detalle_venta VALUES (924, 17, 4, 19.00, 11.40, 64.60);
INSERT INTO public.detalle_venta VALUES (924, 27, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (925, 12, 1, 22.00, 0.00, 22.00);
INSERT INTO public.detalle_venta VALUES (925, 18, 3, 38.00, 0.00, 114.00);
INSERT INTO public.detalle_venta VALUES (926, 9, 3, 18.00, 8.10, 45.90);
INSERT INTO public.detalle_venta VALUES (926, 33, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (927, 16, 1, 24.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (927, 32, 2, 8.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (928, 13, 1, 26.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (928, 28, 1, 7.00, 0.00, 7.00);
INSERT INTO public.detalle_venta VALUES (929, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (929, 3, 1, 28.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (929, 22, 2, 69.00, 0.00, 138.00);
INSERT INTO public.detalle_venta VALUES (930, 5, 2, 12.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (930, 32, 3, 8.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (931, 22, 1, 69.00, 0.00, 69.00);
INSERT INTO public.detalle_venta VALUES (932, 1, 1, 10.00, 1.50, 8.50);
INSERT INTO public.detalle_venta VALUES (932, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (932, 7, 4, 16.00, 0.00, 64.00);
INSERT INTO public.detalle_venta VALUES (932, 28, 3, 7.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (933, 8, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (933, 30, 4, 4.50, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (933, 33, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (934, 4, 4, 68.00, 0.00, 272.00);
INSERT INTO public.detalle_venta VALUES (934, 9, 1, 18.00, 2.70, 15.30);
INSERT INTO public.detalle_venta VALUES (935, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (935, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (936, 14, 3, 21.00, 0.00, 63.00);
INSERT INTO public.detalle_venta VALUES (936, 19, 4, 27.00, 0.00, 108.00);
INSERT INTO public.detalle_venta VALUES (936, 23, 2, 52.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (936, 29, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (937, 8, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (937, 29, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (938, 7, 1, 16.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (938, 28, 1, 7.00, 0.00, 7.00);
INSERT INTO public.detalle_venta VALUES (939, 19, 1, 27.00, 0.00, 27.00);
INSERT INTO public.detalle_venta VALUES (939, 34, 4, 33.00, 0.00, 132.00);
INSERT INTO public.detalle_venta VALUES (940, 11, 2, 8.50, 0.00, 17.00);
INSERT INTO public.detalle_venta VALUES (940, 23, 3, 52.00, 0.00, 156.00);
INSERT INTO public.detalle_venta VALUES (940, 34, 1, 33.00, 0.00, 33.00);
INSERT INTO public.detalle_venta VALUES (941, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (941, 5, 3, 12.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (941, 10, 4, 35.00, 0.00, 140.00);
INSERT INTO public.detalle_venta VALUES (942, 4, 2, 68.00, 0.00, 136.00);
INSERT INTO public.detalle_venta VALUES (942, 6, 4, 13.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (942, 25, 2, 79.00, 0.00, 158.00);
INSERT INTO public.detalle_venta VALUES (942, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (943, 30, 1, 4.50, 0.00, 4.50);
INSERT INTO public.detalle_venta VALUES (944, 1, 3, 10.00, 4.50, 25.50);
INSERT INTO public.detalle_venta VALUES (944, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (944, 7, 1, 16.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (944, 15, 2, 46.00, 0.00, 92.00);
INSERT INTO public.detalle_venta VALUES (945, 14, 3, 21.00, 0.00, 63.00);
INSERT INTO public.detalle_venta VALUES (946, 14, 1, 21.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (946, 15, 4, 46.00, 0.00, 184.00);
INSERT INTO public.detalle_venta VALUES (947, 4, 2, 68.00, 0.00, 136.00);
INSERT INTO public.detalle_venta VALUES (948, 16, 2, 24.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (949, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (949, 14, 3, 21.00, 0.00, 63.00);
INSERT INTO public.detalle_venta VALUES (950, 27, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (950, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (951, 7, 2, 16.00, 0.00, 32.00);
INSERT INTO public.detalle_venta VALUES (952, 34, 4, 33.00, 0.00, 132.00);
INSERT INTO public.detalle_venta VALUES (953, 5, 4, 12.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (953, 6, 2, 13.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (953, 20, 2, 13.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (954, 3, 3, 28.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (954, 4, 3, 68.00, 0.00, 204.00);
INSERT INTO public.detalle_venta VALUES (954, 18, 1, 38.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (954, 24, 3, 12.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (955, 5, 2, 12.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (955, 7, 3, 16.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (955, 22, 3, 69.00, 0.00, 207.00);
INSERT INTO public.detalle_venta VALUES (955, 30, 2, 4.50, 0.00, 9.00);
INSERT INTO public.detalle_venta VALUES (956, 5, 2, 12.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (956, 27, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (957, 14, 3, 21.00, 0.00, 63.00);
INSERT INTO public.detalle_venta VALUES (957, 18, 1, 38.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (958, 1, 3, 10.00, 4.50, 25.50);
INSERT INTO public.detalle_venta VALUES (958, 11, 2, 8.50, 0.00, 17.00);
INSERT INTO public.detalle_venta VALUES (958, 16, 4, 24.00, 0.00, 96.00);
INSERT INTO public.detalle_venta VALUES (958, 17, 4, 19.00, 11.40, 64.60);
INSERT INTO public.detalle_venta VALUES (959, 13, 2, 26.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (960, 1, 1, 10.00, 1.50, 8.50);
INSERT INTO public.detalle_venta VALUES (960, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (960, 9, 2, 18.00, 5.40, 30.60);
INSERT INTO public.detalle_venta VALUES (960, 22, 4, 69.00, 0.00, 276.00);
INSERT INTO public.detalle_venta VALUES (961, 9, 2, 18.00, 5.40, 30.60);
INSERT INTO public.detalle_venta VALUES (962, 14, 1, 21.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (962, 29, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (962, 32, 2, 8.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (963, 7, 3, 16.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (963, 17, 2, 19.00, 5.70, 32.30);
INSERT INTO public.detalle_venta VALUES (963, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (963, 29, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (964, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (964, 4, 1, 68.00, 0.00, 68.00);
INSERT INTO public.detalle_venta VALUES (964, 26, 4, 118.00, 0.00, 472.00);
INSERT INTO public.detalle_venta VALUES (965, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (965, 7, 4, 16.00, 0.00, 64.00);
INSERT INTO public.detalle_venta VALUES (965, 13, 1, 26.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (965, 14, 3, 21.00, 0.00, 63.00);
INSERT INTO public.detalle_venta VALUES (966, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (967, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (968, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (969, 34, 3, 33.00, 0.00, 99.00);
INSERT INTO public.detalle_venta VALUES (970, 17, 2, 19.00, 5.70, 32.30);
INSERT INTO public.detalle_venta VALUES (970, 32, 1, 8.00, 0.00, 8.00);
INSERT INTO public.detalle_venta VALUES (971, 4, 4, 68.00, 0.00, 272.00);
INSERT INTO public.detalle_venta VALUES (971, 6, 4, 13.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (971, 26, 3, 118.00, 0.00, 354.00);
INSERT INTO public.detalle_venta VALUES (972, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (972, 10, 2, 35.00, 0.00, 70.00);
INSERT INTO public.detalle_venta VALUES (973, 4, 4, 68.00, 0.00, 272.00);
INSERT INTO public.detalle_venta VALUES (974, 10, 1, 35.00, 0.00, 35.00);
INSERT INTO public.detalle_venta VALUES (974, 19, 3, 27.00, 0.00, 81.00);
INSERT INTO public.detalle_venta VALUES (974, 24, 3, 12.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (974, 25, 3, 79.00, 0.00, 237.00);
INSERT INTO public.detalle_venta VALUES (975, 5, 3, 12.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (975, 9, 2, 18.00, 5.40, 30.60);
INSERT INTO public.detalle_venta VALUES (975, 24, 1, 12.00, 0.00, 12.00);
INSERT INTO public.detalle_venta VALUES (975, 33, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (976, 23, 4, 52.00, 0.00, 208.00);
INSERT INTO public.detalle_venta VALUES (976, 24, 1, 12.00, 0.00, 12.00);
INSERT INTO public.detalle_venta VALUES (977, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (977, 16, 1, 24.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (977, 31, 1, 98.00, 0.00, 98.00);
INSERT INTO public.detalle_venta VALUES (978, 13, 2, 26.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (979, 17, 3, 19.00, 8.55, 48.45);
INSERT INTO public.detalle_venta VALUES (979, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (979, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (979, 34, 1, 33.00, 0.00, 33.00);
INSERT INTO public.detalle_venta VALUES (980, 21, 3, 15.00, 0.00, 45.00);
INSERT INTO public.detalle_venta VALUES (980, 33, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (981, 9, 1, 18.00, 2.70, 15.30);
INSERT INTO public.detalle_venta VALUES (982, 1, 1, 10.00, 1.50, 8.50);
INSERT INTO public.detalle_venta VALUES (983, 5, 2, 12.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (983, 16, 2, 24.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (983, 26, 1, 118.00, 0.00, 118.00);
INSERT INTO public.detalle_venta VALUES (983, 34, 4, 33.00, 0.00, 132.00);
INSERT INTO public.detalle_venta VALUES (984, 8, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (985, 15, 3, 46.00, 0.00, 138.00);
INSERT INTO public.detalle_venta VALUES (986, 17, 1, 19.00, 2.85, 16.15);
INSERT INTO public.detalle_venta VALUES (987, 12, 1, 22.00, 0.00, 22.00);
INSERT INTO public.detalle_venta VALUES (988, 5, 2, 12.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (988, 28, 1, 7.00, 0.00, 7.00);
INSERT INTO public.detalle_venta VALUES (989, 30, 3, 4.50, 0.00, 13.50);
INSERT INTO public.detalle_venta VALUES (990, 9, 4, 18.00, 10.80, 61.20);
INSERT INTO public.detalle_venta VALUES (990, 31, 1, 98.00, 0.00, 98.00);
INSERT INTO public.detalle_venta VALUES (991, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (991, 24, 3, 12.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (992, 21, 4, 15.00, 0.00, 60.00);
INSERT INTO public.detalle_venta VALUES (993, 11, 2, 8.50, 0.00, 17.00);
INSERT INTO public.detalle_venta VALUES (993, 13, 1, 26.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (994, 1, 1, 10.00, 1.50, 8.50);
INSERT INTO public.detalle_venta VALUES (994, 8, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (994, 30, 3, 4.50, 0.00, 13.50);
INSERT INTO public.detalle_venta VALUES (995, 19, 1, 27.00, 0.00, 27.00);
INSERT INTO public.detalle_venta VALUES (995, 33, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (996, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (997, 4, 3, 68.00, 0.00, 204.00);
INSERT INTO public.detalle_venta VALUES (998, 9, 2, 18.00, 5.40, 30.60);
INSERT INTO public.detalle_venta VALUES (998, 15, 4, 46.00, 0.00, 184.00);
INSERT INTO public.detalle_venta VALUES (998, 28, 1, 7.00, 0.00, 7.00);
INSERT INTO public.detalle_venta VALUES (998, 30, 4, 4.50, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (999, 17, 2, 19.00, 5.70, 32.30);
INSERT INTO public.detalle_venta VALUES (1000, 13, 2, 26.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (1000, 34, 2, 33.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (1001, 1, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (1001, 10, 4, 35.00, 0.00, 140.00);
INSERT INTO public.detalle_venta VALUES (1001, 12, 2, 22.00, 0.00, 44.00);
INSERT INTO public.detalle_venta VALUES (1002, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (1003, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (1003, 8, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (1003, 10, 4, 35.00, 0.00, 140.00);
INSERT INTO public.detalle_venta VALUES (1004, 6, 4, 13.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (1004, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1004, 33, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (1005, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (1005, 26, 1, 118.00, 0.00, 118.00);
INSERT INTO public.detalle_venta VALUES (1005, 34, 4, 33.00, 0.00, 132.00);
INSERT INTO public.detalle_venta VALUES (1006, 8, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (1007, 7, 1, 16.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (1007, 11, 3, 8.50, 0.00, 25.50);
INSERT INTO public.detalle_venta VALUES (1007, 12, 2, 22.00, 0.00, 44.00);
INSERT INTO public.detalle_venta VALUES (1007, 26, 1, 118.00, 0.00, 118.00);
INSERT INTO public.detalle_venta VALUES (1008, 7, 4, 16.00, 0.00, 64.00);
INSERT INTO public.detalle_venta VALUES (1008, 33, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (1009, 10, 4, 35.00, 0.00, 140.00);
INSERT INTO public.detalle_venta VALUES (1009, 12, 2, 22.00, 0.00, 44.00);
INSERT INTO public.detalle_venta VALUES (1009, 13, 1, 26.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (1009, 14, 2, 21.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (1010, 18, 2, 38.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (1010, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (1010, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (1011, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (1011, 9, 4, 18.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (1011, 34, 3, 33.00, 0.00, 99.00);
INSERT INTO public.detalle_venta VALUES (1012, 3, 2, 28.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (1012, 5, 3, 12.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (1012, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (1013, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (1013, 14, 1, 21.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (1013, 16, 4, 24.00, 0.00, 96.00);
INSERT INTO public.detalle_venta VALUES (1013, 34, 2, 33.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (1014, 34, 3, 33.00, 0.00, 99.00);
INSERT INTO public.detalle_venta VALUES (1015, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1015, 23, 3, 52.00, 0.00, 156.00);
INSERT INTO public.detalle_venta VALUES (1015, 24, 1, 12.00, 0.00, 12.00);
INSERT INTO public.detalle_venta VALUES (1015, 27, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (1016, 1, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (1017, 8, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (1017, 24, 1, 12.00, 0.00, 12.00);
INSERT INTO public.detalle_venta VALUES (1017, 31, 4, 98.00, 0.00, 392.00);
INSERT INTO public.detalle_venta VALUES (1018, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1018, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (1018, 24, 1, 12.00, 0.00, 12.00);
INSERT INTO public.detalle_venta VALUES (1019, 11, 3, 8.50, 0.00, 25.50);
INSERT INTO public.detalle_venta VALUES (1019, 13, 2, 26.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (1019, 22, 2, 69.00, 0.00, 138.00);
INSERT INTO public.detalle_venta VALUES (1019, 31, 1, 98.00, 0.00, 98.00);
INSERT INTO public.detalle_venta VALUES (1020, 13, 1, 26.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (1020, 18, 4, 38.00, 0.00, 152.00);
INSERT INTO public.detalle_venta VALUES (1020, 20, 4, 13.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (1021, 3, 4, 28.00, 0.00, 112.00);
INSERT INTO public.detalle_venta VALUES (1021, 14, 4, 21.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (1021, 34, 4, 33.00, 0.00, 132.00);
INSERT INTO public.detalle_venta VALUES (1022, 4, 1, 68.00, 0.00, 68.00);
INSERT INTO public.detalle_venta VALUES (1022, 14, 3, 21.00, 0.00, 63.00);
INSERT INTO public.detalle_venta VALUES (1022, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (1023, 33, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (1024, 4, 2, 68.00, 0.00, 136.00);
INSERT INTO public.detalle_venta VALUES (1024, 26, 1, 118.00, 0.00, 118.00);
INSERT INTO public.detalle_venta VALUES (1024, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (1025, 3, 3, 28.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (1026, 5, 2, 12.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (1026, 14, 4, 21.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (1026, 25, 1, 79.00, 0.00, 79.00);
INSERT INTO public.detalle_venta VALUES (1027, 12, 2, 22.00, 0.00, 44.00);
INSERT INTO public.detalle_venta VALUES (1027, 16, 2, 24.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (1028, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1028, 15, 4, 46.00, 0.00, 184.00);
INSERT INTO public.detalle_venta VALUES (1028, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (1029, 6, 4, 13.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (1029, 17, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (1030, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1030, 27, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (1031, 16, 1, 24.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (1032, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (1032, 14, 3, 21.00, 0.00, 63.00);
INSERT INTO public.detalle_venta VALUES (1032, 18, 2, 38.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (1032, 34, 3, 33.00, 0.00, 99.00);
INSERT INTO public.detalle_venta VALUES (1033, 18, 1, 38.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (1034, 9, 2, 18.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (1034, 17, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (1034, 23, 4, 52.00, 0.00, 208.00);
INSERT INTO public.detalle_venta VALUES (1034, 25, 3, 79.00, 0.00, 237.00);
INSERT INTO public.detalle_venta VALUES (1035, 9, 2, 18.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (1036, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (1036, 5, 2, 12.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (1036, 13, 1, 26.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (1036, 16, 4, 24.00, 0.00, 96.00);
INSERT INTO public.detalle_venta VALUES (1037, 3, 3, 28.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (1037, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (1037, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (1038, 4, 2, 68.00, 0.00, 136.00);
INSERT INTO public.detalle_venta VALUES (1038, 7, 2, 16.00, 0.00, 32.00);
INSERT INTO public.detalle_venta VALUES (1038, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (1038, 28, 3, 7.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (1039, 14, 3, 21.00, 0.00, 63.00);
INSERT INTO public.detalle_venta VALUES (1039, 18, 1, 38.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (1040, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (1041, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (1041, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1042, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (1042, 33, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (1043, 3, 1, 28.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (1043, 9, 4, 18.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (1043, 16, 2, 24.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (1044, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (1044, 9, 4, 18.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (1044, 11, 3, 8.50, 0.00, 25.50);
INSERT INTO public.detalle_venta VALUES (1044, 15, 4, 46.00, 0.00, 184.00);
INSERT INTO public.detalle_venta VALUES (1045, 18, 1, 38.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (1045, 29, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (1046, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (1047, 25, 3, 79.00, 0.00, 237.00);
INSERT INTO public.detalle_venta VALUES (1048, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (1049, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (1050, 5, 4, 12.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (1050, 7, 4, 16.00, 0.00, 64.00);
INSERT INTO public.detalle_venta VALUES (1051, 1, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1052, 13, 2, 26.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (1053, 11, 3, 8.50, 0.00, 25.50);
INSERT INTO public.detalle_venta VALUES (1053, 29, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (1054, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (1055, 7, 2, 16.00, 0.00, 32.00);
INSERT INTO public.detalle_venta VALUES (1055, 22, 2, 69.00, 0.00, 138.00);
INSERT INTO public.detalle_venta VALUES (1056, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1056, 25, 4, 79.00, 0.00, 316.00);
INSERT INTO public.detalle_venta VALUES (1056, 34, 3, 33.00, 0.00, 99.00);
INSERT INTO public.detalle_venta VALUES (1057, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (1057, 26, 4, 118.00, 0.00, 472.00);
INSERT INTO public.detalle_venta VALUES (1057, 30, 4, 4.50, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (1058, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (1058, 9, 4, 18.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (1058, 20, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (1058, 26, 2, 118.00, 0.00, 236.00);
INSERT INTO public.detalle_venta VALUES (1059, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (1059, 14, 4, 21.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (1059, 23, 2, 52.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (1059, 28, 1, 7.00, 0.00, 7.00);
INSERT INTO public.detalle_venta VALUES (1060, 3, 1, 28.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (1060, 24, 4, 12.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (1061, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (1061, 23, 3, 52.00, 0.00, 156.00);
INSERT INTO public.detalle_venta VALUES (1061, 34, 4, 33.00, 0.00, 132.00);
INSERT INTO public.detalle_venta VALUES (1062, 10, 1, 35.00, 0.00, 35.00);
INSERT INTO public.detalle_venta VALUES (1062, 11, 2, 8.50, 0.00, 17.00);
INSERT INTO public.detalle_venta VALUES (1063, 29, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (1063, 34, 1, 33.00, 0.00, 33.00);
INSERT INTO public.detalle_venta VALUES (1064, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1065, 22, 1, 69.00, 0.00, 69.00);
INSERT INTO public.detalle_venta VALUES (1065, 25, 2, 79.00, 0.00, 158.00);
INSERT INTO public.detalle_venta VALUES (1065, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1066, 24, 3, 12.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (1067, 27, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (1068, 1, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (1068, 3, 1, 28.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (1068, 4, 3, 68.00, 0.00, 204.00);
INSERT INTO public.detalle_venta VALUES (1068, 6, 2, 13.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (1069, 13, 2, 26.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (1069, 20, 1, 13.00, 0.00, 13.00);
INSERT INTO public.detalle_venta VALUES (1069, 23, 4, 52.00, 0.00, 208.00);
INSERT INTO public.detalle_venta VALUES (1069, 25, 1, 79.00, 0.00, 79.00);
INSERT INTO public.detalle_venta VALUES (1070, 7, 3, 16.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (1070, 16, 1, 24.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (1071, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (1071, 24, 4, 12.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (1072, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (1072, 3, 4, 28.00, 0.00, 112.00);
INSERT INTO public.detalle_venta VALUES (1072, 26, 3, 118.00, 0.00, 354.00);
INSERT INTO public.detalle_venta VALUES (1072, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (1073, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (1073, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1074, 1, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1074, 12, 1, 22.00, 0.00, 22.00);
INSERT INTO public.detalle_venta VALUES (1074, 24, 2, 12.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (1074, 34, 2, 33.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (1075, 5, 4, 12.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (1075, 23, 1, 52.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (1075, 32, 2, 8.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (1076, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (1076, 10, 4, 35.00, 0.00, 140.00);
INSERT INTO public.detalle_venta VALUES (1076, 12, 2, 22.00, 0.00, 44.00);
INSERT INTO public.detalle_venta VALUES (1076, 13, 3, 26.00, 0.00, 78.00);
INSERT INTO public.detalle_venta VALUES (1077, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (1077, 12, 4, 22.00, 0.00, 88.00);
INSERT INTO public.detalle_venta VALUES (1077, 13, 2, 26.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (1077, 34, 4, 33.00, 0.00, 132.00);
INSERT INTO public.detalle_venta VALUES (1078, 9, 2, 18.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (1079, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1080, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (1080, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (1081, 1, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (1082, 19, 2, 27.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (1083, 6, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (1084, 18, 1, 38.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (1085, 4, 2, 68.00, 0.00, 136.00);
INSERT INTO public.detalle_venta VALUES (1086, 14, 4, 21.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (1087, 5, 2, 12.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (1087, 25, 4, 79.00, 0.00, 316.00);
INSERT INTO public.detalle_venta VALUES (1088, 7, 4, 16.00, 0.00, 64.00);
INSERT INTO public.detalle_venta VALUES (1088, 13, 2, 26.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (1088, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1089, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1090, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (1090, 13, 2, 26.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (1090, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1091, 14, 4, 21.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (1091, 27, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (1092, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (1092, 22, 3, 69.00, 0.00, 207.00);
INSERT INTO public.detalle_venta VALUES (1092, 25, 2, 79.00, 0.00, 158.00);
INSERT INTO public.detalle_venta VALUES (1093, 8, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (1093, 17, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (1094, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (1094, 23, 3, 52.00, 0.00, 156.00);
INSERT INTO public.detalle_venta VALUES (1094, 27, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (1094, 33, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (1095, 15, 1, 46.00, 0.00, 46.00);
INSERT INTO public.detalle_venta VALUES (1096, 3, 4, 28.00, 0.00, 112.00);
INSERT INTO public.detalle_venta VALUES (1096, 9, 2, 18.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (1096, 15, 2, 46.00, 0.00, 92.00);
INSERT INTO public.detalle_venta VALUES (1097, 8, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (1097, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1098, 7, 3, 16.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (1098, 26, 2, 118.00, 0.00, 236.00);
INSERT INTO public.detalle_venta VALUES (1099, 22, 3, 69.00, 0.00, 207.00);
INSERT INTO public.detalle_venta VALUES (1099, 34, 2, 33.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (1100, 3, 2, 28.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (1100, 15, 2, 46.00, 0.00, 92.00);
INSERT INTO public.detalle_venta VALUES (1100, 30, 3, 4.50, 0.00, 13.50);
INSERT INTO public.detalle_venta VALUES (1101, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (1101, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1101, 30, 3, 4.50, 0.00, 13.50);
INSERT INTO public.detalle_venta VALUES (1102, 16, 2, 24.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (1102, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (1103, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (1103, 19, 1, 27.00, 0.00, 27.00);
INSERT INTO public.detalle_venta VALUES (1103, 22, 1, 69.00, 0.00, 69.00);
INSERT INTO public.detalle_venta VALUES (1104, 19, 2, 27.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (1105, 29, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (1106, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (1106, 18, 2, 38.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (1107, 17, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (1107, 21, 1, 15.00, 0.00, 15.00);
INSERT INTO public.detalle_venta VALUES (1108, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (1108, 10, 4, 35.00, 0.00, 140.00);
INSERT INTO public.detalle_venta VALUES (1108, 23, 2, 52.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (1108, 26, 3, 118.00, 0.00, 354.00);
INSERT INTO public.detalle_venta VALUES (1109, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (1109, 23, 3, 52.00, 0.00, 156.00);
INSERT INTO public.detalle_venta VALUES (1110, 8, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (1110, 14, 1, 21.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (1111, 3, 2, 28.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (1111, 29, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (1112, 22, 4, 69.00, 0.00, 276.00);
INSERT INTO public.detalle_venta VALUES (1113, 15, 2, 46.00, 0.00, 92.00);
INSERT INTO public.detalle_venta VALUES (1114, 14, 1, 21.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (1114, 21, 1, 15.00, 0.00, 15.00);
INSERT INTO public.detalle_venta VALUES (1115, 9, 2, 18.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (1116, 3, 2, 28.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (1116, 6, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (1116, 7, 1, 16.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (1116, 27, 1, 19.00, 1.90, 17.10);
INSERT INTO public.detalle_venta VALUES (1117, 11, 2, 8.50, 0.00, 17.00);
INSERT INTO public.detalle_venta VALUES (1117, 21, 1, 15.00, 0.00, 15.00);
INSERT INTO public.detalle_venta VALUES (1117, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (1118, 10, 4, 35.00, 0.00, 140.00);
INSERT INTO public.detalle_venta VALUES (1118, 19, 3, 27.00, 0.00, 81.00);
INSERT INTO public.detalle_venta VALUES (1119, 11, 4, 8.50, 0.00, 34.00);
INSERT INTO public.detalle_venta VALUES (1120, 20, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (1120, 26, 4, 118.00, 0.00, 472.00);
INSERT INTO public.detalle_venta VALUES (1120, 34, 4, 33.00, 0.00, 132.00);
INSERT INTO public.detalle_venta VALUES (1121, 20, 2, 13.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (1121, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (1121, 33, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (1122, 1, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (1122, 6, 1, 13.00, 0.00, 13.00);
INSERT INTO public.detalle_venta VALUES (1122, 10, 4, 35.00, 0.00, 140.00);
INSERT INTO public.detalle_venta VALUES (1122, 19, 4, 27.00, 0.00, 108.00);
INSERT INTO public.detalle_venta VALUES (1123, 6, 4, 13.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (1123, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (1124, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1124, 18, 4, 38.00, 0.00, 152.00);
INSERT INTO public.detalle_venta VALUES (1125, 11, 2, 8.50, 0.00, 17.00);
INSERT INTO public.detalle_venta VALUES (1125, 22, 4, 69.00, 0.00, 276.00);
INSERT INTO public.detalle_venta VALUES (1125, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1125, 30, 1, 4.50, 0.00, 4.50);
INSERT INTO public.detalle_venta VALUES (1126, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (1126, 6, 2, 13.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (1126, 14, 1, 21.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (1127, 33, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (1128, 1, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (1128, 10, 3, 35.00, 0.00, 105.00);
INSERT INTO public.detalle_venta VALUES (1128, 32, 2, 8.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (1128, 34, 4, 33.00, 0.00, 132.00);
INSERT INTO public.detalle_venta VALUES (1129, 4, 4, 68.00, 0.00, 272.00);
INSERT INTO public.detalle_venta VALUES (1129, 22, 2, 69.00, 0.00, 138.00);
INSERT INTO public.detalle_venta VALUES (1130, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (1130, 8, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (1131, 5, 1, 12.00, 0.00, 12.00);
INSERT INTO public.detalle_venta VALUES (1131, 6, 4, 13.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (1131, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (1131, 31, 1, 98.00, 0.00, 98.00);
INSERT INTO public.detalle_venta VALUES (1132, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (1132, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (1132, 4, 2, 68.00, 0.00, 136.00);
INSERT INTO public.detalle_venta VALUES (1132, 11, 3, 8.50, 0.00, 25.50);
INSERT INTO public.detalle_venta VALUES (1133, 19, 1, 27.00, 0.00, 27.00);
INSERT INTO public.detalle_venta VALUES (1134, 9, 4, 18.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (1134, 20, 2, 13.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (1135, 10, 2, 35.00, 0.00, 70.00);
INSERT INTO public.detalle_venta VALUES (1135, 20, 4, 13.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (1136, 12, 2, 22.00, 0.00, 44.00);
INSERT INTO public.detalle_venta VALUES (1137, 15, 4, 46.00, 0.00, 184.00);
INSERT INTO public.detalle_venta VALUES (1138, 4, 4, 68.00, 0.00, 272.00);
INSERT INTO public.detalle_venta VALUES (1138, 24, 2, 12.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (1139, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (1139, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (1140, 19, 1, 27.00, 0.00, 27.00);
INSERT INTO public.detalle_venta VALUES (1141, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (1141, 34, 3, 33.00, 0.00, 99.00);
INSERT INTO public.detalle_venta VALUES (1142, 3, 3, 28.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (1143, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1144, 10, 2, 35.00, 0.00, 70.00);
INSERT INTO public.detalle_venta VALUES (1145, 20, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (1145, 23, 2, 52.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (1146, 6, 4, 13.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (1146, 9, 4, 18.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (1146, 12, 1, 22.00, 0.00, 22.00);
INSERT INTO public.detalle_venta VALUES (1146, 34, 1, 33.00, 0.00, 33.00);
INSERT INTO public.detalle_venta VALUES (1147, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (1147, 15, 3, 46.00, 0.00, 138.00);
INSERT INTO public.detalle_venta VALUES (1147, 20, 1, 13.00, 0.00, 13.00);
INSERT INTO public.detalle_venta VALUES (1148, 4, 3, 68.00, 0.00, 204.00);
INSERT INTO public.detalle_venta VALUES (1148, 10, 2, 35.00, 0.00, 70.00);
INSERT INTO public.detalle_venta VALUES (1149, 3, 4, 28.00, 0.00, 112.00);
INSERT INTO public.detalle_venta VALUES (1149, 7, 4, 16.00, 0.00, 64.00);
INSERT INTO public.detalle_venta VALUES (1149, 25, 4, 79.00, 31.60, 284.40);
INSERT INTO public.detalle_venta VALUES (1149, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (1150, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (1150, 8, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (1150, 13, 1, 26.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (1150, 29, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (1151, 1, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1151, 16, 1, 24.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (1151, 17, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (1151, 20, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (1152, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1153, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1153, 15, 2, 46.00, 0.00, 92.00);
INSERT INTO public.detalle_venta VALUES (1154, 14, 1, 21.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (1154, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (1154, 31, 3, 98.00, 0.00, 294.00);
INSERT INTO public.detalle_venta VALUES (1155, 5, 3, 12.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (1155, 7, 1, 16.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (1155, 9, 2, 18.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (1155, 13, 4, 26.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (1156, 6, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (1156, 7, 4, 16.00, 0.00, 64.00);
INSERT INTO public.detalle_venta VALUES (1156, 9, 4, 18.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (1156, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (1157, 3, 3, 28.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (1158, 12, 3, 22.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (1158, 19, 4, 27.00, 0.00, 108.00);
INSERT INTO public.detalle_venta VALUES (1158, 24, 2, 12.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (1159, 6, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (1159, 9, 2, 18.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (1159, 12, 1, 22.00, 0.00, 22.00);
INSERT INTO public.detalle_venta VALUES (1159, 21, 1, 15.00, 0.00, 15.00);
INSERT INTO public.detalle_venta VALUES (1160, 14, 4, 21.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (1160, 20, 1, 13.00, 0.00, 13.00);
INSERT INTO public.detalle_venta VALUES (1161, 17, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (1161, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (1162, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1163, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (1163, 9, 2, 18.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (1163, 13, 4, 26.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (1164, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (1164, 8, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (1164, 18, 3, 38.00, 0.00, 114.00);
INSERT INTO public.detalle_venta VALUES (1165, 7, 3, 16.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (1166, 8, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (1166, 25, 1, 79.00, 7.90, 71.10);
INSERT INTO public.detalle_venta VALUES (1166, 26, 3, 118.00, 35.40, 318.60);
INSERT INTO public.detalle_venta VALUES (1166, 29, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (1167, 30, 4, 4.50, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (1168, 6, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (1169, 11, 2, 8.50, 0.00, 17.00);
INSERT INTO public.detalle_venta VALUES (1169, 21, 3, 15.00, 0.00, 45.00);
INSERT INTO public.detalle_venta VALUES (1169, 31, 3, 98.00, 0.00, 294.00);
INSERT INTO public.detalle_venta VALUES (1170, 5, 2, 12.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (1170, 25, 2, 79.00, 15.80, 142.20);
INSERT INTO public.detalle_venta VALUES (1170, 33, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (1171, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (1171, 15, 4, 46.00, 0.00, 184.00);
INSERT INTO public.detalle_venta VALUES (1171, 28, 1, 7.00, 0.00, 7.00);
INSERT INTO public.detalle_venta VALUES (1172, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (1172, 17, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (1172, 18, 1, 38.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (1173, 3, 1, 28.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (1173, 15, 2, 46.00, 0.00, 92.00);
INSERT INTO public.detalle_venta VALUES (1173, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1174, 16, 3, 24.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (1175, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (1176, 7, 3, 16.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (1177, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (1177, 8, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (1177, 12, 3, 22.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (1178, 13, 3, 26.00, 0.00, 78.00);
INSERT INTO public.detalle_venta VALUES (1178, 25, 2, 79.00, 15.80, 142.20);
INSERT INTO public.detalle_venta VALUES (1179, 18, 2, 38.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (1179, 21, 3, 15.00, 0.00, 45.00);
INSERT INTO public.detalle_venta VALUES (1179, 22, 4, 69.00, 0.00, 276.00);
INSERT INTO public.detalle_venta VALUES (1180, 5, 1, 12.00, 0.00, 12.00);
INSERT INTO public.detalle_venta VALUES (1180, 19, 4, 27.00, 0.00, 108.00);
INSERT INTO public.detalle_venta VALUES (1181, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (1181, 19, 4, 27.00, 0.00, 108.00);
INSERT INTO public.detalle_venta VALUES (1182, 6, 4, 13.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (1183, 5, 3, 12.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (1183, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (1183, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (1183, 32, 3, 8.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (1184, 16, 1, 24.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (1185, 14, 4, 21.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (1185, 29, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (1186, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (1186, 5, 2, 12.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (1186, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1186, 33, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (1187, 1, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (1187, 3, 3, 28.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (1187, 16, 2, 24.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (1187, 23, 3, 52.00, 0.00, 156.00);
INSERT INTO public.detalle_venta VALUES (1188, 13, 3, 26.00, 0.00, 78.00);
INSERT INTO public.detalle_venta VALUES (1188, 25, 4, 79.00, 31.60, 284.40);
INSERT INTO public.detalle_venta VALUES (1188, 26, 3, 118.00, 35.40, 318.60);
INSERT INTO public.detalle_venta VALUES (1188, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1189, 16, 1, 24.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (1189, 29, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (1190, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (1191, 5, 1, 12.00, 0.00, 12.00);
INSERT INTO public.detalle_venta VALUES (1191, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (1191, 25, 2, 79.00, 15.80, 142.20);
INSERT INTO public.detalle_venta VALUES (1191, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (1192, 4, 1, 68.00, 0.00, 68.00);
INSERT INTO public.detalle_venta VALUES (1193, 5, 3, 12.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (1193, 11, 3, 8.50, 0.00, 25.50);
INSERT INTO public.detalle_venta VALUES (1193, 17, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (1193, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1194, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (1195, 9, 4, 18.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (1195, 32, 3, 8.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (1196, 15, 1, 46.00, 0.00, 46.00);
INSERT INTO public.detalle_venta VALUES (1197, 18, 1, 38.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (1198, 1, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1199, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (1200, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1200, 4, 2, 68.00, 0.00, 136.00);
INSERT INTO public.detalle_venta VALUES (1200, 21, 4, 15.00, 0.00, 60.00);
INSERT INTO public.detalle_venta VALUES (1201, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (1201, 11, 1, 8.50, 0.00, 8.50);
INSERT INTO public.detalle_venta VALUES (1201, 24, 4, 12.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (1202, 7, 4, 16.00, 0.00, 64.00);
INSERT INTO public.detalle_venta VALUES (1202, 12, 1, 22.00, 0.00, 22.00);
INSERT INTO public.detalle_venta VALUES (1203, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (1203, 14, 3, 21.00, 0.00, 63.00);
INSERT INTO public.detalle_venta VALUES (1203, 17, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (1203, 29, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (1204, 13, 1, 26.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (1204, 20, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (1204, 27, 1, 19.00, 1.90, 17.10);
INSERT INTO public.detalle_venta VALUES (1204, 28, 1, 7.00, 0.00, 7.00);
INSERT INTO public.detalle_venta VALUES (1205, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (1205, 3, 3, 28.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (1205, 33, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (1206, 30, 1, 4.50, 0.00, 4.50);
INSERT INTO public.detalle_venta VALUES (1207, 6, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (1207, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (1208, 11, 3, 8.50, 0.00, 25.50);
INSERT INTO public.detalle_venta VALUES (1208, 17, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (1209, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1209, 9, 4, 18.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (1209, 12, 4, 22.00, 0.00, 88.00);
INSERT INTO public.detalle_venta VALUES (1209, 28, 3, 7.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (1210, 3, 1, 28.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (1211, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (1211, 3, 1, 28.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (1211, 11, 4, 8.50, 0.00, 34.00);
INSERT INTO public.detalle_venta VALUES (1212, 6, 4, 13.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (1213, 15, 1, 46.00, 0.00, 46.00);
INSERT INTO public.detalle_venta VALUES (1214, 13, 3, 26.00, 0.00, 78.00);
INSERT INTO public.detalle_venta VALUES (1214, 15, 2, 46.00, 0.00, 92.00);
INSERT INTO public.detalle_venta VALUES (1214, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1214, 31, 3, 98.00, 0.00, 294.00);
INSERT INTO public.detalle_venta VALUES (1215, 15, 3, 46.00, 0.00, 138.00);
INSERT INTO public.detalle_venta VALUES (1215, 24, 3, 12.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (1216, 19, 2, 27.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (1217, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1217, 7, 4, 16.00, 0.00, 64.00);
INSERT INTO public.detalle_venta VALUES (1217, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (1217, 25, 3, 79.00, 23.70, 213.30);
INSERT INTO public.detalle_venta VALUES (1218, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (1218, 17, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (1218, 25, 2, 79.00, 15.80, 142.20);
INSERT INTO public.detalle_venta VALUES (1218, 27, 4, 19.00, 7.60, 68.40);
INSERT INTO public.detalle_venta VALUES (1219, 18, 2, 38.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (1219, 27, 4, 19.00, 7.60, 68.40);
INSERT INTO public.detalle_venta VALUES (1220, 4, 2, 68.00, 0.00, 136.00);
INSERT INTO public.detalle_venta VALUES (1220, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (1220, 17, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (1220, 20, 2, 13.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (1221, 9, 2, 18.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (1221, 29, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (1221, 30, 2, 4.50, 0.00, 9.00);
INSERT INTO public.detalle_venta VALUES (1222, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (1222, 7, 2, 16.00, 0.00, 32.00);
INSERT INTO public.detalle_venta VALUES (1223, 12, 2, 22.00, 0.00, 44.00);
INSERT INTO public.detalle_venta VALUES (1223, 15, 1, 46.00, 0.00, 46.00);
INSERT INTO public.detalle_venta VALUES (1224, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1224, 9, 4, 18.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (1224, 21, 1, 15.00, 0.00, 15.00);
INSERT INTO public.detalle_venta VALUES (1224, 32, 4, 8.00, 0.00, 32.00);
INSERT INTO public.detalle_venta VALUES (1225, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1225, 7, 1, 16.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (1225, 14, 2, 21.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (1225, 34, 1, 33.00, 0.00, 33.00);
INSERT INTO public.detalle_venta VALUES (1226, 9, 2, 18.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (1227, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (1227, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (1228, 19, 3, 27.00, 0.00, 81.00);
INSERT INTO public.detalle_venta VALUES (1228, 23, 3, 52.00, 0.00, 156.00);
INSERT INTO public.detalle_venta VALUES (1229, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (1229, 7, 4, 16.00, 0.00, 64.00);
INSERT INTO public.detalle_venta VALUES (1229, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (1229, 20, 1, 13.00, 0.00, 13.00);
INSERT INTO public.detalle_venta VALUES (1230, 11, 4, 8.50, 0.00, 34.00);
INSERT INTO public.detalle_venta VALUES (1231, 16, 4, 24.00, 0.00, 96.00);
INSERT INTO public.detalle_venta VALUES (1231, 34, 4, 33.00, 0.00, 132.00);
INSERT INTO public.detalle_venta VALUES (1232, 4, 1, 68.00, 0.00, 68.00);
INSERT INTO public.detalle_venta VALUES (1232, 14, 2, 21.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (1233, 14, 1, 21.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (1233, 15, 2, 46.00, 0.00, 92.00);
INSERT INTO public.detalle_venta VALUES (1234, 1, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (1234, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (1234, 21, 3, 15.00, 0.00, 45.00);
INSERT INTO public.detalle_venta VALUES (1234, 30, 1, 4.50, 0.00, 4.50);
INSERT INTO public.detalle_venta VALUES (1235, 4, 4, 68.00, 0.00, 272.00);
INSERT INTO public.detalle_venta VALUES (1235, 34, 4, 33.00, 0.00, 132.00);
INSERT INTO public.detalle_venta VALUES (1236, 1, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (1236, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (1236, 3, 1, 28.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (1236, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (1237, 7, 1, 16.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (1238, 12, 1, 22.00, 0.00, 22.00);
INSERT INTO public.detalle_venta VALUES (1238, 34, 4, 33.00, 0.00, 132.00);
INSERT INTO public.detalle_venta VALUES (1239, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1239, 13, 4, 26.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (1240, 3, 4, 28.00, 0.00, 112.00);
INSERT INTO public.detalle_venta VALUES (1240, 20, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (1241, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (1241, 22, 4, 69.00, 0.00, 276.00);
INSERT INTO public.detalle_venta VALUES (1241, 25, 3, 79.00, 0.00, 237.00);
INSERT INTO public.detalle_venta VALUES (1241, 32, 3, 8.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (1242, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (1242, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (1243, 4, 3, 68.00, 0.00, 204.00);
INSERT INTO public.detalle_venta VALUES (1243, 27, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (1243, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (1243, 32, 2, 8.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (1244, 8, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (1244, 16, 1, 24.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (1244, 34, 4, 33.00, 0.00, 132.00);
INSERT INTO public.detalle_venta VALUES (1245, 4, 3, 68.00, 0.00, 204.00);
INSERT INTO public.detalle_venta VALUES (1245, 12, 3, 22.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (1245, 15, 1, 46.00, 0.00, 46.00);
INSERT INTO public.detalle_venta VALUES (1246, 6, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (1247, 7, 1, 16.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (1247, 14, 3, 21.00, 0.00, 63.00);
INSERT INTO public.detalle_venta VALUES (1248, 11, 1, 8.50, 0.00, 8.50);
INSERT INTO public.detalle_venta VALUES (1248, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1248, 34, 1, 33.00, 0.00, 33.00);
INSERT INTO public.detalle_venta VALUES (1249, 7, 3, 16.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (1249, 14, 3, 21.00, 0.00, 63.00);
INSERT INTO public.detalle_venta VALUES (1250, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (1250, 3, 4, 28.00, 0.00, 112.00);
INSERT INTO public.detalle_venta VALUES (1250, 25, 1, 79.00, 0.00, 79.00);
INSERT INTO public.detalle_venta VALUES (1251, 24, 3, 12.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (1251, 25, 1, 79.00, 0.00, 79.00);
INSERT INTO public.detalle_venta VALUES (1252, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (1252, 8, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (1252, 18, 4, 38.00, 0.00, 152.00);
INSERT INTO public.detalle_venta VALUES (1252, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1253, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (1254, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (1254, 5, 1, 12.00, 0.00, 12.00);
INSERT INTO public.detalle_venta VALUES (1254, 19, 4, 27.00, 0.00, 108.00);
INSERT INTO public.detalle_venta VALUES (1254, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (1255, 22, 4, 69.00, 0.00, 276.00);
INSERT INTO public.detalle_venta VALUES (1256, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (1256, 34, 4, 33.00, 0.00, 132.00);
INSERT INTO public.detalle_venta VALUES (1257, 20, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (1257, 33, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (1258, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1259, 1, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1259, 17, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (1259, 18, 4, 38.00, 0.00, 152.00);
INSERT INTO public.detalle_venta VALUES (1259, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1260, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (1261, 18, 3, 38.00, 0.00, 114.00);
INSERT INTO public.detalle_venta VALUES (1261, 20, 2, 13.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (1262, 3, 2, 28.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (1262, 8, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (1262, 14, 1, 21.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (1262, 18, 1, 38.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (1263, 24, 2, 12.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (1263, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (1264, 20, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (1265, 10, 4, 35.00, 0.00, 140.00);
INSERT INTO public.detalle_venta VALUES (1266, 11, 3, 8.50, 0.00, 25.50);
INSERT INTO public.detalle_venta VALUES (1266, 22, 1, 69.00, 0.00, 69.00);
INSERT INTO public.detalle_venta VALUES (1267, 7, 3, 16.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (1268, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (1268, 4, 1, 68.00, 0.00, 68.00);
INSERT INTO public.detalle_venta VALUES (1268, 27, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (1269, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (1269, 10, 1, 35.00, 0.00, 35.00);
INSERT INTO public.detalle_venta VALUES (1269, 14, 4, 21.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (1270, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1270, 21, 3, 15.00, 0.00, 45.00);
INSERT INTO public.detalle_venta VALUES (1271, 13, 3, 26.00, 0.00, 78.00);
INSERT INTO public.detalle_venta VALUES (1272, 24, 3, 12.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (1272, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1273, 11, 2, 8.50, 0.00, 17.00);
INSERT INTO public.detalle_venta VALUES (1273, 22, 1, 69.00, 0.00, 69.00);
INSERT INTO public.detalle_venta VALUES (1273, 23, 2, 52.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (1273, 33, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (1274, 31, 4, 98.00, 0.00, 392.00);
INSERT INTO public.detalle_venta VALUES (1275, 11, 4, 8.50, 0.00, 34.00);
INSERT INTO public.detalle_venta VALUES (1275, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1276, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1276, 8, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (1276, 19, 2, 27.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (1276, 31, 4, 98.00, 0.00, 392.00);
INSERT INTO public.detalle_venta VALUES (1277, 1, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1277, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (1278, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (1278, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (1279, 29, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (1280, 4, 2, 68.00, 0.00, 136.00);
INSERT INTO public.detalle_venta VALUES (1281, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (1281, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (1282, 8, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (1283, 1, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (1283, 17, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (1284, 25, 4, 79.00, 0.00, 316.00);
INSERT INTO public.detalle_venta VALUES (1284, 34, 3, 33.00, 0.00, 99.00);
INSERT INTO public.detalle_venta VALUES (1285, 12, 1, 22.00, 0.00, 22.00);
INSERT INTO public.detalle_venta VALUES (1285, 24, 4, 12.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (1286, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1286, 21, 2, 15.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (1287, 3, 3, 28.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (1288, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (1289, 12, 2, 22.00, 0.00, 44.00);
INSERT INTO public.detalle_venta VALUES (1290, 12, 2, 22.00, 0.00, 44.00);
INSERT INTO public.detalle_venta VALUES (1290, 16, 3, 24.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (1291, 25, 3, 79.00, 0.00, 237.00);
INSERT INTO public.detalle_venta VALUES (1292, 7, 2, 16.00, 0.00, 32.00);
INSERT INTO public.detalle_venta VALUES (1293, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (1293, 18, 3, 38.00, 0.00, 114.00);
INSERT INTO public.detalle_venta VALUES (1293, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1294, 8, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (1294, 11, 3, 8.50, 0.00, 25.50);
INSERT INTO public.detalle_venta VALUES (1294, 31, 4, 98.00, 0.00, 392.00);
INSERT INTO public.detalle_venta VALUES (1295, 6, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (1295, 11, 4, 8.50, 0.00, 34.00);
INSERT INTO public.detalle_venta VALUES (1295, 18, 1, 38.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (1296, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (1296, 24, 4, 12.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (1296, 28, 1, 7.00, 0.00, 7.00);
INSERT INTO public.detalle_venta VALUES (1296, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1297, 5, 2, 12.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (1298, 24, 3, 12.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (1299, 17, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (1299, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (1300, 1, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1300, 23, 4, 52.00, 0.00, 208.00);
INSERT INTO public.detalle_venta VALUES (1301, 17, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (1302, 8, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (1302, 9, 4, 18.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (1302, 23, 2, 52.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (1302, 25, 3, 79.00, 0.00, 237.00);
INSERT INTO public.detalle_venta VALUES (1303, 21, 1, 15.00, 0.00, 15.00);
INSERT INTO public.detalle_venta VALUES (1303, 30, 4, 4.50, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (1304, 28, 1, 7.00, 0.00, 7.00);
INSERT INTO public.detalle_venta VALUES (1304, 30, 2, 4.50, 0.00, 9.00);
INSERT INTO public.detalle_venta VALUES (1305, 14, 4, 21.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (1306, 22, 3, 69.00, 0.00, 207.00);
INSERT INTO public.detalle_venta VALUES (1306, 25, 4, 79.00, 0.00, 316.00);
INSERT INTO public.detalle_venta VALUES (1307, 13, 1, 26.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (1308, 4, 2, 68.00, 0.00, 136.00);
INSERT INTO public.detalle_venta VALUES (1309, 4, 4, 68.00, 0.00, 272.00);
INSERT INTO public.detalle_venta VALUES (1309, 33, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (1310, 19, 3, 27.00, 0.00, 81.00);
INSERT INTO public.detalle_venta VALUES (1311, 13, 1, 26.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (1312, 25, 2, 79.00, 0.00, 158.00);
INSERT INTO public.detalle_venta VALUES (1313, 25, 4, 79.00, 0.00, 316.00);
INSERT INTO public.detalle_venta VALUES (1314, 4, 1, 68.00, 0.00, 68.00);
INSERT INTO public.detalle_venta VALUES (1314, 5, 4, 12.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (1314, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1315, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1315, 17, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (1316, 1, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (1316, 4, 1, 68.00, 0.00, 68.00);
INSERT INTO public.detalle_venta VALUES (1316, 32, 1, 8.00, 0.00, 8.00);
INSERT INTO public.detalle_venta VALUES (1317, 1, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1317, 11, 1, 8.50, 0.00, 8.50);
INSERT INTO public.detalle_venta VALUES (1318, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1318, 34, 1, 33.00, 0.00, 33.00);
INSERT INTO public.detalle_venta VALUES (1319, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (1320, 1, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1320, 20, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (1321, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (1321, 7, 1, 16.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (1321, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (1322, 7, 4, 16.00, 0.00, 64.00);
INSERT INTO public.detalle_venta VALUES (1323, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1324, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (1324, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (1324, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (1324, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (1325, 7, 1, 16.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (1325, 23, 2, 52.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (1325, 25, 2, 79.00, 0.00, 158.00);
INSERT INTO public.detalle_venta VALUES (1326, 1, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (1326, 16, 4, 24.00, 0.00, 96.00);
INSERT INTO public.detalle_venta VALUES (1326, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1327, 3, 2, 28.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (1327, 15, 3, 46.00, 0.00, 138.00);
INSERT INTO public.detalle_venta VALUES (1327, 25, 3, 79.00, 0.00, 237.00);
INSERT INTO public.detalle_venta VALUES (1327, 27, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (1328, 13, 1, 26.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (1328, 19, 4, 27.00, 0.00, 108.00);
INSERT INTO public.detalle_venta VALUES (1329, 19, 2, 27.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (1330, 1, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1330, 20, 1, 13.00, 0.00, 13.00);
INSERT INTO public.detalle_venta VALUES (1330, 31, 2, 98.00, 0.00, 196.00);
INSERT INTO public.detalle_venta VALUES (1331, 10, 2, 35.00, 0.00, 70.00);
INSERT INTO public.detalle_venta VALUES (1331, 17, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (1331, 22, 4, 69.00, 0.00, 276.00);
INSERT INTO public.detalle_venta VALUES (1331, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (1332, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (1332, 14, 1, 21.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (1332, 32, 2, 8.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (1333, 9, 2, 18.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (1333, 10, 1, 35.00, 0.00, 35.00);
INSERT INTO public.detalle_venta VALUES (1334, 1, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1334, 13, 4, 26.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (1335, 1, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1335, 24, 2, 12.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (1336, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (1336, 11, 2, 8.50, 0.00, 17.00);
INSERT INTO public.detalle_venta VALUES (1336, 17, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (1336, 21, 1, 15.00, 0.00, 15.00);
INSERT INTO public.detalle_venta VALUES (1337, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (1338, 4, 1, 68.00, 0.00, 68.00);
INSERT INTO public.detalle_venta VALUES (1338, 21, 4, 15.00, 0.00, 60.00);
INSERT INTO public.detalle_venta VALUES (1339, 11, 2, 8.50, 0.00, 17.00);
INSERT INTO public.detalle_venta VALUES (1340, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1341, 3, 4, 28.00, 0.00, 112.00);
INSERT INTO public.detalle_venta VALUES (1342, 11, 4, 8.50, 0.00, 34.00);
INSERT INTO public.detalle_venta VALUES (1343, 9, 2, 18.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (1343, 21, 4, 15.00, 0.00, 60.00);
INSERT INTO public.detalle_venta VALUES (1343, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (1344, 34, 2, 33.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (1345, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (1345, 21, 3, 15.00, 0.00, 45.00);
INSERT INTO public.detalle_venta VALUES (1346, 13, 2, 26.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (1346, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1347, 25, 2, 79.00, 0.00, 158.00);
INSERT INTO public.detalle_venta VALUES (1348, 7, 2, 16.00, 0.00, 32.00);
INSERT INTO public.detalle_venta VALUES (1348, 15, 4, 46.00, 0.00, 184.00);
INSERT INTO public.detalle_venta VALUES (1348, 27, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (1349, 8, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (1349, 20, 2, 13.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (1349, 23, 4, 52.00, 0.00, 208.00);
INSERT INTO public.detalle_venta VALUES (1350, 13, 1, 26.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (1350, 34, 4, 33.00, 0.00, 132.00);
INSERT INTO public.detalle_venta VALUES (1351, 9, 2, 18.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (1351, 10, 3, 35.00, 0.00, 105.00);
INSERT INTO public.detalle_venta VALUES (1352, 5, 2, 12.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (1352, 13, 1, 26.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (1353, 18, 3, 38.00, 0.00, 114.00);
INSERT INTO public.detalle_venta VALUES (1353, 24, 4, 12.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (1353, 33, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (1354, 14, 4, 21.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (1354, 18, 1, 38.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (1355, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1355, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (1355, 3, 3, 28.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (1356, 6, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (1357, 6, 4, 13.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (1357, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1358, 4, 2, 68.00, 0.00, 136.00);
INSERT INTO public.detalle_venta VALUES (1358, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (1358, 15, 3, 46.00, 0.00, 138.00);
INSERT INTO public.detalle_venta VALUES (1359, 10, 1, 35.00, 0.00, 35.00);
INSERT INTO public.detalle_venta VALUES (1359, 12, 2, 22.00, 0.00, 44.00);
INSERT INTO public.detalle_venta VALUES (1360, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (1361, 9, 4, 18.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (1362, 3, 2, 28.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (1362, 23, 2, 52.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (1363, 7, 4, 16.00, 0.00, 64.00);
INSERT INTO public.detalle_venta VALUES (1363, 28, 1, 7.00, 0.00, 7.00);
INSERT INTO public.detalle_venta VALUES (1363, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (1363, 30, 4, 4.50, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (1364, 16, 1, 24.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (1364, 18, 1, 38.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (1365, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (1366, 26, 3, 118.00, 0.00, 354.00);
INSERT INTO public.detalle_venta VALUES (1367, 28, 3, 7.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (1368, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (1368, 9, 2, 18.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (1368, 17, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (1368, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1369, 28, 1, 7.00, 0.00, 7.00);
INSERT INTO public.detalle_venta VALUES (1370, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (1370, 17, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (1370, 25, 2, 79.00, 0.00, 158.00);
INSERT INTO public.detalle_venta VALUES (1371, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (1371, 7, 3, 16.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (1371, 30, 4, 4.50, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (1372, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (1373, 8, 2, 19.00, 4.56, 33.44);
INSERT INTO public.detalle_venta VALUES (1374, 1, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1374, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (1374, 32, 2, 8.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (1375, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (1376, 5, 4, 12.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (1376, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (1376, 25, 3, 79.00, 0.00, 237.00);
INSERT INTO public.detalle_venta VALUES (1376, 34, 4, 33.00, 0.00, 132.00);
INSERT INTO public.detalle_venta VALUES (1377, 1, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1377, 9, 2, 18.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (1377, 27, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (1378, 18, 2, 38.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (1378, 20, 2, 13.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (1379, 11, 3, 8.50, 0.00, 25.50);
INSERT INTO public.detalle_venta VALUES (1379, 13, 2, 26.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (1379, 20, 4, 13.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (1379, 26, 3, 118.00, 0.00, 354.00);
INSERT INTO public.detalle_venta VALUES (1380, 6, 1, 13.00, 0.00, 13.00);
INSERT INTO public.detalle_venta VALUES (1381, 3, 3, 28.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (1381, 4, 2, 68.00, 0.00, 136.00);
INSERT INTO public.detalle_venta VALUES (1381, 5, 3, 12.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (1381, 8, 2, 19.00, 4.56, 33.44);
INSERT INTO public.detalle_venta VALUES (1382, 7, 4, 16.00, 0.00, 64.00);
INSERT INTO public.detalle_venta VALUES (1382, 8, 1, 19.00, 2.28, 16.72);
INSERT INTO public.detalle_venta VALUES (1383, 5, 3, 12.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (1383, 14, 3, 21.00, 7.56, 55.44);
INSERT INTO public.detalle_venta VALUES (1383, 34, 4, 33.00, 0.00, 132.00);
INSERT INTO public.detalle_venta VALUES (1384, 14, 1, 21.00, 2.52, 18.48);
INSERT INTO public.detalle_venta VALUES (1385, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (1385, 3, 2, 28.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (1385, 30, 3, 4.50, 0.00, 13.50);
INSERT INTO public.detalle_venta VALUES (1386, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1386, 21, 1, 15.00, 0.00, 15.00);
INSERT INTO public.detalle_venta VALUES (1387, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (1388, 13, 1, 26.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (1389, 20, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (1389, 21, 3, 15.00, 0.00, 45.00);
INSERT INTO public.detalle_venta VALUES (1390, 8, 2, 19.00, 4.56, 33.44);
INSERT INTO public.detalle_venta VALUES (1390, 14, 2, 21.00, 5.04, 36.96);
INSERT INTO public.detalle_venta VALUES (1390, 23, 2, 52.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (1391, 14, 2, 21.00, 5.04, 36.96);
INSERT INTO public.detalle_venta VALUES (1392, 10, 2, 35.00, 0.00, 70.00);
INSERT INTO public.detalle_venta VALUES (1393, 1, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (1393, 10, 4, 35.00, 0.00, 140.00);
INSERT INTO public.detalle_venta VALUES (1394, 9, 2, 18.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (1395, 7, 4, 16.00, 0.00, 64.00);
INSERT INTO public.detalle_venta VALUES (1396, 4, 1, 68.00, 0.00, 68.00);
INSERT INTO public.detalle_venta VALUES (1396, 25, 3, 79.00, 0.00, 237.00);
INSERT INTO public.detalle_venta VALUES (1397, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (1397, 4, 3, 68.00, 0.00, 204.00);
INSERT INTO public.detalle_venta VALUES (1397, 18, 3, 38.00, 0.00, 114.00);
INSERT INTO public.detalle_venta VALUES (1398, 34, 4, 33.00, 0.00, 132.00);
INSERT INTO public.detalle_venta VALUES (1399, 1, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (1399, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (1399, 9, 4, 18.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (1399, 31, 1, 98.00, 0.00, 98.00);
INSERT INTO public.detalle_venta VALUES (1400, 3, 1, 28.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (1400, 8, 2, 19.00, 4.56, 33.44);
INSERT INTO public.detalle_venta VALUES (1400, 16, 4, 24.00, 0.00, 96.00);
INSERT INTO public.detalle_venta VALUES (1401, 4, 2, 68.00, 0.00, 136.00);
INSERT INTO public.detalle_venta VALUES (1401, 34, 2, 33.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (1402, 3, 1, 28.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (1402, 24, 3, 12.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (1403, 3, 3, 28.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (1403, 26, 4, 118.00, 0.00, 472.00);
INSERT INTO public.detalle_venta VALUES (1403, 29, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (1404, 1, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (1404, 7, 4, 16.00, 0.00, 64.00);
INSERT INTO public.detalle_venta VALUES (1404, 8, 3, 19.00, 6.84, 50.16);
INSERT INTO public.detalle_venta VALUES (1404, 11, 3, 8.50, 0.00, 25.50);
INSERT INTO public.detalle_venta VALUES (1405, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (1405, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (1406, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (1406, 19, 4, 27.00, 0.00, 108.00);
INSERT INTO public.detalle_venta VALUES (1407, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (1407, 23, 4, 52.00, 0.00, 208.00);
INSERT INTO public.detalle_venta VALUES (1407, 27, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (1407, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (1408, 11, 2, 8.50, 0.00, 17.00);
INSERT INTO public.detalle_venta VALUES (1409, 17, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (1409, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (1410, 25, 2, 79.00, 0.00, 158.00);
INSERT INTO public.detalle_venta VALUES (1410, 32, 3, 8.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (1411, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1411, 4, 3, 68.00, 0.00, 204.00);
INSERT INTO public.detalle_venta VALUES (1411, 25, 3, 79.00, 0.00, 237.00);
INSERT INTO public.detalle_venta VALUES (1411, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1412, 6, 1, 13.00, 0.00, 13.00);
INSERT INTO public.detalle_venta VALUES (1412, 7, 4, 16.00, 0.00, 64.00);
INSERT INTO public.detalle_venta VALUES (1412, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (1412, 18, 1, 38.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (1413, 14, 3, 21.00, 7.56, 55.44);
INSERT INTO public.detalle_venta VALUES (1413, 15, 2, 46.00, 0.00, 92.00);
INSERT INTO public.detalle_venta VALUES (1413, 17, 1, 19.00, 0.00, 19.00);
INSERT INTO public.detalle_venta VALUES (1414, 3, 3, 28.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (1414, 10, 4, 35.00, 0.00, 140.00);
INSERT INTO public.detalle_venta VALUES (1414, 15, 2, 46.00, 0.00, 92.00);
INSERT INTO public.detalle_venta VALUES (1414, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1415, 14, 2, 21.00, 5.04, 36.96);
INSERT INTO public.detalle_venta VALUES (1416, 28, 3, 7.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (1417, 9, 4, 18.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (1417, 21, 2, 15.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (1417, 33, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (1418, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (1418, 30, 2, 4.50, 0.00, 9.00);
INSERT INTO public.detalle_venta VALUES (1419, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (1419, 28, 1, 7.00, 0.00, 7.00);
INSERT INTO public.detalle_venta VALUES (1420, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1420, 8, 2, 19.00, 4.56, 33.44);
INSERT INTO public.detalle_venta VALUES (1420, 28, 1, 7.00, 0.00, 7.00);
INSERT INTO public.detalle_venta VALUES (1420, 31, 2, 98.00, 0.00, 196.00);
INSERT INTO public.detalle_venta VALUES (1421, 18, 4, 38.00, 0.00, 152.00);
INSERT INTO public.detalle_venta VALUES (1421, 22, 4, 69.00, 0.00, 276.00);
INSERT INTO public.detalle_venta VALUES (1422, 25, 4, 79.00, 0.00, 316.00);
INSERT INTO public.detalle_venta VALUES (1422, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1422, 34, 4, 33.00, 0.00, 132.00);
INSERT INTO public.detalle_venta VALUES (1423, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (1423, 14, 1, 21.00, 2.52, 18.48);
INSERT INTO public.detalle_venta VALUES (1423, 16, 3, 24.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (1424, 7, 4, 16.00, 0.00, 64.00);
INSERT INTO public.detalle_venta VALUES (1425, 10, 2, 35.00, 0.00, 70.00);
INSERT INTO public.detalle_venta VALUES (1425, 13, 2, 26.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (1425, 34, 3, 33.00, 0.00, 99.00);
INSERT INTO public.detalle_venta VALUES (1426, 12, 4, 22.00, 0.00, 88.00);
INSERT INTO public.detalle_venta VALUES (1426, 15, 1, 46.00, 0.00, 46.00);
INSERT INTO public.detalle_venta VALUES (1427, 26, 2, 118.00, 0.00, 236.00);
INSERT INTO public.detalle_venta VALUES (1428, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (1428, 9, 2, 18.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (1428, 11, 2, 8.50, 0.00, 17.00);
INSERT INTO public.detalle_venta VALUES (1428, 21, 1, 15.00, 0.00, 15.00);
INSERT INTO public.detalle_venta VALUES (1429, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (1429, 25, 3, 79.00, 0.00, 237.00);
INSERT INTO public.detalle_venta VALUES (1430, 28, 3, 7.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (1431, 15, 2, 46.00, 0.00, 92.00);
INSERT INTO public.detalle_venta VALUES (1432, 14, 1, 21.00, 2.52, 18.48);
INSERT INTO public.detalle_venta VALUES (1432, 20, 4, 13.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (1433, 12, 4, 22.00, 0.00, 88.00);
INSERT INTO public.detalle_venta VALUES (1433, 16, 4, 24.00, 0.00, 96.00);
INSERT INTO public.detalle_venta VALUES (1433, 34, 4, 33.00, 0.00, 132.00);
INSERT INTO public.detalle_venta VALUES (1434, 29, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (1434, 33, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (1435, 15, 2, 46.00, 0.00, 92.00);
INSERT INTO public.detalle_venta VALUES (1436, 4, 1, 68.00, 0.00, 68.00);
INSERT INTO public.detalle_venta VALUES (1436, 6, 4, 13.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (1436, 13, 1, 26.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (1436, 21, 3, 15.00, 0.00, 45.00);
INSERT INTO public.detalle_venta VALUES (1437, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (1437, 9, 2, 18.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (1437, 12, 4, 22.00, 0.00, 88.00);
INSERT INTO public.detalle_venta VALUES (1437, 26, 4, 118.00, 0.00, 472.00);
INSERT INTO public.detalle_venta VALUES (1438, 20, 2, 13.00, 0.00, 26.00);
INSERT INTO public.detalle_venta VALUES (1439, 7, 1, 16.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (1440, 9, 2, 18.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (1440, 24, 3, 12.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (1440, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (1441, 12, 3, 22.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (1442, 14, 2, 21.00, 5.04, 36.96);
INSERT INTO public.detalle_venta VALUES (1443, 9, 4, 18.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (1444, 10, 3, 35.00, 0.00, 105.00);
INSERT INTO public.detalle_venta VALUES (1444, 25, 3, 79.00, 0.00, 237.00);
INSERT INTO public.detalle_venta VALUES (1444, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (1445, 7, 4, 16.00, 0.00, 64.00);
INSERT INTO public.detalle_venta VALUES (1445, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (1446, 28, 3, 7.00, 0.00, 21.00);
INSERT INTO public.detalle_venta VALUES (1447, 3, 3, 28.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (1448, 1, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (1448, 8, 4, 19.00, 9.12, 66.88);
INSERT INTO public.detalle_venta VALUES (1449, 4, 1, 68.00, 0.00, 68.00);
INSERT INTO public.detalle_venta VALUES (1450, 2, 3, 14.00, 0.00, 42.00);
INSERT INTO public.detalle_venta VALUES (1450, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1451, 5, 1, 12.00, 0.00, 12.00);
INSERT INTO public.detalle_venta VALUES (1451, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (1452, 9, 3, 18.00, 0.00, 54.00);
INSERT INTO public.detalle_venta VALUES (1452, 29, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (1453, 12, 2, 22.00, 0.00, 44.00);
INSERT INTO public.detalle_venta VALUES (1453, 29, 3, 10.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (1454, 3, 4, 28.00, 0.00, 112.00);
INSERT INTO public.detalle_venta VALUES (1454, 9, 4, 18.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (1455, 5, 3, 12.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (1456, 13, 3, 26.00, 0.00, 78.00);
INSERT INTO public.detalle_venta VALUES (1457, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (1457, 31, 3, 98.00, 0.00, 294.00);
INSERT INTO public.detalle_venta VALUES (1458, 14, 4, 21.00, 10.08, 73.92);
INSERT INTO public.detalle_venta VALUES (1459, 15, 1, 46.00, 0.00, 46.00);
INSERT INTO public.detalle_venta VALUES (1460, 15, 2, 46.00, 0.00, 92.00);
INSERT INTO public.detalle_venta VALUES (1460, 18, 3, 38.00, 0.00, 114.00);
INSERT INTO public.detalle_venta VALUES (1461, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (1461, 6, 3, 13.00, 0.00, 39.00);
INSERT INTO public.detalle_venta VALUES (1462, 7, 3, 16.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (1462, 19, 1, 27.00, 0.00, 27.00);
INSERT INTO public.detalle_venta VALUES (1463, 12, 4, 22.00, 0.00, 88.00);
INSERT INTO public.detalle_venta VALUES (1464, 28, 2, 7.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (1465, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1465, 13, 4, 26.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (1465, 27, 3, 19.00, 0.00, 57.00);
INSERT INTO public.detalle_venta VALUES (1465, 33, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (1466, 1, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1466, 15, 4, 46.00, 0.00, 184.00);
INSERT INTO public.detalle_venta VALUES (1467, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (1468, 14, 1, 21.00, 2.52, 18.48);
INSERT INTO public.detalle_venta VALUES (1468, 16, 3, 24.00, 0.00, 72.00);
INSERT INTO public.detalle_venta VALUES (1468, 17, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (1468, 29, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (1469, 8, 4, 19.00, 9.12, 66.88);
INSERT INTO public.detalle_venta VALUES (1469, 16, 2, 24.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (1470, 32, 2, 8.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (1471, 11, 4, 8.50, 0.00, 34.00);
INSERT INTO public.detalle_venta VALUES (1471, 17, 2, 19.00, 0.00, 38.00);
INSERT INTO public.detalle_venta VALUES (1471, 23, 2, 52.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (1472, 13, 3, 26.00, 0.00, 78.00);
INSERT INTO public.detalle_venta VALUES (1473, 23, 2, 52.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (1474, 4, 1, 68.00, 0.00, 68.00);
INSERT INTO public.detalle_venta VALUES (1474, 10, 2, 35.00, 0.00, 70.00);
INSERT INTO public.detalle_venta VALUES (1474, 23, 1, 52.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (1474, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1475, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (1476, 17, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (1477, 16, 2, 24.00, 0.00, 48.00);
INSERT INTO public.detalle_venta VALUES (1478, 29, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1479, 13, 2, 26.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (1480, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (1480, 29, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (1481, 3, 4, 28.00, 0.00, 112.00);
INSERT INTO public.detalle_venta VALUES (1481, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (1481, 34, 3, 33.00, 0.00, 99.00);
INSERT INTO public.detalle_venta VALUES (1482, 6, 1, 13.00, 0.00, 13.00);
INSERT INTO public.detalle_venta VALUES (1482, 24, 2, 12.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (1482, 25, 4, 79.00, 0.00, 316.00);
INSERT INTO public.detalle_venta VALUES (1483, 10, 1, 35.00, 0.00, 35.00);
INSERT INTO public.detalle_venta VALUES (1483, 23, 3, 52.00, 0.00, 156.00);
INSERT INTO public.detalle_venta VALUES (1484, 3, 3, 28.00, 0.00, 84.00);
INSERT INTO public.detalle_venta VALUES (1484, 29, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (1485, 6, 4, 13.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (1485, 20, 4, 13.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (1486, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (1486, 4, 3, 68.00, 0.00, 204.00);
INSERT INTO public.detalle_venta VALUES (1486, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1487, 13, 4, 26.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (1487, 15, 3, 46.00, 0.00, 138.00);
INSERT INTO public.detalle_venta VALUES (1488, 7, 2, 16.00, 0.00, 32.00);
INSERT INTO public.detalle_venta VALUES (1488, 16, 1, 24.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (1489, 3, 1, 28.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (1489, 24, 3, 12.00, 0.00, 36.00);
INSERT INTO public.detalle_venta VALUES (1490, 3, 2, 28.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (1490, 7, 1, 16.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (1491, 22, 2, 69.00, 0.00, 138.00);
INSERT INTO public.detalle_venta VALUES (1491, 30, 2, 4.50, 0.00, 9.00);
INSERT INTO public.detalle_venta VALUES (1492, 1, 1, 10.00, 0.00, 10.00);
INSERT INTO public.detalle_venta VALUES (1493, 1, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1493, 14, 2, 21.00, 5.04, 36.96);
INSERT INTO public.detalle_venta VALUES (1493, 24, 2, 12.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (1494, 12, 3, 22.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (1495, 2, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (1495, 12, 3, 22.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (1495, 13, 4, 26.00, 0.00, 104.00);
INSERT INTO public.detalle_venta VALUES (1495, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1496, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (1496, 28, 1, 7.00, 0.00, 7.00);
INSERT INTO public.detalle_venta VALUES (1496, 34, 1, 33.00, 0.00, 33.00);
INSERT INTO public.detalle_venta VALUES (1497, 6, 4, 13.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (1497, 17, 4, 19.00, 0.00, 76.00);
INSERT INTO public.detalle_venta VALUES (1497, 25, 3, 79.00, 0.00, 237.00);
INSERT INTO public.detalle_venta VALUES (1497, 33, 2, 14.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (1498, 19, 3, 27.00, 0.00, 81.00);
INSERT INTO public.detalle_venta VALUES (1498, 22, 3, 69.00, 0.00, 207.00);
INSERT INTO public.detalle_venta VALUES (1499, 5, 2, 12.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (1499, 7, 1, 16.00, 0.00, 16.00);
INSERT INTO public.detalle_venta VALUES (1499, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1500, 2, 1, 14.00, 0.00, 14.00);
INSERT INTO public.detalle_venta VALUES (1500, 20, 4, 13.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (1501, 19, 4, 27.00, 0.00, 108.00);
INSERT INTO public.detalle_venta VALUES (1502, 29, 4, 10.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1503, 12, 3, 22.00, 0.00, 66.00);
INSERT INTO public.detalle_venta VALUES (1504, 9, 1, 18.00, 0.00, 18.00);
INSERT INTO public.detalle_venta VALUES (1504, 29, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (1505, 21, 2, 15.00, 0.00, 30.00);
INSERT INTO public.detalle_venta VALUES (1505, 30, 2, 4.50, 0.00, 9.00);
INSERT INTO public.detalle_venta VALUES (1506, 2, 4, 14.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (1507, 13, 2, 26.00, 0.00, 52.00);
INSERT INTO public.detalle_venta VALUES (1508, 1, 2, 10.00, 0.00, 20.00);
INSERT INTO public.detalle_venta VALUES (1508, 16, 4, 24.00, 0.00, 96.00);
INSERT INTO public.detalle_venta VALUES (1508, 28, 4, 7.00, 0.00, 28.00);
INSERT INTO public.detalle_venta VALUES (1509, 3, 2, 28.00, 0.00, 56.00);
INSERT INTO public.detalle_venta VALUES (1509, 26, 4, 118.00, 0.00, 472.00);
INSERT INTO public.detalle_venta VALUES (1510, 25, 4, 79.00, 0.00, 316.00);
INSERT INTO public.detalle_venta VALUES (1511, 5, 2, 12.00, 0.00, 24.00);
INSERT INTO public.detalle_venta VALUES (1512, 11, 2, 8.50, 0.00, 17.00);
INSERT INTO public.detalle_venta VALUES (1, 2, 2, 20.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1, 3, 2, 20.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1, 4, 2, 20.00, 0.00, 40.00);
INSERT INTO public.detalle_venta VALUES (1, 1, 20, 15.50, 0.00, 7750.00);


--
-- TOC entry 3701 (class 0 OID 16413)
-- Dependencies: 222
-- Data for Name: empleado; Type: TABLE DATA; Schema: public; Owner: postgres
--

INSERT INTO public.empleado VALUES (1, 'Carla Montaño Vargas', 'Calle Antezana N° 512, Cochabamba', '1984-03-14', 71745210, 'Licenciada en Bioquímica y Farmacia', '2015-02-02', 1, 1);
INSERT INTO public.empleado VALUES (2, 'Jorge Mamani Quispe', 'Calle Jaén N° 87, La Paz', '1980-11-02', 72018833, 'Licenciado en Bioquímica y Farmacia', '2013-06-10', 3, 1);
INSERT INTO public.empleado VALUES (3, 'Patricia Suárez Ribera', 'Calle Velasco N° 230, Santa Cruz', '1987-07-21', 77352904, 'Licenciada en Bioquímica y Farmacia', '2017-01-16', 5, 1);
INSERT INTO public.empleado VALUES (4, 'Daniel Torrico', 'Av. Ayacucho N° 1340, Cochabamba', '1998-05-09', 70712345, 'Técnico Medio en Farmacia', '2021-03-01', 1, 2);
INSERT INTO public.empleado VALUES (5, 'Lucía Fernández Arnez', 'Calle Lanza N° 655, Cochabamba', '2000-09-17', 69548120, 'Auxiliar de Farmacia', '2023-02-13', 1, 2);
INSERT INTO public.empleado VALUES (6, 'Marco Antonio Rocha', 'Av. Oquendo N° 902, Cochabamba', '1995-01-28', 72260417, 'Técnico Superior en Farmacia', '2019-08-05', 1, 2);
INSERT INTO public.empleado VALUES (7, 'Gabriela Claros Pinto', 'Calle Tumusla N° 418, Cochabamba', '1997-12-03', 76491833, 'Técnico Medio en Farmacia', '2020-10-19', 2, 2);
INSERT INTO public.empleado VALUES (8, 'Rodrigo Ledezma Soria', 'Av. América N° 1205, Cochabamba', '1999-04-25', 79720564, 'Auxiliar de Farmacia', '2022-05-02', 2, 2);
INSERT INTO public.empleado VALUES (9, 'Andrea Villarroel Rojas', 'Calle Beni N° 76, Cochabamba', '1996-06-11', 70318892, 'Técnico Superior en Farmacia', '2018-11-12', 2, 2);
INSERT INTO public.empleado VALUES (10, 'Wilson Choque Apaza', 'Calle 15 de Obrajes N° 410, La Paz', '1994-08-30', 73096627, 'Técnico Superior en Farmacia', '2018-03-05', 3, 2);
INSERT INTO public.empleado VALUES (11, 'Mariela Condori Huanca', 'Av. Busch N° 1883, La Paz', '2001-02-14', 67120458, 'Auxiliar de Farmacia', '2024-01-08', 3, 2);
INSERT INTO public.empleado VALUES (12, 'Fernando Guzmán Alcón', 'Calle Méndez Arcos N° 902, La Paz', '1997-10-06', 71556390, 'Técnico Medio en Farmacia', '2021-07-19', 3, 2);
INSERT INTO public.empleado VALUES (13, 'Ximena Paredes Luna', 'Calle Landaeta N° 345, La Paz', '1999-03-19', 76208415, 'Técnico Medio en Farmacia', '2022-02-21', 4, 2);
INSERT INTO public.empleado VALUES (14, 'Álvaro Callisaya Ticona', 'Av. Arce N° 2410, La Paz', '1993-12-08', 72583306, 'Técnico Superior en Farmacia', '2017-09-04', 4, 2);
INSERT INTO public.empleado VALUES (15, 'Paola Ramos Siñani', 'Calle Murillo N° 812, La Paz', '2000-07-27', 69871042, 'Auxiliar de Farmacia', '2023-06-12', 4, 2);
INSERT INTO public.empleado VALUES (16, 'Diego Justiniano Áñez', 'Calle Los Pinos N° 33, Santa Cruz', '1996-09-15', 75621847, 'Técnico Superior en Farmacia', '2019-04-22', 5, 2);
INSERT INTO public.empleado VALUES (17, 'Valeria Saucedo Roca', 'Av. Beni N° 1420, Santa Cruz', '1998-11-30', 77049316, 'Técnico Medio en Farmacia', '2021-01-11', 5, 2);
INSERT INTO public.empleado VALUES (18, 'Sebastián Melgar Durán', 'Calle Warnes N° 560, Santa Cruz', '2001-05-04', 60982735, 'Auxiliar de Farmacia', '2024-03-04', 5, 2);
INSERT INTO public.empleado VALUES (19, 'Karen Égüez Peña', 'Av. Virgen de Cotoca N° 2210, Santa Cruz', '1997-02-22', 78360194, 'Técnico Medio en Farmacia', '2020-06-01', 6, 2);
INSERT INTO public.empleado VALUES (20, 'Luis Fernando Arteaga', 'Calle Cañoto N° 88, Santa Cruz', '1995-07-13', 72891653, 'Técnico Superior en Farmacia', '2018-08-20', 6, 2);
INSERT INTO public.empleado VALUES (21, 'Noelia Vaca Chávez', 'Av. Santos Dumont N° 3120, Santa Cruz', '2002-01-09', 69237481, 'Auxiliar de Farmacia', '2024-07-15', 6, 2);


--
-- TOC entry 3705 (class 0 OID 16444)
-- Dependencies: 226
-- Data for Name: empleado_turno; Type: TABLE DATA; Schema: public; Owner: postgres
--

INSERT INTO public.empleado_turno VALUES (4, 1, '2026-09-01', '2026-09-15');
INSERT INTO public.empleado_turno VALUES (4, 3, '2026-09-16', '2026-09-30');
INSERT INTO public.empleado_turno VALUES (4, 2, '2026-10-01', '2026-10-13');
INSERT INTO public.empleado_turno VALUES (5, 2, '2026-08-01', '2026-09-15');
INSERT INTO public.empleado_turno VALUES (5, 3, '2026-09-16', '2026-10-31');
INSERT INTO public.empleado_turno VALUES (6, 3, '2026-08-01', '2026-09-15');
INSERT INTO public.empleado_turno VALUES (6, 1, '2026-09-16', '2026-10-31');
INSERT INTO public.empleado_turno VALUES (7, 1, '2026-08-01', '2026-09-15');
INSERT INTO public.empleado_turno VALUES (7, 2, '2026-09-16', '2026-10-31');
INSERT INTO public.empleado_turno VALUES (8, 2, '2026-08-01', '2026-09-15');
INSERT INTO public.empleado_turno VALUES (8, 3, '2026-09-16', '2026-10-31');
INSERT INTO public.empleado_turno VALUES (9, 3, '2026-08-01', '2026-09-15');
INSERT INTO public.empleado_turno VALUES (9, 1, '2026-09-16', '2026-10-31');
INSERT INTO public.empleado_turno VALUES (10, 1, '2026-08-01', '2026-09-15');
INSERT INTO public.empleado_turno VALUES (10, 2, '2026-09-16', '2026-10-31');
INSERT INTO public.empleado_turno VALUES (11, 2, '2026-08-01', '2026-09-15');
INSERT INTO public.empleado_turno VALUES (11, 3, '2026-09-16', '2026-10-31');
INSERT INTO public.empleado_turno VALUES (12, 3, '2026-08-01', '2026-09-15');
INSERT INTO public.empleado_turno VALUES (12, 1, '2026-09-16', '2026-10-31');
INSERT INTO public.empleado_turno VALUES (13, 1, '2026-08-01', '2026-09-15');
INSERT INTO public.empleado_turno VALUES (13, 2, '2026-09-16', '2026-10-31');
INSERT INTO public.empleado_turno VALUES (14, 2, '2026-08-01', '2026-09-15');
INSERT INTO public.empleado_turno VALUES (14, 3, '2026-09-16', '2026-10-31');
INSERT INTO public.empleado_turno VALUES (15, 3, '2026-08-01', '2026-09-15');
INSERT INTO public.empleado_turno VALUES (15, 1, '2026-09-16', '2026-10-31');
INSERT INTO public.empleado_turno VALUES (16, 1, '2026-08-01', '2026-09-15');
INSERT INTO public.empleado_turno VALUES (16, 2, '2026-09-16', '2026-10-31');
INSERT INTO public.empleado_turno VALUES (17, 2, '2026-08-01', '2026-09-15');
INSERT INTO public.empleado_turno VALUES (17, 3, '2026-09-16', '2026-10-31');
INSERT INTO public.empleado_turno VALUES (18, 3, '2026-08-01', '2026-09-15');
INSERT INTO public.empleado_turno VALUES (18, 1, '2026-09-16', '2026-10-31');
INSERT INTO public.empleado_turno VALUES (19, 1, '2026-08-01', '2026-09-15');
INSERT INTO public.empleado_turno VALUES (19, 2, '2026-09-16', '2026-10-31');
INSERT INTO public.empleado_turno VALUES (20, 2, '2026-08-01', '2026-09-15');
INSERT INTO public.empleado_turno VALUES (20, 3, '2026-09-16', '2026-10-31');
INSERT INTO public.empleado_turno VALUES (21, 3, '2026-08-01', '2026-09-15');
INSERT INTO public.empleado_turno VALUES (21, 1, '2026-09-16', '2026-10-31');
INSERT INTO public.empleado_turno VALUES (1, 1, '2026-07-01', '2026-12-31');
INSERT INTO public.empleado_turno VALUES (2, 1, '2026-07-01', '2026-12-31');
INSERT INTO public.empleado_turno VALUES (3, 1, '2026-07-01', '2026-12-31');


--
-- TOC entry 3702 (class 0 OID 16421)
-- Dependencies: 223
-- Data for Name: farmaceutico_ciudad; Type: TABLE DATA; Schema: public; Owner: postgres
--

INSERT INTO public.farmaceutico_ciudad VALUES (1, 1);
INSERT INTO public.farmaceutico_ciudad VALUES (2, 2);
INSERT INTO public.farmaceutico_ciudad VALUES (3, 3);


--
-- TOC entry 3699 (class 0 OID 16397)
-- Dependencies: 220
-- Data for Name: farmacia; Type: TABLE DATA; Schema: public; Owner: postgres
--

INSERT INTO public.farmacia VALUES (1, 'FarmaVida Centro', 'Av. Heroínas N° 345, esq. Calle España', '4-4251870', 1);
INSERT INTO public.farmacia VALUES (2, 'FarmaVida Cala Cala', 'Av. Melchor Pérez de Olguín N° 1120', '4-4289455', 1);
INSERT INTO public.farmacia VALUES (3, 'FarmaVida San Miguel', 'Calle 21 de Calacoto N° 8350', '2-2795512', 2);
INSERT INTO public.farmacia VALUES (4, 'FarmaVida El Prado', 'Av. 16 de Julio (El Prado) N° 1590', '2-2331476', 2);
INSERT INTO public.farmacia VALUES (5, 'FarmaVida Equipetrol', 'Av. San Martín N° 455, Barrio Equipetrol', '3-3412290', 3);
INSERT INTO public.farmacia VALUES (6, 'FarmaVida Plan 3000', 'Av. Paurito, Calle 5 N° 210, Plan 3000', '3-3628841', 3);


--
-- TOC entry 3709 (class 0 OID 16475)
-- Dependencies: 230
-- Data for Name: laboratorio; Type: TABLE DATA; Schema: public; Owner: postgres
--

INSERT INTO public.laboratorio VALUES (1, 'Laboratorios Bagó de Bolivia', '+591 2 2770101', 'Argentina');
INSERT INTO public.laboratorio VALUES (2, 'Laboratorios INTI', '+591 2 2223430', 'Bolivia');
INSERT INTO public.laboratorio VALUES (3, 'Laboratorios Cofar', '+591 4 4260021', 'Bolivia');
INSERT INTO public.laboratorio VALUES (4, 'Laboratorios Vita', '+591 2 2410512', 'Bolivia');
INSERT INTO public.laboratorio VALUES (5, 'Bayer', '+49 214 300', 'Alemania');
INSERT INTO public.laboratorio VALUES (6, 'Pfizer', '+1 212 733 2323', 'Estados Unidos');


--
-- TOC entry 3710 (class 0 OID 16483)
-- Dependencies: 231
-- Data for Name: medicamento; Type: TABLE DATA; Schema: public; Owner: postgres
--

INSERT INTO public.medicamento VALUES (1, 'Analgésico', 2);
INSERT INTO public.medicamento VALUES (2, 'Antiinflamatorio', 1);
INSERT INTO public.medicamento VALUES (3, 'Antibiótico', 3);
INSERT INTO public.medicamento VALUES (4, 'Antibiótico', 1);
INSERT INTO public.medicamento VALUES (5, 'Antiinflamatorio', 4);
INSERT INTO public.medicamento VALUES (6, 'Antihistamínico', 2);
INSERT INTO public.medicamento VALUES (7, 'Antiulceroso', 3);
INSERT INTO public.medicamento VALUES (8, 'Antidiabético', 6);
INSERT INTO public.medicamento VALUES (9, 'Antigripal', 2);
INSERT INTO public.medicamento VALUES (10, 'Corticoide', 4);
INSERT INTO public.medicamento VALUES (11, 'Antiagregante plaquetario', 5);
INSERT INTO public.medicamento VALUES (12, 'Antihistamínico', 1);
INSERT INTO public.medicamento VALUES (13, 'Antibiótico', 5);
INSERT INTO public.medicamento VALUES (14, 'Antihipertensivo', 6);
INSERT INTO public.medicamento VALUES (15, 'Broncodilatador', 3);
INSERT INTO public.medicamento VALUES (16, 'Antiinflamatorio', 4);
INSERT INTO public.medicamento VALUES (17, 'Antipirético', 1);
INSERT INTO public.medicamento VALUES (18, 'Vitamínico', 2);


--
-- TOC entry 3711 (class 0 OID 16491)
-- Dependencies: 232
-- Data for Name: monodroga; Type: TABLE DATA; Schema: public; Owner: postgres
--

INSERT INTO public.monodroga VALUES (1, 'Paracetamol', 'Analgésico y antipirético de uso general');
INSERT INTO public.monodroga VALUES (2, 'Ibuprofeno', 'Antiinflamatorio no esteroideo, analgésico y antipirético');
INSERT INTO public.monodroga VALUES (3, 'Amoxicilina', 'Antibiótico betalactámico del grupo de las penicilinas');
INSERT INTO public.monodroga VALUES (4, 'Ácido clavulánico', 'Inhibidor de betalactamasas que potencia a la amoxicilina');
INSERT INTO public.monodroga VALUES (5, 'Diclofenaco', 'Antiinflamatorio no esteroideo');
INSERT INTO public.monodroga VALUES (6, 'Loratadina', 'Antihistamínico de segunda generación');
INSERT INTO public.monodroga VALUES (7, 'Omeprazol', 'Inhibidor de la bomba de protones');
INSERT INTO public.monodroga VALUES (8, 'Metformina', 'Hipoglucemiante oral del grupo de las biguanidas');
INSERT INTO public.monodroga VALUES (9, 'Clorfenamina', 'Antihistamínico de primera generación');
INSERT INTO public.monodroga VALUES (10, 'Dexametasona', 'Glucocorticoide sintético');
INSERT INTO public.monodroga VALUES (11, 'Ácido acetilsalicílico', 'Antiagregante plaquetario y analgésico');
INSERT INTO public.monodroga VALUES (12, 'Cetirizina', 'Antihistamínico de segunda generación');
INSERT INTO public.monodroga VALUES (13, 'Ciprofloxacino', 'Antibiótico del grupo de las fluoroquinolonas');
INSERT INTO public.monodroga VALUES (14, 'Losartán', 'Antagonista de los receptores de angiotensina II');
INSERT INTO public.monodroga VALUES (15, 'Salbutamol', 'Agonista beta-2 adrenérgico broncodilatador');
INSERT INTO public.monodroga VALUES (16, 'Tiamina', 'Vitamina B1');
INSERT INTO public.monodroga VALUES (17, 'Piridoxina', 'Vitamina B6');
INSERT INTO public.monodroga VALUES (18, 'Cianocobalamina', 'Vitamina B12');


--
-- TOC entry 3707 (class 0 OID 16459)
-- Dependencies: 228
-- Data for Name: presentacion; Type: TABLE DATA; Schema: public; Owner: postgres
--

INSERT INTO public.presentacion VALUES (1, 'Caja x 10 tabletas', 'unidades', '10');
INSERT INTO public.presentacion VALUES (2, 'Caja x 20 tabletas', 'unidades', '20');
INSERT INTO public.presentacion VALUES (3, 'Caja x 10 cápsulas', 'unidades', '10');
INSERT INTO public.presentacion VALUES (4, 'Jarabe de 100 ml', 'ml', '100');
INSERT INTO public.presentacion VALUES (5, 'Jarabe de 120 ml', 'ml', '120');
INSERT INTO public.presentacion VALUES (6, 'Ampollas x 5 unidades', 'unidades', '5');
INSERT INTO public.presentacion VALUES (7, 'Inyecciones x 10 unidades', 'unidades', '10');
INSERT INTO public.presentacion VALUES (8, 'Pomada de 60 gr', 'gr', '60');
INSERT INTO public.presentacion VALUES (9, 'Inhalador de 200 dosis', 'dosis', '200');
INSERT INTO public.presentacion VALUES (10, 'Frasco de 400 ml', 'ml', '400');
INSERT INTO public.presentacion VALUES (11, 'Tubo de 90 gr', 'gr', '90');
INSERT INTO public.presentacion VALUES (12, 'Paquete x 30 unidades', 'unidades', '30');
INSERT INTO public.presentacion VALUES (13, 'Lata de 400 gr', 'gr', '400');
INSERT INTO public.presentacion VALUES (14, 'Botella de 500 ml', 'ml', '500');
INSERT INTO public.presentacion VALUES (15, 'Botella de 2 litros', 'litros', '2');
INSERT INTO public.presentacion VALUES (16, 'Bolsa de 1 litro', 'litros', '1');
INSERT INTO public.presentacion VALUES (17, 'Paquete x 4 rollos', 'unidades', '4');
INSERT INTO public.presentacion VALUES (18, 'Aerosol de 400 ml', 'ml', '400');
INSERT INTO public.presentacion VALUES (19, 'Barra de 25 gr', 'gr', '25');
INSERT INTO public.presentacion VALUES (20, 'Tubo de 50 ml', 'ml', '50');


--
-- TOC entry 3708 (class 0 OID 16467)
-- Dependencies: 229
-- Data for Name: producto; Type: TABLE DATA; Schema: public; Owner: postgres
--

INSERT INTO public.producto VALUES (1, 'MED-001', 'Paracetamol 500 mg', 'Analgésico y antipirético', 6.50, 10.00, 1, 2);
INSERT INTO public.producto VALUES (2, 'MED-002', 'Ibuprofeno 400 mg', 'Antiinflamatorio no esteroideo', 9.00, 14.00, 1, 2);
INSERT INTO public.producto VALUES (5, 'MED-005', 'Diclofenaco sódico 50 mg', 'Antiinflamatorio y analgésico', 7.00, 12.00, 1, 2);
INSERT INTO public.producto VALUES (6, 'MED-006', 'Loratadina 10 mg', 'Antihistamínico para alergias', 8.00, 13.00, 1, 1);
INSERT INTO public.producto VALUES (7, 'MED-007', 'Omeprazol 20 mg', 'Protector gástrico', 10.00, 16.00, 1, 3);
INSERT INTO public.producto VALUES (8, 'MED-008', 'Metformina 850 mg', 'Antidiabético oral', 12.00, 19.00, 1, 2);
INSERT INTO public.producto VALUES (9, 'MED-009', 'Antigripal Paracetamol + Clorfenamina', 'Alivio de síntomas de la gripe', 11.00, 18.00, 1, 1);
INSERT INTO public.producto VALUES (10, 'MED-010', 'Dexametasona 4 mg/ml', 'Corticoide inyectable', 22.00, 35.00, 1, 6);
INSERT INTO public.producto VALUES (11, 'MED-011', 'Ácido acetilsalicílico 100 mg', 'Antiagregante plaquetario', 5.00, 8.50, 1, 2);
INSERT INTO public.producto VALUES (12, 'MED-012', 'Cetirizina jarabe 5 mg/5 ml', 'Antihistamínico pediátrico', 14.00, 22.00, 1, 4);
INSERT INTO public.producto VALUES (13, 'MED-013', 'Ciprofloxacino 500 mg', 'Antibiótico', 16.00, 26.00, 1, 1);
INSERT INTO public.producto VALUES (14, 'MED-014', 'Losartán 50 mg', 'Antihipertensivo', 13.00, 21.00, 1, 2);
INSERT INTO public.producto VALUES (15, 'MED-015', 'Salbutamol inhalador 100 mcg', 'Broncodilatador', 30.00, 46.00, 1, 9);
INSERT INTO public.producto VALUES (16, 'MED-016', 'Diclofenaco gel 1%', 'Antiinflamatorio de uso tópico', 15.00, 24.00, 1, 8);
INSERT INTO public.producto VALUES (17, 'MED-017', 'Ibuprofeno suspensión 100 mg/5 ml', 'Antipirético pediátrico', 12.00, 19.00, 1, 5);
INSERT INTO public.producto VALUES (18, 'MED-018', 'Complejo B inyectable', 'Vitaminas del complejo B', 25.00, 38.00, 1, 7);
INSERT INTO public.producto VALUES (19, 'HIG-001', 'Shampoo anticaspa', 'Shampoo para uso diario', 18.00, 27.00, 2, 10);
INSERT INTO public.producto VALUES (20, 'HIG-002', 'Pasta dental con flúor', 'Crema dental triple acción', 8.00, 13.00, 2, 11);
INSERT INTO public.producto VALUES (21, 'HIG-003', 'Alcohol en gel 70%', 'Desinfectante de manos', 9.00, 15.00, 2, 14);
INSERT INTO public.producto VALUES (22, 'BEL-001', 'Protector solar FPS 50', 'Protección solar facial y corporal', 45.00, 69.00, 3, 20);
INSERT INTO public.producto VALUES (23, 'BEL-002', 'Crema hidratante facial', 'Hidratación para todo tipo de piel', 35.00, 52.00, 3, 11);
INSERT INTO public.producto VALUES (24, 'BEL-003', 'Bálsamo labial', 'Protección e hidratación de labios', 7.00, 12.00, 3, 19);
INSERT INTO public.producto VALUES (25, 'BEB-001', 'Pañales talla M', 'Pañales desechables para bebé', 55.00, 79.00, 4, 12);
INSERT INTO public.producto VALUES (26, 'BEB-002', 'Leche de fórmula etapa 1', 'Fórmula infantil de 0 a 6 meses', 85.00, 118.00, 4, 13);
INSERT INTO public.producto VALUES (27, 'BEB-003', 'Toallitas húmedas para bebé', 'Toallitas sin alcohol', 12.00, 19.00, 4, 12);
INSERT INTO public.producto VALUES (28, 'BEB-101', 'Agua mineral sin gas', 'Agua mineral natural', 4.00, 7.00, 5, 15);
INSERT INTO public.producto VALUES (29, 'BEB-102', 'Bebida hidratante', 'Bebida con electrolitos', 6.00, 10.00, 5, 14);
INSERT INTO public.producto VALUES (30, 'ALI-001', 'Barra de cereal con frutas', 'Snack de cereales', 2.50, 4.50, 6, 19);
INSERT INTO public.producto VALUES (31, 'ALI-002', 'Suplemento nutricional en polvo', 'Complemento alimenticio para adultos', 70.00, 98.00, 6, 13);
INSERT INTO public.producto VALUES (32, 'HOG-001', 'Lavandina', 'Desinfectante para el hogar', 5.00, 8.00, 7, 16);
INSERT INTO public.producto VALUES (33, 'HOG-002', 'Papel higiénico doble hoja', 'Papel higiénico suave', 9.00, 14.00, 7, 17);
INSERT INTO public.producto VALUES (34, 'HOG-003', 'Insecticida en aerosol', 'Contra moscas y mosquitos', 22.00, 33.00, 7, 18);
INSERT INTO public.producto VALUES (4, 'MED-004', 'Amoxicilina + Ácido clavulánico 875/125 mg', 'Antibiótico combinado', 45.00, 45.00, 1, 1);
INSERT INTO public.producto VALUES (3, 'MED-003', 'Amoxicilina 500 mg', 'Antibiótico de amplio espectro', 18.00, 5.00, 1, 3);


--
-- TOC entry 3719 (class 0 OID 16554)
-- Dependencies: 240
-- Data for Name: rol; Type: TABLE DATA; Schema: public; Owner: postgres
--

INSERT INTO public.rol VALUES (1, 'Administrador', 'Gestiona usuarios, roles y la información general del sistema');
INSERT INTO public.rol VALUES (2, 'Encargado de Farmacia', 'Gestiona productos, stock y consultas de ventas de su farmacia');
INSERT INTO public.rol VALUES (3, 'Cajero', 'Registra las ventas de la farmacia a la que está asignado');


--
-- TOC entry 3703 (class 0 OID 16428)
-- Dependencies: 224
-- Data for Name: salario; Type: TABLE DATA; Schema: public; Owner: postgres
--

INSERT INTO public.salario VALUES (1, '2026-07', 7200.00, 3960.00, 0.00, 0.00, 11160.00, '2026-07-28', '2026-08-01', 1);
INSERT INTO public.salario VALUES (2, '2026-07', 7200.00, 4680.00, 200.00, 50.00, 12030.00, '2026-07-28', '2026-08-01', 2);
INSERT INTO public.salario VALUES (3, '2026-07', 7200.00, 3240.00, 300.00, 120.00, 10620.00, '2026-07-28', '2026-08-01', 3);
INSERT INTO public.salario VALUES (4, '2026-07', 3500.00, 875.00, 0.00, 0.00, 4375.00, '2026-07-28', '2026-08-01', 4);
INSERT INTO public.salario VALUES (5, '2026-07', 3500.00, 525.00, 200.00, 50.00, 4175.00, '2026-07-28', '2026-08-01', 5);
INSERT INTO public.salario VALUES (6, '2026-07', 3500.00, 1050.00, 200.00, 0.00, 4750.00, '2026-07-28', '2026-08-01', 6);
INSERT INTO public.salario VALUES (7, '2026-07', 3500.00, 875.00, 200.00, 50.00, 4525.00, '2026-07-28', '2026-08-01', 7);
INSERT INTO public.salario VALUES (8, '2026-07', 3500.00, 700.00, 300.00, 120.00, 4380.00, '2026-07-28', '2026-08-01', 8);
INSERT INTO public.salario VALUES (9, '2026-07', 3500.00, 1225.00, 150.00, 120.00, 4755.00, '2026-07-28', '2026-08-01', 9);
INSERT INTO public.salario VALUES (10, '2026-07', 3500.00, 1400.00, 200.00, 0.00, 5100.00, '2026-07-28', '2026-08-01', 10);
INSERT INTO public.salario VALUES (11, '2026-07', 3500.00, 350.00, 0.00, 0.00, 3850.00, '2026-07-28', '2026-08-01', 11);
INSERT INTO public.salario VALUES (12, '2026-07', 3500.00, 875.00, 200.00, 0.00, 4575.00, '2026-07-28', '2026-08-01', 12);
INSERT INTO public.salario VALUES (13, '2026-07', 3500.00, 700.00, 0.00, 0.00, 4200.00, '2026-07-28', '2026-08-01', 13);
INSERT INTO public.salario VALUES (14, '2026-07', 3500.00, 1400.00, 0.00, 0.00, 4900.00, '2026-07-28', '2026-08-01', 14);
INSERT INTO public.salario VALUES (15, '2026-07', 3500.00, 525.00, 0.00, 120.00, 3905.00, '2026-07-28', '2026-08-01', 15);
INSERT INTO public.salario VALUES (16, '2026-07', 3500.00, 1225.00, 300.00, 0.00, 5025.00, '2026-07-28', '2026-08-01', 16);
INSERT INTO public.salario VALUES (17, '2026-07', 3500.00, 875.00, 300.00, 0.00, 4675.00, '2026-07-28', '2026-08-01', 17);
INSERT INTO public.salario VALUES (18, '2026-07', 3500.00, 350.00, 0.00, 0.00, 3850.00, '2026-07-28', '2026-08-01', 18);
INSERT INTO public.salario VALUES (19, '2026-07', 3500.00, 1050.00, 0.00, 0.00, 4550.00, '2026-07-28', '2026-08-01', 19);
INSERT INTO public.salario VALUES (20, '2026-07', 3500.00, 1225.00, 0.00, 120.00, 4605.00, '2026-07-28', '2026-08-01', 20);
INSERT INTO public.salario VALUES (21, '2026-07', 3500.00, 350.00, 150.00, 100.00, 3900.00, '2026-07-28', '2026-08-01', 21);
INSERT INTO public.salario VALUES (22, '2026-08', 7200.00, 3960.00, 200.00, 100.00, 11260.00, '2026-08-27', '2026-09-01', 1);
INSERT INTO public.salario VALUES (23, '2026-08', 7200.00, 4680.00, 0.00, 100.00, 11780.00, '2026-08-27', '2026-09-01', 2);
INSERT INTO public.salario VALUES (24, '2026-08', 7200.00, 3240.00, 0.00, 0.00, 10440.00, '2026-08-27', '2026-09-01', 3);
INSERT INTO public.salario VALUES (25, '2026-08', 3500.00, 875.00, 200.00, 50.00, 4525.00, '2026-08-27', '2026-09-01', 4);
INSERT INTO public.salario VALUES (26, '2026-08', 3500.00, 525.00, 0.00, 0.00, 4025.00, '2026-08-27', '2026-09-01', 5);
INSERT INTO public.salario VALUES (27, '2026-08', 3500.00, 1225.00, 150.00, 0.00, 4875.00, '2026-08-27', '2026-09-01', 6);
INSERT INTO public.salario VALUES (28, '2026-08', 3500.00, 875.00, 300.00, 100.00, 4575.00, '2026-08-27', '2026-09-01', 7);
INSERT INTO public.salario VALUES (29, '2026-08', 3500.00, 700.00, 300.00, 50.00, 4450.00, '2026-08-27', '2026-09-01', 8);
INSERT INTO public.salario VALUES (30, '2026-08', 3500.00, 1225.00, 0.00, 0.00, 4725.00, '2026-08-27', '2026-09-01', 9);
INSERT INTO public.salario VALUES (31, '2026-08', 3500.00, 1400.00, 300.00, 0.00, 5200.00, '2026-08-27', '2026-09-01', 10);
INSERT INTO public.salario VALUES (32, '2026-08', 3500.00, 350.00, 0.00, 0.00, 3850.00, '2026-08-27', '2026-09-01', 11);
INSERT INTO public.salario VALUES (33, '2026-08', 3500.00, 875.00, 150.00, 0.00, 4525.00, '2026-08-27', '2026-09-01', 12);
INSERT INTO public.salario VALUES (34, '2026-08', 3500.00, 700.00, 150.00, 50.00, 4300.00, '2026-08-27', '2026-09-01', 13);
INSERT INTO public.salario VALUES (35, '2026-08', 3500.00, 1400.00, 200.00, 0.00, 5100.00, '2026-08-27', '2026-09-01', 14);
INSERT INTO public.salario VALUES (36, '2026-08', 3500.00, 525.00, 0.00, 0.00, 4025.00, '2026-08-27', '2026-09-01', 15);
INSERT INTO public.salario VALUES (37, '2026-08', 3500.00, 1225.00, 200.00, 120.00, 4805.00, '2026-08-27', '2026-09-01', 16);
INSERT INTO public.salario VALUES (38, '2026-08', 3500.00, 875.00, 200.00, 0.00, 4575.00, '2026-08-27', '2026-09-01', 17);
INSERT INTO public.salario VALUES (39, '2026-08', 3500.00, 350.00, 150.00, 50.00, 3950.00, '2026-08-27', '2026-09-01', 18);
INSERT INTO public.salario VALUES (40, '2026-08', 3500.00, 1050.00, 0.00, 120.00, 4430.00, '2026-08-27', '2026-09-01', 19);
INSERT INTO public.salario VALUES (41, '2026-08', 3500.00, 1400.00, 150.00, 50.00, 5000.00, '2026-08-27', '2026-09-01', 20);
INSERT INTO public.salario VALUES (42, '2026-08', 3500.00, 350.00, 150.00, 50.00, 3950.00, '2026-08-27', '2026-09-01', 21);
INSERT INTO public.salario VALUES (43, '2026-09', 7200.00, 3960.00, 200.00, 120.00, 11240.00, '2026-09-28', '2026-10-01', 1);
INSERT INTO public.salario VALUES (44, '2026-09', 7200.00, 4680.00, 0.00, 50.00, 11830.00, '2026-09-28', '2026-10-01', 2);
INSERT INTO public.salario VALUES (45, '2026-09', 7200.00, 3240.00, 0.00, 120.00, 10320.00, '2026-09-28', '2026-10-01', 3);
INSERT INTO public.salario VALUES (46, '2026-09', 3500.00, 875.00, 0.00, 120.00, 4255.00, '2026-09-28', '2026-10-01', 4);
INSERT INTO public.salario VALUES (47, '2026-09', 3500.00, 525.00, 0.00, 100.00, 3925.00, '2026-09-28', '2026-10-01', 5);
INSERT INTO public.salario VALUES (48, '2026-09', 3500.00, 1225.00, 200.00, 100.00, 4825.00, '2026-09-28', '2026-10-01', 6);
INSERT INTO public.salario VALUES (49, '2026-09', 3500.00, 875.00, 0.00, 100.00, 4275.00, '2026-09-28', '2026-10-01', 7);
INSERT INTO public.salario VALUES (50, '2026-09', 3500.00, 700.00, 200.00, 0.00, 4400.00, '2026-09-28', '2026-10-01', 8);
INSERT INTO public.salario VALUES (51, '2026-09', 3500.00, 1225.00, 150.00, 0.00, 4875.00, '2026-09-28', '2026-10-01', 9);
INSERT INTO public.salario VALUES (52, '2026-09', 3500.00, 1400.00, 150.00, 0.00, 5050.00, '2026-09-28', '2026-10-01', 10);
INSERT INTO public.salario VALUES (53, '2026-09', 3500.00, 350.00, 0.00, 100.00, 3750.00, '2026-09-28', '2026-10-01', 11);
INSERT INTO public.salario VALUES (54, '2026-09', 3500.00, 875.00, 300.00, 0.00, 4675.00, '2026-09-28', '2026-10-01', 12);
INSERT INTO public.salario VALUES (55, '2026-09', 3500.00, 700.00, 300.00, 0.00, 4500.00, '2026-09-28', '2026-10-01', 13);
INSERT INTO public.salario VALUES (56, '2026-09', 3500.00, 1575.00, 300.00, 50.00, 5325.00, '2026-09-28', '2026-10-01', 14);
INSERT INTO public.salario VALUES (57, '2026-09', 3500.00, 525.00, 0.00, 50.00, 3975.00, '2026-09-28', '2026-10-01', 15);
INSERT INTO public.salario VALUES (58, '2026-09', 3500.00, 1225.00, 150.00, 100.00, 4775.00, '2026-09-28', '2026-10-01', 16);
INSERT INTO public.salario VALUES (59, '2026-09', 3500.00, 875.00, 0.00, 50.00, 4325.00, '2026-09-28', '2026-10-01', 17);
INSERT INTO public.salario VALUES (60, '2026-09', 3500.00, 350.00, 300.00, 50.00, 4100.00, '2026-09-28', '2026-10-01', 18);
INSERT INTO public.salario VALUES (61, '2026-09', 3500.00, 1050.00, 300.00, 0.00, 4850.00, '2026-09-28', '2026-10-01', 19);
INSERT INTO public.salario VALUES (62, '2026-09', 3500.00, 1400.00, 150.00, 0.00, 5050.00, '2026-09-28', '2026-10-01', 20);
INSERT INTO public.salario VALUES (63, '2026-09', 3500.00, 350.00, 0.00, 0.00, 3850.00, '2026-09-28', '2026-10-01', 21);


--
-- TOC entry 3713 (class 0 OID 16506)
-- Dependencies: 234
-- Data for Name: stock_existencia; Type: TABLE DATA; Schema: public; Owner: postgres
--

INSERT INTO public.stock_existencia VALUES (1, 1, '2028-06-30', 93, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (1, 1, '2027-10-04', 10, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (1, 2, '2028-03-31', 33, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (1, 2, '2027-07-05', 14, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (1, 3, '2027-03-05', 40, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (1, 4, '2027-09-30', 142, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (1, 5, '2028-01-31', 158, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (1, 6, '2028-05-31', 150, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (1, 8, '2028-08-31', 76, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (1, 9, '2027-10-31', 91, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (1, 9, '2027-02-03', 32, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (1, 10, '2027-07-31', 149, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (1, 11, '2028-10-31', 144, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (1, 12, '2027-06-30', 155, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (1, 13, '2028-02-29', 152, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (1, 14, '2028-09-30', 136, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (1, 15, '2027-08-31', 167, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (1, 16, '2027-12-31', 33, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (1, 17, '2027-05-31', 99, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (1, 18, '2027-11-30', 106, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (1, 19, '2028-04-30', 142, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (1, 20, '2028-07-31', 50, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (1, 21, '2027-12-31', 137, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (1, 22, '2027-10-31', 156, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (1, 23, '2027-09-30', 91, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (1, 24, '2028-01-31', 140, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (1, 25, '2029-06-30', 71, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (1, 26, '2027-08-31', 133, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (1, 27, '2028-03-31', 147, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (1, 28, '2027-12-31', 41, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (1, 29, '2027-06-30', 93, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (1, 30, '2027-02-28', 152, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (1, 31, '2027-11-30', 119, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (1, 32, '2028-06-30', 49, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (1, 33, '2030-12-31', 74, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (1, 34, '2029-03-31', 130, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (2, 1, '2028-06-30', 62, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (2, 2, '2028-03-31', 140, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (2, 3, '2027-11-30', 28, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (2, 4, '2027-09-30', 48, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (2, 5, '2028-01-31', 25, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (2, 6, '2028-05-31', 140, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (2, 7, '2027-12-31', 173, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (2, 8, '2028-08-31', 164, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (2, 9, '2027-10-31', 46, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (2, 10, '2027-07-31', 75, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (2, 11, '2028-10-31', 88, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (2, 12, '2027-06-30', 55, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (2, 13, '2028-02-29', 36, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (2, 14, '2028-09-30', 164, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (2, 15, '2027-08-31', 93, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (2, 16, '2027-12-31', 116, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (2, 17, '2027-05-31', 64, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (2, 18, '2027-11-30', 26, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (2, 19, '2028-04-30', 105, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (2, 20, '2028-07-31', 174, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (2, 21, '2027-12-31', 172, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (2, 22, '2027-10-31', 150, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (2, 23, '2027-09-30', 59, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (2, 24, '2028-01-31', 164, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (2, 25, '2029-06-30', 82, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (2, 26, '2027-08-31', 146, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (2, 27, '2028-03-31', 175, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (2, 28, '2027-12-31', 58, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (2, 29, '2027-06-30', 178, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (2, 30, '2027-02-28', 154, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (2, 31, '2027-11-30', 99, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (2, 32, '2028-06-30', 46, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (2, 33, '2030-12-31', 131, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (2, 34, '2029-03-31', 65, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (3, 1, '2028-06-30', 59, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (3, 1, '2027-10-04', 35, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (3, 2, '2028-03-31', 175, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (3, 2, '2027-07-05', 19, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (3, 3, '2027-11-30', 154, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (3, 3, '2027-03-05', 23, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (3, 4, '2027-09-30', 124, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (3, 5, '2028-01-31', 63, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (3, 6, '2028-05-31', 158, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (3, 7, '2027-12-31', 75, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (3, 8, '2028-08-31', 121, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (3, 9, '2027-10-31', 28, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (3, 9, '2027-02-03', 40, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (3, 10, '2027-07-31', 52, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (3, 11, '2028-10-31', 124, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (3, 12, '2027-06-30', 43, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (3, 13, '2028-02-29', 38, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (3, 14, '2028-09-30', 113, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (3, 15, '2027-08-31', 115, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (3, 16, '2027-12-31', 31, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (3, 17, '2027-05-31', 31, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (3, 18, '2027-11-30', 155, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (3, 19, '2028-04-30', 146, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (3, 20, '2028-07-31', 108, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (3, 21, '2027-12-31', 102, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (3, 22, '2027-10-31', 140, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (3, 23, '2027-09-30', 108, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (3, 24, '2028-01-31', 56, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (3, 25, '2029-06-30', 152, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (3, 26, '2027-08-31', 144, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (3, 27, '2028-03-31', 171, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (3, 28, '2027-12-31', 68, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (3, 29, '2027-06-30', 64, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (3, 30, '2027-02-28', 176, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (3, 31, '2027-11-30', 158, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (3, 32, '2028-06-30', 77, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (3, 33, '2030-12-31', 136, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (3, 34, '2029-03-31', 111, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (4, 5, '2028-01-31', 165, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (4, 6, '2028-05-31', 127, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (4, 7, '2027-12-31', 33, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (4, 8, '2028-08-31', 75, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (4, 9, '2027-10-31', 69, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (4, 10, '2027-07-31', 36, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (4, 11, '2028-10-31', 164, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (4, 12, '2027-06-30', 37, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (4, 13, '2028-02-29', 140, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (4, 14, '2028-09-30', 73, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (4, 15, '2027-08-31', 148, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (4, 16, '2027-12-31', 30, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (4, 17, '2027-05-31', 58, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (4, 18, '2027-11-30', 160, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (4, 19, '2028-04-30', 80, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (4, 20, '2028-07-31', 157, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (4, 21, '2027-12-31', 60, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (4, 22, '2027-10-31', 66, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (4, 23, '2027-09-30', 72, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (4, 24, '2028-01-31', 124, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (4, 25, '2029-06-30', 94, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (4, 26, '2027-08-31', 133, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (4, 27, '2028-03-31', 161, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (4, 28, '2027-12-31', 131, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (4, 29, '2027-06-30', 45, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (4, 30, '2027-02-28', 123, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (4, 31, '2027-11-30', 103, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (4, 32, '2028-06-30', 72, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (4, 33, '2030-12-31', 113, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (4, 34, '2029-03-31', 69, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (5, 1, '2028-06-30', 92, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (5, 1, '2027-10-04', 24, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (5, 2, '2028-03-31', 152, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (5, 2, '2027-07-05', 34, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (5, 3, '2027-11-30', 131, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (5, 3, '2027-03-05', 19, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (5, 4, '2027-09-30', 144, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (5, 5, '2028-01-31', 70, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (5, 6, '2028-05-31', 108, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (5, 7, '2027-12-31', 157, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (5, 8, '2028-08-31', 148, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (5, 9, '2027-10-31', 138, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (5, 9, '2027-02-03', 13, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (4, 3, '2027-11-30', 82, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (1, 7, '2027-12-31', 110, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (4, 1, '2028-06-30', 122, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (1, 3, '2027-11-30', 110, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (5, 10, '2027-07-31', 159, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (5, 11, '2028-10-31', 159, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (5, 12, '2027-06-30', 95, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (5, 13, '2028-02-29', 49, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (5, 14, '2028-09-30', 79, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (5, 15, '2027-08-31', 84, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (5, 16, '2027-12-31', 26, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (5, 17, '2027-05-31', 48, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (5, 18, '2027-11-30', 141, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (5, 19, '2028-04-30', 109, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (5, 20, '2028-07-31', 129, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (5, 21, '2027-12-31', 164, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (5, 22, '2027-10-31', 71, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (5, 23, '2027-09-30', 31, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (5, 24, '2028-01-31', 115, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (5, 25, '2029-06-30', 65, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (5, 26, '2027-08-31', 115, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (5, 27, '2028-03-31', 168, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (5, 28, '2027-12-31', 171, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (5, 29, '2027-06-30', 162, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (5, 30, '2027-02-28', 80, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (5, 31, '2027-11-30', 53, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (5, 32, '2028-06-30', 96, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (5, 33, '2030-12-31', 167, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (5, 34, '2029-03-31', 170, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (6, 1, '2028-06-30', 79, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (6, 2, '2028-03-31', 170, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (6, 3, '2027-11-30', 100, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (6, 4, '2027-09-30', 169, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (6, 5, '2028-01-31', 93, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (6, 6, '2028-05-31', 167, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (6, 7, '2027-12-31', 58, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (6, 8, '2028-08-31', 50, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (6, 9, '2027-10-31', 92, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (6, 10, '2027-07-31', 49, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (6, 11, '2028-10-31', 136, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (6, 12, '2027-06-30', 68, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (6, 13, '2028-02-29', 52, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (6, 14, '2028-09-30', 40, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (6, 15, '2027-08-31', 116, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (6, 16, '2027-12-31', 72, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (6, 17, '2027-05-31', 52, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (6, 18, '2027-11-30', 154, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (6, 19, '2028-04-30', 105, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (6, 20, '2028-07-31', 95, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (6, 21, '2027-12-31', 175, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (6, 22, '2027-10-31', 41, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (6, 23, '2027-09-30', 99, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (6, 24, '2028-01-31', 105, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (6, 25, '2029-06-30', 66, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (6, 26, '2027-08-31', 91, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (6, 27, '2028-03-31', 90, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (6, 28, '2027-12-31', 41, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (6, 29, '2027-06-30', 28, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (6, 30, '2027-02-28', 130, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (6, 31, '2027-11-30', 90, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (6, 32, '2028-06-30', 131, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (6, 33, '2030-12-31', 28, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (6, 34, '2029-03-31', 39, 10, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (4, 2, '2028-03-31', 176, 20, '2026-10-05');
INSERT INTO public.stock_existencia VALUES (4, 4, '2027-09-30', 40, 20, '2026-10-05');


--
-- TOC entry 3704 (class 0 OID 16436)
-- Dependencies: 225
-- Data for Name: turno; Type: TABLE DATA; Schema: public; Owner: postgres
--

INSERT INTO public.turno VALUES (1, 'Mañana', '07:00:00', '15:00:00');
INSERT INTO public.turno VALUES (2, 'Tarde', '15:00:00', '23:00:00');
INSERT INTO public.turno VALUES (3, 'Noche', '23:00:00', '07:00:00');


--
-- TOC entry 3720 (class 0 OID 16563)
-- Dependencies: 241
-- Data for Name: usuario; Type: TABLE DATA; Schema: public; Owner: postgres
--

INSERT INTO public.usuario VALUES (1, 'admin', '8d90ed647b948fa80c3c9bbf5316c78f151723f52fb9d6101f818af8afff69ec', 'ACTIVO', 1, NULL);
INSERT INTO public.usuario VALUES (2, 'mantonio', '96a91166033bb0453bcfa55270944b9532609acaa7dcca2cbcbe29c4f9623a86', 'ACTIVO', 2, 6);
INSERT INTO public.usuario VALUES (3, 'dtorrico', 'f86a102716735f0a51f4937051298cfb4e2ce233190f2e0b7d35b4d0731515b6', 'ACTIVO', 3, 4);
INSERT INTO public.usuario VALUES (4, 'avillarroel', 'ed1399f58b1a4407e8000db80c3bd277e5e3d359fb17115527fb449c73ee4a99', 'ACTIVO', 2, 9);
INSERT INTO public.usuario VALUES (5, 'gclaros', '16c8f111ad14ef3e6a39da6383a376f5c682c33d2a7048e5f717cfb76471853b', 'ACTIVO', 3, 7);
INSERT INTO public.usuario VALUES (6, 'fguzman', 'f4e38d9b781745cc0316580d2255cd4e65d54af45de20faa22778a63a6c6bbf4', 'ACTIVO', 2, 12);
INSERT INTO public.usuario VALUES (7, 'wchoque', 'fb037a4113a08e722d6cb0e65fa978b661c8e96d01f427783f78ada3a797acb6', 'ACTIVO', 3, 10);
INSERT INTO public.usuario VALUES (8, 'pramos', '7df404b0c20d8d3a1f8d8f30b03f8fe744cb746a901765399b92e9537680528f', 'ACTIVO', 2, 15);
INSERT INTO public.usuario VALUES (9, 'xparedes', '2465ab206fc125d920dc7acfa510983140e57ac4195d4b8b4aad64349db08abe', 'ACTIVO', 3, 13);
INSERT INTO public.usuario VALUES (10, 'smelgar', '948c8dd41ec7150a38059aac7adc311f7ebebeff6547ae4458625fab2b2d4c1a', 'ACTIVO', 2, 18);
INSERT INTO public.usuario VALUES (11, 'djustiniano', 'fc02a9af9139a2fe00115a83f8485e004fcb9c72692606eca19c80b33b57e2e0', 'ACTIVO', 3, 16);
INSERT INTO public.usuario VALUES (12, 'nvaca', '64804f109d0aa859606494922c7d4996c726933969340512e7ea6c85fccb4756', 'INACTIVO', 2, 21);
INSERT INTO public.usuario VALUES (13, 'keguez', '921b7053ac511f33d7b0d698fddfed61b7597345b7476d4dd527b7519d15d391', 'ACTIVO', 3, 19);


--
-- TOC entry 3715 (class 0 OID 16522)
-- Dependencies: 236
-- Data for Name: venta; Type: TABLE DATA; Schema: public; Owner: postgres
--

INSERT INTO public.venta VALUES (1, '2026-01-02', 4, 15, 27);
INSERT INTO public.venta VALUES (2, '2026-01-02', 5, 18, NULL);
INSERT INTO public.venta VALUES (3, '2026-01-02', 6, 20, NULL);
INSERT INTO public.venta VALUES (4, '2026-01-02', 6, 20, NULL);
INSERT INTO public.venta VALUES (5, '2026-01-03', 1, 4, NULL);
INSERT INTO public.venta VALUES (6, '2026-01-03', 1, 6, 6);
INSERT INTO public.venta VALUES (7, '2026-01-03', 2, 7, NULL);
INSERT INTO public.venta VALUES (8, '2026-01-03', 3, 10, NULL);
INSERT INTO public.venta VALUES (9, '2026-01-03', 4, 13, 14);
INSERT INTO public.venta VALUES (10, '2026-01-04', 1, 6, 4);
INSERT INTO public.venta VALUES (11, '2026-01-04', 2, 8, NULL);
INSERT INTO public.venta VALUES (12, '2026-01-04', 2, 9, NULL);
INSERT INTO public.venta VALUES (13, '2026-01-04', 4, 14, 9);
INSERT INTO public.venta VALUES (14, '2026-01-04', 5, 16, NULL);
INSERT INTO public.venta VALUES (15, '2026-01-04', 5, 18, NULL);
INSERT INTO public.venta VALUES (16, '2026-01-05', 1, 4, NULL);
INSERT INTO public.venta VALUES (17, '2026-01-05', 1, 5, NULL);
INSERT INTO public.venta VALUES (18, '2026-01-05', 1, 4, 1);
INSERT INTO public.venta VALUES (19, '2026-01-05', 3, 11, NULL);
INSERT INTO public.venta VALUES (20, '2026-01-05', 3, 10, 27);
INSERT INTO public.venta VALUES (21, '2026-01-05', 4, 15, NULL);
INSERT INTO public.venta VALUES (22, '2026-01-05', 4, 14, NULL);
INSERT INTO public.venta VALUES (23, '2026-01-05', 5, 18, 21);
INSERT INTO public.venta VALUES (24, '2026-01-06', 1, 5, NULL);
INSERT INTO public.venta VALUES (25, '2026-01-06', 1, 4, NULL);
INSERT INTO public.venta VALUES (26, '2026-01-06', 2, 9, NULL);
INSERT INTO public.venta VALUES (27, '2026-01-06', 3, 11, 11);
INSERT INTO public.venta VALUES (28, '2026-01-06', 3, 12, 27);
INSERT INTO public.venta VALUES (29, '2026-01-06', 4, 15, NULL);
INSERT INTO public.venta VALUES (30, '2026-01-06', 5, 18, 24);
INSERT INTO public.venta VALUES (31, '2026-01-07', 2, 8, NULL);
INSERT INTO public.venta VALUES (32, '2026-01-07', 3, 11, NULL);
INSERT INTO public.venta VALUES (33, '2026-01-07', 4, 14, 12);
INSERT INTO public.venta VALUES (34, '2026-01-07', 6, 20, NULL);
INSERT INTO public.venta VALUES (35, '2026-01-08', 1, 6, 7);
INSERT INTO public.venta VALUES (36, '2026-01-08', 3, 10, NULL);
INSERT INTO public.venta VALUES (37, '2026-01-08', 3, 11, NULL);
INSERT INTO public.venta VALUES (38, '2026-01-08', 6, 20, NULL);
INSERT INTO public.venta VALUES (39, '2026-01-09', 2, 7, 7);
INSERT INTO public.venta VALUES (40, '2026-01-09', 2, 8, 6);
INSERT INTO public.venta VALUES (41, '2026-01-09', 3, 12, NULL);
INSERT INTO public.venta VALUES (42, '2026-01-09', 6, 21, NULL);
INSERT INTO public.venta VALUES (43, '2026-01-10', 1, 5, 6);
INSERT INTO public.venta VALUES (44, '2026-01-10', 3, 10, NULL);
INSERT INTO public.venta VALUES (45, '2026-01-10', 5, 16, 17);
INSERT INTO public.venta VALUES (46, '2026-01-10', 6, 19, 23);
INSERT INTO public.venta VALUES (47, '2026-01-10', 6, 21, 22);
INSERT INTO public.venta VALUES (48, '2026-01-11', 5, 18, 19);
INSERT INTO public.venta VALUES (49, '2026-01-11', 6, 20, NULL);
INSERT INTO public.venta VALUES (50, '2026-01-12', 1, 6, NULL);
INSERT INTO public.venta VALUES (51, '2026-01-12', 2, 8, NULL);
INSERT INTO public.venta VALUES (52, '2026-01-12', 2, 7, 1);
INSERT INTO public.venta VALUES (53, '2026-01-12', 3, 11, NULL);
INSERT INTO public.venta VALUES (54, '2026-01-12', 4, 14, 14);
INSERT INTO public.venta VALUES (55, '2026-01-12', 4, 13, NULL);
INSERT INTO public.venta VALUES (56, '2026-01-12', 5, 16, 28);
INSERT INTO public.venta VALUES (57, '2026-01-12', 6, 20, 28);
INSERT INTO public.venta VALUES (58, '2026-01-12', 6, 21, 19);
INSERT INTO public.venta VALUES (59, '2026-01-13', 2, 7, NULL);
INSERT INTO public.venta VALUES (60, '2026-01-13', 4, 14, NULL);
INSERT INTO public.venta VALUES (61, '2026-01-13', 4, 15, 10);
INSERT INTO public.venta VALUES (62, '2026-01-13', 6, 21, NULL);
INSERT INTO public.venta VALUES (63, '2026-01-14', 1, 6, NULL);
INSERT INTO public.venta VALUES (64, '2026-01-14', 2, 7, 6);
INSERT INTO public.venta VALUES (65, '2026-01-14', 2, 7, NULL);
INSERT INTO public.venta VALUES (66, '2026-01-14', 3, 10, 14);
INSERT INTO public.venta VALUES (67, '2026-01-14', 3, 12, NULL);
INSERT INTO public.venta VALUES (68, '2026-01-14', 4, 14, 10);
INSERT INTO public.venta VALUES (69, '2026-01-14', 5, 16, NULL);
INSERT INTO public.venta VALUES (70, '2026-01-15', 1, 4, 2);
INSERT INTO public.venta VALUES (71, '2026-01-15', 1, 5, NULL);
INSERT INTO public.venta VALUES (72, '2026-01-15', 4, 15, 11);
INSERT INTO public.venta VALUES (73, '2026-01-15', 5, 16, NULL);
INSERT INTO public.venta VALUES (74, '2026-01-15', 6, 21, NULL);
INSERT INTO public.venta VALUES (75, '2026-01-16', 2, 8, NULL);
INSERT INTO public.venta VALUES (76, '2026-01-16', 4, 13, NULL);
INSERT INTO public.venta VALUES (77, '2026-01-16', 6, 19, NULL);
INSERT INTO public.venta VALUES (78, '2026-01-16', 6, 20, 17);
INSERT INTO public.venta VALUES (79, '2026-01-17', 1, 6, NULL);
INSERT INTO public.venta VALUES (80, '2026-01-17', 2, 7, NULL);
INSERT INTO public.venta VALUES (81, '2026-01-17', 5, 17, NULL);
INSERT INTO public.venta VALUES (82, '2026-01-18', 3, 12, 14);
INSERT INTO public.venta VALUES (83, '2026-01-18', 4, 14, 27);
INSERT INTO public.venta VALUES (84, '2026-01-18', 5, 18, 23);
INSERT INTO public.venta VALUES (85, '2026-01-18', 6, 21, NULL);
INSERT INTO public.venta VALUES (86, '2026-01-18', 6, 20, NULL);
INSERT INTO public.venta VALUES (87, '2026-01-19', 1, 5, NULL);
INSERT INTO public.venta VALUES (88, '2026-01-19', 1, 4, NULL);
INSERT INTO public.venta VALUES (89, '2026-01-19', 1, 5, 1);
INSERT INTO public.venta VALUES (90, '2026-01-19', 2, 8, 3);
INSERT INTO public.venta VALUES (91, '2026-01-19', 2, 9, 8);
INSERT INTO public.venta VALUES (92, '2026-01-19', 4, 13, 9);
INSERT INTO public.venta VALUES (93, '2026-01-19', 5, 16, NULL);
INSERT INTO public.venta VALUES (94, '2026-01-20', 1, 5, 8);
INSERT INTO public.venta VALUES (95, '2026-01-20', 5, 17, 18);
INSERT INTO public.venta VALUES (96, '2026-01-20', 6, 20, 18);
INSERT INTO public.venta VALUES (97, '2026-01-21', 1, 6, NULL);
INSERT INTO public.venta VALUES (98, '2026-01-21', 2, 7, NULL);
INSERT INTO public.venta VALUES (99, '2026-01-21', 3, 12, 9);
INSERT INTO public.venta VALUES (100, '2026-01-21', 3, 11, 27);
INSERT INTO public.venta VALUES (101, '2026-01-21', 5, 18, NULL);
INSERT INTO public.venta VALUES (102, '2026-01-21', 5, 18, 23);
INSERT INTO public.venta VALUES (103, '2026-01-21', 6, 21, NULL);
INSERT INTO public.venta VALUES (104, '2026-01-22', 1, 4, NULL);
INSERT INTO public.venta VALUES (105, '2026-01-22', 2, 7, NULL);
INSERT INTO public.venta VALUES (106, '2026-01-22', 2, 9, 5);
INSERT INTO public.venta VALUES (107, '2026-01-22', 5, 18, NULL);
INSERT INTO public.venta VALUES (108, '2026-01-23', 1, 4, 2);
INSERT INTO public.venta VALUES (109, '2026-01-23', 4, 15, NULL);
INSERT INTO public.venta VALUES (110, '2026-01-23', 5, 16, 25);
INSERT INTO public.venta VALUES (111, '2026-01-24', 2, 7, NULL);
INSERT INTO public.venta VALUES (112, '2026-01-24', 3, 10, NULL);
INSERT INTO public.venta VALUES (113, '2026-01-25', 1, 5, 6);
INSERT INTO public.venta VALUES (114, '2026-01-25', 2, 7, NULL);
INSERT INTO public.venta VALUES (115, '2026-01-25', 3, 10, NULL);
INSERT INTO public.venta VALUES (116, '2026-01-25', 5, 17, 18);
INSERT INTO public.venta VALUES (117, '2026-01-25', 5, 17, NULL);
INSERT INTO public.venta VALUES (118, '2026-01-25', 6, 20, 25);
INSERT INTO public.venta VALUES (119, '2026-01-25', 6, 19, NULL);
INSERT INTO public.venta VALUES (120, '2026-01-26', 1, 4, 7);
INSERT INTO public.venta VALUES (121, '2026-01-26', 1, 6, 1);
INSERT INTO public.venta VALUES (122, '2026-01-26', 2, 7, NULL);
INSERT INTO public.venta VALUES (123, '2026-01-26', 4, 13, 14);
INSERT INTO public.venta VALUES (124, '2026-01-26', 6, 21, NULL);
INSERT INTO public.venta VALUES (125, '2026-01-27', 1, 5, NULL);
INSERT INTO public.venta VALUES (126, '2026-01-27', 1, 6, NULL);
INSERT INTO public.venta VALUES (127, '2026-01-27', 3, 10, 15);
INSERT INTO public.venta VALUES (128, '2026-01-27', 5, 18, NULL);
INSERT INTO public.venta VALUES (129, '2026-01-28', 1, 5, NULL);
INSERT INTO public.venta VALUES (130, '2026-01-28', 2, 7, 6);
INSERT INTO public.venta VALUES (131, '2026-01-28', 4, 13, NULL);
INSERT INTO public.venta VALUES (132, '2026-01-28', 5, 18, 21);
INSERT INTO public.venta VALUES (133, '2026-01-28', 6, 19, NULL);
INSERT INTO public.venta VALUES (134, '2026-01-29', 2, 9, 1);
INSERT INTO public.venta VALUES (135, '2026-01-29', 3, 12, 9);
INSERT INTO public.venta VALUES (136, '2026-01-29', 4, 13, NULL);
INSERT INTO public.venta VALUES (137, '2026-01-29', 4, 14, NULL);
INSERT INTO public.venta VALUES (138, '2026-01-29', 5, 17, NULL);
INSERT INTO public.venta VALUES (139, '2026-01-29', 6, 21, 25);
INSERT INTO public.venta VALUES (140, '2026-01-29', 6, 21, 17);
INSERT INTO public.venta VALUES (141, '2026-01-30', 3, 12, 9);
INSERT INTO public.venta VALUES (142, '2026-01-30', 5, 16, 20);
INSERT INTO public.venta VALUES (143, '2026-01-30', 5, 18, 21);
INSERT INTO public.venta VALUES (144, '2026-01-31', 1, 4, 6);
INSERT INTO public.venta VALUES (145, '2026-01-31', 3, 10, 9);
INSERT INTO public.venta VALUES (146, '2026-01-31', 3, 11, 12);
INSERT INTO public.venta VALUES (147, '2026-01-31', 5, 16, NULL);
INSERT INTO public.venta VALUES (148, '2026-02-01', 1, 4, NULL);
INSERT INTO public.venta VALUES (149, '2026-02-01', 1, 6, NULL);
INSERT INTO public.venta VALUES (150, '2026-02-01', 4, 14, 11);
INSERT INTO public.venta VALUES (151, '2026-02-01', 5, 18, NULL);
INSERT INTO public.venta VALUES (152, '2026-02-02', 1, 5, 4);
INSERT INTO public.venta VALUES (153, '2026-02-02', 2, 9, 6);
INSERT INTO public.venta VALUES (154, '2026-02-02', 2, 9, 8);
INSERT INTO public.venta VALUES (155, '2026-02-02', 2, 9, 1);
INSERT INTO public.venta VALUES (156, '2026-02-02', 3, 10, 30);
INSERT INTO public.venta VALUES (157, '2026-02-02', 3, 11, NULL);
INSERT INTO public.venta VALUES (158, '2026-02-02', 4, 15, 11);
INSERT INTO public.venta VALUES (159, '2026-02-02', 5, 17, NULL);
INSERT INTO public.venta VALUES (160, '2026-02-02', 5, 18, NULL);
INSERT INTO public.venta VALUES (161, '2026-02-02', 6, 19, 18);
INSERT INTO public.venta VALUES (162, '2026-02-02', 6, 20, 19);
INSERT INTO public.venta VALUES (163, '2026-02-03', 1, 6, NULL);
INSERT INTO public.venta VALUES (164, '2026-02-03', 3, 11, NULL);
INSERT INTO public.venta VALUES (165, '2026-02-03', 3, 12, 12);
INSERT INTO public.venta VALUES (166, '2026-02-03', 5, 17, 24);
INSERT INTO public.venta VALUES (167, '2026-02-04', 3, 10, 16);
INSERT INTO public.venta VALUES (168, '2026-02-04', 5, 18, 22);
INSERT INTO public.venta VALUES (169, '2026-02-05', 1, 5, 2);
INSERT INTO public.venta VALUES (170, '2026-02-05', 4, 14, 10);
INSERT INTO public.venta VALUES (171, '2026-02-05', 6, 19, NULL);
INSERT INTO public.venta VALUES (172, '2026-02-06', 1, 6, 4);
INSERT INTO public.venta VALUES (173, '2026-02-06', 1, 6, NULL);
INSERT INTO public.venta VALUES (174, '2026-02-06', 5, 18, NULL);
INSERT INTO public.venta VALUES (175, '2026-02-06', 5, 18, 21);
INSERT INTO public.venta VALUES (176, '2026-02-06', 6, 21, NULL);
INSERT INTO public.venta VALUES (177, '2026-02-07', 1, 6, NULL);
INSERT INTO public.venta VALUES (178, '2026-02-07', 1, 6, 5);
INSERT INTO public.venta VALUES (179, '2026-02-07', 2, 9, 5);
INSERT INTO public.venta VALUES (180, '2026-02-07', 3, 10, 12);
INSERT INTO public.venta VALUES (181, '2026-02-07', 4, 14, NULL);
INSERT INTO public.venta VALUES (182, '2026-02-07', 5, 17, 28);
INSERT INTO public.venta VALUES (183, '2026-02-08', 2, 7, 4);
INSERT INTO public.venta VALUES (184, '2026-02-08', 3, 11, 30);
INSERT INTO public.venta VALUES (185, '2026-02-08', 4, 13, NULL);
INSERT INTO public.venta VALUES (186, '2026-02-08', 4, 14, 30);
INSERT INTO public.venta VALUES (187, '2026-02-08', 5, 17, NULL);
INSERT INTO public.venta VALUES (188, '2026-02-08', 5, 17, NULL);
INSERT INTO public.venta VALUES (189, '2026-02-08', 6, 21, 28);
INSERT INTO public.venta VALUES (190, '2026-02-08', 6, 21, NULL);
INSERT INTO public.venta VALUES (191, '2026-02-09', 1, 6, 1);
INSERT INTO public.venta VALUES (192, '2026-02-09', 3, 11, NULL);
INSERT INTO public.venta VALUES (193, '2026-02-09', 6, 20, NULL);
INSERT INTO public.venta VALUES (194, '2026-02-10', 2, 9, 29);
INSERT INTO public.venta VALUES (195, '2026-02-10', 3, 12, NULL);
INSERT INTO public.venta VALUES (196, '2026-02-10', 3, 12, 11);
INSERT INTO public.venta VALUES (197, '2026-02-10', 4, 13, NULL);
INSERT INTO public.venta VALUES (198, '2026-02-10', 5, 18, NULL);
INSERT INTO public.venta VALUES (199, '2026-02-11', 1, 5, 8);
INSERT INTO public.venta VALUES (200, '2026-02-11', 1, 4, 26);
INSERT INTO public.venta VALUES (201, '2026-02-11', 2, 9, NULL);
INSERT INTO public.venta VALUES (202, '2026-02-11', 4, 14, 13);
INSERT INTO public.venta VALUES (203, '2026-02-11', 5, 18, NULL);
INSERT INTO public.venta VALUES (204, '2026-02-11', 6, 21, NULL);
INSERT INTO public.venta VALUES (205, '2026-02-12', 3, 12, 13);
INSERT INTO public.venta VALUES (206, '2026-02-12', 4, 13, NULL);
INSERT INTO public.venta VALUES (207, '2026-02-13', 2, 8, NULL);
INSERT INTO public.venta VALUES (208, '2026-02-13', 2, 9, NULL);
INSERT INTO public.venta VALUES (209, '2026-02-13', 4, 15, 9);
INSERT INTO public.venta VALUES (210, '2026-02-13', 5, 16, NULL);
INSERT INTO public.venta VALUES (211, '2026-02-13', 5, 16, 20);
INSERT INTO public.venta VALUES (212, '2026-02-14', 1, 6, 5);
INSERT INTO public.venta VALUES (213, '2026-02-14', 2, 8, NULL);
INSERT INTO public.venta VALUES (214, '2026-02-14', 3, 10, 15);
INSERT INTO public.venta VALUES (215, '2026-02-14', 3, 11, 14);
INSERT INTO public.venta VALUES (216, '2026-02-14', 4, 15, NULL);
INSERT INTO public.venta VALUES (217, '2026-02-14', 5, 16, NULL);
INSERT INTO public.venta VALUES (218, '2026-02-14', 6, 21, 20);
INSERT INTO public.venta VALUES (219, '2026-02-15', 2, 7, 2);
INSERT INTO public.venta VALUES (220, '2026-02-15', 2, 7, NULL);
INSERT INTO public.venta VALUES (221, '2026-02-15', 3, 11, NULL);
INSERT INTO public.venta VALUES (222, '2026-02-15', 4, 14, NULL);
INSERT INTO public.venta VALUES (223, '2026-02-15', 5, 18, NULL);
INSERT INTO public.venta VALUES (224, '2026-02-15', 5, 18, NULL);
INSERT INTO public.venta VALUES (225, '2026-02-15', 6, 20, 25);
INSERT INTO public.venta VALUES (226, '2026-02-16', 1, 6, NULL);
INSERT INTO public.venta VALUES (227, '2026-02-16', 1, 5, NULL);
INSERT INTO public.venta VALUES (228, '2026-02-16', 1, 4, 1);
INSERT INTO public.venta VALUES (229, '2026-02-16', 2, 8, 2);
INSERT INTO public.venta VALUES (230, '2026-02-16', 2, 8, NULL);
INSERT INTO public.venta VALUES (231, '2026-02-16', 3, 10, NULL);
INSERT INTO public.venta VALUES (232, '2026-02-16', 3, 10, 30);
INSERT INTO public.venta VALUES (233, '2026-02-16', 4, 14, 9);
INSERT INTO public.venta VALUES (234, '2026-02-16', 5, 16, NULL);
INSERT INTO public.venta VALUES (235, '2026-02-16', 6, 19, NULL);
INSERT INTO public.venta VALUES (236, '2026-02-16', 6, 20, NULL);
INSERT INTO public.venta VALUES (237, '2026-02-17', 1, 4, NULL);
INSERT INTO public.venta VALUES (238, '2026-02-17', 2, 8, 5);
INSERT INTO public.venta VALUES (239, '2026-02-18', 2, 8, 26);
INSERT INTO public.venta VALUES (240, '2026-02-18', 3, 10, NULL);
INSERT INTO public.venta VALUES (241, '2026-02-18', 5, 16, 20);
INSERT INTO public.venta VALUES (242, '2026-02-18', 5, 16, NULL);
INSERT INTO public.venta VALUES (243, '2026-02-18', 6, 19, 24);
INSERT INTO public.venta VALUES (244, '2026-02-19', 2, 8, NULL);
INSERT INTO public.venta VALUES (245, '2026-02-19', 3, 12, NULL);
INSERT INTO public.venta VALUES (246, '2026-02-19', 4, 13, NULL);
INSERT INTO public.venta VALUES (247, '2026-02-19', 6, 21, 17);
INSERT INTO public.venta VALUES (248, '2026-02-19', 6, 20, NULL);
INSERT INTO public.venta VALUES (249, '2026-02-20', 1, 4, 1);
INSERT INTO public.venta VALUES (250, '2026-02-20', 2, 9, NULL);
INSERT INTO public.venta VALUES (251, '2026-02-20', 4, 14, NULL);
INSERT INTO public.venta VALUES (252, '2026-02-20', 5, 18, NULL);
INSERT INTO public.venta VALUES (253, '2026-02-21', 1, 5, 4);
INSERT INTO public.venta VALUES (254, '2026-02-21', 2, 9, NULL);
INSERT INTO public.venta VALUES (255, '2026-02-21', 2, 7, NULL);
INSERT INTO public.venta VALUES (256, '2026-02-21', 5, 18, 17);
INSERT INTO public.venta VALUES (257, '2026-02-21', 5, 17, NULL);
INSERT INTO public.venta VALUES (258, '2026-02-21', 6, 20, 24);
INSERT INTO public.venta VALUES (259, '2026-02-21', 6, 21, NULL);
INSERT INTO public.venta VALUES (260, '2026-02-22', 1, 4, 7);
INSERT INTO public.venta VALUES (261, '2026-02-22', 1, 5, 8);
INSERT INTO public.venta VALUES (262, '2026-02-22', 2, 8, NULL);
INSERT INTO public.venta VALUES (263, '2026-02-22', 3, 11, 10);
INSERT INTO public.venta VALUES (264, '2026-02-22', 4, 15, NULL);
INSERT INTO public.venta VALUES (265, '2026-02-22', 4, 15, NULL);
INSERT INTO public.venta VALUES (266, '2026-02-22', 5, 16, NULL);
INSERT INTO public.venta VALUES (267, '2026-02-22', 5, 16, 24);
INSERT INTO public.venta VALUES (268, '2026-02-22', 6, 20, 21);
INSERT INTO public.venta VALUES (269, '2026-02-23', 1, 4, NULL);
INSERT INTO public.venta VALUES (270, '2026-02-23', 2, 9, 7);
INSERT INTO public.venta VALUES (271, '2026-02-23', 2, 8, 1);
INSERT INTO public.venta VALUES (272, '2026-02-23', 3, 11, NULL);
INSERT INTO public.venta VALUES (273, '2026-02-23', 4, 13, NULL);
INSERT INTO public.venta VALUES (274, '2026-02-23', 5, 18, 18);
INSERT INTO public.venta VALUES (275, '2026-02-24', 2, 7, NULL);
INSERT INTO public.venta VALUES (276, '2026-02-24', 3, 11, 10);
INSERT INTO public.venta VALUES (277, '2026-02-24', 4, 14, NULL);
INSERT INTO public.venta VALUES (278, '2026-02-24', 6, 21, 22);
INSERT INTO public.venta VALUES (279, '2026-02-25', 4, 14, 11);
INSERT INTO public.venta VALUES (280, '2026-02-25', 6, 20, NULL);
INSERT INTO public.venta VALUES (281, '2026-02-26', 1, 4, NULL);
INSERT INTO public.venta VALUES (282, '2026-02-26', 1, 4, 7);
INSERT INTO public.venta VALUES (283, '2026-02-26', 3, 11, 27);
INSERT INTO public.venta VALUES (284, '2026-02-26', 5, 17, 24);
INSERT INTO public.venta VALUES (285, '2026-02-26', 6, 20, 24);
INSERT INTO public.venta VALUES (286, '2026-02-26', 6, 19, 22);
INSERT INTO public.venta VALUES (287, '2026-02-27', 1, 6, 5);
INSERT INTO public.venta VALUES (288, '2026-02-27', 2, 9, 8);
INSERT INTO public.venta VALUES (289, '2026-02-27', 2, 9, 5);
INSERT INTO public.venta VALUES (290, '2026-02-27', 4, 15, NULL);
INSERT INTO public.venta VALUES (291, '2026-02-27', 5, 17, NULL);
INSERT INTO public.venta VALUES (292, '2026-02-27', 6, 20, 18);
INSERT INTO public.venta VALUES (293, '2026-02-28', 3, 10, NULL);
INSERT INTO public.venta VALUES (294, '2026-02-28', 4, 14, 16);
INSERT INTO public.venta VALUES (295, '2026-03-01', 1, 5, 8);
INSERT INTO public.venta VALUES (296, '2026-03-01', 1, 4, NULL);
INSERT INTO public.venta VALUES (297, '2026-03-01', 2, 8, 5);
INSERT INTO public.venta VALUES (298, '2026-03-01', 4, 15, NULL);
INSERT INTO public.venta VALUES (299, '2026-03-01', 4, 13, 12);
INSERT INTO public.venta VALUES (300, '2026-03-01', 5, 17, NULL);
INSERT INTO public.venta VALUES (301, '2026-03-02', 1, 4, 1);
INSERT INTO public.venta VALUES (302, '2026-03-03', 1, 4, 7);
INSERT INTO public.venta VALUES (303, '2026-03-03', 2, 9, NULL);
INSERT INTO public.venta VALUES (304, '2026-03-03', 3, 10, NULL);
INSERT INTO public.venta VALUES (305, '2026-03-03', 4, 13, 15);
INSERT INTO public.venta VALUES (306, '2026-03-03', 5, 17, NULL);
INSERT INTO public.venta VALUES (307, '2026-03-04', 4, 15, NULL);
INSERT INTO public.venta VALUES (308, '2026-03-04', 5, 16, 17);
INSERT INTO public.venta VALUES (309, '2026-03-04', 5, 17, NULL);
INSERT INTO public.venta VALUES (310, '2026-03-05', 3, 12, NULL);
INSERT INTO public.venta VALUES (311, '2026-03-05', 4, 15, NULL);
INSERT INTO public.venta VALUES (312, '2026-03-05', 5, 17, NULL);
INSERT INTO public.venta VALUES (313, '2026-03-05', 5, 16, NULL);
INSERT INTO public.venta VALUES (314, '2026-03-06', 2, 8, NULL);
INSERT INTO public.venta VALUES (315, '2026-03-07', 2, 8, NULL);
INSERT INTO public.venta VALUES (316, '2026-03-07', 3, 12, 9);
INSERT INTO public.venta VALUES (317, '2026-03-07', 3, 10, NULL);
INSERT INTO public.venta VALUES (318, '2026-03-07', 4, 14, 13);
INSERT INTO public.venta VALUES (319, '2026-03-07', 5, 18, NULL);
INSERT INTO public.venta VALUES (320, '2026-03-07', 6, 19, NULL);
INSERT INTO public.venta VALUES (321, '2026-03-08', 1, 4, NULL);
INSERT INTO public.venta VALUES (322, '2026-03-08', 2, 8, 3);
INSERT INTO public.venta VALUES (323, '2026-03-08', 3, 10, 9);
INSERT INTO public.venta VALUES (324, '2026-03-08', 4, 14, NULL);
INSERT INTO public.venta VALUES (325, '2026-03-08', 4, 13, NULL);
INSERT INTO public.venta VALUES (326, '2026-03-08', 6, 19, 24);
INSERT INTO public.venta VALUES (327, '2026-03-09', 1, 5, NULL);
INSERT INTO public.venta VALUES (328, '2026-03-09', 1, 4, 29);
INSERT INTO public.venta VALUES (329, '2026-03-09', 2, 7, 5);
INSERT INTO public.venta VALUES (330, '2026-03-09', 4, 15, 1);
INSERT INTO public.venta VALUES (331, '2026-03-09', 6, 20, NULL);
INSERT INTO public.venta VALUES (332, '2026-03-10', 1, 4, 5);
INSERT INTO public.venta VALUES (333, '2026-03-10', 1, 4, 8);
INSERT INTO public.venta VALUES (334, '2026-03-10', 3, 10, 30);
INSERT INTO public.venta VALUES (335, '2026-03-10', 5, 18, 20);
INSERT INTO public.venta VALUES (336, '2026-03-11', 1, 5, 29);
INSERT INTO public.venta VALUES (337, '2026-03-11', 1, 6, NULL);
INSERT INTO public.venta VALUES (338, '2026-03-11', 4, 15, NULL);
INSERT INTO public.venta VALUES (339, '2026-03-11', 4, 15, 11);
INSERT INTO public.venta VALUES (340, '2026-03-12', 2, 8, 2);
INSERT INTO public.venta VALUES (341, '2026-03-12', 3, 12, 10);
INSERT INTO public.venta VALUES (342, '2026-03-12', 4, 14, 15);
INSERT INTO public.venta VALUES (343, '2026-03-12', 6, 20, 22);
INSERT INTO public.venta VALUES (344, '2026-03-13', 1, 6, NULL);
INSERT INTO public.venta VALUES (345, '2026-03-13', 3, 12, NULL);
INSERT INTO public.venta VALUES (346, '2026-03-13', 5, 18, NULL);
INSERT INTO public.venta VALUES (347, '2026-03-14', 1, 6, 26);
INSERT INTO public.venta VALUES (348, '2026-03-14', 1, 6, 7);
INSERT INTO public.venta VALUES (349, '2026-03-14', 4, 13, NULL);
INSERT INTO public.venta VALUES (350, '2026-03-14', 5, 18, NULL);
INSERT INTO public.venta VALUES (351, '2026-03-14', 6, 21, 21);
INSERT INTO public.venta VALUES (352, '2026-03-14', 6, 21, NULL);
INSERT INTO public.venta VALUES (353, '2026-03-15', 1, 6, 7);
INSERT INTO public.venta VALUES (354, '2026-03-15', 1, 5, NULL);
INSERT INTO public.venta VALUES (355, '2026-03-15', 2, 7, NULL);
INSERT INTO public.venta VALUES (356, '2026-03-15', 3, 10, NULL);
INSERT INTO public.venta VALUES (357, '2026-03-15', 3, 10, 14);
INSERT INTO public.venta VALUES (358, '2026-03-15', 5, 16, NULL);
INSERT INTO public.venta VALUES (359, '2026-03-15', 6, 19, NULL);
INSERT INTO public.venta VALUES (360, '2026-03-16', 1, 4, 1);
INSERT INTO public.venta VALUES (361, '2026-03-16', 2, 7, 5);
INSERT INTO public.venta VALUES (362, '2026-03-16', 2, 8, 8);
INSERT INTO public.venta VALUES (363, '2026-03-16', 3, 10, NULL);
INSERT INTO public.venta VALUES (364, '2026-03-16', 4, 14, 10);
INSERT INTO public.venta VALUES (365, '2026-03-16', 5, 16, 19);
INSERT INTO public.venta VALUES (366, '2026-03-17', 1, 6, 6);
INSERT INTO public.venta VALUES (367, '2026-03-17', 4, 14, 14);
INSERT INTO public.venta VALUES (368, '2026-03-18', 1, 6, 26);
INSERT INTO public.venta VALUES (369, '2026-03-18', 2, 8, NULL);
INSERT INTO public.venta VALUES (370, '2026-03-18', 2, 9, NULL);
INSERT INTO public.venta VALUES (371, '2026-03-18', 6, 21, 22);
INSERT INTO public.venta VALUES (372, '2026-03-19', 1, 5, 4);
INSERT INTO public.venta VALUES (373, '2026-03-19', 1, 6, NULL);
INSERT INTO public.venta VALUES (374, '2026-03-19', 1, 4, 1);
INSERT INTO public.venta VALUES (375, '2026-03-19', 3, 11, 10);
INSERT INTO public.venta VALUES (376, '2026-03-19', 4, 15, 27);
INSERT INTO public.venta VALUES (377, '2026-03-19', 5, 17, 19);
INSERT INTO public.venta VALUES (378, '2026-03-19', 5, 16, 21);
INSERT INTO public.venta VALUES (379, '2026-03-20', 1, 4, 8);
INSERT INTO public.venta VALUES (380, '2026-03-20', 2, 9, 29);
INSERT INTO public.venta VALUES (381, '2026-03-20', 2, 7, 2);
INSERT INTO public.venta VALUES (382, '2026-03-20', 4, 14, 14);
INSERT INTO public.venta VALUES (383, '2026-03-20', 4, 15, NULL);
INSERT INTO public.venta VALUES (384, '2026-03-20', 6, 19, NULL);
INSERT INTO public.venta VALUES (385, '2026-03-20', 6, 20, 22);
INSERT INTO public.venta VALUES (386, '2026-03-21', 1, 6, NULL);
INSERT INTO public.venta VALUES (387, '2026-03-21', 3, 11, 10);
INSERT INTO public.venta VALUES (388, '2026-03-21', 4, 13, NULL);
INSERT INTO public.venta VALUES (389, '2026-03-21', 5, 18, NULL);
INSERT INTO public.venta VALUES (390, '2026-03-22', 1, 5, 26);
INSERT INTO public.venta VALUES (391, '2026-03-22', 2, 7, 7);
INSERT INTO public.venta VALUES (392, '2026-03-22', 4, 14, 15);
INSERT INTO public.venta VALUES (393, '2026-03-22', 5, 16, 22);
INSERT INTO public.venta VALUES (394, '2026-03-23', 2, 7, NULL);
INSERT INTO public.venta VALUES (395, '2026-03-23', 2, 8, 1);
INSERT INTO public.venta VALUES (396, '2026-03-23', 5, 17, 23);
INSERT INTO public.venta VALUES (397, '2026-03-23', 6, 19, NULL);
INSERT INTO public.venta VALUES (398, '2026-03-23', 6, 19, 18);
INSERT INTO public.venta VALUES (399, '2026-03-24', 2, 7, 26);
INSERT INTO public.venta VALUES (400, '2026-03-24', 2, 8, NULL);
INSERT INTO public.venta VALUES (401, '2026-03-24', 4, 15, NULL);
INSERT INTO public.venta VALUES (402, '2026-03-24', 5, 18, 20);
INSERT INTO public.venta VALUES (403, '2026-03-25', 4, 14, 12);
INSERT INTO public.venta VALUES (404, '2026-03-25', 5, 17, NULL);
INSERT INTO public.venta VALUES (405, '2026-03-26', 1, 5, NULL);
INSERT INTO public.venta VALUES (406, '2026-03-26', 1, 6, 7);
INSERT INTO public.venta VALUES (407, '2026-03-26', 2, 7, 7);
INSERT INTO public.venta VALUES (408, '2026-03-26', 4, 13, 10);
INSERT INTO public.venta VALUES (409, '2026-03-26', 5, 17, 28);
INSERT INTO public.venta VALUES (410, '2026-03-26', 6, 20, 21);
INSERT INTO public.venta VALUES (411, '2026-03-26', 6, 20, NULL);
INSERT INTO public.venta VALUES (412, '2026-03-27', 1, 6, 6);
INSERT INTO public.venta VALUES (413, '2026-03-27', 4, 13, 9);
INSERT INTO public.venta VALUES (414, '2026-03-27', 5, 16, 20);
INSERT INTO public.venta VALUES (415, '2026-03-28', 2, 8, NULL);
INSERT INTO public.venta VALUES (416, '2026-03-28', 4, 14, 16);
INSERT INTO public.venta VALUES (417, '2026-03-28', 5, 17, 21);
INSERT INTO public.venta VALUES (418, '2026-03-28', 5, 17, 20);
INSERT INTO public.venta VALUES (419, '2026-03-28', 6, 20, NULL);
INSERT INTO public.venta VALUES (420, '2026-03-28', 6, 19, 20);
INSERT INTO public.venta VALUES (421, '2026-03-29', 4, 14, NULL);
INSERT INTO public.venta VALUES (422, '2026-03-29', 6, 21, NULL);
INSERT INTO public.venta VALUES (423, '2026-03-30', 1, 6, 1);
INSERT INTO public.venta VALUES (424, '2026-03-30', 4, 15, 10);
INSERT INTO public.venta VALUES (425, '2026-03-30', 5, 17, NULL);
INSERT INTO public.venta VALUES (426, '2026-03-31', 1, 5, NULL);
INSERT INTO public.venta VALUES (427, '2026-03-31', 2, 7, 3);
INSERT INTO public.venta VALUES (428, '2026-03-31', 3, 11, NULL);
INSERT INTO public.venta VALUES (429, '2026-03-31', 3, 10, NULL);
INSERT INTO public.venta VALUES (430, '2026-03-31', 4, 14, NULL);
INSERT INTO public.venta VALUES (431, '2026-03-31', 5, 17, NULL);
INSERT INTO public.venta VALUES (432, '2026-03-31', 6, 21, NULL);
INSERT INTO public.venta VALUES (433, '2026-04-01', 2, 8, NULL);
INSERT INTO public.venta VALUES (434, '2026-04-01', 3, 11, NULL);
INSERT INTO public.venta VALUES (435, '2026-04-01', 3, 10, NULL);
INSERT INTO public.venta VALUES (436, '2026-04-01', 4, 13, 15);
INSERT INTO public.venta VALUES (437, '2026-04-02', 1, 4, 29);
INSERT INTO public.venta VALUES (438, '2026-04-02', 2, 9, NULL);
INSERT INTO public.venta VALUES (439, '2026-04-02', 3, 12, NULL);
INSERT INTO public.venta VALUES (440, '2026-04-02', 3, 12, 27);
INSERT INTO public.venta VALUES (441, '2026-04-02', 4, 13, 9);
INSERT INTO public.venta VALUES (442, '2026-04-03', 1, 6, NULL);
INSERT INTO public.venta VALUES (443, '2026-04-03', 1, 4, NULL);
INSERT INTO public.venta VALUES (444, '2026-04-03', 3, 12, NULL);
INSERT INTO public.venta VALUES (445, '2026-04-03', 3, 10, NULL);
INSERT INTO public.venta VALUES (446, '2026-04-03', 4, 13, NULL);
INSERT INTO public.venta VALUES (447, '2026-04-03', 5, 17, 17);
INSERT INTO public.venta VALUES (448, '2026-04-04', 1, 4, NULL);
INSERT INTO public.venta VALUES (449, '2026-04-04', 6, 19, NULL);
INSERT INTO public.venta VALUES (450, '2026-04-05', 1, 4, NULL);
INSERT INTO public.venta VALUES (451, '2026-04-05', 1, 4, 4);
INSERT INTO public.venta VALUES (452, '2026-04-05', 3, 11, 11);
INSERT INTO public.venta VALUES (453, '2026-04-05', 3, 11, 11);
INSERT INTO public.venta VALUES (454, '2026-04-05', 4, 13, NULL);
INSERT INTO public.venta VALUES (455, '2026-04-05', 6, 20, 20);
INSERT INTO public.venta VALUES (456, '2026-04-06', 2, 7, 2);
INSERT INTO public.venta VALUES (457, '2026-04-06', 4, 14, NULL);
INSERT INTO public.venta VALUES (458, '2026-04-06', 5, 18, NULL);
INSERT INTO public.venta VALUES (459, '2026-04-06', 6, 21, 23);
INSERT INTO public.venta VALUES (460, '2026-04-07', 2, 8, 7);
INSERT INTO public.venta VALUES (461, '2026-04-07', 2, 9, NULL);
INSERT INTO public.venta VALUES (462, '2026-04-07', 3, 12, 12);
INSERT INTO public.venta VALUES (463, '2026-04-07', 4, 13, 15);
INSERT INTO public.venta VALUES (464, '2026-04-07', 5, 18, NULL);
INSERT INTO public.venta VALUES (465, '2026-04-07', 6, 20, NULL);
INSERT INTO public.venta VALUES (466, '2026-04-08', 2, 8, NULL);
INSERT INTO public.venta VALUES (467, '2026-04-08', 3, 11, 13);
INSERT INTO public.venta VALUES (468, '2026-04-08', 6, 20, 20);
INSERT INTO public.venta VALUES (469, '2026-04-09', 1, 6, NULL);
INSERT INTO public.venta VALUES (470, '2026-04-09', 3, 11, NULL);
INSERT INTO public.venta VALUES (471, '2026-04-09', 3, 11, 14);
INSERT INTO public.venta VALUES (472, '2026-04-09', 6, 21, NULL);
INSERT INTO public.venta VALUES (473, '2026-04-09', 6, 19, 17);
INSERT INTO public.venta VALUES (474, '2026-04-10', 1, 6, 29);
INSERT INTO public.venta VALUES (475, '2026-04-10', 1, 4, 29);
INSERT INTO public.venta VALUES (476, '2026-04-10', 6, 19, NULL);
INSERT INTO public.venta VALUES (477, '2026-04-11', 3, 10, 12);
INSERT INTO public.venta VALUES (478, '2026-04-12', 5, 16, NULL);
INSERT INTO public.venta VALUES (479, '2026-04-13', 1, 5, NULL);
INSERT INTO public.venta VALUES (480, '2026-04-13', 2, 8, 29);
INSERT INTO public.venta VALUES (481, '2026-04-13', 4, 13, 9);
INSERT INTO public.venta VALUES (482, '2026-04-13', 4, 14, NULL);
INSERT INTO public.venta VALUES (483, '2026-04-13', 5, 17, 23);
INSERT INTO public.venta VALUES (484, '2026-04-14', 1, 4, NULL);
INSERT INTO public.venta VALUES (485, '2026-04-14', 1, 5, NULL);
INSERT INTO public.venta VALUES (486, '2026-04-14', 2, 7, 7);
INSERT INTO public.venta VALUES (487, '2026-04-14', 3, 10, 16);
INSERT INTO public.venta VALUES (488, '2026-04-14', 5, 18, NULL);
INSERT INTO public.venta VALUES (489, '2026-04-14', 5, 18, 25);
INSERT INTO public.venta VALUES (490, '2026-04-14', 6, 21, 28);
INSERT INTO public.venta VALUES (491, '2026-04-15', 1, 4, NULL);
INSERT INTO public.venta VALUES (492, '2026-04-15', 1, 5, 1);
INSERT INTO public.venta VALUES (493, '2026-04-15', 3, 12, 10);
INSERT INTO public.venta VALUES (494, '2026-04-15', 3, 11, NULL);
INSERT INTO public.venta VALUES (495, '2026-04-15', 4, 15, NULL);
INSERT INTO public.venta VALUES (496, '2026-04-15', 5, 16, 21);
INSERT INTO public.venta VALUES (497, '2026-04-15', 6, 19, 22);
INSERT INTO public.venta VALUES (498, '2026-04-16', 1, 4, 7);
INSERT INTO public.venta VALUES (499, '2026-04-16', 2, 7, 6);
INSERT INTO public.venta VALUES (500, '2026-04-16', 2, 9, NULL);
INSERT INTO public.venta VALUES (501, '2026-04-16', 3, 10, 16);
INSERT INTO public.venta VALUES (502, '2026-04-16', 4, 14, 13);
INSERT INTO public.venta VALUES (503, '2026-04-17', 1, 4, NULL);
INSERT INTO public.venta VALUES (504, '2026-04-17', 6, 19, 25);
INSERT INTO public.venta VALUES (505, '2026-04-17', 6, 20, 28);
INSERT INTO public.venta VALUES (506, '2026-04-18', 2, 9, 6);
INSERT INTO public.venta VALUES (507, '2026-04-18', 2, 8, 29);
INSERT INTO public.venta VALUES (508, '2026-04-18', 3, 11, 9);
INSERT INTO public.venta VALUES (509, '2026-04-18', 4, 15, 16);
INSERT INTO public.venta VALUES (510, '2026-04-18', 5, 16, 22);
INSERT INTO public.venta VALUES (511, '2026-04-18', 6, 21, 25);
INSERT INTO public.venta VALUES (512, '2026-04-19', 3, 11, 9);
INSERT INTO public.venta VALUES (513, '2026-04-19', 3, 11, 13);
INSERT INTO public.venta VALUES (514, '2026-04-19', 5, 17, 17);
INSERT INTO public.venta VALUES (515, '2026-04-19', 5, 18, 18);
INSERT INTO public.venta VALUES (516, '2026-04-19', 6, 20, 21);
INSERT INTO public.venta VALUES (517, '2026-04-19', 6, 21, 22);
INSERT INTO public.venta VALUES (518, '2026-04-20', 3, 11, NULL);
INSERT INTO public.venta VALUES (519, '2026-04-20', 4, 15, NULL);
INSERT INTO public.venta VALUES (520, '2026-04-20', 6, 20, NULL);
INSERT INTO public.venta VALUES (521, '2026-04-21', 1, 5, NULL);
INSERT INTO public.venta VALUES (522, '2026-04-21', 2, 7, 29);
INSERT INTO public.venta VALUES (523, '2026-04-21', 5, 16, NULL);
INSERT INTO public.venta VALUES (524, '2026-04-21', 5, 18, 24);
INSERT INTO public.venta VALUES (525, '2026-04-22', 3, 10, 16);
INSERT INTO public.venta VALUES (526, '2026-04-22', 4, 14, 10);
INSERT INTO public.venta VALUES (527, '2026-04-22', 4, 15, 11);
INSERT INTO public.venta VALUES (528, '2026-04-22', 5, 18, 18);
INSERT INTO public.venta VALUES (529, '2026-04-23', 2, 7, NULL);
INSERT INTO public.venta VALUES (530, '2026-04-23', 2, 7, 3);
INSERT INTO public.venta VALUES (531, '2026-04-23', 3, 12, 12);
INSERT INTO public.venta VALUES (532, '2026-04-23', 4, 14, 14);
INSERT INTO public.venta VALUES (533, '2026-04-23', 5, 16, NULL);
INSERT INTO public.venta VALUES (534, '2026-04-23', 5, 17, 25);
INSERT INTO public.venta VALUES (535, '2026-04-24', 1, 6, 5);
INSERT INTO public.venta VALUES (536, '2026-04-24', 4, 15, NULL);
INSERT INTO public.venta VALUES (537, '2026-04-25', 2, 7, NULL);
INSERT INTO public.venta VALUES (538, '2026-04-25', 3, 11, 30);
INSERT INTO public.venta VALUES (539, '2026-04-25', 4, 15, 13);
INSERT INTO public.venta VALUES (540, '2026-04-25', 4, 14, NULL);
INSERT INTO public.venta VALUES (541, '2026-04-25', 5, 18, NULL);
INSERT INTO public.venta VALUES (542, '2026-04-25', 6, 19, 19);
INSERT INTO public.venta VALUES (543, '2026-04-26', 4, 15, NULL);
INSERT INTO public.venta VALUES (544, '2026-04-26', 4, 14, NULL);
INSERT INTO public.venta VALUES (545, '2026-04-26', 5, 18, NULL);
INSERT INTO public.venta VALUES (546, '2026-04-26', 5, 17, 18);
INSERT INTO public.venta VALUES (547, '2026-04-27', 1, 4, NULL);
INSERT INTO public.venta VALUES (548, '2026-04-27', 1, 5, 6);
INSERT INTO public.venta VALUES (549, '2026-04-27', 2, 7, 7);
INSERT INTO public.venta VALUES (550, '2026-04-27', 3, 12, NULL);
INSERT INTO public.venta VALUES (551, '2026-04-27', 4, 15, 11);
INSERT INTO public.venta VALUES (552, '2026-04-27', 5, 16, 18);
INSERT INTO public.venta VALUES (553, '2026-04-28', 1, 4, 5);
INSERT INTO public.venta VALUES (554, '2026-04-28', 2, 7, NULL);
INSERT INTO public.venta VALUES (555, '2026-04-28', 3, 11, 27);
INSERT INTO public.venta VALUES (556, '2026-04-28', 6, 20, NULL);
INSERT INTO public.venta VALUES (557, '2026-04-29', 3, 11, NULL);
INSERT INTO public.venta VALUES (558, '2026-04-29', 6, 21, 21);
INSERT INTO public.venta VALUES (559, '2026-04-29', 6, 19, NULL);
INSERT INTO public.venta VALUES (560, '2026-04-30', 2, 8, NULL);
INSERT INTO public.venta VALUES (561, '2026-04-30', 4, 13, 9);
INSERT INTO public.venta VALUES (562, '2026-04-30', 6, 21, 19);
INSERT INTO public.venta VALUES (563, '2026-04-30', 6, 20, 17);
INSERT INTO public.venta VALUES (564, '2026-05-01', 2, 8, NULL);
INSERT INTO public.venta VALUES (565, '2026-05-01', 3, 10, NULL);
INSERT INTO public.venta VALUES (566, '2026-05-01', 5, 18, 20);
INSERT INTO public.venta VALUES (567, '2026-05-01', 6, 21, 23);
INSERT INTO public.venta VALUES (568, '2026-05-02', 2, 9, 2);
INSERT INTO public.venta VALUES (569, '2026-05-02', 4, 13, 16);
INSERT INTO public.venta VALUES (570, '2026-05-02', 5, 16, 23);
INSERT INTO public.venta VALUES (571, '2026-05-02', 6, 20, NULL);
INSERT INTO public.venta VALUES (572, '2026-05-02', 6, 21, NULL);
INSERT INTO public.venta VALUES (573, '2026-05-03', 2, 7, NULL);
INSERT INTO public.venta VALUES (574, '2026-05-03', 3, 12, 30);
INSERT INTO public.venta VALUES (575, '2026-05-03', 5, 18, NULL);
INSERT INTO public.venta VALUES (576, '2026-05-03', 6, 19, 25);
INSERT INTO public.venta VALUES (577, '2026-05-03', 6, 19, 19);
INSERT INTO public.venta VALUES (578, '2026-05-04', 2, 8, NULL);
INSERT INTO public.venta VALUES (579, '2026-05-04', 3, 11, NULL);
INSERT INTO public.venta VALUES (580, '2026-05-04', 6, 19, 19);
INSERT INTO public.venta VALUES (581, '2026-05-05', 1, 5, NULL);
INSERT INTO public.venta VALUES (582, '2026-05-05', 2, 8, NULL);
INSERT INTO public.venta VALUES (583, '2026-05-05', 3, 10, NULL);
INSERT INTO public.venta VALUES (584, '2026-05-06', 2, 8, NULL);
INSERT INTO public.venta VALUES (585, '2026-05-07', 1, 6, 29);
INSERT INTO public.venta VALUES (586, '2026-05-07', 2, 7, NULL);
INSERT INTO public.venta VALUES (587, '2026-05-07', 4, 13, 12);
INSERT INTO public.venta VALUES (588, '2026-05-07', 4, 13, NULL);
INSERT INTO public.venta VALUES (589, '2026-05-08', 2, 8, NULL);
INSERT INTO public.venta VALUES (590, '2026-05-08', 2, 9, NULL);
INSERT INTO public.venta VALUES (591, '2026-05-08', 4, 14, NULL);
INSERT INTO public.venta VALUES (592, '2026-05-08', 5, 16, 19);
INSERT INTO public.venta VALUES (593, '2026-05-08', 5, 17, 17);
INSERT INTO public.venta VALUES (594, '2026-05-08', 6, 20, NULL);
INSERT INTO public.venta VALUES (595, '2026-05-09', 1, 6, 3);
INSERT INTO public.venta VALUES (596, '2026-05-09', 1, 6, 26);
INSERT INTO public.venta VALUES (597, '2026-05-09', 5, 16, 24);
INSERT INTO public.venta VALUES (598, '2026-05-09', 6, 19, NULL);
INSERT INTO public.venta VALUES (599, '2026-05-09', 6, 21, 17);
INSERT INTO public.venta VALUES (600, '2026-05-10', 1, 6, 5);
INSERT INTO public.venta VALUES (601, '2026-05-10', 1, 6, NULL);
INSERT INTO public.venta VALUES (602, '2026-05-10', 2, 7, NULL);
INSERT INTO public.venta VALUES (603, '2026-05-10', 4, 14, 27);
INSERT INTO public.venta VALUES (604, '2026-05-10', 6, 19, NULL);
INSERT INTO public.venta VALUES (605, '2026-05-10', 6, 19, NULL);
INSERT INTO public.venta VALUES (606, '2026-05-11', 4, 14, NULL);
INSERT INTO public.venta VALUES (607, '2026-05-11', 4, 14, NULL);
INSERT INTO public.venta VALUES (608, '2026-05-11', 5, 18, NULL);
INSERT INTO public.venta VALUES (609, '2026-05-11', 6, 19, 28);
INSERT INTO public.venta VALUES (610, '2026-05-12', 4, 15, NULL);
INSERT INTO public.venta VALUES (611, '2026-05-12', 5, 17, 22);
INSERT INTO public.venta VALUES (612, '2026-05-13', 1, 4, 2);
INSERT INTO public.venta VALUES (613, '2026-05-13', 1, 4, 7);
INSERT INTO public.venta VALUES (614, '2026-05-13', 3, 10, NULL);
INSERT INTO public.venta VALUES (615, '2026-05-13', 4, 14, NULL);
INSERT INTO public.venta VALUES (616, '2026-05-14', 1, 5, 2);
INSERT INTO public.venta VALUES (617, '2026-05-14', 3, 10, 15);
INSERT INTO public.venta VALUES (618, '2026-05-14', 4, 14, 9);
INSERT INTO public.venta VALUES (619, '2026-05-14', 5, 18, 23);
INSERT INTO public.venta VALUES (620, '2026-05-15', 1, 5, NULL);
INSERT INTO public.venta VALUES (621, '2026-05-15', 2, 9, 2);
INSERT INTO public.venta VALUES (622, '2026-05-15', 4, 13, NULL);
INSERT INTO public.venta VALUES (623, '2026-05-15', 5, 16, 22);
INSERT INTO public.venta VALUES (624, '2026-05-15', 5, 18, 22);
INSERT INTO public.venta VALUES (625, '2026-05-16', 1, 6, 7);
INSERT INTO public.venta VALUES (626, '2026-05-16', 2, 9, NULL);
INSERT INTO public.venta VALUES (627, '2026-05-16', 4, 14, NULL);
INSERT INTO public.venta VALUES (628, '2026-05-17', 1, 4, 5);
INSERT INTO public.venta VALUES (629, '2026-05-17', 1, 4, 8);
INSERT INTO public.venta VALUES (630, '2026-05-17', 2, 8, NULL);
INSERT INTO public.venta VALUES (631, '2026-05-18', 3, 11, 13);
INSERT INTO public.venta VALUES (632, '2026-05-18', 3, 10, NULL);
INSERT INTO public.venta VALUES (633, '2026-05-18', 4, 13, 14);
INSERT INTO public.venta VALUES (634, '2026-05-19', 1, 6, NULL);
INSERT INTO public.venta VALUES (635, '2026-05-19', 3, 12, 15);
INSERT INTO public.venta VALUES (636, '2026-05-19', 4, 13, NULL);
INSERT INTO public.venta VALUES (637, '2026-05-19', 6, 20, 22);
INSERT INTO public.venta VALUES (638, '2026-05-20', 1, 5, NULL);
INSERT INTO public.venta VALUES (639, '2026-05-20', 1, 5, NULL);
INSERT INTO public.venta VALUES (640, '2026-05-20', 2, 9, NULL);
INSERT INTO public.venta VALUES (641, '2026-05-20', 3, 12, 9);
INSERT INTO public.venta VALUES (642, '2026-05-20', 4, 15, 13);
INSERT INTO public.venta VALUES (643, '2026-05-20', 6, 21, NULL);
INSERT INTO public.venta VALUES (644, '2026-05-21', 2, 9, NULL);
INSERT INTO public.venta VALUES (645, '2026-05-21', 2, 7, NULL);
INSERT INTO public.venta VALUES (646, '2026-05-21', 3, 10, 14);
INSERT INTO public.venta VALUES (647, '2026-05-21', 3, 11, 16);
INSERT INTO public.venta VALUES (648, '2026-05-21', 4, 15, NULL);
INSERT INTO public.venta VALUES (649, '2026-05-21', 5, 17, 18);
INSERT INTO public.venta VALUES (650, '2026-05-22', 2, 9, 26);
INSERT INTO public.venta VALUES (651, '2026-05-22', 5, 18, 21);
INSERT INTO public.venta VALUES (652, '2026-05-22', 5, 18, 20);
INSERT INTO public.venta VALUES (653, '2026-05-23', 1, 4, 5);
INSERT INTO public.venta VALUES (654, '2026-05-23', 3, 12, 30);
INSERT INTO public.venta VALUES (655, '2026-05-23', 3, 10, NULL);
INSERT INTO public.venta VALUES (656, '2026-05-23', 5, 18, NULL);
INSERT INTO public.venta VALUES (657, '2026-05-23', 6, 21, NULL);
INSERT INTO public.venta VALUES (658, '2026-05-24', 2, 9, NULL);
INSERT INTO public.venta VALUES (659, '2026-05-24', 3, 11, 11);
INSERT INTO public.venta VALUES (660, '2026-05-24', 3, 10, NULL);
INSERT INTO public.venta VALUES (661, '2026-05-24', 5, 18, 23);
INSERT INTO public.venta VALUES (662, '2026-05-24', 6, 19, 25);
INSERT INTO public.venta VALUES (663, '2026-05-25', 1, 5, NULL);
INSERT INTO public.venta VALUES (664, '2026-05-25', 1, 6, NULL);
INSERT INTO public.venta VALUES (665, '2026-05-25', 3, 12, NULL);
INSERT INTO public.venta VALUES (666, '2026-05-25', 5, 17, NULL);
INSERT INTO public.venta VALUES (667, '2026-05-26', 2, 9, NULL);
INSERT INTO public.venta VALUES (668, '2026-05-26', 3, 11, 11);
INSERT INTO public.venta VALUES (669, '2026-05-26', 4, 14, 30);
INSERT INTO public.venta VALUES (670, '2026-05-26', 5, 16, NULL);
INSERT INTO public.venta VALUES (671, '2026-05-26', 5, 18, 18);
INSERT INTO public.venta VALUES (672, '2026-05-26', 6, 19, NULL);
INSERT INTO public.venta VALUES (673, '2026-05-27', 3, 11, NULL);
INSERT INTO public.venta VALUES (674, '2026-05-27', 4, 15, NULL);
INSERT INTO public.venta VALUES (675, '2026-05-27', 5, 16, NULL);
INSERT INTO public.venta VALUES (676, '2026-05-27', 6, 21, 18);
INSERT INTO public.venta VALUES (677, '2026-05-28', 1, 4, 29);
INSERT INTO public.venta VALUES (678, '2026-05-28', 1, 4, 7);
INSERT INTO public.venta VALUES (679, '2026-05-28', 2, 7, 2);
INSERT INTO public.venta VALUES (680, '2026-05-28', 2, 7, NULL);
INSERT INTO public.venta VALUES (681, '2026-05-28', 3, 11, 11);
INSERT INTO public.venta VALUES (682, '2026-05-28', 4, 14, 15);
INSERT INTO public.venta VALUES (683, '2026-05-28', 4, 14, NULL);
INSERT INTO public.venta VALUES (684, '2026-05-29', 1, 4, 2);
INSERT INTO public.venta VALUES (685, '2026-05-29', 4, 15, 27);
INSERT INTO public.venta VALUES (686, '2026-05-29', 5, 18, 21);
INSERT INTO public.venta VALUES (687, '2026-05-29', 5, 16, 22);
INSERT INTO public.venta VALUES (688, '2026-05-29', 6, 21, NULL);
INSERT INTO public.venta VALUES (689, '2026-05-30', 1, 5, NULL);
INSERT INTO public.venta VALUES (690, '2026-05-30', 1, 6, NULL);
INSERT INTO public.venta VALUES (691, '2026-05-30', 5, 17, 21);
INSERT INTO public.venta VALUES (692, '2026-05-30', 5, 16, 18);
INSERT INTO public.venta VALUES (693, '2026-05-30', 6, 19, NULL);
INSERT INTO public.venta VALUES (694, '2026-05-30', 6, 19, 17);
INSERT INTO public.venta VALUES (695, '2026-05-31', 1, 5, NULL);
INSERT INTO public.venta VALUES (696, '2026-05-31', 2, 7, NULL);
INSERT INTO public.venta VALUES (697, '2026-05-31', 3, 10, 10);
INSERT INTO public.venta VALUES (698, '2026-05-31', 6, 19, NULL);
INSERT INTO public.venta VALUES (699, '2026-06-01', 2, 9, 4);
INSERT INTO public.venta VALUES (700, '2026-06-01', 5, 17, NULL);
INSERT INTO public.venta VALUES (701, '2026-06-01', 5, 17, 22);
INSERT INTO public.venta VALUES (702, '2026-06-02', 1, 4, 3);
INSERT INTO public.venta VALUES (703, '2026-06-02', 2, 8, NULL);
INSERT INTO public.venta VALUES (704, '2026-06-02', 2, 7, 1);
INSERT INTO public.venta VALUES (705, '2026-06-02', 4, 15, 11);
INSERT INTO public.venta VALUES (706, '2026-06-03', 1, 6, 3);
INSERT INTO public.venta VALUES (707, '2026-06-03', 1, 5, NULL);
INSERT INTO public.venta VALUES (708, '2026-06-03', 2, 8, 6);
INSERT INTO public.venta VALUES (709, '2026-06-03', 2, 9, NULL);
INSERT INTO public.venta VALUES (710, '2026-06-03', 3, 10, 27);
INSERT INTO public.venta VALUES (711, '2026-06-03', 4, 13, 16);
INSERT INTO public.venta VALUES (712, '2026-06-03', 6, 21, 17);
INSERT INTO public.venta VALUES (713, '2026-06-04', 1, 4, NULL);
INSERT INTO public.venta VALUES (714, '2026-06-04', 2, 7, 6);
INSERT INTO public.venta VALUES (715, '2026-06-04', 4, 14, NULL);
INSERT INTO public.venta VALUES (716, '2026-06-04', 5, 17, 22);
INSERT INTO public.venta VALUES (717, '2026-06-04', 5, 16, NULL);
INSERT INTO public.venta VALUES (718, '2026-06-04', 6, 19, NULL);
INSERT INTO public.venta VALUES (719, '2026-06-05', 1, 4, 3);
INSERT INTO public.venta VALUES (720, '2026-06-05', 1, 5, NULL);
INSERT INTO public.venta VALUES (721, '2026-06-05', 3, 12, 11);
INSERT INTO public.venta VALUES (722, '2026-06-05', 5, 18, NULL);
INSERT INTO public.venta VALUES (723, '2026-06-05', 6, 21, 28);
INSERT INTO public.venta VALUES (724, '2026-06-05', 6, 19, 24);
INSERT INTO public.venta VALUES (725, '2026-06-06', 2, 9, 5);
INSERT INTO public.venta VALUES (726, '2026-06-06', 4, 15, NULL);
INSERT INTO public.venta VALUES (727, '2026-06-06', 4, 14, 15);
INSERT INTO public.venta VALUES (728, '2026-06-07', 1, 6, 5);
INSERT INTO public.venta VALUES (729, '2026-06-07', 2, 8, 26);
INSERT INTO public.venta VALUES (730, '2026-06-07', 2, 8, 29);
INSERT INTO public.venta VALUES (731, '2026-06-07', 3, 11, 9);
INSERT INTO public.venta VALUES (732, '2026-06-07', 3, 10, NULL);
INSERT INTO public.venta VALUES (733, '2026-06-07', 4, 15, 27);
INSERT INTO public.venta VALUES (734, '2026-06-07', 5, 17, NULL);
INSERT INTO public.venta VALUES (735, '2026-06-07', 6, 20, NULL);
INSERT INTO public.venta VALUES (736, '2026-06-08', 1, 6, 5);
INSERT INTO public.venta VALUES (737, '2026-06-08', 2, 8, NULL);
INSERT INTO public.venta VALUES (738, '2026-06-08', 6, 21, 24);
INSERT INTO public.venta VALUES (739, '2026-06-09', 3, 10, NULL);
INSERT INTO public.venta VALUES (740, '2026-06-09', 4, 13, 9);
INSERT INTO public.venta VALUES (741, '2026-06-09', 5, 18, 19);
INSERT INTO public.venta VALUES (742, '2026-06-09', 6, 20, 22);
INSERT INTO public.venta VALUES (743, '2026-06-10', 1, 5, 3);
INSERT INTO public.venta VALUES (744, '2026-06-10', 1, 6, NULL);
INSERT INTO public.venta VALUES (745, '2026-06-10', 3, 10, 30);
INSERT INTO public.venta VALUES (746, '2026-06-10', 5, 16, NULL);
INSERT INTO public.venta VALUES (747, '2026-06-11', 5, 16, 20);
INSERT INTO public.venta VALUES (748, '2026-06-11', 6, 20, 22);
INSERT INTO public.venta VALUES (749, '2026-06-12', 1, 6, NULL);
INSERT INTO public.venta VALUES (750, '2026-06-12', 2, 8, 3);
INSERT INTO public.venta VALUES (751, '2026-06-12', 2, 9, NULL);
INSERT INTO public.venta VALUES (752, '2026-06-12', 3, 11, 10);
INSERT INTO public.venta VALUES (753, '2026-06-12', 3, 12, 30);
INSERT INTO public.venta VALUES (754, '2026-06-12', 4, 15, NULL);
INSERT INTO public.venta VALUES (755, '2026-06-12', 4, 14, NULL);
INSERT INTO public.venta VALUES (756, '2026-06-12', 5, 17, 28);
INSERT INTO public.venta VALUES (757, '2026-06-12', 5, 17, NULL);
INSERT INTO public.venta VALUES (758, '2026-06-13', 2, 8, 6);
INSERT INTO public.venta VALUES (759, '2026-06-13', 3, 11, NULL);
INSERT INTO public.venta VALUES (760, '2026-06-14', 3, 10, NULL);
INSERT INTO public.venta VALUES (761, '2026-06-14', 4, 13, 11);
INSERT INTO public.venta VALUES (762, '2026-06-14', 5, 16, NULL);
INSERT INTO public.venta VALUES (763, '2026-06-15', 1, 4, 7);
INSERT INTO public.venta VALUES (764, '2026-06-15', 3, 10, NULL);
INSERT INTO public.venta VALUES (765, '2026-06-15', 4, 15, NULL);
INSERT INTO public.venta VALUES (766, '2026-06-15', 5, 18, NULL);
INSERT INTO public.venta VALUES (767, '2026-06-16', 1, 6, NULL);
INSERT INTO public.venta VALUES (768, '2026-06-16', 2, 8, NULL);
INSERT INTO public.venta VALUES (769, '2026-06-16', 3, 12, 10);
INSERT INTO public.venta VALUES (770, '2026-06-16', 4, 13, NULL);
INSERT INTO public.venta VALUES (771, '2026-06-16', 6, 20, 20);
INSERT INTO public.venta VALUES (772, '2026-06-17', 2, 9, NULL);
INSERT INTO public.venta VALUES (773, '2026-06-17', 3, 11, NULL);
INSERT INTO public.venta VALUES (774, '2026-06-17', 4, 13, 15);
INSERT INTO public.venta VALUES (775, '2026-06-17', 4, 15, NULL);
INSERT INTO public.venta VALUES (776, '2026-06-17', 5, 16, 21);
INSERT INTO public.venta VALUES (777, '2026-06-17', 5, 17, 20);
INSERT INTO public.venta VALUES (778, '2026-06-17', 6, 21, NULL);
INSERT INTO public.venta VALUES (779, '2026-06-18', 2, 9, NULL);
INSERT INTO public.venta VALUES (780, '2026-06-18', 3, 10, NULL);
INSERT INTO public.venta VALUES (781, '2026-06-18', 4, 13, NULL);
INSERT INTO public.venta VALUES (782, '2026-06-18', 5, 17, 19);
INSERT INTO public.venta VALUES (783, '2026-06-18', 5, 17, NULL);
INSERT INTO public.venta VALUES (784, '2026-06-18', 6, 20, 22);
INSERT INTO public.venta VALUES (785, '2026-06-19', 1, 4, 4);
INSERT INTO public.venta VALUES (786, '2026-06-19', 2, 9, NULL);
INSERT INTO public.venta VALUES (787, '2026-06-19', 3, 12, 11);
INSERT INTO public.venta VALUES (788, '2026-06-19', 5, 16, 17);
INSERT INTO public.venta VALUES (789, '2026-06-19', 6, 20, NULL);
INSERT INTO public.venta VALUES (790, '2026-06-19', 6, 19, NULL);
INSERT INTO public.venta VALUES (791, '2026-06-20', 1, 6, 29);
INSERT INTO public.venta VALUES (792, '2026-06-20', 1, 6, 29);
INSERT INTO public.venta VALUES (793, '2026-06-20', 3, 10, NULL);
INSERT INTO public.venta VALUES (794, '2026-06-20', 6, 20, 18);
INSERT INTO public.venta VALUES (795, '2026-06-20', 6, 20, NULL);
INSERT INTO public.venta VALUES (796, '2026-06-21', 1, 4, NULL);
INSERT INTO public.venta VALUES (797, '2026-06-21', 2, 8, NULL);
INSERT INTO public.venta VALUES (798, '2026-06-21', 2, 9, NULL);
INSERT INTO public.venta VALUES (799, '2026-06-21', 3, 11, NULL);
INSERT INTO public.venta VALUES (800, '2026-06-21', 4, 13, NULL);
INSERT INTO public.venta VALUES (801, '2026-06-22', 1, 5, NULL);
INSERT INTO public.venta VALUES (802, '2026-06-22', 1, 6, 26);
INSERT INTO public.venta VALUES (803, '2026-06-22', 5, 17, NULL);
INSERT INTO public.venta VALUES (804, '2026-06-22', 6, 20, 19);
INSERT INTO public.venta VALUES (805, '2026-06-23', 1, 6, 29);
INSERT INTO public.venta VALUES (806, '2026-06-23', 4, 14, 14);
INSERT INTO public.venta VALUES (807, '2026-06-23', 6, 19, NULL);
INSERT INTO public.venta VALUES (808, '2026-06-24', 3, 12, 27);
INSERT INTO public.venta VALUES (809, '2026-06-24', 3, 11, 9);
INSERT INTO public.venta VALUES (810, '2026-06-24', 4, 15, NULL);
INSERT INTO public.venta VALUES (811, '2026-06-24', 4, 13, NULL);
INSERT INTO public.venta VALUES (812, '2026-06-24', 5, 17, NULL);
INSERT INTO public.venta VALUES (813, '2026-06-25', 1, 6, NULL);
INSERT INTO public.venta VALUES (814, '2026-06-25', 1, 6, 3);
INSERT INTO public.venta VALUES (815, '2026-06-25', 2, 8, NULL);
INSERT INTO public.venta VALUES (816, '2026-06-25', 2, 8, 26);
INSERT INTO public.venta VALUES (817, '2026-06-25', 3, 10, 15);
INSERT INTO public.venta VALUES (818, '2026-06-25', 4, 15, 11);
INSERT INTO public.venta VALUES (819, '2026-06-25', 6, 19, 22);
INSERT INTO public.venta VALUES (820, '2026-06-25', 6, 19, NULL);
INSERT INTO public.venta VALUES (821, '2026-06-26', 1, 4, NULL);
INSERT INTO public.venta VALUES (822, '2026-06-26', 1, 6, NULL);
INSERT INTO public.venta VALUES (823, '2026-06-26', 2, 7, 7);
INSERT INTO public.venta VALUES (824, '2026-06-26', 4, 13, NULL);
INSERT INTO public.venta VALUES (825, '2026-06-26', 5, 16, 21);
INSERT INTO public.venta VALUES (826, '2026-06-26', 6, 19, 28);
INSERT INTO public.venta VALUES (827, '2026-06-27', 2, 7, NULL);
INSERT INTO public.venta VALUES (828, '2026-06-27', 3, 11, 16);
INSERT INTO public.venta VALUES (829, '2026-06-27', 4, 13, NULL);
INSERT INTO public.venta VALUES (830, '2026-06-27', 4, 14, NULL);
INSERT INTO public.venta VALUES (831, '2026-06-27', 5, 16, 24);
INSERT INTO public.venta VALUES (832, '2026-06-27', 5, 16, 22);
INSERT INTO public.venta VALUES (833, '2026-06-27', 6, 20, NULL);
INSERT INTO public.venta VALUES (834, '2026-06-28', 1, 5, 8);
INSERT INTO public.venta VALUES (835, '2026-06-28', 2, 7, 8);
INSERT INTO public.venta VALUES (836, '2026-06-28', 4, 15, NULL);
INSERT INTO public.venta VALUES (837, '2026-06-29', 2, 7, 8);
INSERT INTO public.venta VALUES (838, '2026-06-29', 2, 9, NULL);
INSERT INTO public.venta VALUES (839, '2026-06-29', 4, 14, NULL);
INSERT INTO public.venta VALUES (840, '2026-06-29', 5, 16, 18);
INSERT INTO public.venta VALUES (841, '2026-06-29', 5, 17, 19);
INSERT INTO public.venta VALUES (842, '2026-06-29', 6, 19, NULL);
INSERT INTO public.venta VALUES (843, '2026-06-29', 6, 21, NULL);
INSERT INTO public.venta VALUES (844, '2026-06-30', 1, 4, 8);
INSERT INTO public.venta VALUES (845, '2026-06-30', 1, 4, NULL);
INSERT INTO public.venta VALUES (846, '2026-06-30', 5, 16, 20);
INSERT INTO public.venta VALUES (847, '2026-07-01', 2, 7, 7);
INSERT INTO public.venta VALUES (848, '2026-07-01', 4, 15, 10);
INSERT INTO public.venta VALUES (849, '2026-07-01', 4, 15, NULL);
INSERT INTO public.venta VALUES (850, '2026-07-01', 5, 17, 25);
INSERT INTO public.venta VALUES (851, '2026-07-01', 5, 18, 19);
INSERT INTO public.venta VALUES (852, '2026-07-02', 1, 5, NULL);
INSERT INTO public.venta VALUES (853, '2026-07-02', 1, 6, 3);
INSERT INTO public.venta VALUES (854, '2026-07-02', 3, 12, 12);
INSERT INTO public.venta VALUES (855, '2026-07-02', 3, 11, NULL);
INSERT INTO public.venta VALUES (856, '2026-07-02', 4, 14, NULL);
INSERT INTO public.venta VALUES (857, '2026-07-02', 5, 16, NULL);
INSERT INTO public.venta VALUES (858, '2026-07-03', 1, 6, NULL);
INSERT INTO public.venta VALUES (859, '2026-07-03', 2, 8, 6);
INSERT INTO public.venta VALUES (860, '2026-07-03', 4, 15, 15);
INSERT INTO public.venta VALUES (861, '2026-07-03', 6, 20, NULL);
INSERT INTO public.venta VALUES (862, '2026-07-03', 6, 20, NULL);
INSERT INTO public.venta VALUES (863, '2026-07-04', 1, 6, 4);
INSERT INTO public.venta VALUES (864, '2026-07-04', 2, 8, NULL);
INSERT INTO public.venta VALUES (865, '2026-07-04', 4, 15, 10);
INSERT INTO public.venta VALUES (866, '2026-07-04', 6, 19, NULL);
INSERT INTO public.venta VALUES (867, '2026-07-05', 2, 7, 2);
INSERT INTO public.venta VALUES (868, '2026-07-05', 3, 10, 14);
INSERT INTO public.venta VALUES (869, '2026-07-05', 5, 16, 17);
INSERT INTO public.venta VALUES (870, '2026-07-05', 5, 18, 25);
INSERT INTO public.venta VALUES (871, '2026-07-05', 6, 21, NULL);
INSERT INTO public.venta VALUES (872, '2026-07-06', 1, 6, 5);
INSERT INTO public.venta VALUES (873, '2026-07-06', 2, 8, NULL);
INSERT INTO public.venta VALUES (874, '2026-07-06', 5, 16, 24);
INSERT INTO public.venta VALUES (875, '2026-07-07', 2, 7, NULL);
INSERT INTO public.venta VALUES (876, '2026-07-07', 2, 8, 8);
INSERT INTO public.venta VALUES (877, '2026-07-07', 5, 16, NULL);
INSERT INTO public.venta VALUES (878, '2026-07-07', 6, 20, 23);
INSERT INTO public.venta VALUES (879, '2026-07-08', 1, 4, 5);
INSERT INTO public.venta VALUES (880, '2026-07-08', 1, 5, NULL);
INSERT INTO public.venta VALUES (881, '2026-07-08', 3, 11, 11);
INSERT INTO public.venta VALUES (882, '2026-07-08', 4, 14, 11);
INSERT INTO public.venta VALUES (883, '2026-07-08', 4, 13, 13);
INSERT INTO public.venta VALUES (884, '2026-07-08', 5, 18, 25);
INSERT INTO public.venta VALUES (885, '2026-07-08', 5, 16, 22);
INSERT INTO public.venta VALUES (886, '2026-07-09', 1, 6, 8);
INSERT INTO public.venta VALUES (887, '2026-07-09', 4, 14, 16);
INSERT INTO public.venta VALUES (888, '2026-07-09', 6, 21, 28);
INSERT INTO public.venta VALUES (889, '2026-07-10', 2, 7, 5);
INSERT INTO public.venta VALUES (890, '2026-07-10', 3, 11, 27);
INSERT INTO public.venta VALUES (891, '2026-07-10', 3, 10, NULL);
INSERT INTO public.venta VALUES (892, '2026-07-10', 5, 16, 28);
INSERT INTO public.venta VALUES (893, '2026-07-10', 6, 21, NULL);
INSERT INTO public.venta VALUES (894, '2026-07-11', 2, 8, NULL);
INSERT INTO public.venta VALUES (895, '2026-07-11', 4, 14, NULL);
INSERT INTO public.venta VALUES (896, '2026-07-11', 4, 13, 10);
INSERT INTO public.venta VALUES (897, '2026-07-11', 5, 16, NULL);
INSERT INTO public.venta VALUES (898, '2026-07-11', 5, 16, 25);
INSERT INTO public.venta VALUES (899, '2026-07-11', 6, 20, NULL);
INSERT INTO public.venta VALUES (900, '2026-07-12', 3, 11, NULL);
INSERT INTO public.venta VALUES (901, '2026-07-12', 3, 11, NULL);
INSERT INTO public.venta VALUES (902, '2026-07-12', 4, 13, NULL);
INSERT INTO public.venta VALUES (903, '2026-07-12', 5, 17, NULL);
INSERT INTO public.venta VALUES (904, '2026-07-12', 5, 18, NULL);
INSERT INTO public.venta VALUES (905, '2026-07-12', 6, 19, NULL);
INSERT INTO public.venta VALUES (906, '2026-07-12', 6, 19, 28);
INSERT INTO public.venta VALUES (907, '2026-07-13', 1, 4, NULL);
INSERT INTO public.venta VALUES (908, '2026-07-13', 1, 6, 3);
INSERT INTO public.venta VALUES (909, '2026-07-13', 4, 15, 10);
INSERT INTO public.venta VALUES (910, '2026-07-13', 5, 17, NULL);
INSERT INTO public.venta VALUES (911, '2026-07-13', 5, 16, 18);
INSERT INTO public.venta VALUES (912, '2026-07-13', 6, 21, NULL);
INSERT INTO public.venta VALUES (913, '2026-07-14', 1, 5, NULL);
INSERT INTO public.venta VALUES (914, '2026-07-14', 1, 5, 8);
INSERT INTO public.venta VALUES (915, '2026-07-14', 3, 11, NULL);
INSERT INTO public.venta VALUES (916, '2026-07-14', 3, 12, NULL);
INSERT INTO public.venta VALUES (917, '2026-07-14', 5, 18, NULL);
INSERT INTO public.venta VALUES (918, '2026-07-14', 5, 16, 24);
INSERT INTO public.venta VALUES (919, '2026-07-14', 6, 21, 25);
INSERT INTO public.venta VALUES (920, '2026-07-15', 2, 8, NULL);
INSERT INTO public.venta VALUES (921, '2026-07-15', 4, 14, NULL);
INSERT INTO public.venta VALUES (922, '2026-07-15', 5, 18, NULL);
INSERT INTO public.venta VALUES (923, '2026-07-15', 5, 16, NULL);
INSERT INTO public.venta VALUES (924, '2026-07-16', 4, 13, 16);
INSERT INTO public.venta VALUES (925, '2026-07-16', 4, 14, NULL);
INSERT INTO public.venta VALUES (926, '2026-07-16', 5, 17, 17);
INSERT INTO public.venta VALUES (927, '2026-07-16', 5, 16, NULL);
INSERT INTO public.venta VALUES (928, '2026-07-17', 3, 12, NULL);
INSERT INTO public.venta VALUES (929, '2026-07-17', 4, 14, 16);
INSERT INTO public.venta VALUES (930, '2026-07-17', 4, 14, 10);
INSERT INTO public.venta VALUES (931, '2026-07-18', 4, 15, 10);
INSERT INTO public.venta VALUES (932, '2026-07-18', 4, 14, 12);
INSERT INTO public.venta VALUES (933, '2026-07-18', 6, 21, NULL);
INSERT INTO public.venta VALUES (934, '2026-07-18', 6, 21, 24);
INSERT INTO public.venta VALUES (935, '2026-07-19', 2, 8, 3);
INSERT INTO public.venta VALUES (936, '2026-07-19', 2, 8, NULL);
INSERT INTO public.venta VALUES (937, '2026-07-19', 4, 15, 14);
INSERT INTO public.venta VALUES (938, '2026-07-19', 4, 14, NULL);
INSERT INTO public.venta VALUES (939, '2026-07-19', 5, 18, 21);
INSERT INTO public.venta VALUES (940, '2026-07-19', 6, 20, NULL);
INSERT INTO public.venta VALUES (941, '2026-07-20', 1, 5, 7);
INSERT INTO public.venta VALUES (942, '2026-07-20', 1, 5, NULL);
INSERT INTO public.venta VALUES (943, '2026-07-20', 3, 10, 16);
INSERT INTO public.venta VALUES (944, '2026-07-20', 4, 14, 11);
INSERT INTO public.venta VALUES (945, '2026-07-20', 5, 18, 23);
INSERT INTO public.venta VALUES (946, '2026-07-20', 5, 16, NULL);
INSERT INTO public.venta VALUES (947, '2026-07-20', 6, 20, NULL);
INSERT INTO public.venta VALUES (948, '2026-07-21', 1, 4, NULL);
INSERT INTO public.venta VALUES (949, '2026-07-21', 2, 8, NULL);
INSERT INTO public.venta VALUES (950, '2026-07-21', 2, 8, 29);
INSERT INTO public.venta VALUES (951, '2026-07-21', 5, 16, 21);
INSERT INTO public.venta VALUES (952, '2026-07-22', 1, 5, NULL);
INSERT INTO public.venta VALUES (953, '2026-07-22', 1, 6, NULL);
INSERT INTO public.venta VALUES (954, '2026-07-22', 2, 9, NULL);
INSERT INTO public.venta VALUES (955, '2026-07-22', 4, 13, 27);
INSERT INTO public.venta VALUES (956, '2026-07-22', 4, 14, 16);
INSERT INTO public.venta VALUES (957, '2026-07-22', 6, 21, 17);
INSERT INTO public.venta VALUES (958, '2026-07-23', 3, 10, 9);
INSERT INTO public.venta VALUES (959, '2026-07-23', 3, 11, 14);
INSERT INTO public.venta VALUES (960, '2026-07-23', 4, 13, 27);
INSERT INTO public.venta VALUES (961, '2026-07-23', 5, 17, 25);
INSERT INTO public.venta VALUES (962, '2026-07-23', 5, 16, 19);
INSERT INTO public.venta VALUES (963, '2026-07-23', 6, 20, 20);
INSERT INTO public.venta VALUES (964, '2026-07-24', 3, 10, 14);
INSERT INTO public.venta VALUES (965, '2026-07-24', 4, 15, 12);
INSERT INTO public.venta VALUES (966, '2026-07-25', 1, 5, 6);
INSERT INTO public.venta VALUES (967, '2026-07-25', 2, 7, 5);
INSERT INTO public.venta VALUES (968, '2026-07-25', 2, 8, NULL);
INSERT INTO public.venta VALUES (969, '2026-07-25', 3, 11, 10);
INSERT INTO public.venta VALUES (970, '2026-07-25', 4, 15, 12);
INSERT INTO public.venta VALUES (971, '2026-07-25', 5, 16, NULL);
INSERT INTO public.venta VALUES (972, '2026-07-26', 1, 4, 3);
INSERT INTO public.venta VALUES (973, '2026-07-26', 4, 14, 15);
INSERT INTO public.venta VALUES (974, '2026-07-26', 5, 17, NULL);
INSERT INTO public.venta VALUES (975, '2026-07-26', 5, 16, 19);
INSERT INTO public.venta VALUES (976, '2026-07-26', 6, 20, 21);
INSERT INTO public.venta VALUES (977, '2026-07-27', 1, 5, 26);
INSERT INTO public.venta VALUES (978, '2026-07-27', 4, 15, 11);
INSERT INTO public.venta VALUES (979, '2026-07-27', 5, 18, 17);
INSERT INTO public.venta VALUES (980, '2026-07-27', 6, 21, 18);
INSERT INTO public.venta VALUES (981, '2026-07-28', 4, 13, NULL);
INSERT INTO public.venta VALUES (982, '2026-07-28', 4, 13, NULL);
INSERT INTO public.venta VALUES (983, '2026-07-28', 5, 18, 22);
INSERT INTO public.venta VALUES (984, '2026-07-29', 1, 5, 4);
INSERT INTO public.venta VALUES (985, '2026-07-29', 1, 6, 4);
INSERT INTO public.venta VALUES (986, '2026-07-29', 2, 9, NULL);
INSERT INTO public.venta VALUES (987, '2026-07-29', 2, 7, 5);
INSERT INTO public.venta VALUES (988, '2026-07-30', 3, 12, 15);
INSERT INTO public.venta VALUES (989, '2026-07-30', 3, 11, NULL);
INSERT INTO public.venta VALUES (990, '2026-07-30', 4, 15, NULL);
INSERT INTO public.venta VALUES (991, '2026-07-30', 4, 14, NULL);
INSERT INTO public.venta VALUES (992, '2026-07-30', 5, 18, NULL);
INSERT INTO public.venta VALUES (993, '2026-07-30', 5, 17, 23);
INSERT INTO public.venta VALUES (994, '2026-07-31', 1, 5, 8);
INSERT INTO public.venta VALUES (995, '2026-07-31', 1, 4, 4);
INSERT INTO public.venta VALUES (996, '2026-07-31', 2, 7, 26);
INSERT INTO public.venta VALUES (997, '2026-07-31', 3, 12, NULL);
INSERT INTO public.venta VALUES (998, '2026-07-31', 4, 14, NULL);
INSERT INTO public.venta VALUES (999, '2026-07-31', 6, 21, 22);
INSERT INTO public.venta VALUES (1000, '2026-07-31', 6, 19, 19);
INSERT INTO public.venta VALUES (1001, '2026-08-01', 1, 4, 3);
INSERT INTO public.venta VALUES (1002, '2026-08-01', 2, 9, NULL);
INSERT INTO public.venta VALUES (1003, '2026-08-01', 3, 12, 16);
INSERT INTO public.venta VALUES (1004, '2026-08-01', 4, 14, 13);
INSERT INTO public.venta VALUES (1005, '2026-08-01', 4, 14, NULL);
INSERT INTO public.venta VALUES (1006, '2026-08-01', 4, 14, NULL);
INSERT INTO public.venta VALUES (1007, '2026-08-01', 5, 17, 20);
INSERT INTO public.venta VALUES (1008, '2026-08-01', 6, 21, 21);
INSERT INTO public.venta VALUES (1009, '2026-08-01', 6, 20, 19);
INSERT INTO public.venta VALUES (1010, '2026-08-02', 1, 4, 3);
INSERT INTO public.venta VALUES (1011, '2026-08-02', 2, 8, NULL);
INSERT INTO public.venta VALUES (1012, '2026-08-02', 2, 9, NULL);
INSERT INTO public.venta VALUES (1013, '2026-08-02', 3, 11, NULL);
INSERT INTO public.venta VALUES (1014, '2026-08-02', 3, 12, NULL);
INSERT INTO public.venta VALUES (1015, '2026-08-02', 4, 15, 14);
INSERT INTO public.venta VALUES (1016, '2026-08-02', 4, 13, 27);
INSERT INTO public.venta VALUES (1017, '2026-08-02', 4, 15, NULL);
INSERT INTO public.venta VALUES (1018, '2026-08-02', 5, 17, NULL);
INSERT INTO public.venta VALUES (1019, '2026-08-02', 6, 19, NULL);
INSERT INTO public.venta VALUES (1020, '2026-08-03', 1, 6, 4);
INSERT INTO public.venta VALUES (1021, '2026-08-03', 1, 6, 29);
INSERT INTO public.venta VALUES (1022, '2026-08-03', 1, 4, NULL);
INSERT INTO public.venta VALUES (1023, '2026-08-03', 2, 8, NULL);
INSERT INTO public.venta VALUES (1024, '2026-08-03', 2, 8, 7);
INSERT INTO public.venta VALUES (1025, '2026-08-03', 3, 10, NULL);
INSERT INTO public.venta VALUES (1026, '2026-08-03', 3, 11, 27);
INSERT INTO public.venta VALUES (1027, '2026-08-03', 4, 13, 27);
INSERT INTO public.venta VALUES (1028, '2026-08-03', 4, 14, 30);
INSERT INTO public.venta VALUES (1029, '2026-08-03', 4, 14, 11);
INSERT INTO public.venta VALUES (1030, '2026-08-03', 5, 18, 22);
INSERT INTO public.venta VALUES (1031, '2026-08-03', 5, 17, NULL);
INSERT INTO public.venta VALUES (1032, '2026-08-03', 6, 21, 23);
INSERT INTO public.venta VALUES (1033, '2026-08-03', 6, 19, NULL);
INSERT INTO public.venta VALUES (1034, '2026-08-04', 1, 6, NULL);
INSERT INTO public.venta VALUES (1035, '2026-08-04', 2, 7, 29);
INSERT INTO public.venta VALUES (1036, '2026-08-04', 2, 9, NULL);
INSERT INTO public.venta VALUES (1037, '2026-08-04', 2, 9, 8);
INSERT INTO public.venta VALUES (1038, '2026-08-04', 3, 12, NULL);
INSERT INTO public.venta VALUES (1039, '2026-08-04', 4, 14, NULL);
INSERT INTO public.venta VALUES (1040, '2026-08-04', 4, 13, NULL);
INSERT INTO public.venta VALUES (1041, '2026-08-04', 5, 18, NULL);
INSERT INTO public.venta VALUES (1042, '2026-08-04', 5, 18, 24);
INSERT INTO public.venta VALUES (1043, '2026-08-04', 5, 16, 23);
INSERT INTO public.venta VALUES (1044, '2026-08-04', 6, 19, 21);
INSERT INTO public.venta VALUES (1045, '2026-08-05', 1, 5, NULL);
INSERT INTO public.venta VALUES (1046, '2026-08-05', 1, 4, NULL);
INSERT INTO public.venta VALUES (1047, '2026-08-05', 1, 5, 2);
INSERT INTO public.venta VALUES (1048, '2026-08-05', 2, 7, NULL);
INSERT INTO public.venta VALUES (1049, '2026-08-05', 2, 9, NULL);
INSERT INTO public.venta VALUES (1050, '2026-08-05', 3, 10, NULL);
INSERT INTO public.venta VALUES (1051, '2026-08-05', 4, 14, 27);
INSERT INTO public.venta VALUES (1052, '2026-08-05', 4, 15, 10);
INSERT INTO public.venta VALUES (1053, '2026-08-05', 5, 18, NULL);
INSERT INTO public.venta VALUES (1054, '2026-08-05', 5, 16, 28);
INSERT INTO public.venta VALUES (1055, '2026-08-05', 6, 20, 24);
INSERT INTO public.venta VALUES (1056, '2026-08-06', 1, 6, NULL);
INSERT INTO public.venta VALUES (1057, '2026-08-06', 1, 5, NULL);
INSERT INTO public.venta VALUES (1058, '2026-08-06', 2, 8, 2);
INSERT INTO public.venta VALUES (1059, '2026-08-06', 2, 7, 5);
INSERT INTO public.venta VALUES (1060, '2026-08-06', 3, 10, NULL);
INSERT INTO public.venta VALUES (1061, '2026-08-06', 4, 13, NULL);
INSERT INTO public.venta VALUES (1062, '2026-08-06', 4, 15, NULL);
INSERT INTO public.venta VALUES (1063, '2026-08-06', 5, 16, 21);
INSERT INTO public.venta VALUES (1064, '2026-08-06', 5, 17, 18);
INSERT INTO public.venta VALUES (1065, '2026-08-06', 6, 21, 19);
INSERT INTO public.venta VALUES (1066, '2026-08-07', 1, 6, NULL);
INSERT INTO public.venta VALUES (1067, '2026-08-07', 1, 6, NULL);
INSERT INTO public.venta VALUES (1068, '2026-08-07', 1, 4, 26);
INSERT INTO public.venta VALUES (1069, '2026-08-07', 2, 9, 8);
INSERT INTO public.venta VALUES (1070, '2026-08-07', 2, 8, 6);
INSERT INTO public.venta VALUES (1071, '2026-08-07', 3, 10, NULL);
INSERT INTO public.venta VALUES (1072, '2026-08-07', 4, 15, 12);
INSERT INTO public.venta VALUES (1073, '2026-08-07', 4, 13, NULL);
INSERT INTO public.venta VALUES (1074, '2026-08-07', 5, 18, NULL);
INSERT INTO public.venta VALUES (1075, '2026-08-07', 6, 19, 23);
INSERT INTO public.venta VALUES (1076, '2026-08-08', 1, 4, NULL);
INSERT INTO public.venta VALUES (1077, '2026-08-08', 2, 8, NULL);
INSERT INTO public.venta VALUES (1078, '2026-08-08', 2, 7, 5);
INSERT INTO public.venta VALUES (1079, '2026-08-08', 3, 12, 9);
INSERT INTO public.venta VALUES (1080, '2026-08-08', 3, 10, 12);
INSERT INTO public.venta VALUES (1081, '2026-08-08', 4, 14, NULL);
INSERT INTO public.venta VALUES (1082, '2026-08-08', 4, 13, 13);
INSERT INTO public.venta VALUES (1083, '2026-08-08', 4, 13, NULL);
INSERT INTO public.venta VALUES (1084, '2026-08-08', 5, 16, NULL);
INSERT INTO public.venta VALUES (1085, '2026-08-08', 6, 20, NULL);
INSERT INTO public.venta VALUES (1086, '2026-08-08', 6, 21, NULL);
INSERT INTO public.venta VALUES (1087, '2026-08-08', 6, 20, NULL);
INSERT INTO public.venta VALUES (1088, '2026-08-09', 1, 5, NULL);
INSERT INTO public.venta VALUES (1089, '2026-08-09', 1, 5, 5);
INSERT INTO public.venta VALUES (1090, '2026-08-09', 2, 7, NULL);
INSERT INTO public.venta VALUES (1091, '2026-08-09', 2, 9, 7);
INSERT INTO public.venta VALUES (1092, '2026-08-09', 3, 12, NULL);
INSERT INTO public.venta VALUES (1093, '2026-08-09', 3, 10, NULL);
INSERT INTO public.venta VALUES (1094, '2026-08-09', 3, 12, 16);
INSERT INTO public.venta VALUES (1095, '2026-08-09', 4, 13, NULL);
INSERT INTO public.venta VALUES (1096, '2026-08-09', 4, 13, NULL);
INSERT INTO public.venta VALUES (1097, '2026-08-09', 4, 15, NULL);
INSERT INTO public.venta VALUES (1098, '2026-08-09', 5, 18, NULL);
INSERT INTO public.venta VALUES (1099, '2026-08-09', 5, 17, 28);
INSERT INTO public.venta VALUES (1100, '2026-08-09', 6, 20, 21);
INSERT INTO public.venta VALUES (1101, '2026-08-09', 6, 20, NULL);
INSERT INTO public.venta VALUES (1102, '2026-08-09', 6, 20, NULL);
INSERT INTO public.venta VALUES (1103, '2026-08-10', 1, 6, 4);
INSERT INTO public.venta VALUES (1104, '2026-08-10', 1, 4, 7);
INSERT INTO public.venta VALUES (1105, '2026-08-10', 2, 8, NULL);
INSERT INTO public.venta VALUES (1106, '2026-08-10', 2, 8, NULL);
INSERT INTO public.venta VALUES (1107, '2026-08-10', 3, 11, 9);
INSERT INTO public.venta VALUES (1108, '2026-08-10', 4, 13, NULL);
INSERT INTO public.venta VALUES (1109, '2026-08-10', 4, 14, NULL);
INSERT INTO public.venta VALUES (1110, '2026-08-10', 5, 18, NULL);
INSERT INTO public.venta VALUES (1111, '2026-08-10', 5, 16, 21);
INSERT INTO public.venta VALUES (1112, '2026-08-10', 6, 21, NULL);
INSERT INTO public.venta VALUES (1113, '2026-08-10', 6, 19, NULL);
INSERT INTO public.venta VALUES (1114, '2026-08-11', 1, 5, 8);
INSERT INTO public.venta VALUES (1115, '2026-08-11', 1, 6, NULL);
INSERT INTO public.venta VALUES (1116, '2026-08-11', 1, 4, 29);
INSERT INTO public.venta VALUES (1117, '2026-08-11', 1, 6, 1);
INSERT INTO public.venta VALUES (1118, '2026-08-11', 2, 7, NULL);
INSERT INTO public.venta VALUES (1119, '2026-08-11', 3, 11, 14);
INSERT INTO public.venta VALUES (1120, '2026-08-11', 3, 12, NULL);
INSERT INTO public.venta VALUES (1121, '2026-08-11', 4, 15, NULL);
INSERT INTO public.venta VALUES (1122, '2026-08-11', 4, 15, 14);
INSERT INTO public.venta VALUES (1123, '2026-08-11', 5, 18, NULL);
INSERT INTO public.venta VALUES (1124, '2026-08-11', 6, 21, 23);
INSERT INTO public.venta VALUES (1125, '2026-08-12', 1, 6, NULL);
INSERT INTO public.venta VALUES (1126, '2026-08-12', 2, 8, 3);
INSERT INTO public.venta VALUES (1127, '2026-08-12', 2, 8, 5);
INSERT INTO public.venta VALUES (1128, '2026-08-12', 3, 11, NULL);
INSERT INTO public.venta VALUES (1129, '2026-08-12', 3, 12, 16);
INSERT INTO public.venta VALUES (1130, '2026-08-12', 3, 11, NULL);
INSERT INTO public.venta VALUES (1131, '2026-08-12', 4, 13, 30);
INSERT INTO public.venta VALUES (1132, '2026-08-12', 4, 15, NULL);
INSERT INTO public.venta VALUES (1133, '2026-08-12', 4, 14, NULL);
INSERT INTO public.venta VALUES (1134, '2026-08-12', 5, 16, 21);
INSERT INTO public.venta VALUES (1135, '2026-08-12', 5, 16, NULL);
INSERT INTO public.venta VALUES (1136, '2026-08-12', 6, 19, NULL);
INSERT INTO public.venta VALUES (1137, '2026-08-13', 1, 5, NULL);
INSERT INTO public.venta VALUES (1138, '2026-08-13', 1, 6, NULL);
INSERT INTO public.venta VALUES (1139, '2026-08-13', 1, 4, NULL);
INSERT INTO public.venta VALUES (1140, '2026-08-13', 2, 8, NULL);
INSERT INTO public.venta VALUES (1141, '2026-08-13', 3, 10, 12);
INSERT INTO public.venta VALUES (1142, '2026-08-13', 3, 11, NULL);
INSERT INTO public.venta VALUES (1143, '2026-08-13', 4, 13, NULL);
INSERT INTO public.venta VALUES (1144, '2026-08-13', 4, 14, NULL);
INSERT INTO public.venta VALUES (1145, '2026-08-13', 4, 15, NULL);
INSERT INTO public.venta VALUES (1146, '2026-08-13', 5, 18, NULL);
INSERT INTO public.venta VALUES (1147, '2026-08-13', 5, 17, 20);
INSERT INTO public.venta VALUES (1148, '2026-08-13', 6, 21, NULL);
INSERT INTO public.venta VALUES (1149, '2026-08-13', 6, 20, NULL);
INSERT INTO public.venta VALUES (1150, '2026-08-13', 6, 21, NULL);
INSERT INTO public.venta VALUES (1151, '2026-08-14', 1, 5, 4);
INSERT INTO public.venta VALUES (1152, '2026-08-14', 1, 5, 6);
INSERT INTO public.venta VALUES (1153, '2026-08-14', 2, 9, 4);
INSERT INTO public.venta VALUES (1154, '2026-08-14', 2, 7, 5);
INSERT INTO public.venta VALUES (1155, '2026-08-14', 3, 12, NULL);
INSERT INTO public.venta VALUES (1156, '2026-08-14', 4, 14, NULL);
INSERT INTO public.venta VALUES (1157, '2026-08-14', 4, 13, 9);
INSERT INTO public.venta VALUES (1158, '2026-08-14', 4, 14, 27);
INSERT INTO public.venta VALUES (1159, '2026-08-14', 5, 17, 22);
INSERT INTO public.venta VALUES (1160, '2026-08-14', 5, 18, NULL);
INSERT INTO public.venta VALUES (1161, '2026-08-14', 6, 20, 20);
INSERT INTO public.venta VALUES (1162, '2026-08-15', 1, 6, 5);
INSERT INTO public.venta VALUES (1163, '2026-08-15', 2, 7, 7);
INSERT INTO public.venta VALUES (1164, '2026-08-15', 3, 10, NULL);
INSERT INTO public.venta VALUES (1165, '2026-08-15', 4, 13, 11);
INSERT INTO public.venta VALUES (1166, '2026-08-15', 5, 18, 25);
INSERT INTO public.venta VALUES (1167, '2026-08-15', 5, 17, NULL);
INSERT INTO public.venta VALUES (1168, '2026-08-15', 6, 19, 21);
INSERT INTO public.venta VALUES (1169, '2026-08-16', 1, 4, 3);
INSERT INTO public.venta VALUES (1170, '2026-08-16', 2, 8, NULL);
INSERT INTO public.venta VALUES (1171, '2026-08-16', 2, 9, NULL);
INSERT INTO public.venta VALUES (1172, '2026-08-16', 3, 10, 10);
INSERT INTO public.venta VALUES (1173, '2026-08-16', 4, 13, NULL);
INSERT INTO public.venta VALUES (1174, '2026-08-16', 4, 13, 16);
INSERT INTO public.venta VALUES (1175, '2026-08-16', 4, 13, NULL);
INSERT INTO public.venta VALUES (1176, '2026-08-16', 5, 18, 23);
INSERT INTO public.venta VALUES (1177, '2026-08-16', 5, 18, NULL);
INSERT INTO public.venta VALUES (1178, '2026-08-16', 6, 19, NULL);
INSERT INTO public.venta VALUES (1179, '2026-08-16', 6, 20, NULL);
INSERT INTO public.venta VALUES (1180, '2026-08-17', 1, 6, NULL);
INSERT INTO public.venta VALUES (1181, '2026-08-17', 2, 9, NULL);
INSERT INTO public.venta VALUES (1182, '2026-08-17', 2, 8, NULL);
INSERT INTO public.venta VALUES (1183, '2026-08-17', 2, 9, 26);
INSERT INTO public.venta VALUES (1184, '2026-08-17', 3, 11, 12);
INSERT INTO public.venta VALUES (1185, '2026-08-17', 3, 11, NULL);
INSERT INTO public.venta VALUES (1186, '2026-08-17', 4, 14, 14);
INSERT INTO public.venta VALUES (1187, '2026-08-17', 4, 14, 11);
INSERT INTO public.venta VALUES (1188, '2026-08-17', 5, 16, NULL);
INSERT INTO public.venta VALUES (1189, '2026-08-17', 5, 18, NULL);
INSERT INTO public.venta VALUES (1190, '2026-08-17', 5, 17, NULL);
INSERT INTO public.venta VALUES (1191, '2026-08-17', 6, 20, 21);
INSERT INTO public.venta VALUES (1192, '2026-08-17', 6, 21, NULL);
INSERT INTO public.venta VALUES (1193, '2026-08-18', 1, 4, 5);
INSERT INTO public.venta VALUES (1194, '2026-08-18', 2, 9, 6);
INSERT INTO public.venta VALUES (1195, '2026-08-18', 2, 7, NULL);
INSERT INTO public.venta VALUES (1196, '2026-08-18', 3, 12, NULL);
INSERT INTO public.venta VALUES (1197, '2026-08-18', 3, 10, NULL);
INSERT INTO public.venta VALUES (1198, '2026-08-18', 4, 14, 15);
INSERT INTO public.venta VALUES (1199, '2026-08-18', 4, 15, NULL);
INSERT INTO public.venta VALUES (1200, '2026-08-18', 5, 18, NULL);
INSERT INTO public.venta VALUES (1201, '2026-08-18', 5, 18, NULL);
INSERT INTO public.venta VALUES (1202, '2026-08-18', 6, 20, 23);
INSERT INTO public.venta VALUES (1203, '2026-08-18', 6, 19, 20);
INSERT INTO public.venta VALUES (1204, '2026-08-19', 1, 6, 26);
INSERT INTO public.venta VALUES (1205, '2026-08-19', 1, 5, 26);
INSERT INTO public.venta VALUES (1206, '2026-08-19', 2, 7, 6);
INSERT INTO public.venta VALUES (1207, '2026-08-19', 2, 7, 8);
INSERT INTO public.venta VALUES (1208, '2026-08-19', 3, 11, 16);
INSERT INTO public.venta VALUES (1209, '2026-08-19', 3, 12, 9);
INSERT INTO public.venta VALUES (1210, '2026-08-19', 4, 15, NULL);
INSERT INTO public.venta VALUES (1211, '2026-08-19', 4, 15, NULL);
INSERT INTO public.venta VALUES (1212, '2026-08-19', 4, 13, 13);
INSERT INTO public.venta VALUES (1213, '2026-08-19', 5, 16, 19);
INSERT INTO public.venta VALUES (1214, '2026-08-19', 5, 16, NULL);
INSERT INTO public.venta VALUES (1215, '2026-08-19', 5, 17, NULL);
INSERT INTO public.venta VALUES (1216, '2026-08-19', 6, 21, 19);
INSERT INTO public.venta VALUES (1217, '2026-08-19', 6, 19, NULL);
INSERT INTO public.venta VALUES (1218, '2026-08-19', 6, 21, 21);
INSERT INTO public.venta VALUES (1219, '2026-08-20', 1, 6, NULL);
INSERT INTO public.venta VALUES (1220, '2026-08-20', 2, 9, NULL);
INSERT INTO public.venta VALUES (1221, '2026-08-20', 2, 9, NULL);
INSERT INTO public.venta VALUES (1222, '2026-08-20', 3, 11, NULL);
INSERT INTO public.venta VALUES (1223, '2026-08-20', 3, 10, 27);
INSERT INTO public.venta VALUES (1224, '2026-08-20', 4, 15, 27);
INSERT INTO public.venta VALUES (1225, '2026-08-20', 4, 15, NULL);
INSERT INTO public.venta VALUES (1226, '2026-08-20', 5, 17, 19);
INSERT INTO public.venta VALUES (1227, '2026-08-20', 6, 20, 28);
INSERT INTO public.venta VALUES (1228, '2026-08-20', 6, 20, NULL);
INSERT INTO public.venta VALUES (1229, '2026-08-21', 1, 6, 7);
INSERT INTO public.venta VALUES (1230, '2026-08-21', 1, 6, NULL);
INSERT INTO public.venta VALUES (1231, '2026-08-21', 1, 5, NULL);
INSERT INTO public.venta VALUES (1232, '2026-08-21', 2, 8, 2);
INSERT INTO public.venta VALUES (1233, '2026-08-21', 2, 7, NULL);
INSERT INTO public.venta VALUES (1234, '2026-08-21', 3, 11, 30);
INSERT INTO public.venta VALUES (1235, '2026-08-21', 3, 10, 14);
INSERT INTO public.venta VALUES (1236, '2026-08-21', 4, 14, 13);
INSERT INTO public.venta VALUES (1237, '2026-08-21', 4, 14, NULL);
INSERT INTO public.venta VALUES (1238, '2026-08-21', 5, 16, NULL);
INSERT INTO public.venta VALUES (1239, '2026-08-21', 6, 20, NULL);
INSERT INTO public.venta VALUES (1240, '2026-08-21', 6, 19, 17);
INSERT INTO public.venta VALUES (1241, '2026-08-22', 1, 4, 29);
INSERT INTO public.venta VALUES (1242, '2026-08-22', 2, 8, NULL);
INSERT INTO public.venta VALUES (1243, '2026-08-22', 2, 8, NULL);
INSERT INTO public.venta VALUES (1244, '2026-08-22', 3, 10, NULL);
INSERT INTO public.venta VALUES (1245, '2026-08-22', 3, 10, NULL);
INSERT INTO public.venta VALUES (1246, '2026-08-22', 4, 13, NULL);
INSERT INTO public.venta VALUES (1247, '2026-08-22', 4, 14, 16);
INSERT INTO public.venta VALUES (1248, '2026-08-22', 5, 17, 17);
INSERT INTO public.venta VALUES (1249, '2026-08-22', 5, 16, NULL);
INSERT INTO public.venta VALUES (1250, '2026-08-22', 6, 21, 19);
INSERT INTO public.venta VALUES (1251, '2026-08-22', 6, 20, 28);
INSERT INTO public.venta VALUES (1252, '2026-08-23', 1, 4, NULL);
INSERT INTO public.venta VALUES (1253, '2026-08-23', 1, 4, NULL);
INSERT INTO public.venta VALUES (1254, '2026-08-23', 1, 4, 6);
INSERT INTO public.venta VALUES (1255, '2026-08-23', 2, 9, NULL);
INSERT INTO public.venta VALUES (1256, '2026-08-23', 3, 10, 14);
INSERT INTO public.venta VALUES (1257, '2026-08-23', 3, 10, 11);
INSERT INTO public.venta VALUES (1258, '2026-08-23', 4, 13, 13);
INSERT INTO public.venta VALUES (1259, '2026-08-23', 4, 15, 14);
INSERT INTO public.venta VALUES (1260, '2026-08-23', 4, 15, NULL);
INSERT INTO public.venta VALUES (1261, '2026-08-23', 5, 16, NULL);
INSERT INTO public.venta VALUES (1262, '2026-08-23', 6, 19, 20);
INSERT INTO public.venta VALUES (1263, '2026-08-24', 1, 5, 3);
INSERT INTO public.venta VALUES (1264, '2026-08-24', 1, 6, 3);
INSERT INTO public.venta VALUES (1265, '2026-08-24', 2, 9, 6);
INSERT INTO public.venta VALUES (1266, '2026-08-24', 2, 9, NULL);
INSERT INTO public.venta VALUES (1267, '2026-08-24', 3, 12, 16);
INSERT INTO public.venta VALUES (1268, '2026-08-24', 3, 12, 10);
INSERT INTO public.venta VALUES (1269, '2026-08-24', 3, 10, 15);
INSERT INTO public.venta VALUES (1270, '2026-08-24', 4, 14, NULL);
INSERT INTO public.venta VALUES (1271, '2026-08-24', 4, 13, 9);
INSERT INTO public.venta VALUES (1272, '2026-08-24', 5, 17, 24);
INSERT INTO public.venta VALUES (1273, '2026-08-24', 5, 17, NULL);
INSERT INTO public.venta VALUES (1274, '2026-08-24', 6, 19, NULL);
INSERT INTO public.venta VALUES (1275, '2026-08-24', 6, 21, 20);
INSERT INTO public.venta VALUES (1276, '2026-08-25', 1, 5, NULL);
INSERT INTO public.venta VALUES (1277, '2026-08-25', 1, 6, NULL);
INSERT INTO public.venta VALUES (1278, '2026-08-25', 1, 4, 7);
INSERT INTO public.venta VALUES (1279, '2026-08-25', 2, 9, NULL);
INSERT INTO public.venta VALUES (1280, '2026-08-25', 3, 12, 27);
INSERT INTO public.venta VALUES (1281, '2026-08-25', 3, 11, NULL);
INSERT INTO public.venta VALUES (1282, '2026-08-25', 4, 14, NULL);
INSERT INTO public.venta VALUES (1283, '2026-08-25', 4, 15, NULL);
INSERT INTO public.venta VALUES (1284, '2026-08-25', 5, 16, NULL);
INSERT INTO public.venta VALUES (1285, '2026-08-25', 5, 17, 18);
INSERT INTO public.venta VALUES (1286, '2026-08-25', 6, 19, NULL);
INSERT INTO public.venta VALUES (1287, '2026-08-25', 6, 20, 18);
INSERT INTO public.venta VALUES (1288, '2026-08-26', 1, 6, NULL);
INSERT INTO public.venta VALUES (1289, '2026-08-26', 1, 4, 7);
INSERT INTO public.venta VALUES (1290, '2026-08-26', 2, 9, NULL);
INSERT INTO public.venta VALUES (1291, '2026-08-26', 2, 7, 26);
INSERT INTO public.venta VALUES (1292, '2026-08-26', 3, 11, NULL);
INSERT INTO public.venta VALUES (1293, '2026-08-26', 4, 15, NULL);
INSERT INTO public.venta VALUES (1294, '2026-08-26', 4, 13, NULL);
INSERT INTO public.venta VALUES (1295, '2026-08-26', 5, 18, 24);
INSERT INTO public.venta VALUES (1296, '2026-08-26', 5, 16, 20);
INSERT INTO public.venta VALUES (1297, '2026-08-26', 6, 19, 20);
INSERT INTO public.venta VALUES (1298, '2026-08-26', 6, 21, 24);
INSERT INTO public.venta VALUES (1299, '2026-08-26', 6, 19, NULL);
INSERT INTO public.venta VALUES (1300, '2026-08-27', 1, 6, 26);
INSERT INTO public.venta VALUES (1301, '2026-08-27', 1, 6, 26);
INSERT INTO public.venta VALUES (1302, '2026-08-27', 2, 9, NULL);
INSERT INTO public.venta VALUES (1303, '2026-08-27', 2, 9, 29);
INSERT INTO public.venta VALUES (1304, '2026-08-27', 2, 7, NULL);
INSERT INTO public.venta VALUES (1305, '2026-08-27', 3, 12, 9);
INSERT INTO public.venta VALUES (1306, '2026-08-27', 3, 12, NULL);
INSERT INTO public.venta VALUES (1307, '2026-08-27', 4, 15, NULL);
INSERT INTO public.venta VALUES (1308, '2026-08-27', 4, 13, NULL);
INSERT INTO public.venta VALUES (1309, '2026-08-27', 5, 16, NULL);
INSERT INTO public.venta VALUES (1310, '2026-08-27', 5, 16, 19);
INSERT INTO public.venta VALUES (1311, '2026-08-27', 5, 18, NULL);
INSERT INTO public.venta VALUES (1312, '2026-08-27', 6, 20, 25);
INSERT INTO public.venta VALUES (1313, '2026-08-27', 6, 21, NULL);
INSERT INTO public.venta VALUES (1314, '2026-08-27', 6, 19, NULL);
INSERT INTO public.venta VALUES (1315, '2026-08-28', 1, 4, NULL);
INSERT INTO public.venta VALUES (1316, '2026-08-28', 1, 5, NULL);
INSERT INTO public.venta VALUES (1317, '2026-08-28', 2, 8, NULL);
INSERT INTO public.venta VALUES (1318, '2026-08-28', 2, 9, NULL);
INSERT INTO public.venta VALUES (1319, '2026-08-28', 3, 10, NULL);
INSERT INTO public.venta VALUES (1320, '2026-08-28', 4, 13, NULL);
INSERT INTO public.venta VALUES (1321, '2026-08-28', 4, 14, 13);
INSERT INTO public.venta VALUES (1322, '2026-08-28', 4, 13, 27);
INSERT INTO public.venta VALUES (1323, '2026-08-28', 5, 18, NULL);
INSERT INTO public.venta VALUES (1324, '2026-08-28', 5, 18, 25);
INSERT INTO public.venta VALUES (1325, '2026-08-28', 6, 21, NULL);
INSERT INTO public.venta VALUES (1326, '2026-08-28', 6, 20, 23);
INSERT INTO public.venta VALUES (1327, '2026-08-28', 6, 20, 18);
INSERT INTO public.venta VALUES (1328, '2026-08-29', 1, 6, 7);
INSERT INTO public.venta VALUES (1329, '2026-08-29', 2, 9, 2);
INSERT INTO public.venta VALUES (1330, '2026-08-29', 2, 7, 8);
INSERT INTO public.venta VALUES (1331, '2026-08-29', 2, 8, NULL);
INSERT INTO public.venta VALUES (1332, '2026-08-29', 3, 10, 10);
INSERT INTO public.venta VALUES (1333, '2026-08-29', 3, 12, 11);
INSERT INTO public.venta VALUES (1334, '2026-08-29', 4, 14, NULL);
INSERT INTO public.venta VALUES (1335, '2026-08-29', 5, 16, 21);
INSERT INTO public.venta VALUES (1336, '2026-08-29', 5, 17, 28);
INSERT INTO public.venta VALUES (1337, '2026-08-29', 6, 19, NULL);
INSERT INTO public.venta VALUES (1338, '2026-08-29', 6, 20, NULL);
INSERT INTO public.venta VALUES (1339, '2026-08-30', 1, 6, 4);
INSERT INTO public.venta VALUES (1340, '2026-08-30', 1, 5, NULL);
INSERT INTO public.venta VALUES (1341, '2026-08-30', 2, 7, 6);
INSERT INTO public.venta VALUES (1342, '2026-08-30', 3, 12, NULL);
INSERT INTO public.venta VALUES (1343, '2026-08-30', 3, 11, 12);
INSERT INTO public.venta VALUES (1344, '2026-08-30', 4, 14, NULL);
INSERT INTO public.venta VALUES (1345, '2026-08-30', 4, 13, NULL);
INSERT INTO public.venta VALUES (1346, '2026-08-30', 5, 17, 17);
INSERT INTO public.venta VALUES (1347, '2026-08-30', 6, 19, 28);
INSERT INTO public.venta VALUES (1348, '2026-08-31', 1, 4, 2);
INSERT INTO public.venta VALUES (1349, '2026-08-31', 2, 9, 7);
INSERT INTO public.venta VALUES (1350, '2026-08-31', 2, 8, NULL);
INSERT INTO public.venta VALUES (1351, '2026-08-31', 3, 11, 16);
INSERT INTO public.venta VALUES (1352, '2026-08-31', 3, 10, 16);
INSERT INTO public.venta VALUES (1353, '2026-08-31', 3, 11, NULL);
INSERT INTO public.venta VALUES (1354, '2026-08-31', 4, 13, 11);
INSERT INTO public.venta VALUES (1355, '2026-08-31', 4, 15, NULL);
INSERT INTO public.venta VALUES (1356, '2026-08-31', 4, 15, 16);
INSERT INTO public.venta VALUES (1357, '2026-08-31', 5, 18, NULL);
INSERT INTO public.venta VALUES (1358, '2026-08-31', 6, 20, NULL);
INSERT INTO public.venta VALUES (1359, '2026-08-31', 6, 20, NULL);
INSERT INTO public.venta VALUES (1360, '2026-09-01', 4, 14, 27);
INSERT INTO public.venta VALUES (1361, '2026-09-01', 4, 13, 11);
INSERT INTO public.venta VALUES (1362, '2026-09-01', 5, 18, NULL);
INSERT INTO public.venta VALUES (1363, '2026-09-01', 6, 19, 22);
INSERT INTO public.venta VALUES (1364, '2026-09-02', 1, 4, NULL);
INSERT INTO public.venta VALUES (1365, '2026-09-02', 3, 12, 9);
INSERT INTO public.venta VALUES (1366, '2026-09-02', 5, 17, 28);
INSERT INTO public.venta VALUES (1367, '2026-09-02', 5, 16, 18);
INSERT INTO public.venta VALUES (1368, '2026-09-03', 2, 9, 7);
INSERT INTO public.venta VALUES (1369, '2026-09-03', 3, 10, 11);
INSERT INTO public.venta VALUES (1370, '2026-09-03', 5, 18, 17);
INSERT INTO public.venta VALUES (1371, '2026-09-03', 5, 16, 17);
INSERT INTO public.venta VALUES (1372, '2026-09-03', 6, 21, NULL);
INSERT INTO public.venta VALUES (1373, '2026-09-04', 2, 9, 5);
INSERT INTO public.venta VALUES (1374, '2026-09-04', 4, 15, NULL);
INSERT INTO public.venta VALUES (1375, '2026-09-05', 1, 6, NULL);
INSERT INTO public.venta VALUES (1376, '2026-09-05', 2, 8, NULL);
INSERT INTO public.venta VALUES (1377, '2026-09-05', 2, 7, 8);
INSERT INTO public.venta VALUES (1378, '2026-09-05', 3, 10, 9);
INSERT INTO public.venta VALUES (1379, '2026-09-05', 4, 15, 13);
INSERT INTO public.venta VALUES (1380, '2026-09-05', 4, 13, 15);
INSERT INTO public.venta VALUES (1381, '2026-09-05', 5, 18, NULL);
INSERT INTO public.venta VALUES (1382, '2026-09-06', 1, 4, NULL);
INSERT INTO public.venta VALUES (1383, '2026-09-06', 2, 8, NULL);
INSERT INTO public.venta VALUES (1384, '2026-09-06', 2, 8, 4);
INSERT INTO public.venta VALUES (1385, '2026-09-06', 6, 21, 17);
INSERT INTO public.venta VALUES (1386, '2026-09-07', 2, 7, NULL);
INSERT INTO public.venta VALUES (1387, '2026-09-07', 3, 11, NULL);
INSERT INTO public.venta VALUES (1388, '2026-09-07', 3, 10, 9);
INSERT INTO public.venta VALUES (1389, '2026-09-07', 4, 15, 30);
INSERT INTO public.venta VALUES (1390, '2026-09-07', 5, 16, 20);
INSERT INTO public.venta VALUES (1391, '2026-09-08', 1, 5, NULL);
INSERT INTO public.venta VALUES (1392, '2026-09-08', 3, 10, 27);
INSERT INTO public.venta VALUES (1393, '2026-09-08', 3, 10, 9);
INSERT INTO public.venta VALUES (1394, '2026-09-08', 4, 15, 30);
INSERT INTO public.venta VALUES (1395, '2026-09-08', 5, 16, 28);
INSERT INTO public.venta VALUES (1396, '2026-09-08', 5, 18, NULL);
INSERT INTO public.venta VALUES (1397, '2026-09-09', 1, 4, NULL);
INSERT INTO public.venta VALUES (1398, '2026-09-09', 2, 9, 4);
INSERT INTO public.venta VALUES (1399, '2026-09-09', 3, 10, NULL);
INSERT INTO public.venta VALUES (1400, '2026-09-09', 5, 18, NULL);
INSERT INTO public.venta VALUES (1401, '2026-09-10', 1, 4, 3);
INSERT INTO public.venta VALUES (1402, '2026-09-10', 2, 7, 3);
INSERT INTO public.venta VALUES (1403, '2026-09-10', 4, 13, NULL);
INSERT INTO public.venta VALUES (1404, '2026-09-10', 4, 15, NULL);
INSERT INTO public.venta VALUES (1405, '2026-09-10', 5, 18, 25);
INSERT INTO public.venta VALUES (1406, '2026-09-11', 1, 6, 3);
INSERT INTO public.venta VALUES (1407, '2026-09-11', 2, 9, NULL);
INSERT INTO public.venta VALUES (1408, '2026-09-11', 3, 10, 9);
INSERT INTO public.venta VALUES (1409, '2026-09-11', 4, 14, NULL);
INSERT INTO public.venta VALUES (1410, '2026-09-11', 6, 21, NULL);
INSERT INTO public.venta VALUES (1411, '2026-09-12', 1, 5, 5);
INSERT INTO public.venta VALUES (1412, '2026-09-12', 2, 8, NULL);
INSERT INTO public.venta VALUES (1413, '2026-09-12', 3, 10, NULL);
INSERT INTO public.venta VALUES (1414, '2026-09-12', 4, 15, NULL);
INSERT INTO public.venta VALUES (1415, '2026-09-12', 5, 17, NULL);
INSERT INTO public.venta VALUES (1416, '2026-09-13', 1, 5, 8);
INSERT INTO public.venta VALUES (1417, '2026-09-13', 4, 14, 14);
INSERT INTO public.venta VALUES (1418, '2026-09-13', 5, 16, NULL);
INSERT INTO public.venta VALUES (1419, '2026-09-13', 6, 20, NULL);
INSERT INTO public.venta VALUES (1420, '2026-09-14', 2, 8, NULL);
INSERT INTO public.venta VALUES (1421, '2026-09-14', 3, 12, 14);
INSERT INTO public.venta VALUES (1422, '2026-09-14', 5, 17, 18);
INSERT INTO public.venta VALUES (1423, '2026-09-14', 6, 19, 24);
INSERT INTO public.venta VALUES (1424, '2026-09-15', 1, 6, NULL);
INSERT INTO public.venta VALUES (1425, '2026-09-15', 1, 6, NULL);
INSERT INTO public.venta VALUES (1426, '2026-09-15', 2, 8, 2);
INSERT INTO public.venta VALUES (1427, '2026-09-15', 2, 7, NULL);
INSERT INTO public.venta VALUES (1428, '2026-09-15', 4, 14, NULL);
INSERT INTO public.venta VALUES (1429, '2026-09-15', 4, 14, 16);
INSERT INTO public.venta VALUES (1430, '2026-09-16', 1, 4, NULL);
INSERT INTO public.venta VALUES (1431, '2026-09-16', 1, 4, NULL);
INSERT INTO public.venta VALUES (1432, '2026-09-16', 2, 7, NULL);
INSERT INTO public.venta VALUES (1433, '2026-09-16', 3, 11, 13);
INSERT INTO public.venta VALUES (1434, '2026-09-16', 4, 13, 11);
INSERT INTO public.venta VALUES (1435, '2026-09-16', 5, 18, NULL);
INSERT INTO public.venta VALUES (1436, '2026-09-17', 1, 4, NULL);
INSERT INTO public.venta VALUES (1437, '2026-09-17', 4, 13, 13);
INSERT INTO public.venta VALUES (1438, '2026-09-17', 5, 18, NULL);
INSERT INTO public.venta VALUES (1439, '2026-09-17', 5, 18, NULL);
INSERT INTO public.venta VALUES (1440, '2026-09-18', 1, 6, NULL);
INSERT INTO public.venta VALUES (1441, '2026-09-18', 4, 14, 12);
INSERT INTO public.venta VALUES (1442, '2026-09-19', 1, 5, 4);
INSERT INTO public.venta VALUES (1443, '2026-09-19', 2, 8, NULL);
INSERT INTO public.venta VALUES (1444, '2026-09-19', 4, 15, 11);
INSERT INTO public.venta VALUES (1445, '2026-09-19', 5, 17, 25);
INSERT INTO public.venta VALUES (1446, '2026-09-20', 1, 4, 2);
INSERT INTO public.venta VALUES (1447, '2026-09-20', 1, 5, 4);
INSERT INTO public.venta VALUES (1448, '2026-09-20', 2, 9, 8);
INSERT INTO public.venta VALUES (1449, '2026-09-20', 2, 8, NULL);
INSERT INTO public.venta VALUES (1450, '2026-09-20', 4, 13, 15);
INSERT INTO public.venta VALUES (1451, '2026-09-20', 5, 17, 24);
INSERT INTO public.venta VALUES (1452, '2026-09-21', 1, 6, NULL);
INSERT INTO public.venta VALUES (1453, '2026-09-21', 1, 5, NULL);
INSERT INTO public.venta VALUES (1454, '2026-09-21', 5, 18, NULL);
INSERT INTO public.venta VALUES (1455, '2026-09-21', 6, 21, 24);
INSERT INTO public.venta VALUES (1456, '2026-09-22', 3, 10, NULL);
INSERT INTO public.venta VALUES (1457, '2026-09-22', 4, 13, 13);
INSERT INTO public.venta VALUES (1458, '2026-09-22', 4, 14, NULL);
INSERT INTO public.venta VALUES (1459, '2026-09-22', 5, 16, 28);
INSERT INTO public.venta VALUES (1460, '2026-09-23', 1, 4, NULL);
INSERT INTO public.venta VALUES (1461, '2026-09-23', 1, 6, NULL);
INSERT INTO public.venta VALUES (1462, '2026-09-23', 2, 8, NULL);
INSERT INTO public.venta VALUES (1463, '2026-09-23', 6, 20, NULL);
INSERT INTO public.venta VALUES (1464, '2026-09-23', 6, 19, NULL);
INSERT INTO public.venta VALUES (1465, '2026-09-24', 3, 12, 16);
INSERT INTO public.venta VALUES (1466, '2026-09-24', 5, 17, NULL);
INSERT INTO public.venta VALUES (1467, '2026-09-24', 6, 20, 23);
INSERT INTO public.venta VALUES (1468, '2026-09-25', 2, 8, 7);
INSERT INTO public.venta VALUES (1469, '2026-09-25', 2, 9, 3);
INSERT INTO public.venta VALUES (1470, '2026-09-25', 5, 17, 17);
INSERT INTO public.venta VALUES (1471, '2026-09-26', 6, 20, NULL);
INSERT INTO public.venta VALUES (1472, '2026-09-27', 1, 6, NULL);
INSERT INTO public.venta VALUES (1473, '2026-09-27', 1, 4, NULL);
INSERT INTO public.venta VALUES (1474, '2026-09-27', 2, 8, 7);
INSERT INTO public.venta VALUES (1475, '2026-09-27', 2, 8, NULL);
INSERT INTO public.venta VALUES (1476, '2026-09-27', 3, 12, 9);
INSERT INTO public.venta VALUES (1477, '2026-09-28', 1, 4, 6);
INSERT INTO public.venta VALUES (1478, '2026-09-28', 2, 7, 8);
INSERT INTO public.venta VALUES (1479, '2026-09-28', 5, 16, NULL);
INSERT INTO public.venta VALUES (1480, '2026-09-28', 5, 17, NULL);
INSERT INTO public.venta VALUES (1481, '2026-09-29', 3, 12, 15);
INSERT INTO public.venta VALUES (1482, '2026-09-29', 4, 13, NULL);
INSERT INTO public.venta VALUES (1483, '2026-09-29', 5, 18, 17);
INSERT INTO public.venta VALUES (1484, '2026-09-29', 5, 16, 18);
INSERT INTO public.venta VALUES (1485, '2026-09-29', 6, 20, 25);
INSERT INTO public.venta VALUES (1486, '2026-09-29', 6, 21, 19);
INSERT INTO public.venta VALUES (1487, '2026-09-30', 1, 5, NULL);
INSERT INTO public.venta VALUES (1488, '2026-09-30', 2, 8, 5);
INSERT INTO public.venta VALUES (1489, '2026-09-30', 6, 21, NULL);
INSERT INTO public.venta VALUES (1490, '2026-10-01', 1, 6, 2);
INSERT INTO public.venta VALUES (1491, '2026-10-01', 3, 12, 30);
INSERT INTO public.venta VALUES (1492, '2026-10-01', 5, 17, NULL);
INSERT INTO public.venta VALUES (1493, '2026-10-02', 2, 7, 2);
INSERT INTO public.venta VALUES (1494, '2026-10-02', 5, 16, 18);
INSERT INTO public.venta VALUES (1495, '2026-10-03', 1, 6, NULL);
INSERT INTO public.venta VALUES (1496, '2026-10-03', 1, 5, 26);
INSERT INTO public.venta VALUES (1497, '2026-10-03', 3, 12, NULL);
INSERT INTO public.venta VALUES (1498, '2026-10-03', 4, 13, 15);
INSERT INTO public.venta VALUES (1499, '2026-10-03', 4, 15, 9);
INSERT INTO public.venta VALUES (1500, '2026-10-04', 1, 5, 8);
INSERT INTO public.venta VALUES (1501, '2026-10-04', 1, 6, NULL);
INSERT INTO public.venta VALUES (1502, '2026-10-04', 2, 7, NULL);
INSERT INTO public.venta VALUES (1503, '2026-10-04', 3, 11, 13);
INSERT INTO public.venta VALUES (1504, '2026-10-04', 3, 12, NULL);
INSERT INTO public.venta VALUES (1505, '2026-10-04', 4, 15, 15);
INSERT INTO public.venta VALUES (1506, '2026-10-04', 4, 14, NULL);
INSERT INTO public.venta VALUES (1507, '2026-10-04', 5, 16, 22);
INSERT INTO public.venta VALUES (1508, '2026-10-04', 6, 20, 18);
INSERT INTO public.venta VALUES (1509, '2026-10-05', 1, 4, 26);
INSERT INTO public.venta VALUES (1510, '2026-10-05', 2, 7, NULL);
INSERT INTO public.venta VALUES (1511, '2026-10-05', 4, 14, 16);
INSERT INTO public.venta VALUES (1512, '2026-10-05', 4, 14, 14);
INSERT INTO public.venta VALUES (1513, '2026-11-10', 1, 1, 1);
INSERT INTO public.venta VALUES (1514, '2026-11-11', 1, 1, 1);


--
-- TOC entry 3738 (class 0 OID 0)
-- Dependencies: 245
-- Name: bitacora_precio_idbitacora_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.bitacora_precio_idbitacora_seq', 1, true);


--
-- TOC entry 3739 (class 0 OID 0)
-- Dependencies: 247
-- Name: bitacora_stock_idbitacora_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.bitacora_stock_idbitacora_seq', 3, true);


--
-- TOC entry 3740 (class 0 OID 0)
-- Dependencies: 243
-- Name: bitacora_venta_idbitacora_seq; Type: SEQUENCE SET; Schema: public; Owner: postgres
--

SELECT pg_catalog.setval('public.bitacora_venta_idbitacora_seq', 2, true);


--
-- TOC entry 3506 (class 2606 OID 16854)
-- Name: bitacora_precio bitacora_precio_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.bitacora_precio
    ADD CONSTRAINT bitacora_precio_pkey PRIMARY KEY (idbitacora);


--
-- TOC entry 3508 (class 2606 OID 16866)
-- Name: bitacora_stock bitacora_stock_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.bitacora_stock
    ADD CONSTRAINT bitacora_stock_pkey PRIMARY KEY (idbitacora);


--
-- TOC entry 3504 (class 2606 OID 16843)
-- Name: bitacora_venta bitacora_venta_pkey; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.bitacora_venta
    ADD CONSTRAINT bitacora_venta_pkey PRIMARY KEY (idbitacora);


--
-- TOC entry 3502 (class 2606 OID 16590)
-- Name: auditoria_sistema pk_auditoria_sistema; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.auditoria_sistema
    ADD CONSTRAINT pk_auditoria_sistema PRIMARY KEY (idauditoria);


--
-- TOC entry 3456 (class 2606 OID 16412)
-- Name: cargo pk_cargo; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.cargo
    ADD CONSTRAINT pk_cargo PRIMARY KEY (idcargo);


--
-- TOC entry 3468 (class 2606 OID 16458)
-- Name: categoria pk_categoria; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.categoria
    ADD CONSTRAINT pk_categoria PRIMARY KEY (idcategoria);


--
-- TOC entry 3452 (class 2606 OID 16396)
-- Name: ciudad pk_ciudad; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.ciudad
    ADD CONSTRAINT pk_ciudad PRIMARY KEY (idciudad);


--
-- TOC entry 3484 (class 2606 OID 16521)
-- Name: cliente pk_cliente; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.cliente
    ADD CONSTRAINT pk_cliente PRIMARY KEY (idcliente);


--
-- TOC entry 3480 (class 2606 OID 16505)
-- Name: composicion_medicamento pk_composicion_medicamento; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.composicion_medicamento
    ADD CONSTRAINT pk_composicion_medicamento PRIMARY KEY (idproducto, idmonodroga);


--
-- TOC entry 3490 (class 2606 OID 16544)
-- Name: descuento pk_descuento; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.descuento
    ADD CONSTRAINT pk_descuento PRIMARY KEY (iddescuento);


--
-- TOC entry 3492 (class 2606 OID 16553)
-- Name: descuento_producto pk_descuento_producto; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.descuento_producto
    ADD CONSTRAINT pk_descuento_producto PRIMARY KEY (iddescuento, idproducto, idciudad, fechainicio);


--
-- TOC entry 3488 (class 2606 OID 16536)
-- Name: detalle_venta pk_detalle_venta; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.detalle_venta
    ADD CONSTRAINT pk_detalle_venta PRIMARY KEY (idventa, idproducto);


--
-- TOC entry 3458 (class 2606 OID 16420)
-- Name: empleado pk_empleado; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.empleado
    ADD CONSTRAINT pk_empleado PRIMARY KEY (idempleado);


--
-- TOC entry 3466 (class 2606 OID 16450)
-- Name: empleado_turno pk_empleado_turno; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.empleado_turno
    ADD CONSTRAINT pk_empleado_turno PRIMARY KEY (idempleado, idturno);


--
-- TOC entry 3460 (class 2606 OID 16427)
-- Name: farmaceutico_ciudad pk_farmaceutico_ciudad; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.farmaceutico_ciudad
    ADD CONSTRAINT pk_farmaceutico_ciudad PRIMARY KEY (idciudad, idempleado);


--
-- TOC entry 3454 (class 2606 OID 16404)
-- Name: farmacia pk_farmacia; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.farmacia
    ADD CONSTRAINT pk_farmacia PRIMARY KEY (idfarmacia);


--
-- TOC entry 3474 (class 2606 OID 16482)
-- Name: laboratorio pk_laboratorio; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.laboratorio
    ADD CONSTRAINT pk_laboratorio PRIMARY KEY (idlaboratorio);


--
-- TOC entry 3476 (class 2606 OID 16490)
-- Name: medicamento pk_medicamento; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.medicamento
    ADD CONSTRAINT pk_medicamento PRIMARY KEY (idproducto);


--
-- TOC entry 3478 (class 2606 OID 16498)
-- Name: monodroga pk_monodroga; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.monodroga
    ADD CONSTRAINT pk_monodroga PRIMARY KEY (idmonodroga);


--
-- TOC entry 3470 (class 2606 OID 16466)
-- Name: presentacion pk_presentacion; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.presentacion
    ADD CONSTRAINT pk_presentacion PRIMARY KEY (idpresentacion);


--
-- TOC entry 3472 (class 2606 OID 16474)
-- Name: producto pk_producto; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.producto
    ADD CONSTRAINT pk_producto PRIMARY KEY (idproducto);


--
-- TOC entry 3494 (class 2606 OID 16562)
-- Name: rol pk_rol; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.rol
    ADD CONSTRAINT pk_rol PRIMARY KEY (idrol);


--
-- TOC entry 3462 (class 2606 OID 16435)
-- Name: salario pk_salario; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.salario
    ADD CONSTRAINT pk_salario PRIMARY KEY (idsalario);


--
-- TOC entry 3482 (class 2606 OID 16513)
-- Name: stock_existencia pk_stock_existencia; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.stock_existencia
    ADD CONSTRAINT pk_stock_existencia PRIMARY KEY (idfarmacia, idproducto, fechavencimiento);


--
-- TOC entry 3464 (class 2606 OID 16443)
-- Name: turno pk_turno; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.turno
    ADD CONSTRAINT pk_turno PRIMARY KEY (idturno);


--
-- TOC entry 3496 (class 2606 OID 16574)
-- Name: usuario pk_usuario; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.usuario
    ADD CONSTRAINT pk_usuario PRIMARY KEY (idusuario);


--
-- TOC entry 3486 (class 2606 OID 16527)
-- Name: venta pk_venta; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.venta
    ADD CONSTRAINT pk_venta PRIMARY KEY (idventa);


--
-- TOC entry 3498 (class 2606 OID 16578)
-- Name: usuario uq_usuario_idempleado; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.usuario
    ADD CONSTRAINT uq_usuario_idempleado UNIQUE (idempleado);


--
-- TOC entry 3500 (class 2606 OID 16576)
-- Name: usuario uq_usuario_nombreusuario; Type: CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.usuario
    ADD CONSTRAINT uq_usuario_nombreusuario UNIQUE (nombreusuario);


--
-- TOC entry 3540 (class 2620 OID 16872)
-- Name: detalle_venta trg_actualizar_inventario; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_actualizar_inventario AFTER INSERT ON public.detalle_venta FOR EACH ROW EXECUTE FUNCTION public.fn_actualizar_inventario();


--
-- TOC entry 3536 (class 2620 OID 16882)
-- Name: producto trg_bitacora_cambio_precio; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_bitacora_cambio_precio AFTER UPDATE ON public.producto FOR EACH ROW EXECUTE FUNCTION public.fn_bitacora_cambio_precio();


--
-- TOC entry 3538 (class 2620 OID 16884)
-- Name: stock_existencia trg_bitacora_cambio_stock; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_bitacora_cambio_stock AFTER UPDATE ON public.stock_existencia FOR EACH ROW EXECUTE FUNCTION public.fn_bitacora_cambio_stock();


--
-- TOC entry 3541 (class 2620 OID 16880)
-- Name: detalle_venta trg_bitacora_venta_total; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_bitacora_venta_total AFTER INSERT ON public.detalle_venta FOR EACH ROW EXECUTE FUNCTION public.fn_bitacora_venta_total();


--
-- TOC entry 3539 (class 2620 OID 16878)
-- Name: venta trg_bitacora_ventas; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_bitacora_ventas AFTER INSERT ON public.venta FOR EACH ROW EXECUTE FUNCTION public.fn_bitacora_ventas();


--
-- TOC entry 3542 (class 2620 OID 16870)
-- Name: detalle_venta trg_control_stock_ventas; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_control_stock_ventas BEFORE INSERT ON public.detalle_venta FOR EACH ROW EXECUTE FUNCTION public.fn_control_stock_ventas();


--
-- TOC entry 3543 (class 2620 OID 16888)
-- Name: descuento_producto trg_fecha_descuento; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_fecha_descuento BEFORE INSERT ON public.descuento_producto FOR EACH ROW EXECUTE FUNCTION public.fn_fecha_descuento();


--
-- TOC entry 3544 (class 2620 OID 16889)
-- Name: descuento_producto trg_fecha_descuento_actualizacion; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_fecha_descuento_actualizacion BEFORE UPDATE ON public.descuento_producto FOR EACH ROW EXECUTE FUNCTION public.fn_fecha_descuento();


--
-- TOC entry 3537 (class 2620 OID 16874)
-- Name: producto trg_validar_precio_venta; Type: TRIGGER; Schema: public; Owner: postgres
--

CREATE TRIGGER trg_validar_precio_venta BEFORE INSERT OR UPDATE ON public.producto FOR EACH ROW EXECUTE FUNCTION public.fn_validar_precio_venta();


--
-- TOC entry 3535 (class 2606 OID 16721)
-- Name: auditoria_sistema fk_auditoria_usuario; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.auditoria_sistema
    ADD CONSTRAINT fk_auditoria_usuario FOREIGN KEY (idusuario) REFERENCES public.usuario(idusuario);


--
-- TOC entry 3521 (class 2606 OID 16651)
-- Name: composicion_medicamento fk_composicion_medicamento; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.composicion_medicamento
    ADD CONSTRAINT fk_composicion_medicamento FOREIGN KEY (idproducto) REFERENCES public.medicamento(idproducto);


--
-- TOC entry 3522 (class 2606 OID 16656)
-- Name: composicion_medicamento fk_composicion_monodroga; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.composicion_medicamento
    ADD CONSTRAINT fk_composicion_monodroga FOREIGN KEY (idmonodroga) REFERENCES public.monodroga(idmonodroga);


--
-- TOC entry 3530 (class 2606 OID 16706)
-- Name: descuento_producto fk_descuento_producto_ciudad; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.descuento_producto
    ADD CONSTRAINT fk_descuento_producto_ciudad FOREIGN KEY (idciudad) REFERENCES public.ciudad(idciudad);


--
-- TOC entry 3531 (class 2606 OID 16696)
-- Name: descuento_producto fk_descuento_producto_descuento; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.descuento_producto
    ADD CONSTRAINT fk_descuento_producto_descuento FOREIGN KEY (iddescuento) REFERENCES public.descuento(iddescuento);


--
-- TOC entry 3532 (class 2606 OID 16701)
-- Name: descuento_producto fk_descuento_producto_producto; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.descuento_producto
    ADD CONSTRAINT fk_descuento_producto_producto FOREIGN KEY (idproducto) REFERENCES public.producto(idproducto);


--
-- TOC entry 3528 (class 2606 OID 16691)
-- Name: detalle_venta fk_detalle_venta_producto; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.detalle_venta
    ADD CONSTRAINT fk_detalle_venta_producto FOREIGN KEY (idproducto) REFERENCES public.producto(idproducto);


--
-- TOC entry 3529 (class 2606 OID 16686)
-- Name: detalle_venta fk_detalle_venta_venta; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.detalle_venta
    ADD CONSTRAINT fk_detalle_venta_venta FOREIGN KEY (idventa) REFERENCES public.venta(idventa);


--
-- TOC entry 3510 (class 2606 OID 16601)
-- Name: empleado fk_empleado_cargo; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.empleado
    ADD CONSTRAINT fk_empleado_cargo FOREIGN KEY (idcargo) REFERENCES public.cargo(idcargo);


--
-- TOC entry 3511 (class 2606 OID 16596)
-- Name: empleado fk_empleado_farmacia; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.empleado
    ADD CONSTRAINT fk_empleado_farmacia FOREIGN KEY (idfarmacia) REFERENCES public.farmacia(idfarmacia);


--
-- TOC entry 3515 (class 2606 OID 16621)
-- Name: empleado_turno fk_empleado_turno_empleado; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.empleado_turno
    ADD CONSTRAINT fk_empleado_turno_empleado FOREIGN KEY (idempleado) REFERENCES public.empleado(idempleado);


--
-- TOC entry 3516 (class 2606 OID 16626)
-- Name: empleado_turno fk_empleado_turno_turno; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.empleado_turno
    ADD CONSTRAINT fk_empleado_turno_turno FOREIGN KEY (idturno) REFERENCES public.turno(idturno);


--
-- TOC entry 3512 (class 2606 OID 16606)
-- Name: farmaceutico_ciudad fk_farmaceutico_ciudad_ciudad; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.farmaceutico_ciudad
    ADD CONSTRAINT fk_farmaceutico_ciudad_ciudad FOREIGN KEY (idciudad) REFERENCES public.ciudad(idciudad);


--
-- TOC entry 3513 (class 2606 OID 16611)
-- Name: farmaceutico_ciudad fk_farmaceutico_ciudad_empleado; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.farmaceutico_ciudad
    ADD CONSTRAINT fk_farmaceutico_ciudad_empleado FOREIGN KEY (idempleado) REFERENCES public.empleado(idempleado);


--
-- TOC entry 3509 (class 2606 OID 16591)
-- Name: farmacia fk_farmacia_ciudad; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.farmacia
    ADD CONSTRAINT fk_farmacia_ciudad FOREIGN KEY (idciudad) REFERENCES public.ciudad(idciudad);


--
-- TOC entry 3519 (class 2606 OID 16646)
-- Name: medicamento fk_medicamento_laboratorio; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.medicamento
    ADD CONSTRAINT fk_medicamento_laboratorio FOREIGN KEY (idlaboratorio) REFERENCES public.laboratorio(idlaboratorio);


--
-- TOC entry 3520 (class 2606 OID 16641)
-- Name: medicamento fk_medicamento_producto; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.medicamento
    ADD CONSTRAINT fk_medicamento_producto FOREIGN KEY (idproducto) REFERENCES public.producto(idproducto);


--
-- TOC entry 3517 (class 2606 OID 16631)
-- Name: producto fk_producto_categoria; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.producto
    ADD CONSTRAINT fk_producto_categoria FOREIGN KEY (idcategoria) REFERENCES public.categoria(idcategoria);


--
-- TOC entry 3518 (class 2606 OID 16636)
-- Name: producto fk_producto_presentacion; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.producto
    ADD CONSTRAINT fk_producto_presentacion FOREIGN KEY (idpresentacion) REFERENCES public.presentacion(idpresentacion);


--
-- TOC entry 3514 (class 2606 OID 16616)
-- Name: salario fk_salario_empleado; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.salario
    ADD CONSTRAINT fk_salario_empleado FOREIGN KEY (idempleado) REFERENCES public.empleado(idempleado);


--
-- TOC entry 3523 (class 2606 OID 16661)
-- Name: stock_existencia fk_stock_farmacia; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.stock_existencia
    ADD CONSTRAINT fk_stock_farmacia FOREIGN KEY (idfarmacia) REFERENCES public.farmacia(idfarmacia);


--
-- TOC entry 3524 (class 2606 OID 16666)
-- Name: stock_existencia fk_stock_producto; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.stock_existencia
    ADD CONSTRAINT fk_stock_producto FOREIGN KEY (idproducto) REFERENCES public.producto(idproducto);


--
-- TOC entry 3533 (class 2606 OID 16716)
-- Name: usuario fk_usuario_empleado; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.usuario
    ADD CONSTRAINT fk_usuario_empleado FOREIGN KEY (idempleado) REFERENCES public.empleado(idempleado);


--
-- TOC entry 3534 (class 2606 OID 16711)
-- Name: usuario fk_usuario_rol; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.usuario
    ADD CONSTRAINT fk_usuario_rol FOREIGN KEY (idrol) REFERENCES public.rol(idrol);


--
-- TOC entry 3525 (class 2606 OID 16681)
-- Name: venta fk_venta_cliente; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.venta
    ADD CONSTRAINT fk_venta_cliente FOREIGN KEY (idcliente) REFERENCES public.cliente(idcliente);


--
-- TOC entry 3526 (class 2606 OID 16676)
-- Name: venta fk_venta_empleado; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.venta
    ADD CONSTRAINT fk_venta_empleado FOREIGN KEY (idempleado) REFERENCES public.empleado(idempleado);


--
-- TOC entry 3527 (class 2606 OID 16671)
-- Name: venta fk_venta_farmacia; Type: FK CONSTRAINT; Schema: public; Owner: postgres
--

ALTER TABLE ONLY public.venta
    ADD CONSTRAINT fk_venta_farmacia FOREIGN KEY (idfarmacia) REFERENCES public.farmacia(idfarmacia);


--
-- TOC entry 3695 (class 3256 OID 16828)
-- Name: stock_existencia admin_ver_todo_stock; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY admin_ver_todo_stock ON public.stock_existencia TO rol_administrador USING (true);


--
-- TOC entry 3694 (class 3256 OID 16827)
-- Name: venta admin_ver_todo_ventas; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY admin_ver_todo_ventas ON public.venta TO rol_administrador USING (true);


--
-- TOC entry 3697 (class 3256 OID 16868)
-- Name: stock_existencia aislar_stock_por_farmacia; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY aislar_stock_por_farmacia ON public.stock_existencia TO rol_encargado, rol_cajero USING ((idfarmacia = ( SELECT e.idfarmacia
   FROM (public.usuario u
     JOIN public.empleado e ON ((u.idempleado = e.idempleado)))
  WHERE ((u.nombreusuario)::text = SESSION_USER))));


--
-- TOC entry 3696 (class 3256 OID 16867)
-- Name: venta aislar_ventas_por_farmacia; Type: POLICY; Schema: public; Owner: postgres
--

CREATE POLICY aislar_ventas_por_farmacia ON public.venta TO rol_encargado, rol_cajero USING ((idfarmacia = ( SELECT e.idfarmacia
   FROM (public.usuario u
     JOIN public.empleado e ON ((u.idempleado = e.idempleado)))
  WHERE ((u.nombreusuario)::text = SESSION_USER))));


--
-- TOC entry 3692 (class 0 OID 16506)
-- Dependencies: 234
-- Name: stock_existencia; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.stock_existencia ENABLE ROW LEVEL SECURITY;

--
-- TOC entry 3693 (class 0 OID 16522)
-- Dependencies: 236
-- Name: venta; Type: ROW SECURITY; Schema: public; Owner: postgres
--

ALTER TABLE public.venta ENABLE ROW LEVEL SECURITY;

-- Completed on 2026-11-29 21:24:56 -04

--
-- PostgreSQL database dump complete
--



-- 4. Ajuste de bitácoras (database/04_ajustes_bitacoras.sql)
SET search_path TO public;
/* ==================================================================
   CADENA DE FARMACIAS - FASE 4
   Ajustes a las funciones de las bitácoras (sin cambiar la estructura)

   No crea ni modifica tablas, columnas ni triggers. Solo reemplaza el
   código de 4 funciones con CREATE OR REPLACE FUNCTION; los triggers
   existentes las siguen llamando igual.

   1. Usuario de las bitácoras: antes se guardaba session_user, que
      siempre es el usuario con el que la aplicación se conecta a
      PostgreSQL (postgres). Ahora se guarda el usuario del sistema que
      hizo la operación (dtorrico, mantonio...), que la aplicación indica
      con set_config('app.usuario', ..., true) dentro de su transacción.
      Si nadie lo indica (por ejemplo, una consulta desde pgAdmin), se
      sigue guardando session_user como antes.

   2. Monto total de la venta: si un detalle llegaba sin subtotal (NULL),
      montoTotal + NULL dejaba el monto de la bitácora en NULL. Ahora se
      suma 0 en ese caso.

   Ejecutar una sola vez sobre la base cadena_farmacias.
   ================================================================== */

-- Usuario responsable de la operación
CREATE OR REPLACE FUNCTION fn_usuario_bitacora()
RETURNS VARCHAR AS $$
    SELECT COALESCE(NULLIF(current_setting('app.usuario', true), ''), session_user)::VARCHAR;
$$ LANGUAGE sql STABLE;


-- Bitácora de ventas
CREATE OR REPLACE FUNCTION fn_bitacora_ventas()
RETURNS TRIGGER AS $$
BEGIN
    INSERT INTO bitacora_venta (usuario, accion, idVenta, montoTotal)
    VALUES (
        fn_usuario_bitacora(),
        'REGISTRO NUEVA VENTA',
        NEW.idVenta,
        0.00 -- El total se consolida con trg_bitacora_venta_total al insertar cada detalle
    );
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;


-- Monto total de la venta en la bitácora
CREATE OR REPLACE FUNCTION fn_bitacora_venta_total()
RETURNS TRIGGER AS $$
BEGIN
    UPDATE bitacora_venta
    SET montoTotal = montoTotal + COALESCE(NEW.subtotal, 0)
    WHERE idVenta = NEW.idVenta;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;


-- Bitácora de cambios de precio
CREATE OR REPLACE FUNCTION fn_bitacora_cambio_precio()
RETURNS TRIGGER AS $$
BEGIN
    IF OLD.precioVenta IS DISTINCT FROM NEW.precioVenta THEN
        INSERT INTO bitacora_precio (
            idProducto, nombreProducto, precioAnterior, precioNuevo, usuario
        ) VALUES (
            NEW.idProducto,
            NEW.nombre,
            OLD.precioVenta,
            NEW.precioVenta,
            fn_usuario_bitacora()
        );
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;


-- Bitácora de cambios de stock
CREATE OR REPLACE FUNCTION fn_bitacora_cambio_stock()
RETURNS TRIGGER AS $$
DECLARE
    v_nombre_producto VARCHAR(150);
BEGIN
    IF OLD.cantidad IS DISTINCT FROM NEW.cantidad THEN
        SELECT nombre INTO v_nombre_producto FROM producto WHERE idProducto = NEW.idProducto;

        INSERT INTO bitacora_stock (
            idFarmacia, idProducto, nombreProducto, cantidadAnterior, cantidadNueva, usuario
        ) VALUES (
            NEW.idFarmacia,
            NEW.idProducto,
            v_nombre_producto,
            OLD.cantidad,
            NEW.cantidad,
            fn_usuario_bitacora()
        );
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- 5. Comprobación
SELECT (SELECT count(*) FROM information_schema.tables WHERE table_schema = 'public' AND table_type = 'BASE TABLE') AS tablas,
       (SELECT count(DISTINCT trigger_name) FROM information_schema.triggers WHERE trigger_schema = 'public') AS triggers,
       (SELECT count(*) FROM usuario) AS usuarios,
       (SELECT count(*) FROM venta) AS ventas;
