# Sistema de la cadena de farmacias FarmaVida

Taller de Base de Datos, Fase 4, Parte II. Interfaces del sistema sobre la base `cadena_farmacias` de la Fase 3.

- **Backend:** Node.js + Express, conectado a PostgreSQL con `pg`.
- **Frontend:** React (Vite), con el diseño del prototipo.
- **Base de datos:** la misma de la Fase 3. No se modificó ninguna tabla, columna ni trigger, solo el código de 4 funciones de bitácora (ver *Ajustes a la base de la Fase 3*).

## Puesta en marcha

### Requisitos

- **PostgreSQL 18** con pgAdmin 4 (el instalador de PostgreSQL ya trae pgAdmin). Anota la contraseña del usuario `postgres` que pongas al instalarlo.
- **Node.js 18 o superior** (https://nodejs.org, versión LTS).

### 1. Crear la base de datos (una sola vez)

`database/00_instalar_base_completa.sql` crea **toda** la base `cadena_farmacias`: roles, tablas, datos, funciones, triggers, bitácoras, permisos y políticas, con los ajustes de bitácora ya aplicados.

1. Si ya tienes una base `cadena_farmacias` de otra versión, bórrala o renómbrala en pgAdmin.
2. En pgAdmin, selecciona la base **`postgres`** y abre **Tools → PSQL Tool**. Tiene que ser la PSQL Tool, no el Query Tool: el script usa `\connect`, que solo entiende psql.
3. Escribe el comando con la ruta de tu carpeta, usando barras `/`:

   ```
   \i 'C:/ruta/Base-de-datos---farmacia/database/00_instalar_base_completa.sql'
   ```

4. Al terminar debe mostrar:

   ```
    tablas | triggers | usuarios | ventas
   --------+----------+----------+--------
        27 |        9 |       13 |   1514
   ```

### 2. Configurar la conexión (una sola vez)

En la carpeta `backend`, copia `.env.example`, renombra la copia como `.env` y escribe la contraseña de `postgres` en `DB_PASSWORD`:

```
DB_HOST=localhost
DB_PORT=5432
DB_NAME=cadena_farmacias
DB_USER=postgres
DB_PASSWORD=tu_contraseña
PORT=3000
```

Si no recuerdas la contraseña, en pgAdmin puedes cambiarla con `ALTER USER postgres PASSWORD 'nueva';` desde el Query Tool. Usa solo letras y números.

### 3. Instalar y ejecutar

Desde una terminal (PowerShell, CMD o la de VS Code):

```
cd backend
npm install
npm start
```

`npm install` solo hace falta la primera vez. Cuando aparezca `Sistema de la cadena de farmacias en http://localhost:3000`, abre **http://localhost:3000** en el navegador. La terminal tiene que quedar abierta mientras se usa el sistema; para apagarlo, presiona `Ctrl + C`.

### Si algo falla

| Síntoma | Causa y solución |
| --- | --- |
| "Error interno del servidor" al iniciar sesión | El backend no puede conectarse a PostgreSQL. Abre http://localhost:3000/api/salud: si dice `"ok":false`, revisa `DB_PASSWORD` y `DB_NAME` en `backend/.env` y vuelve a ejecutar `npm start`. |
| `ERROR: database "cadena_farmacias" already exists` | Ya existe una base con ese nombre. Bórrala o renómbrala y vuelve a ejecutar el script. |
| `invalid command \connect` o errores de sintaxis con `\` | Se ejecutó en el Query Tool. Usa **Tools → PSQL Tool**. |
| `could not open file` | La ruta del `\i` está mal. Usa barras `/` y comillas simples. |
| `npm` no se reconoce | Falta instalar Node.js, o hay que cerrar y abrir la terminal después de instalarlo. |
| `EADDRINUSE: address already in use :::3000` | El sistema ya está abierto en otra terminal. Ciérrala o cambia `PORT` en `.env`. |

### Para desarrollar

El frontend ya viene compilado en `frontend/dist`, y el backend lo sirve en el mismo puerto. Si modificas el frontend, vuelve a compilarlo:

```
cd frontend
npm install
npm run build
```

Para desarrollar con recarga automática, usa dos terminales: `npm run dev` en `backend` y `npm run dev` en `frontend`. Después abre http://localhost:5173.

## Usuarios para probar

Son los usuarios de los datos de prueba. Las contraseñas están cifradas con SHA-256 en la tabla `usuario`.

| Usuario | Contraseña | Rol | Farmacia |
| --- | --- | --- | --- |
| `admin` | `Admin2026*` | Administrador | Todas |
| `mantonio` | `mantonio2026` | Encargado de Farmacia | FarmaVida Centro (Cochabamba) |
| `dtorrico` | `dtorrico2026` | Cajero | FarmaVida Centro (Cochabamba) |
| `avillarroel` | `avillarroel2026` | Encargado de Farmacia | FarmaVida Cala Cala (Cochabamba) |
| `gclaros` | `gclaros2026` | Cajero | FarmaVida Cala Cala (Cochabamba) |
| `fguzman` | `fguzman2026` | Encargado de Farmacia | FarmaVida San Miguel (La Paz) |
| `wchoque` | `wchoque2026` | Cajero | FarmaVida San Miguel (La Paz) |
| `pramos` | `pramos2026` | Encargado de Farmacia | FarmaVida El Prado (La Paz) |
| `xparedes` | `xparedes2026` | Cajero | FarmaVida El Prado (La Paz) |
| `smelgar` | `smelgar2026` | Encargado de Farmacia | FarmaVida Equipetrol (Santa Cruz) |
| `djustiniano` | `djustiniano2026` | Cajero | FarmaVida Equipetrol (Santa Cruz) |
| `nvaca` | `nvaca2026` | Encargado de Farmacia | FarmaVida Plan 3000 (Santa Cruz), **inactivo: no puede ingresar** |
| `keguez` | `keguez2026` | Cajero | FarmaVida Plan 3000 (Santa Cruz) |

## Qué ve cada rol

- **Cajero:** Nueva venta, Historial de ventas, Inventario (solo lectura) y Clientes. Siempre trabaja con su farmacia.
- **Encargado de farmacia:** lo del cajero, más Productos, Medicamentos, ajustes de Inventario, y Empleados y Turnos de su farmacia (solo lectura).
- **Administrador:** todo, en todas las farmacias, menos Nueva venta: no es un empleado, así que no registra ventas. Incluye Farmacias, Descuentos, Planillas, Usuarios y Bitácoras.

En una venta no se elige quién atiende: queda registrado el empleado de la cuenta con la que se ingresó.

La API también lo hace cumplir: un cajero que intente ver o registrar datos de otra farmacia recibe un error 403, aunque escriba la dirección a mano.

## Pantallas y tablas que usan

Para el informe: cada interfaz con las tablas de la base que utiliza.

| Pantalla | Qué hace | Operaciones | Tablas |
| --- | --- | --- | --- |
| Iniciar sesión | Valida usuario y contraseña (SHA-256) y el estado activo | Consulta | usuario, rol, empleado, farmacia |
| Nueva venta | Busca productos, arma la venta con descuentos vigentes y la registra en una transacción | Registro | venta, detalle_venta, producto, stock_existencia, cliente, empleado, descuento, descuento_producto |
| Historial de ventas | Lista con filtros por farmacia, fechas, empleado y cliente, y detalle de cada venta | Consulta | venta, detalle_venta, producto, farmacia, empleado, cliente |
| Productos | Catálogo con búsqueda y filtro por categoría | Registro, consulta, modificación, eliminación | producto, categoria, presentacion, medicamento |
| Medicamentos | Producto + laboratorio + acción terapéutica + monodrogas, guardados juntos | Registro, consulta, modificación, eliminación | producto, medicamento, laboratorio, monodroga, composicion_medicamento |
| Inventario | Existencias por lote, lotes bajo el mínimo, ajustes y lotes nuevos | Registro, consulta, modificación | stock_existencia, producto, categoria |
| Farmacias | Sucursales por ciudad | Registro, consulta, modificación, eliminación | farmacia, ciudad, empleado |
| Empleados | Personal por farmacia y cargo | Registro, consulta, modificación, eliminación | empleado, farmacia, cargo |
| Turnos | Asignación de turnos por periodo; quién trabajó en qué farmacia, turno y periodo | Registro, consulta, modificación, eliminación | empleado_turno, turno, empleado, farmacia |
| Clientes | Datos personales y cantidad de compras | Registro, consulta, modificación, eliminación | cliente, venta |
| Descuentos | Promociones y su vigencia por producto y ciudad | Registro, consulta, modificación, eliminación | descuento, descuento_producto, producto, ciudad |
| Planillas | Boletas mensuales con antigüedad (5 % por año) y total calculados | Registro, consulta, modificación, eliminación | salario, empleado, cargo, farmacia |
| Usuarios | Altas, rol, empleado asociado, estado y cambio de contraseña | Registro, consulta, modificación, eliminación | usuario, rol, empleado |
| Bitácoras | Historial de ventas, precios y stock, y auditoría del sistema | Consulta | bitacora_venta, bitacora_precio, bitacora_stock, auditoria_sistema, usuario |

## Cómo se usan los triggers de la Fase 3

El sistema no repite en JavaScript lo que ya hace la base: inserta y actualiza, y deja que los triggers validen y registren.

- **Venta:** el backend inserta la venta y sus detalles en **una transacción**.
  - `trg_control_stock_ventas` valida el stock.
  - `trg_actualizar_inventario` lo descuenta, empezando por el lote que vence primero.
  - `trg_bitacora_ventas` y `trg_bitacora_venta_total` registran la venta y su monto.
  - Si un producto no tiene stock, el trigger lanza el error, **se deshace toda la venta** y la pantalla muestra el mensaje del trigger.
- **Precio:** si el precio es 0 o menor, `trg_validar_precio_venta` lo rechaza. Si el precio cambia, `trg_bitacora_cambio_precio` lo registra.
- **Stock:** cada ajuste de inventario y cada venta quedan en `bitacora_stock`.
- **Descuentos:** `trg_fecha_descuento` rechaza una fecha final anterior a la inicial.
- **Auditoría:** cada registro, modificación y eliminación hecho desde el sistema se guarda también en `auditoria_sistema`, con el usuario que lo hizo.

## Ajustes a la base de la Fase 3

Ya están incluidos en `00_instalar_base_completa.sql`. No cambian la estructura, porque no crean ni modifican tablas, columnas ni triggers. Solo reemplazan el código de 4 funciones con `CREATE OR REPLACE FUNCTION` y agregan una función auxiliar:

1. **Usuario de las bitácoras.** Antes se guardaba `session_user`, que siempre es `postgres`, porque la aplicación se conecta con ese usuario. Ahora el backend indica en cada transacción qué usuario del sistema opera (`set_config('app.usuario', ...)`), y las bitácoras guardan `dtorrico`, `mantonio`, etc. Si nadie lo indica, por ejemplo en una consulta desde pgAdmin, se guarda `session_user` como antes.
2. **Monto total de la venta.** Si un detalle llegaba sin subtotal, el monto de la bitácora quedaba en NULL. Ahora suma 0 en ese caso.

## Pruebas

`backend/test/api.test.js` tiene 16 pruebas de la API: todas las pantallas, los triggers, las bitácoras y los permisos por rol.

Crean y borran datos, así que **se ejecutan sobre una copia de la base**, nunca sobre la de la presentación:

En el Query Tool de pgAdmin, sobre la base `postgres` (sin conexiones abiertas a `cadena_farmacias`):

```sql
CREATE DATABASE cadena_farmacias_test TEMPLATE cadena_farmacias;
```

En PowerShell:

```
$env:DB_NAME="cadena_farmacias_test"; npm test
```

En Linux o macOS:

```
DB_NAME=cadena_farmacias_test npm test
```

La carpeta `capturas` tiene el recorrido completo del sistema hecho en Chrome con los tres roles.

## Estructura

```
database/   00_instalar_base_completa.sql: crea toda la base de datos
backend/    API: src/routes tiene una ruta por módulo; src/db.js, la conexión y las transacciones
frontend/   React: src/pages tiene las pantallas; src/components, el menú y la tabla con formulario reutilizable
capturas/   capturas del recorrido de prueba
```
