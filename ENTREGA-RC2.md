# LiveLift RC2: antes de abrir el piloto

**Estado:** candidato local, no publicado. El flujo original de Phoenix sigue
siendo la referencia; los permisos, cobros y escrituras siguen en el servidor.
No hay un volumen de usuarios certificado.

## Qué puedo usar ahora

| Necesidad | Qué hacer |
| --- | --- |
| Encender un solo componente para una población pequeña | Configura un porcentaje por módulo y asigna un identificador aleatorio, no personal, emitido por el servidor y estable por sesión. La decisión se conserva durante el montaje. Un módulo no listado se queda en LiveView. [Guía de rollout](docs/native-livecomponent.md#gradual-rollout-optional). |
| Medirlo sin crear un nuevo servicio | Agrega `LiveLift.Metrics` al supervisor de la aplicación. Exporta contadores e histogramas de duración y separa admisiones estáticas de conectadas. No abre un puerto, no persiste identificadores y no suma dos veces las dos fases como usuarios. Si habilitas scraping, protege el endpoint y agrega los nodos en tu observabilidad. [Métricas](docs/telemetry.md#optional-node-metrics). |
| Avisar de una edición pendiente o sin confirmar | Lee `data-live-lift-status` y escucha `live-lift:status` / `live-lift:interrupted`. «Online» no es un recibo de guardado. No vuelvas a enviar automáticamente una operación ambigua. [Estados](docs/island-status.md). |
| Navegar una colección grande | Usa `LiveLift.KeysetPage.fetch/4` en el servidor. El ejemplo `/paged-catalog` enseña 25 productos a la vez de un catálogo sintético de 100 000. El host debe aplicar orden estable, permisos, filtros e índices adecuados **antes** de paginar. [Cursor y ejemplo Ecto](docs/bounded-catalog.md). |
| Evitar desplegar archivos generados obsoletos | Ejecuta `mix live_lift.compile --check` con la ruta, entorno y opciones del build que guardó los archivos. Detecta diferencias sin corregirlas silenciosamente. No certifica el bundle de un tercero ni inspecciona tu CDN. [Verificar assets](docs/versioned-assets.md#catch-stale-generated-assets-before-bundling). |

## Probar en tu app sin depender de la publicación de una versión

1. Usa esta copia de trabajo en una rama de staging: `{:live_lift, path: "/ruta/LiveLift-Produccion-RC2"}`. Que el candidato y la versión pública tengan el mismo número `1.0.0` **no** significa que tengan el mismo contenido.
2. Sigue la [integración Phoenix](docs/phoenix-integration.md). Si usas la demo, `cd examples/demo && mix setup && mix phx.server`; visita `/paged-catalog` y los ejemplos de formularios/contadores.
3. Elige **un** componente no crítico y un grupo de control. Define de antemano límites con tu tráfico, p95 visibles y confirmadas, errores y bytes. Revisa únicamente admisiones **conectadas** para estimar montajes; ni siquiera éstas equivalen a usuarios únicos.
4. Ensaya la reversión en un tab nuevo y otro que ya estaba abierto. Bajar el porcentaje modifica montajes nuevos, no expulsa al grupo existente. Para la interrupción inmediata utiliza el interruptor global o por módulo en **cada nodo**; los clientes lo ven en la siguiente interacción sincronizada o al recargar. Conserva los digests anteriores durante el cambio.
5. Antes de expandirlo mide el host real en varias instancias, con dispositivos y red representativos. Para listas, mide también las consultas y la latencia hasta el navegador; los números de render local no son una promesa de solicitudes por segundo ni de conexiones simultáneas.

## Evidencia local de esta ronda

- Mac Apple M4, Elixir 1.20.2, OTP 29; locks con Phoenix LiveView 1.2.18. 228 pruebas de biblioteca con cada parser; 53 pruebas Node; 12 pruebas Phoenix de demo y 59 casos de paridad en 11 módulos; 1 440 comparaciones Ecto/JS.
- La integración requirió agregar casos de paridad a la función «fijar producto» y separar correctamente los fixtures de la aplicación consumidora. Las comprobaciones no se relajaron.
- Paquete Hex local: 80 archivos contrastados con el checkout, dos construcciones idénticas, seis pruebas del verificador. SHA-256: `b077f96ec5c65c02b8dac53ed060593df76dc71fc3eed38981d2b9c80358a32d`. El runtime comprimido subió de 9 030 a 9 423 bytes por los indicadores de sincronización; el límite es 10 000 bytes.
- Catálogo: 4 000 GET **seriales en memoria** contra el endpoint Phoenix (Plug.Test, sin base de datos ni red), p50 120 µs, p95 148 µs, p99 197 µs y máximo 9 229 bytes HTML. No representa 4 000 usuarios.
- El colector no es gratis: en 160 000 emisiones sintéticas de un mismo evento, mediana con ocho emisores y cuatro schedulers: 2,57 ms apagado y 19,17 ms encendido. Los contadores particionados evitan disputarse una sola fila. Son mediciones del colector, no de una petición Phoenix.
- Navegadores de escritorio en loopback: matriz completa sin reintentos en Chromium, Firefox y WebKit, **345 pasaron y 39 perfiles optativos quedaron omitidos**. No son pruebas en iPhone/Android físicos.
- Una app Phoenix recién generada probó los dos grupos, el guardado y el retorno a servidor con métricas. Se verificaron tanto la integración estándar como la manual con hooks y WebSocket propios, incluidos guardado y rollback global/por componente en los tres motores. Otro consumidor comprobó que cambiar un handler hace fallar el chequeo de assets antiguos sin reescribirlos.
- **Límite observado:** en WebKit, navegar 80 páginas en unos 1,6 s mediante un script excedió la cuota de llamadas al historial. Aunque las filas cambiaron, eso no garantiza que la dirección ni «Atrás» sigan sincronizados. No uses los controles del navegador como API para recorrer un catálogo masivamente: utiliza la consulta paginada del servidor.
- En el bundle digerido, 15/15 comprobaciones pasaron: estado, reconexión, fallback y catálogo. Con 400 ms entre acciones (fuera de la medición), cada navegador completó 80 navegaciones con las 25 filas esperadas en orden, una sola isla, la URL correcta y sin errores de página. Esto no elimina la cuota de WebKit ni implica pruebas de carga distribuidas.

El ZIP contiene el checkout sin historial ni dependencias y el mismo paquete bajo `dist-local/live_lift-1.0.0.tar`, junto a su SHA-256. No se publicó el código ni el paquete.
