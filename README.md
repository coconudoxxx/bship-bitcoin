# Bitcoin · El barco que ancla el pasado

Una escena interactiva en pixel art que representa la minería de Bitcoin, las transacciones, la mempool y la cadena de bloques como un barco industrial. Incluye una guía dentro de la propia escena.

## Capturas de pantalla

Las capturas muestran la escena en modo simulado.

### Vista general

![Vista general del barco y la mempool](docs/screenshots/barco-btc-vista-general.png)

### Sala de minería

![Detalle de las calderas y la sala ASIC](docs/screenshots/barco-btc-sala-mineria.png)

### Biblioteca UTXO

![Detalle de la biblioteca de salidas sin gastar](docs/screenshots/barco-btc-biblioteca-utxo.png)

## Archivos

- [barco-btc-viewer.html](barco-btc-viewer.html) — escena principal, correspondiente al HTML incluido en `barco-btc-viewer-v420-windows.bat`.
- [index.html](index.html) — entrada para GitHub Pages que abre la escena principal.
- [barco-btc-viewer-v241.html](barco-btc-viewer-v241.html) — versión HTML anterior, conservada por separado.
- [barco-btc-viewer-v420-windows.bat](barco-btc-viewer-v420-windows.bat) — lanzador para Windows con la escena integrada y un puente local opcional para consultar Bitcoin Core.

## Cómo abrirlo

### En el navegador

Abre `barco-btc-viewer.html` o `barco-btc-viewer-v241.html` con un navegador moderno. El modo simulado funciona sin una fuente de datos externa. Algunas funciones de datos en vivo requieren conexión a Internet o una fuente local compatible.

### En Windows

Abre `barco-btc-viewer-v420-windows.bat`. El lanzador inicia el puente local y abre la escena en el navegador. Normalmente utiliza `http://localhost:8400/` y prueba los siguientes puertos si está ocupado. Para detenerlo, cierra su ventana.

## Controles y modos

- Arrastra la escena para desplazarte y usa los controles de zoom para acercarte o alejarte.
- Abre **Menú** para cambiar la vista, pausar la simulación o consultar la guía.
- El selector **SIMULADO/REAL** permite elegir una fuente de datos disponible. La versión 420 contempla mempool.space, bitview.space y BRK local.
- El explorador permite consultar bloques, transacciones y direcciones según la fuente disponible.

La escena es una representación educativa. En modo real, los datos disponibles proceden de la fuente elegida y la animación reconstruye el proceso de forma ilustrativa. El proyecto no mina bitcoin.
