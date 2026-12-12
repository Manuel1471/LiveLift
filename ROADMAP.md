# ROADMAP de LiveLift

Objetivo: que quien ya usa Phoenix LiveView pueda **mover partes de su interfaz al
cliente, a elección**, escribiendo lo mismo que ya sabe, y llegar por etapas a
capacidades parecidas a las de Hologram sin reescribir su aplicación.

Las duraciones son estimaciones gruesas para una sola persona y son muy inciertas.
Orden de magnitud hasta 1.0: 7 a 10 meses.

## Estado de ejecución

**Las fases 5 y 6 están cerradas. La fase 7 está en curso.** La persistencia
restaura borradores de campos elegidos por la app. La auditoría de
handlers y temporizadores y la medición de frecuencia y latencia
ya están verificadas. La paridad de migración pasó en una app Phoenix
nueva. La guía en formato diff y los diagnósticos accionables ya están
verificados. El inspector de desarrollo y la instalación con Igniter desde
un paquete de Hex también están verificados. El candidato `0.1.0-rc.1`
está disponible en Hex y HexDocs. La verificación en una app Phoenix nueva
cubrió la instalación, la migración y el runtime incluido en Hex.
[Verificación de la fase 6](docs/progress/6-public-registry.md).

`0.1.0-rc.2` está disponible en Hex y HexDocs. Se verificó la firma del
archivo público de Hex contra el workflow y el commit de la publicación.
[Notas de la candidata](CHANGELOG.md#010-rc2) ·
[Evidencia de procedencia](docs/progress/7-hex-release-policy.md#verified-public-release).

El 2026-12-11 se preparó localmente `1.0.0` (`mix.exs`, `assets/package.json`,
`CHANGELOG.md` y `docs/phoenix-integration.md` actualizados a `1.0.0`) tras la
dispensa explícita del mantenedor del requisito de dos aplicaciones piloto en
producción. Las comprobaciones locales automatizadas pasaron (194 pruebas Mix
por parser, 46/46 en `assets`, 9 pruebas y 57 casos de paridad en el demo, 318
pruebas E2E en tres navegadores y 8.877 / 10.000 bytes gzip en el runtime). Las
comprobaciones externas o humanas (sesión manual con lector de pantalla,
auditoría externa de seguridad por terceros y ejecución programada alojada
contra LiveView `main`) siguen sin ejecutarse localmente.

Hex es el único canal de publicación del roadmap. `live_lift` incluye el
runtime JavaScript que Mix integra en el build de assets de Phoenix.
La instalación de LiveLift en una app Phoenix solo requiere la dependencia
de Hex. [Guía de assets](docs/versioned-assets.md).

La revisión de rendimiento (`aacf2ff`) midió una edición nativa en listas de 100 y
1.000 filas y redujo el costo de validar el estado en BEAM y Chromium.
El formato de las respuestas sigue siendo el mismo. El
[spike](docs/state-validation-profile-spike.md) y la
[evidencia comparativa](docs/progress/state-validation-optimization.md)
registran la mejora y el trabajo pendiente sobre el costo de las respuestas.

La versión candidata incluye `@client :local` para acciones de interfaz que
no requieren enviar un evento a LiveView. El [demo](https://github.com/Manuel1471/LiveLift/blob/main/examples/demo/README.md)
combina una lista local, una acción optimista y una selección guardada por
el servidor. El hook también omite la decodificación de snapshots con la
misma revisión y confirmación, fuera del flujo de recuperación. La
[medición](docs/progress/unchanged-snapshot-optimization.md) registra el
resultado y el presupuesto de assets.

La revisión de pruebas del 22 de noviembre de 2026 reforzó la cobertura
de reconexión, debounce, instalación y mapas de origen. Los
[resultados de regresión](docs/progress/test-refresh.md) y
[el estado de producción](docs/production-readiness.md) documentan la
evidencia local y las comprobaciones pendientes.

### Orden de cierre

| Fase | Estado | Criterio de cierre o evidencia |
|---|---|---|
| S, 0 y 1 | Cerradas | Spikes de API, paridad base y el mismo componente en modo servidor y cliente. Ver las fases correspondientes |
| 2 | Cerrada | Tres casos nativos de aceptación y paridad Elixir/JS. Ver evidencia en fase 2 |
| 3 | Cerrada | Convergencia ante reordenamiento, duplicados y reconexión. Ver evidencia en fase 3 |
| 4 | Cerrada | Carga por isla y presupuestos de runtime y 1,000 filas verificados. Ver evidencia en fase 4 |
| 5 | Cerrada | 5.1 a 5.4 verificadas y 225 pruebas en la regresión integral |
| 6 | Cerrada | Migración, diagnóstico e instalación desde Hex verificados en otra app |
| 7 | En curso | Verificar compatibilidad, seguridad y operación |
| 1.0 | Preparada localmente | Versión `1.0.0` preparada localmente; requisito de dos apps piloto dispensado por el mantenedor el 2026-12-11; comprobaciones externas/humanas no ejecutadas localmente |
| 8 | Opcional, posterior a 1.0 | Decidir con datos de las apps piloto |

### Cola de la fase 5

| Orden | Entrega | Estado | Para cerrarla |
|---|---|---|---|
| 5.1 | Temporizadores | Cerrada | Ruta de LiveComponent y ruta de LiveView probadas en cliente y servidor, con reconciliación, cancelación al desmontar y política de reconexión |
| 5.2 | Validación con `Ecto.Changeset` | Cerrada | Paridad de valores y errores en formularios válidos e inválidos |
| 5.3 | Comandos `JS` locales y lista permitida | Cerrada | Comportamiento de los comandos admitidos y rechazo explícito del resto |
| 5.4 | Persistencia opcional con `sessionStorage` | Cerrada | Restauración, caducidad, límites y regresión integral de la fase |

Se trabaja en una sola entrega a la vez. Cada entrega se documenta, se
verifica contra su criterio y se registra en su propio commit antes de activar
la siguiente. Los pasos de investigación y sus resultados se anotan en la fase
correspondiente. Los avances de fases futuras quedan como antecedentes
para su verificación cuando les toque. Cada cierre enlaza evidencia
reproducible y el commit del cambio.

Una regresión puede interrumpir la entrega activa. Se registra la corrección y
se retoma el mismo punto de la cola. Los criterios externos de 1.0, como la
revisión cruzada y las apps piloto, se verifican por separado.

## Principios

1. **LiveView-shaped.** Nada de sintaxis nueva donde LiveView ya tiene una (`~H`,
   `phx-*`, `:if`, `:for`, `attr`/`slot`, `handle_event/3`, `assign`/`update`).
2. **No tocar LiveView.** Solo API pública, hooks y eventos. Sin forks ni parches.
3. **Presupuesto de conceptos nuevos:** `use LiveLift` y una marca `@client` por handler admitido.
4. **Reversible.** Subir o bajar de nivel es añadir o quitar una marca.
5. **El servidor es la autoridad.** Nunca acepta estado del cliente, solo parámetros
   que valida como cualquier `handle_event`.
6. **Lo no soportado falla al compilar** con un mensaje que dice qué hacer.
7. **Paridad Elixir/JavaScript probada**, no supuesta.

## Escalera de migración

| Nivel | Qué corre en el cliente | Activación |
|---|---|---|
| 0 | Nada (LiveView puro) | Estado actual de la app |
| 1 | Comandos `JS` y hooks | Ya existe en LiveView |
| 2 | Un handler con predicción optimista | `@client true` sobre `handle_event` |
| 3 | Un handler con cambios locales en la isla | `@client :local` sobre `handle_event` |
| 4 | Una región con varios componentes, contexto y navegación local | Post-1.0 |
| 5 | Página completa cliente-primero, datos locales y offline | Post-1.0, opcional |

API objetivo:

```elixir
defmodule MyAppWeb.Counter do
  use Phoenix.LiveComponent
  use LiveLift

  def render(assigns) do
    ~H"""
    <button phx-click="inc" phx-target={@myself}>{@count}</button>
    """
  end

  @client true
  def handle_event("inc", _params, socket) do
    {:noreply, update(socket, :count, &(&1 + 1))}
  end
end
```

## Fase S: Spikes de viabilidad (1 semana)

Resolver estas preguntas antes de construir sobre la API objetivo. Documentar
cada resultado en `docs/`.

- [x] **S1.** `use LiveLift` lee `@client true` con `@on_definition` y extrae el `~H`
  del cuerpo de `render/1` para construir la plantilla del cliente.
- [x] **S2.** La frontera `phx-update="ignore"` se genera alrededor de `render/1`
  sin que el usuario cambie cómo escribe sus componentes.
- [x] **S3.** Se puede envolver `handle_event/3` con `defoverridable` para empujar el
  parche autoritativo sin depender de internos de LiveView.
- [x] **S4.** Un componente con el mismo `~H` y `handle_event/3` compila y renderiza
  con solo cambiar el `use` y añadir `@client true`. El spike corre en CI.
- [x] **S5 (puerta de migración).** El mismo componente funciona en Chromium en
  ambos modos: el clic optimista y la respuesta autoritativa convergen sin
  reescribir `~H`, `phx-*` ni `handle_event/3`. Bloquea el lanzamiento de la API
  nueva aunque S1–S4 pasen.

**Si alguno falla:** plan B con marca explícita (por ejemplo `<.client>` en el
template o macro propio). Se debilita la promesa de cero aprendizaje, no la idea.

Resultados y límites de los spikes: `docs/liveview-api-spikes.md`.

## Fase 0: Cimientos (1 a 2 semanas, v0.2)

- [x] Paridad de atributos con entidades HTML (`&amp;` y similares).
- [x] Sincronizar `checked`, `select` y `textarea` en el reconciliador.
- [x] Quitar el `<span>` que envuelve cada `{@x}` (anclas de texto).
- [x] Higiene: `.gitignore` completo, sacar `docs/release.md` del paquete Hex, una sola
  copia del runtime, CI con la versión real de Elixir/OTP.
- [x] Documento de **semántica formal** (números, igualdad, truthiness, errores).
- [x] **Arnés de paridad con propiedades** (StreamData + Node): expresiones y plantillas
  aleatorias, servidor contra cliente.

**Listo cuando:** el arnés corre miles de casos en CI sin diferencias.

## Fase 1: Superficie LiveView (3 a 4 semanas, v0.3)

- [x] `use LiveLift` y `@client true` sobre `Phoenix.LiveComponent` para el
  subconjunto inicial de `phx-click` y un `assign/update`.
- [x] El servidor renderiza con el `~H` real en la API nueva (el renderizador de
  strings permanece para compatibilidad con la API anterior).
- [x] Frontera `phx-update="ignore"` generada automáticamente.
- [x] `phx-click`, `phx-change`, `phx-submit`, `phx-value-*` en lugar de `$click`
  en el subconjunto inicial de eventos con parámetros planos.
- [x] Deprecar `client_template`, `defclient`, `$click` y `island` con avisos
  al usar `LiveLift.Client` o llamar `LiveLift.View.island/1`.
- [x] `mix live_lift.migrate` para convertir el subconjunto anterior. Convierte
  plantillas literales con `$click`, `$input` de texto y textarea, `$change` de select
  y `$submit` de formularios con mapas anidados acotados, junto con acciones de actualización de mapa,
  incluso varios campos que leen el estado original, a un componente nuevo.
  Rechaza explícitamente el resto. El spike S6 mostró que `$server` envía
  estado y revisión al LiveView padre y que sustituirlo por `phx-click` cambia
  el contrato. La guía manual y el rechazo se verificaron en una app Phoenix
  generada de cero con `test/integration/phoenix_consumer.sh`.
- [x] Aislar el parser interno de Phoenix tras un módulo adaptador; CI contra LiveView
  `main` (fallo permitido); parser propio de respaldo para el subconjunto
  publicado, comparado con el parser de LiveView en las plantillas del demo y
  ejecutado por CI al compilar la librería y el demo.

**Listo cuando:** el mismo módulo corre en modo servidor y en modo cliente con HTML
equivalente, y el diff entre ambas versiones es `use LiveLift` y `@client true`.
La API no se anuncia como lista hasta pasar S5 en el navegador.
S5 pasó para el contador inicial. Los formularios `phx-change` y
`phx-submit` con mapas anidados acotados tienen paridad Elixir/JavaScript y
una prueba en Chromium, Firefox y WebKit. `$server` requiere la migración
manual documentada; los componentes anidados y handlers más
amplios pertenecen al cierre del subconjunto de la fase 2.

**Evidencia de cierre:** `test/integration/phoenix_consumer.sh` genera una app
Phoenix independiente, instala LiveLift desde el checkout local, verifica el
rechazo de `$server` sin archivo parcial, prueba un guardado con estado
autoritativo y ejecuta `mix live_lift.test`, `mix assets.build` y
`mix assets.deploy`. Los tests de navegador S5 cubren ambos modos del
componente. Este gate valida la integración local; la instalación desde Hex sin
ruta al checkout pertenece a la fase 6 y espera la publicación humana.

## Fase 2: Compilador v2 (4 a 6 semanas, v0.4)

Introducir una **representación intermedia (IR)**: AST de Elixir, normalización
(pipes, `if`), tipos mínimos, emisión de JavaScript. Errores con archivo y línea.

Orden de funcionalidades:

1. Pattern matching en cabeceras de función (necesario para `handle_event("x", _, socket)`).
2. `socket`, `assign`, `update`, `assign_new`.
3. Plantilla: `:if`, `:for`, componentes de función con `attr` y slots,
   `class={[...]}`, `phx-debounce`.
4. Números decimales (decidir el modelo numérico antes de implementarlos).
5. `case`, `cond`, `defp` con varias cláusulas, `|>`.
6. `Enum`: `find`, `reduce`, `sort_by`, `count`, `take`, `drop`, `uniq`, `join`,
   `flat_map`, `with_index`.
7. `String`: `trim`, `length`, `downcase`, `contains?`, `split`, `replace`.
8. `Map` y `List`: `merge`, `delete`, `take`, `keys`, `values`.

El subconjunto inicial ya acepta patrones anidados como
`%{"profile" => %{"note" => note}}` y cadenas
de `assign/update`, tanto por pipe como por llamadas anidadas. La matriz
documenta qué patrones de handlers y callbacks de `assign_new` quedan en el
servidor. El módulo [LiveLift.Client.IR](https://github.com/Manuel1471/LiveLift/blob/main/lib/live_lift/client/ir.ex) baja pipes a llamadas y representa
cada `if` con sus dos ramas antes de emitir JavaScript. Distingue condiciones
booleanas de valores que requieren las reglas de verdad de Elixir. El
compilador mantiene el diagnóstico del handler con archivo y línea.
El modelo para literales decimales está documentado en
`docs/decimal-model-spike.md`: floats binarios finitos con un escalar etiquetado
en el protocolo de estado. La sintaxis decimal ya compila; 5,000 patrones de
bits finitos, operaciones mixtas, paridad de handler nativo y render de
plantilla en DOM simulado pasaron. El demo `/native-float` verificó render
inicial, predicción y respuesta autoritativa en Chromium, Firefox y WebKit. El
benchmark reproducible `LIVE_LIFT_BENCH=1 npx playwright test -g 'benchmark native float action' --project=chromium`
midió cinco lotes de 50 clics: mediana de 16 µs por acción flotante en esta
máquina, frente a 40 µs para el contador entero de otra plantilla; son cargas
distintas y no una comparación de velocidad de tipos. El paquete de referencia
subió 511 bytes gzip respecto del commit anterior (`53,539` a `54,050` bytes).
`cond` compila en handlers marcados: el corpus de 1,000 estados, un caso de
ausencia de rama verdadera y un caso de evaluación perezosa pasan en
Elixir/JavaScript. El botón «Minimum one» lo verifica en tres navegadores.
El paquete de referencia conservó `54,050` bytes gzip tras este cambio; el
helper de `cond` no se incluye cuando ninguna acción lo utiliza.
`case` compila patrones sin guarda de literales, listas, mapas parciales,
variables y `_`, con distinción entre `1` y `1.0`, y entre `-0.0` y `0.0`.
Dos acciones con 1,000
estados generados cada una, errores por falta de coincidencia, dos casos de
paridad de la app y un handler nativo en tres navegadores verifican el alcance.
Guardas, pins, tuplas y variables repetidas se rechazan antes de emitir JS.
El benchmark de paquete de referencia permaneció en `54,050` bytes gzip al
no usar `case` en esa app; el benchmark DOM de 1,000 filas y el de evento
Phoenix se ejecutaron de nuevo sin regresión funcional.
Los `defp` locales con varias cláusulas sin guarda compilan aunque se declaren
después del handler. Tres componentes de prueba verifican listas, mapas, `nil`,
varios argumentos, llamadas entre helpers y errores sin cláusula; la app demo
añade 2 casos de paridad y un flujo de navegador en Chromium, Firefox y WebKit.
Recursión, guardas y expansión excesiva se rechazan con ubicación de origen.
El paquete de referencia conservó `54,050` bytes gzip cuando no usa helpers;
los benchmarks de render, DOM y evento Phoenix se repitieron.
`|>` en expresiones compila hacia llamadas admitidas, incluidas funciones
locales: el corpus de 1,000 estados ahora cubre dos cadenas y el handler
`helper_step` del demo pasa paridad y navegador con una llamada por pipe.
El paquete de referencia siguió en `54,050` bytes gzip; se repitieron los
benchmarks de render, DOM y evento Phoenix.
`assign_new/3` con clave átomo y callback sin argumentos admite campos ausentes
en el snapshot inicial. Un valor presente, incluso `nil`, evita evaluar el
callback. El demo `/native-optional` y dos casos de paridad comprueban creación
y conservación; tres navegadores comprueban render inicial y convergencia.
La plantilla nativa ya admite atributos `class`, `title`, `aria-label` y
`value` con expresiones de asignaciones, y listas de clase con `&&` condicional.
También acepta `:for` nativo con `id={item.id}` como clave estable y conserva
la fila enfocada al reordenarla. Los componentes de función locales con props
explícitas y `~H` literal se expanden para el cliente; el demo usa uno para
el error de validación y otro para un botón con evento del padre. El slot
predeterminado funciona una vez con `render_slot(@inner_block)` y contenido
en el ámbito del llamador. Los demás casos sin ID estable quedan en el servidor;
slots con nombre y componentes remotos se rechazan con ubicación de origen y
permanecen en el servidor en esta versión.
Los eventos nativos ya admiten `phx-value-id={item.id}` y el demo añade y quita
filas con handlers `@client true`. Una acción que quita el botón pulsado se envía
al servidor mediante la raíz estable del componente.
El demo ahora edita una fila con un formulario plano `phx-change`/`phx-submit`
y un handler `Enum.map/2`, sin sintaxis de componentes nueva. El hook evita que
el segundo evento `change` genere una petición nativa duplicada con `_target`.
Los formularios con parámetros de mapa anidados hasta cuatro segmentos ya pasan
paridad y navegador; los arrays y controles especiales siguen pendientes.
`Map.take/2` ya acepta una lista literal de claves átomo; la paridad se comprueba
con estados generados. El [spike de mapas](docs/map-iteration-spike.md)
demostró que el orden observado al extraer claves o valores depende de la
representación del mapa. Se admiten las proyecciones bajo `length/1` o
`Enum.count/1`, y los nombres de claves si se convierten a texto y se ordenan
de forma explícita. Las proyecciones sin ordenar ni contar se rechazan con
ubicación de origen.
`String.contains?/2`, `String.trim/1` y `String.length/1` ya tienen paridad
en el corpus probado, incluidos espacios Unicode y grafemas complejos. La
segmentación de grafemas depende de `Intl.Segmenter` y de la versión Unicode del
navegador.
El spike `docs/downcase-spike.md` comparó todos los valores escalares Unicode:
1,488 cambian al bajar de caja y la conversión por carácter en JavaScript tuvo
cero diferencias con Elixir en este toolchain. `String.downcase/1` ya compila;
el corpus de 1,000 estados y el demo con sigma griega comprueban paridad y
convergencia en tres navegadores. El paquete de referencia, que no usa
`downcase`, midió `54,049` bytes gzip; se repitieron los benchmarks de render,
evento Phoenix y DOM.
El spike `docs/split-spike.md` fijó 22 caracteres de espacio para `split/1`,
la separación por grafemas cuando el patrón es vacío, la precedencia de
patrones solapados y las opciones `trim`/`parts`. `String.split/1,2,3` ya
compila en ese alcance; el corpus de 1,000 estados y el demo verifican
paridad. Los regex y las opciones dinámicas se rechazan con ubicación de
origen. La prueba de navegador pasó en Chromium, Firefox y WebKit. El paquete
de referencia permaneció en `54,049` bytes gzip; se repitieron los benchmarks
de render, evento Phoenix y DOM.
El spike `docs/replace-spike.md` fijó patrones solapados, reemplazo vacío por
grafemas, callback con iodata y la opción literal `global`. `String.replace/3,4`
pasó el corpus de 1,000 estados, casos de rechazo y el demo en Chromium,
Firefox y WebKit. `mix assets.build` y `mix assets.deploy` pasaron. El paquete
de referencia midió `54,050` bytes gzip, un byte más que la medición anterior;
se repitieron los benchmarks de render, evento Phoenix y DOM. Sigue `Map`/`List`.
`Enum.take/2`, `Enum.drop/2` y `Enum.uniq/1` también tienen paridad para listas
seguras. `Enum.find/2,3` ya tiene paridad con 1,000 estados y un handler nativo
que converge en tres navegadores. El paquete de referencia, que no usa esta
operación, mide `54,049` bytes gzip; los benchmarks de render, evento Phoenix
y DOM se ejecutaron de nuevo.
`Enum.reduce/2,3` compila con callback anónimo de dos argumentos. El corpus de
1,000 estados cubre acumuladores numéricos, `nil`, `false` y listas vacías;
`reduce/2` vacío falla en ambos runtimes. El demo concatena las etiquetas de
filas propias de la app y converge en Chromium, Firefox y WebKit.
El paquete de referencia, que tampoco usa `reduce`, conservó `54,049` bytes
gzip; se repitieron los benchmarks de render, evento Phoenix y DOM. La
mediana DOM de inversión de 1,000 filas fue 55.4 ms en linkedom; este
benchmark no mide `reduce` directamente.
El spike `docs/sort-by-spike.md` confirma el orden de términos para valores
seguros y la diferencia UTF-8/UTF-16. `Enum.sort_by/2` ya pasa 1,000 listas
mixtas y 302 listas numéricas con floats etiquetados; el demo verifica orden,
foco y convergencia en tres navegadores. En 25 inversiones y ordenamientos
locales de 1,000 filas, Chromium midió mediana de 10.9 ms y p95 de 18.3 ms:
el p95 supera el presupuesto de un frame. El bundle de referencia, que no usa
`sort_by`, midió `54,050` bytes gzip con LiveLift y `47,221` sin él.
`Enum.count/1,2` ya compila para listas; el corpus de 1,000 estados comprueba
longitud, listas vacías y predicados con verdad de Elixir. El demo cuenta filas
propias de la app. El paquete de referencia, que no usa `count`, conservó `54,050` bytes
gzip; se repitieron los benchmarks de render, evento Phoenix y DOM.
`Enum.join/1,2` compila para listas de valores convertibles según el subconjunto
publicado de `String.Chars`, con separador de string. El corpus de 1,000 estados
cubre `nil`, booleanos, enteros, Unicode y chardata; otro test cubre floats y
`-0.0`, y se rechazan mapas y puntos Unicode inválidos. El demo concatena
etiquetas con separador propio y converge en tres navegadores. El bundle de
referencia, que no usa `join`, conservó `54,050` bytes gzip; se repitieron los
benchmarks de render, evento Phoenix y DOM.
`Enum.flat_map/2` compila callbacks anónimos que devuelven listas. El corpus
de 1,000 estados prueba expansión, filtrado y lista vacía; los resultados
escalares se rechazan y la salida se limita a 10,000 elementos. El demo
expande etiquetas de filas propias de la app. El paquete de referencia, que no usa `flat_map`, midió
`54,049` bytes gzip; se repitieron los benchmarks de render, evento Phoenix y
DOM.
`Enum.with_index/2` con callback anónimo compila y pasa el corpus de 1,000
estados; el demo numera etiquetas sin cambiar la sintaxis de LiveView. Las
variantes que devuelven tuplas (`/1` y `/2` con offset) fallan al compilar con
una alternativa explícita porque el estado de LiveLift no admite tuplas. Con
esta decisión, el bloque `Enum` de la fase queda resuelto. El paquete de referencia,
que no usa `with_index`, midió `54,049` bytes gzip; se repitieron los benchmarks
de render, evento Phoenix y DOM.
`Map.merge/2` y `Map.delete/2` ya tienen paridad para mapas seguros.
`List.delete/2` borra la primera coincidencia exacta, incluso con números dentro
de mapas y listas. El corpus compara índices negativos, positivos y fuera de
rango en `List.insert_at/3`, `List.replace_at/3` y `List.delete_at/2`. El demo
usa estas operaciones para añadir, reemplazar y quitar filas. Las funciones
de listas que requieren tuplas se mantienen en el servidor.

Trampas de paridad a probar a propósito: `String.length` por grafemas (`Intl.Segmenter`),
orden de strings fuera del plano básico, `downcase` con Unicode, redondeo y formato de
decimales, representación de átomos como valores.

**Listo cuando:** tres casos de aceptación compilan sin escapes: todo optimista,
validación de formulario en vivo, lista ordenable.

**Tablero de cierre de la fase 2** (se sigue de arriba abajo):

| Bloque | Estado | Evidencia o salida requerida |
|---|---|---|
| Componentes locales con props y slot predeterminado | Verificado | Tests de compilación y formulario con slot en Chromium, Firefox y WebKit |
| Slots con nombre y componentes remotos | Alcance decidido | Rechazo accionable con origen; quedan en LiveView servidor |
| `class={[...]}` | Verificado | Comparación de render inicial y actualización para listas condicionales |
| `phx-debounce` | Verificado para input/textarea | HTML inicial, temporizador y `blur` en tres navegadores; otras formas se rechazan |
| Alcance de handlers | Verificado | Operaciones publicadas y formas rechazadas en la matriz de handlers |
| IR y normalización | Verificado | Corpus de paridad incluye pipes hacia `if` y ramas que no se deben evaluar. Los rechazos conservan archivo y línea |
| Tres casos completos | Verificado | Contador, formulario anidado y lista ordenable; detalles abajo |
| Regresión final de fase | Verificado | 120 tests de librería, 27 del runtime, 7 del demo, paridad y 126 pruebas en tres navegadores |

"Pendiente" no implica que toda forma vaya a implementarse. Un rechazo preciso
es una decisión de alcance válida para esta versión; la documentación debe
explicar qué queda en el servidor. Una forma implementada requiere semántica
publicada y prueba Elixir/JavaScript antes de cambiar su estado a "Verificado".

| Caso de aceptación | Estado | Evidencia que falta |
|---|---|---|
| Contador optimista con guardado del servidor | Verificado | Ninguna: demo y app Phoenix generada, con paridad y navegador |
| Validación de formulario en vivo con mapa anidado | Verificado | Ninguna: casos válidos e inválidos en Elixir/JS y Chromium, Firefox y WebKit |
| Lista ordenable con filas editables y foco estable | Verificado | Ninguna: `move_to_top` elige una fila, conserva foco e identidad en tres navegadores; paridad Elixir/JS |

El gate también requiere cerrar o rechazar explícitamente con ubicación de
origen los componentes de función, slots y las formas del compilador indicadas
arriba. Los checks de fases posteriores no cuentan para este cierre.

**Evidencia de cierre (commit de código `2d0a086`).** La suite de Playwright
ejecutó los tres casos de aceptación en Chromium, Firefox y WebKit. El arnés
compara el mismo corpus de 1,006 estados en Elixir, Node y los tres navegadores,
incluidos grafemas, mapas y listas, control de flujo y aritmética. La
comparación en memoria detectó un `-0` entero oculto por JSON y verificó su
corrección. El demo pasó `mix live_lift.test`, `mix assets.build` y
`mix assets.deploy`. La app Phoenix generada por
`sh test/integration/phoenix_consumer.sh` pasó su integración desde checkout
local al verificar la normalización del compilador.

`mix run bench/benchmark.exs`, `bench/phoenix_bundle.sh`,
`bench/phoenix_event.sh` y `cd bench && npm run dom` se ejecutaron de nuevo. El
paquete de referencia midió 47,351 bytes gzip con Phoenix y 54,179 con LiveLift.
La inversión de 1,000 filas en linkedom midió 57.8 ms de mediana y 68.1 ms p95.
El presupuesto de un frame se verifica en navegador real en la fase 4.

## Fase 3: Sincronización optimista (4 a 6 semanas, v0.5)

El [spike de orden de acciones](docs/action-order-spike.md) reprodujo pérdida
de una acción al entregar la secuencia 2 antes que la 1. La primera entrega
de esta fase debe distinguir una secuencia faltante de un duplicado y
reintentar sin ejecutar dos veces un handler.

- **Verificado:** El evento viaja por LiveView; el servidor ejecuta el mismo
  `handle_event` sobre **sus propios assigns**.
  [Contrato](docs/sync.md#follow-an-optimistic-click) ·
  [Prueba del handler](test/live_lift/component_test.exs).
- **Verificado:** Una corrección envía el snapshot autoritativo con revisión;
  el cliente reaplica en orden las acciones pendientes.
  [Contrato](docs/sync.md#follow-an-optimistic-click) ·
  [Pruebas del hook](assets/js/live_lift/client_hook.test.js).
- **Hecho:** Confirmación de secuencia contigua, detección de huecos y
  reintentos ordenados. El servidor no ejecuta duplicados y conserva la
  confirmación al recibir eventos LiveView sin secuencia. Chromium, Firefox y
  WebKit entregaron 2 antes de 1 por el WebSocket real, duplicaron la primera
  acción y verificaron dos incrementos en el servidor.
- **Hecho:** Reconexión con identidad por montaje. Se reintentan las acciones
  pendientes para la misma instancia conservando sus IDs. Un montaje nuevo
  conserva su snapshot y descarta acciones enviadas al anterior. Las acciones
  creadas sin conexión caducan a los 30 segundos y la cola se conserva mientras
  el hook siga montado.
- **Verificado:** Límites de tamaño de estado, listas y parámetros en ambos
  lados. [Contrato](docs/native-livecomponent.md#event-limits-and-reconciliation) ·
  [Pruebas de parámetros](docs/progress/7-event-parameter-boundaries.md).
- **Hecho:** `:reconnect_conflict` permite reproducir acciones nunca enviadas
  o descartarlas tras un montaje nuevo.

**Listo cuando:** pruebas caóticas (corte de red, reordenamiento, duplicados) con
Playwright y una propiedad de **convergencia**: en reposo, cliente y servidor tienen el
mismo estado.

**Evidencia de cierre (código hasta `dddcd98`).** Dos arneses con 1,000
semillas comprobaron respuestas reordenadas y duplicadas, y entrega alterada
en ambas direcciones con una solicitud perdida. Las secuencias usan acciones
que producen resultados distintos si se invierte su orden. Playwright
confirmó los huecos y duplicados en el WebSocket real y la reconexión con
acciones offline en Chromium, Firefox y WebKit. La reanudación de la misma
instancia se comprobó en Node, y los tres navegadores comprobaron que una
reconexión que monta otra instancia usa su snapshot. El almacenamiento entre
recargas de página se desarrolla en la fase 5.

Pasaron 122 pruebas Elixir, 31 del runtime, 7 del demo y 129 en navegador.
La paridad del demo y la compilación de assets también pasaron. Se repitieron
las cuatro mediciones del repositorio. El paquete Phoenix de referencia
midió 54,545 bytes gzip con LiveLift y 47,351 bytes sin LiveLift.

## Fase 4: Rendimiento (3 a 4 semanas, v0.6)

- **Hecho:** Los planes de dependencias conservan filas y subárboles cuando las
  rutas que leen se mantienen iguales. Los controles de formulario sin clave
  siguen pasando por su reconciliación de valor y selección.
- **Hecho:** El diff mueve filas con clave con un cursor entre hermanos y
  preserva identidad y foco. Las respuestas autoritativas se agrupan con
  `requestAnimationFrame`, con temporizador de respaldo. La predicción y
  recuperación de huecos siguen siendo inmediatas.
- **Hecho:** Carga diferida mediante `mix live_lift.compile --split`. El
  [spike de assets](docs/island-loading-spike.md) verificó los chunks
  digeridos. Los tres navegadores confirmaron la descarga por ruta, la
  interacción durante una espera y el error de descarga.
- **Verificado:** Benchmark del contador nativo en Chromium con 75 ms de
  latencia simulada, dos corridas y comandos reproducibles.
  [Método y resultados](docs/progress/6-event-telemetry.md#browser-measurement).

La omisión de renders sin cambios ya funciona para acciones y respuestas
autoritativas. Las filas con clave que dependen solo del elemento conservan su
DOM al cambiar de orden; un benchmark anterior del demo con 1,000 filas
midió 3.3 ms de mediana y 7.5 ms p95 en Chromium.
La lista nativa con formularios por fila midió 10.5 ms de mediana y 15.8 ms p95
en 25 inversiones locales de 1,000 filas en Chromium. Está cerca del presupuesto
de un frame; el benchmark reproduce el caso con `/native-list?rows=1000`.
El ordenamiento nativo de esas filas midió 10.9 ms de mediana y 18.3 ms p95
en 25 ciclos antes de las optimizaciones de esta fase.

El [spike de asignaciones del DOM](docs/keyed-row-render-spike.md) observó
1,020 elementos creados al invertir 1,000 filas. Las referencias a las filas
existentes redujeron ese total a 20 y mantuvieron la identidad del input.
En la misma máquina, el p95 de inversión bajó de 17.4 a 13.3 ms y el de
ordenamiento de 19.5 a 15.1 ms. La edición de una fila midió 2.5 ms de
mediana y 8.3 ms p95. Las filas ahora comparan las rutas de estado que leen.
Una corrección autoritativa con 1,000 filas conservó los inputs y creó
como máximo dos elementos de fila entre predicción y corrección en los
tres navegadores. La reutilización de subárboles fuera de listas redujo los
elementos creados en la inversión a dos. La medición aislada de 25 muestras
dio p95 de 13.5 ms para invertir, 17.7 ms para ordenar y 8.3 ms para editar.
La regresión completa pasó 132 pruebas en los tres navegadores.
El siguiente cambio sustituyó el acceso a la lista viva de hijos por un
cursor entre hermanos. En la corrida de 25 muestras, el p95 fue 13.1 ms al
invertir, 16.2 ms al ordenar y 7.3 ms al editar. Con la agrupación por frame,
la corrida nativa dio p95 de 12.9, 15.8 y 7.7 ms respectivamente. Pasaron
24 pruebas dirigidas a sincronización y correcciones en los tres navegadores.
El núcleo minificado antes de la carga diferida pesó 7,721 bytes gzip.

Presupuestos de partida (a afinar con mediciones): runtime núcleo por debajo de unos
8 KB gzip; actualizar 1,000 filas en menos de un frame.

**Evidencia de cierre (código hasta `086c74b`).** Pasaron 122 pruebas
Elixir, 33 de Node, 7 del demo, 39 casos de paridad y 141 pruebas en
Chromium, Firefox y WebKit. La prueba de carga pasó también sus nueve
casos contra la entrada digerida. La medición de 25 muestras en Chromium
con 1,000 filas dio 12.1 ms p95 al invertir, 14.9 ms al ordenar y 8.0 ms al
editar, con conservación del foco y de los inputs en el caso de edición.
El runtime minificado midió 8,119 bytes gzip, por debajo de 8 KiB. En el
demo, el paquete inicial bajó de 61,600 a 55,162 bytes gzip con la carga
por isla. El comando reproducible es `python3 bench/island_bundle.py`.

## Fase 5: Funciones con la sintaxis de siempre (3 a 4 semanas, v0.7)

### 5.1 Temporizadores

| Paso | Estado | Evidencia o prueba requerida |
|---|---|---|
| a. Spike de enrutamiento | Verificado | El [spike de enrutamiento](docs/timer-routing-spike.md) (`e3db6b1`) prueba que `Process.send_after(self(), ...)` llega al `handle_info/2` del LiveView padre. Para apuntar a un LiveComponent, Phoenix ofrece `send_update_after/3` |
| b. Reconciliación autoritativa de `update` | Verificado | `update/2` y `update_many/1` conservan la revisión inicial y avanzan al cambiar los datos de la isla (`3052a90`). Playwright verifica en los tres navegadores que un temporizador de Phoenix actualiza la isla y que la siguiente acción conserva su secuencia |
| c. Temporizador en el cliente de un LiveComponent | Verificado | `62ac763` ejecuta la predicción con el WebSocket retenido y verifica que una solicitud duplicada produce una sola actualización del servidor y un solo cambio visible |
| d. Temporizador en el cliente de un LiveView | Verificado | `f53e75e` prueba el enrutamiento al LiveView. `b17d99b` compila el `handle_info/2` y verifica su orden con acciones pendientes y la entrega duplicada del evento |
| e. Verificación de ciclo de vida | Verificado | `855e60e` cubre varios temporizadores, desmontaje y nueva instancia en los tres navegadores, y conserva temporizadores confirmados al reconectar a la misma instancia |

La prueba de c pasó en Chromium, Firefox y WebKit con assets digeridos
(`LIVE_LIFT_TEST_DEPLOY=1 npm run e2e -- --grep 'a (marked|server) timer'`,
desde `bench/`). El núcleo minificado midió 8,188 bytes gzip frente a
8,085 antes del cambio con el mismo comando. La cola del temporizador se
genera solo en los módulos que la usan. La paridad del arnés de acciones
comprueba el estado al programar el temporizador. La prueba de navegador
cubre el efecto diferido y la confirmación de Phoenix.

La prueba de d retiene los eventos que programan un temporizador y duplican
un contador. Partiendo de uno, el navegador muestra dos y después doce antes
de recibir una respuesta. Phoenix converge al mismo valor tras reenviar la
programación dos veces. Pasaron 15 casos dirigidos en los tres navegadores
con assets digeridos y 44 casos de paridad, incluidos los resultados de
`handle_info/2`. El mismo comando de tamaño dio 8,188 bytes gzip en el núcleo
y `python3 bench/island_bundle.py` dio 55,287 bytes gzip al inicio del demo
con carga por isla.

El cierre de 5.1 pasó 33 pruebas dirigidas con assets digeridos
(`LIVE_LIFT_TEST_DEPLOY=1 npm run e2e -- --grep 'timer|root events|offline clicks'`,
desde `bench/`). Pasaron 126 pruebas Elixir, 34 de Node, 8 del demo y 44 casos
de paridad. El arnés compara el estado al programar y el resultado de entrega
en ambas rutas. El núcleo quedó en 8,190 bytes gzip, frente a 8,188 antes del
cambio. La prueba de reconexión a la misma instancia usó un reloj controlado
y comprobó que no se emite una segunda solicitud de programación.

### 5.2 Validación con Ecto.Changeset

El [spike de formularios](docs/changeset-form-spike.md) comprobó siete casos
con Ecto y Phoenix. La primera proyección compila `.valid?` y
`Ecto.Changeset.get_field/2` tras `validate_required/3`,
`validate_length/3` y `validate_format/4`. El arnés
`elixir bench/changeset_parity.exs` compara 1,440 entradas con Ecto real.
`2b80b10` verifica además la proyección del valor mostrado, los errores con
su conteo y la lectura de campos usados. Los mismos 1,440 casos pasaron
en Chromium, Firefox y WebKit.
[Evidencia y límites de la proyección](docs/progress/5.2-changeset-form-projection.md).

`2a1d8aa` verificó el formulario nativo completo por WebSocket. El navegador
muestra el error antes de entregar el evento, luego converge con Ecto al
confirmar el resultado. Los tres navegadores comprobaron campos sin usar,
espacios en blanco, entradas válidas y envío del formulario. El núcleo
quedó en 8,182 bytes gzip.
[Evidencia de cierre](docs/progress/5.2-changeset-verification.md).

### 5.3 Comandos JS locales

El [spike](docs/liveview-js-spike.md) en `c2fb110` comprobó que el foco de un
nodo conservado sobrevive al parche y que una clase agregada por Phoenix
puede desaparecer al actualizar el nodo. `dcf9f1d` verifica `focus` y
`focus_first` con bindings nativos. El compilador conserva la codificación
de Phoenix y rechaza opciones calculadas, selectores globales y comandos
fuera de la lista inicial con E053.
[Evidencia del incremento](docs/progress/5.3-native-focus.md).

`d1ea0ae` verificó que las clases aplicadas por `add_class`, `remove_class`
y `toggle_class` sobreviven a parches sobre el mismo nodo. El [spike de
dispatch](docs/native-js-dispatch-spike.md) en `b21bcf9` verificó la
entrega de un evento local al JavaScript de la app. `4aadc46`
compila la forma admitida de `JS.dispatch`, con nombre literal de la app
y `bubbles: false`. El cierre pasó 195 pruebas de navegador, 15 con assets
digeridos, y el runtime compartido quedó en 8,179 bytes gzip.
[Evidencia de clases](docs/progress/5.3-native-classes.md) y
[evidencia de cierre](docs/progress/5.3-native-dispatch.md).

### 5.4 Persistencia local opcional

El [spike de almacenamiento](docs/session-storage-spike.md) verificó que
una recarga monta otra isla, que una pestaña con `opener` puede copiar
datos y que un parche puede sobrescribir un campo enlazado aunque
reutilice el nodo. La [decisión](docs/decisions/ADR-0005-session-storage-scope.md)
elige restaurar borradores de campos marcados y usar el envío normal de
LiveView.

`24fae86` verificó restauración tras recargar, conservación
durante parches, aislamiento de registros, caducidad, límites y envío
normal en Chromium, Firefox y WebKit. La regresión integral de la fase 5
pasó 225 pruebas y la corrida con assets digeridos pasó 42. El runtime
compartido quedó en 8,179 bytes gzip.
[Evidencia de cierre](docs/progress/5.4-draft-persistence.md).

## Fase 6: Migración y experiencia de desarrollo (puerta posterior a fase 5)

- **Verificado:** `mix live_lift.audit` informa qué handlers son candidatos
  al subconjunto cliente y explica los rechazos. `a4291f9` incorpora los
  temporizadores de LiveComponent y LiveView de 5.1. La app Phoenix de
  integración verificó el diagnóstico con un temporizador real de
  componente. [Evidencia de auditoría](docs/progress/6-audit-timers.md).
- **Verificado:** El span nativo de Phoenix mide frecuencia y duración
  antes y después de optar. `de4c741` verificó ese baseline y midió por separado
  el cambio del DOM y la confirmación, con muestras intercaladas y assets
  digeridos. [Evidencia de telemetría](docs/progress/6-event-telemetry.md).
- **Verificado:** `mix live_lift.test` compara tipos JSON y la entrega
  autoritativa de temporizadores. `f429316` verificó una app Phoenix nueva
  con LiveComponent y LiveView, casos de Unicode, `nil` y el límite de
  entero seguro, y fallos de CI por omitir un evento o un módulo.
  [Evidencia de paridad](docs/progress/6-migration-parity.md).
- **Verificado:** La [guía de migración en formato diff](docs/liveview-migration-diff.md)
  muestra la auditoría, el opt-in, la paridad y la reversión. `4959080`
  aplica el diff publicado en la app Phoenix de prueba y verifica el
  estado antes y después. [Evidencia de la guía](docs/progress/6-migration-diff.md).
- **Verificado:** `cd471f6` entrega diagnósticos con archivo, línea, causa,
  corrección y un [catálogo de errores](docs/errors/README.md). Una app Phoenix
  nueva comprobó que la auditoría y la compilación identifican la misma
  llamada rechazada. [Evidencia de diagnósticos](docs/progress/6-compiler-diagnostics.md).
- **Verificado:** `53337a6` añade un inspector de desarrollo para consultar
  predicciones, correcciones del servidor y estados anteriores. La suite
  verifica los tres navegadores y los assets desplegados coinciden byte
  por byte con el baseline. [Spike](docs/devtools-state-spike.md) y
  [evidencia](docs/progress/6-state-inspector.md).
- **Verificado:** `4a07695` integra los assets con Igniter 0.8.5 en una app
  Phoenix nueva usando un paquete Hex local desempaquetado. Verificó la
  vista previa, la conservación de tareas y comentarios, la idempotencia
  y el rechazo sin cambios parciales. [Spike](docs/igniter-install-spike.md)
  y [evidencia](docs/progress/6-igniter-install.md). La instalación con
  Igniter también pasó usando el [registro público de Hex](docs/progress/6-public-registry.md).
- **Verificado:** `2127494` añade tipos TypeScript y comprueba en el build
  que el runtime corresponde al código generado. [Spike](docs/asset-compatibility-spike.md)
  y [evidencia](docs/progress/6-versioned-assets.md).
- **Verificado en Hex:** La app consumidora resolvió `live_lift 0.1.0-rc.1`
  desde el registro público y pasó migración, paridad y los builds de assets.
  En Chromium, Firefox y WebKit, el runtime incluido mostró el cambio
  local antes de la confirmación y LiveView guardó el resultado.
  [Evidencia](docs/progress/6-public-registry.md).

## Fase 7: Seguridad y operación (4 semanas, v0.9)

Inventario de trabajo pendiente y evidencia que debe verificarse para cerrar la fase.

| Puerta abierta | Estado actual | Evidencia que falta |
|---|---|---|
| Cobertura HEEx | Corpus diferencial verificado para las formas enumeradas abajo | Delimitar y comprobar las formas restantes sin afirmar cobertura de HEEx arbitrario |
| Operabilidad con lector de pantalla | Teclado y axe verificados en tres navegadores | Sesión manual con tecnología asistiva y resultado registrado |
| Compatibilidad programada con LiveView `main` | Carril tras push y reproducción local verificados | Primera ejecución programada de GitHub Actions con revisión upstream registrada |
| Revisión de seguridad independiente | Modelo de amenazas, pruebas internas y paquete de revisión preparados | Informe de un revisor independiente sobre un candidato identificable y resolución de hallazgos |

Las comprobaciones locales posteriores se registran abajo sin cerrar estas
puertas por sí solas. [Criterios de 1.0](#criterios-para-10) se evalúan después
de la fase 7.

**Decisión del mantenedor, 2026-11-29:** primero cerrar el alcance técnico
previsto para 1.0 y las pruebas automatizadas. La sesión con lector de
pantalla, la revisión independiente, la ejecución programada alojada y los
pilotos en apps reales quedan pendientes de evidencia posterior. Este cambio
de secuencia no los convierte en pruebas aprobadas ni declara lista la versión
1.0.0. La fase 7 conserva sus puertas originales hasta registrar esa evidencia.

- **Verificado:** Modelo de amenazas y revisión interna de los dos usos de
  `innerHTML`. Chromium, Firefox y WebKit cargaron los módulos bajo una CSP
  sin `unsafe-eval` ni scripts inline. Pasaron las acciones locales, las
  confirmaciones optimistas y el guardado por LiveView.
  [Evidencia de CSP y del modelo de amenazas](docs/progress/7-script-csp.md).
- **Verificado:** Las tres claves de prototype pollution se rechazan en
  estado y parámetros, en Elixir y JavaScript. El compilador procesa 1.000
  expresiones con semilla fija, rechaza explícitamente las no admitidas y
  comprueba en Node la sintaxis de cada acción generada.
  [Modelo y alcance](docs/security.md#resource-and-prototype-pollution-limits) ·
  [Corpus](test/live_lift/compiler_fuzz_test.exs).
- **Verificado:** Los límites exactos de parámetros de eventos coinciden en
  servidor y hook: 64 campos, 65.536 bytes UTF-8 y cuatro niveles; ambos
  rechazan el siguiente valor antes de ejecutar la acción.
  [Pruebas y límites](docs/progress/7-event-parameter-boundaries.md).
- **Verificado localmente:** La revisión cruzada encontró que el hook aceptaba etiquetas
  de flotantes no canónicas y que el generador difería de Elixir cerca de
  2^53. La corrección pasa el corpus, los navegadores y una comprobación
  local con OTP 27; el hook medía 8.366 de los 10.000 bytes gzip autorizados.
  [Spike y evidencia](docs/float-wire-canonical-spike.md).
- **Verificado localmente:** El HTML inicial de Phoenix convierte CRLF y CR
  a LF al parsearse. Las actualizaciones del hook conservan ahora ese valor
  en atributos y texto, incluso cuando CR y LF pertenecen a bindings vecinos.
  Las pruebas de Chromium, Firefox y WebKit comparan el DOM y los parámetros
  de dos clics; `pre` y `textarea` mantienen cero diferencias en su corpus.
  El hook mide 8.585 de 10.000 bytes gzip.
  [Spike y regresión](docs/native-newline-parity-spike.md).
- **Verificado:** El hook conserva el valor de atributos estáticos que
  contienen entidades HTML ambiguas, incluido un enlace con `&copy=plain`,
  después del primer render en Chromium, Firefox y WebKit.
  [Spike y reproducción](docs/static-attribute-entity-spike.md).
- **Verificado:** Corpus HEEx nativo con 1,040 casos de paridad de DOM y
  128 casos rechazados comprobados por ambos parsers. Cubre condiciones,
  listas, componentes, slots, comandos JS, eventos y formularios.
  [Evidencia del corpus](docs/progress/7-heex-fuzzing.md).
- **Verificado:** 1,024 cambios de estado generados para plantillas que
  combinan listas anidadas y hermanas, slots, formularios y comandos.
  El DOM actualizado coincide con un render completo del mismo estado.
  [Evidencia de reconciliación](docs/progress/7-heex-fuzzing.md#composed-templates-and-state-transitions).
- **Verificado localmente:** Una prueba de navegador compara el HTML inicial
  de Phoenix y la primera actualización cliente de una sección `:if` con
  filas `:for` keyed y componente local con props y slot. Los tres navegadores
  conservan ambas filas, su identidad, foco y parámetros del evento.
  Otra regresión retrasa la carga del módulo, reordena el estado en LiveView
  y comprueba que la hidratación conserve las filas SSR y el foco.
  [Spike de hidratación](docs/native-hydration-composition-spike.md).
- **Verificado:** 640 comparaciones directas con el HTML que genera
  Phoenix para las mismas plantillas y estados, antes y después de
  actualizar el DOM desde LiveLift.
  [Evidencia de paridad con Phoenix](docs/progress/7-heex-fuzzing.md#comparison-with-phoenix-heex).
- **Verificado:** Ambos parsers compilan las mismas variantes de atributos
  y reportan archivo, línea y diagnóstico para los casos inválidos
  probados. [Evidencia de sintaxis](docs/progress/7-heex-fuzzing.md#attribute-syntax-and-diagnostics).
- **Verificado:** Ambos parsers produjeron el mismo árbol en las plantillas
  compilables del demo y del corpus público. De 2.807 plantillas públicas,
  158 compilaron en ambos. Alinear los nombres de props de componentes
  terminados en `?` o `!` redujo de 99 a 20 los rechazos con códigos distintos.
  Aplicar las reglas de bindings solo a elementos HTML redujo esa cifra a 11.
  Al compartir la gramática de atributos, los 2.649 rechazos restantes
  coincidieron en su primer código de diagnóstico.
  CI compara el demo con LiveView 1.2.0 y 1.2.15 y la auditoría semanal
  informa las diferencias del corpus público. [Spike y método](docs/template-parser-corpus-spike.md).
- **Verificado:** Ambos parsers ubican las declaraciones de documento
  y remiten al layout de Phoenix. Los comentarios HTML y las llaves
  literales pasan la comparación con el render de Phoenix.
  [Evidencia](docs/progress/7-heex-fuzzing.md#document-declarations-and-literal-markup).
- **Verificado:** Los bindings HEEx `:let` en llamadas de componentes y
  slots nombrados quedan fuera del subconjunto cliente. Ambos parsers
  devuelven `E062` con línea y una salida hacia el servidor para las tres
  formas comprobadas.
  [Cobertura y límite](docs/progress/7-heex-fuzzing.md#unsupported-let-bindings).
- **Verificado localmente:** Los elementos HTML de texto crudo o parseo
  especial (`xmp`, `noembed`, `noframes`, `plaintext`, `noscript`, `listing`,
  `template`) causaban diferencias entre el HTML inicial y el render cliente
  en los tres navegadores. Ambos parsers ahora los rechazan con `E064` y
  línea de origen. Un `title` HTML admite texto estático, pero rechaza
  bindings y nodos estructurales; el `title` SVG permanece disponible.
  La validación detecta HTML que expulsa al navegador del namespace SVG,
  incluso tras expandir componentes locales.
  [Spike y límite](docs/raw-text-html-spike.md).
- **Verificado:** Ambos parsers omiten los comentarios HEEx, incluso dentro
  de comentarios HTML, y ubican los cierres ausentes. El corpus diferencial
  compara 768 renders de Phoenix, incluidos los estados con comentarios.
  [Spike](docs/heex-comments-spike.md) y
  [evidencia](docs/progress/7-heex-fuzzing.md#server-side-heex-comments).
- **Verificado:** El corpus amplía la comparación a 1.152 renders de Phoenix
  y 304 variantes rechazadas con ambos parsers. Los cambios marcados de
  un `select` múltiple y los nombres anidados en controles con binding
  directo ya producen `E063`. [Evidencia](docs/progress/7-heex-fuzzing.md#direct-form-controls-and-component-boundaries).
- **Verificado:** La validación de formularios incluye los controles
  que aportan los componentes locales y sus slots. El diagnóstico ubica
  el formulario en su archivo de origen. El demo guarda un campo compuesto
  y recupera su borrador. [Spike y pruebas](docs/progress/7-heex-fuzzing.md#forms-after-component-expansion).
- **Verificado:** Los atributos HTML `type`, `name` y `multiple` de
  los controles se validan sin distinguir mayúsculas. Los eventos
  marcados requieren tipos de `input` escritos sin entidades HTML.
  [Spike y corpus](docs/progress/7-heex-fuzzing.md#html-control-attribute-casing).
- **Verificado:** Ambos parsers rechazan atributos HTML duplicados que
  solo difieren en mayúsculas, incluso si LiveLift genera uno de ellos.
  El corpus de rechazos cubre 512 casos por parser.
  [Spike y corpus](docs/progress/7-heex-fuzzing.md#duplicate-html-attributes).
- **Verificado:** Los casos de saltos de línea literales y dinámicos en
  `pre` y `textarea` coinciden en los tres navegadores al montar y al
  actualizar el estado. Las vistas afectadas incluyen su propio helper.
  [Spike reproducible](docs/preformatted-text-spike.md#dynamic-line-breaks).
- **Verificado:** Las expresiones nativas de clase conservan `class=""`
  para `nil`, `false` y `true`, igual que Phoenix. Las transiciones
  entre escalares y listas coinciden en los tres navegadores.
  [Prueba de paridad](docs/progress/7-heex-fuzzing.md#empty-native-class-attributes).
- **Verificado:** Las filas directas de una tabla conservan el `tbody`
  implícito de Phoenix al reordenar, vaciar y restaurar la lista. El
  editor conserva valor, foco y selección al mover su fila.
  [Spike y comprobaciones](docs/implicit-table-body-spike.md).
- **Verificado:** Los SVG en HEEx conservan sus nombres y atributos
  durante las actualizaciones. Los grupos mantienen su identidad al
  reordenarse por clave.
  [Spike y comprobaciones](docs/svg-dom-spike.md).
- **Verificado:** Las listas de opciones conservan la selección de Phoenix
  al insertar, retirar y reordenar opciones, incluso con valores duplicados.
  [Spike y comprobaciones](docs/select-option-parity-spike.md).
- **Verificado:** El `textarea` conserva valor editado, foco y selección
  cuando el valor por defecto sigue igual. Un cambio real del valor se
  aplica al control. [Pruebas de edición](docs/preformatted-text-spike.md#textarea-edits-and-state-transitions).
- **Verificado:** El wrapper emite duración y resultado por `:telemetry`.
  El navegador informa fallos de carga de vistas con un mensaje fijo y
  conserva los eventos de LiveView. Los conflictos de repetición también
  omiten la excepción original. [Evidencia](docs/progress/7-client-error-reporting.md).
- **Verificado:** El interruptor global y por componente devuelve las
  cargas nuevas a LiveView. En Chromium, Firefox y WebKit, las pestañas
  abiertas recargan al siguiente evento marcado y siguen respondiendo.
  [Evidencia del interruptor](docs/progress/7-emergency-switch.md).
- **Verificado:** El foco se conserva al reordenar filas y axe no detectó
  infracciones WCAG A/AA en la página principal del demo en Chromium,
  Firefox y WebKit. La revisión con lector de pantalla sigue pendiente.
  [Evidencia de accesibilidad](docs/progress/7-browser-operability.md).
- **Verificado:** Los recorridos por teclado pasan en los tres navegadores
  con assets de producción. El contador expone el conteo y el guardado
  como estados con nombre. Tras mover una fila, el foco y el orden de
  tabulación siguen su nueva posición.
  [Pruebas y revisión manual pendiente](docs/progress/7-browser-operability.md#keyboard-interaction).
- **Verificado:** Los mapas de origen del registro completo y de los
  chunks apuntan a la plantilla y al handler Elixir de cada acción
  nativa. [Evidencia de mapas de handlers](docs/progress/7-action-source-maps.md).
- **Verificado:** El rango LiveView 1.2.x conserva su prueba en 1.2.0, y
  la matriz ahora usa 1.2.15 como referencia actual. La app consumidora
  verifica migración, paridad y confirmación de LiveView en tres
  navegadores. Sobre el candidato local `0130fb9`, ambos pines pasaron
  182 pruebas con cada parser y 38 pruebas JS en Linux ARM64. Se
  actualizaron los lockfiles tras auditar con Hex.
  [Evidencia de compatibilidad](docs/progress/7-liveview-compatibility.md).
- **Verificado localmente:** La matriz con Elixir 1.18 y OTP 27 pasó
  en Linux ARM64 y en Linux x86-64 emulado para ambos pines de LiveView
  y ambos parsers.
  [Ejecución en x86-64](docs/progress/7-liveview-compatibility.md#linux-x86-64-compatibility).
- **Verificado en GitHub Actions tras un push:** El carril de LiveView `main`
  registró la revisión upstream y pasó ambos parsers y el spike de API.
  Una extracción local del commit `4025423` repitió los tres pasos contra
  la revisión upstream fijada y pasó 182 pruebas en cada parser.
  La primera ejecución programada sigue pendiente.
  [Carril semanal y resultados](docs/progress/7-liveview-compatibility.md#weekly-upstream-check).
- **Verificado:** La matriz publicada distingue los navegadores probados
  y las versiones con las APIs requeridas. Con LiveLift desactivado,
  Phoenix valida y guarda texto Unicode al simular ambas APIs ausentes.
  Los formularios aceptan el `_target` nativo también antes del montaje.
  [Spike y comprobaciones](docs/progress/7-browser-capabilities.md).
- **Verificado:** Una segunda app Phoenix integra LiveLift a mano con
  su propia fábrica de hooks y ruta de WebSocket. El instalador detecta
  la fábrica y deja intactos los tres archivos de integración.
  [Prueba de la app consumidora](docs/progress/7-custom-consumer.md).
- **Verificado localmente:** Una app Phoenix nueva instaló el paquete
  Hex local con Igniter, compiló y desplegó assets, predijo y confirmó
  eventos en Chromium, Firefox y WebKit, y volvió a LiveView al revertir
  la marca. [Comando y límites](docs/progress/7-package-consumer.md).
- **Verificado localmente:** El navegador rechaza sustitutos UTF-16 sin
  pareja antes de predecir o enviar eventos. Los validadores y compiladores
  rechazan claves con un salto de línea final y conservan emoji e
  identificadores ASCII válidos. La comprobación directa pasó en tres
  navegadores. [Reproducción y límites](docs/progress/7-unicode-boundary.md).
- **Medido:** El auditor revisó 1.562 cláusulas de 12 repositorios públicos
  fijados por commit. Detectó cero candidatas con el componente completo
  y 33 al aislar el handler. El corpus se puede repetir para medir la
  adopción potencial con los mismos proyectos.
  [Spike y resultados](docs/public-app-audit-spike.md).
- **Medido:** El prototipo de `assign/2` y variables locales elevó de 33
  a 90 las cláusulas que pasan el análisis del handler. La comprobación
  conjunta con las plantillas siguió en cero. Ambos parsers ahora
  identifican las expresiones EEx rechazadas y sugieren el equivalente HEEx.
  [Spike y evidencia](docs/public-handler-shapes-spike.md).
- **Verificado:** LiveLift usa el archivo `.html.heex` que Phoenix descubre
  junto a un LiveView o LiveComponent. El auditor y los mapas de origen
  apuntan al archivo original. El demo ejercita esta ruta con assets de
  producción en Chromium, Firefox y WebKit.
  [Spike y resultados](docs/colocated-heex-spike.md).
- **Verificado:** Un handler marcado puede conservar el `assign/2` nativo
  con un mapa o una lista de palabras clave literales. El navegador y
  LiveView coinciden cuando el lote introduce campos ausentes del estado
  inicial. [Spike, paridad y medición](docs/native-batch-assign-spike.md).
- **Verificado:** Las lecturas con corchetes devuelven `nil` para parámetros
  ausentes. `Map.get/2` exige un mapa y los patrones conservan sus claves
  requeridas. El demo comprueba la predicción con un evento que omite
  el parámetro. [Spike y paridad](docs/event-param-read-spike.md).
- **Verificado:** El auditor valida los componentes de función locales
  con las mismas reglas que la compilación, incluidos los componentes
  anidados y el slot por defecto. [Spike y resultados](docs/inline-template-audit-spike.md).
- **Verificado localmente:** La guía define el versionado y las
  deprecaciones. Una herramienta prepara el changelog para la versión de
  Mix y CI valida y muestra esas notas antes de publicar.
  [Evidencia de preparación](docs/progress/7-hex-release-policy.md).
- **Verificado:** `0.1.0-rc.2` pasó CI y Hex publicó el mismo archivo que
  GitHub Actions atestiguó. La verificación validó el hash, la firma, el
  workflow, la rama y el commit de origen.
  [Evidencia de firma](docs/progress/7-hex-release-policy.md#verified-public-release).
- **Verificado:** El caso de 100 componentes comprueba todos los valores y
  revisiones en Chromium, Firefox y WebKit. El benchmark de Chromium mide
  ambas variantes con cargas intercaladas y espera al montaje.
  [Evidencia y medición](docs/progress/7-browser-operability.md).
- **Verificado en Chromium:** Tras montar, reordenar y desmontar una
  lista de 1.000 filas dentro del mismo documento, quedaron liberadas
  las referencias muestreadas y el nodo desmontado tenía cero listeners.
  [Spike, umbrales y reproducción](docs/native-list-retention-spike.md).
- **Verificado:** La misma lista libera sus listeners al desmontarse
  en Chromium, Firefox y WebKit. Tras siete visitas en un documento,
  tampoco aumenta el número de elementos conectados en el contenido.
  [Comprobación en los tres navegadores](docs/native-list-retention-spike.md#cross-browser-teardown).
- **Verificado:** Atrás, adelante y recarga vuelven a montar desde el
  estado de la URL. Dos pestañas con la misma sesión conservan sus
  instancias y confirmaciones independientes.
  [Spike y pruebas de navegación](docs/root-liveview-navigation-spike.md).
- **Verificado:** Una actualización real de Phoenix PubSub modifica la
  base de una pestaña con una acción pendiente. LiveLift vuelve a aplicar
  la predicción sobre esa base y confirma una sola vez el evento duplicado.
  [Prueba entre pestañas](docs/pubsub-reconciliation-spike.md).
- **Verificado:** Al reconectar, LiveLift avisa cuando descarta acciones
  offline de más de 30 segundos y aplica las acciones recientes una sola
  vez. La prueba inspecciona las secuencias en Chromium, Firefox y WebKit.
  [Spike y prueba de caducidad](docs/offline-expiry-browser-spike.md).
- **Verificado:** Al reconectar con una instancia nueva, la política
  `:discard` revierte las predicciones offline y la siguiente acción
  conectada empieza en secuencia 1. La política predeterminada reenvía
  las acciones en el orden original.
  [Prueba de ambas políticas](docs/offline-expiry-browser-spike.md#configured-conflict-policy).
- **Verificado:** Un borrador de 4.096 unidades UTF‑16 se restaura hasta
  30 minutos después de la última edición. Al vencer, recargar muestra
  el valor de Phoenix y elimina el registro. Los tres navegadores también
  descartan formatos de almacenamiento desconocidos.
  [Evidencia de caducidad](docs/progress/5.4-draft-persistence.md#phase-7--expiry-and-record-format).
- **Verificado:** Con callbacks demorados en el navegador, los
  temporizadores de LiveView predicen una vez y convergen con Phoenix.
  Si Phoenix confirma primero, se cancela el callback local pendiente.
  [Spike de temporizadores en navegador](docs/browser-timer-delay-spike.md).
- **Verificado localmente:** El control que ejecuta CI mide el hook
  compartido con esbuild y gzip y falla al superar el límite autorizado
  de 10.000 bytes. [Evidencia y comando](docs/progress/7-runtime-budget.md).
- **Medido:** La revisión `b01165c` pasó los 11 benchmarks optativos con
  assets de producción. En cuatro corridas comparadas, las operaciones
  locales de 1.000 filas quedaron dentro de un frame en Chromium sin
  limitar la CPU. El p95 de edición conectada superó un frame al
  limitar la CPU a 4×.
  [Resultados y método](docs/progress/7-review-performance.md).
- **Medido:** Reutilizar el contexto de cada bucle y reducir asignaciones
  en la validación dejó el p95 de edición local de 1.000 filas en 13,5 y
  14,9 ms en dos corridas a 4×. La confirmación sigue dependiendo del
  procesamiento de la respuesta de LiveView.
  [Perfil y comparación](docs/state-validation-profile-spike.md#review-baseline-follow-up).
- **Medido:** Una edición conectada en el demo de 1.000 filas devuelve
  110.215 bytes de JSON con LiveLift y 157 con LiveView solo. El mismo
  estado aparece en la confirmación y como atributo escapado en el diff.
  [Medición de mensajes WebSocket](docs/row-edit-websocket-spike.md).
- **Medido:** Con compresión WebSocket negociada, la misma respuesta de
  1.000 filas ocupó entre 11.197 y 11.198 bytes en las medianas de dos
  corridas de LiveLift. LiveView solo ocupó 11 bytes a la mediana.
  En dos comparaciones a 4×, la compresión aumentó entre 18% y 22% el
  tiempo de CPU del servidor durante el perfil. La latencia local de
  confirmación no mostró una mejora consistente.
  [Bytes, CPU y latencia](docs/row-edit-websocket-spike.md#compression-cpu-and-latency).
- **Medido:** Con el enlace descendente local limitado a unos 461 kB/s,
  la confirmación de una edición en 1.000 filas bajó de una mediana de
  aproximadamente 282 ms sin compresión a 43 ms con compresión en dos
  pares de corridas. Son resultados del fixture, no de una red real.
  [Método y resultados](docs/row-edit-websocket-spike.md#bandwidth-limited-edits).
- **Verificado localmente:** El demo conserva los mapas del compilador
  para desarrollo y limpia los mapas de los assets públicos antes de
  que Phoenix genere el manifiesto de producción.
  [Evidencia](docs/progress/7-deployed-source-maps.md).
- **Verificado localmente (2026-12-11):** Endurecimiento de compilador/HEEx
  (mangling de palabras reservadas de JS en `@client`, claves reservadas
  `E055` en `assign/2,3`, `update/3` y `assign_new/3`, rechazos `E064` para
  `<math>`, etiquetas de documento, `<image>` HTML y elementos vacíos con
  hijos, `E063` para `phx-*` estáticos no soportados, `E061` para
  `data-live-lift-*`, `E062` para pattern matching sobre `assigns` en
  componentes locales y normalización de etiquetas HTML con mayúsculas y
  `<!doctype>` en ambos parsers) y fiabilidad/limpieza del runtime
  (recuperación al snapshot autoritativo si falla el replay pendiente en
  `applyAuthoritative`, guardas de `selectionStart`/`setSelectionRange` en
  tipos de `input` sin soporte y limpieza de listeners/observers de
  borradores y comandos de clase al desmontar). En macOS arm64 (Elixir
  1.20.2 / OTP 29, Node v26.5.0): `mix format --check-formatted` y
  `mix compile --warnings-as-errors` sin errores; 191 pruebas Mix con cada
  parser (`mix test` y `LIVE_LIFT_FORCE_TEMPLATE_FALLBACK=1 mix test`);
  44/44 pruebas del runtime (`assets`); 9 pruebas y 57 casos de paridad en
  10 módulos del demo; `assets.build` y `assets.deploy` del demo correctos;
  318 pruebas E2E aprobadas (36 benchmarks optativos omitidos, 0 fallos) y
  12 pruebas E2E con assets desplegados en Chromium, Firefox y WebKit;
  runtime compartido en 8.824 / 10.000 bytes gzip
  (`python3 bench/runtime_budget.py examples/demo/_build/esbuild-darwin-arm64`)
  y bundles del demo en 66.715 bytes eager / 56.114 bytes split en 10 chunks
  diferidos (`python3 bench/island_bundle.py`).
  [Presupuesto del runtime](docs/progress/7-runtime-budget.md) ·
  [Modelo de seguridad](docs/security.md).

- **Verificado localmente (2026-12-11, preparación local de `1.0.0`):**
  Correcciones de compilador/HEEx/runtime (conservación de lecturas originales
  de `socket.assigns` dentro de callbacks `update/3`, respeto de shadowing en
  patrones `fn` y `case` al reescribir parámetros de evento de mapa, rechazo
  `E064` de `<` literal en `<textarea>` estático y `<col>` directo en `<table>`
  en ambos parsers, y conservación de escritura en curso en `<input phx-debounce>`
  ante renders no relacionados) y optimizaciones de rendimiento (emisión con
  tree-shaking transitivo de `@helpers` por módulo y registro, reduciendo el
  módulo nativo mínimo `Counter` de 18.996 a 2.303 bytes, -87,9%; y búsqueda
  de reutilización DOM `:for` con clave acotada al contenedor padre). En macOS
  arm64 (Elixir 1.20.2 / OTP 29, Node v26.5.0): `mix test` aprobó 194 pruebas y
  `LIVE_LIFT_FORCE_TEMPLATE_FALLBACK=1 mix test` aprobó 194 pruebas; `assets`
  aprobó 46/46 pruebas; `examples/demo` aprobó 9 pruebas Mix y 57 casos de
  paridad en 10 módulos (`mix live_lift.test --cases test/live_lift_cases.json`);
  `bench` aprobó 318 pruebas E2E (36 benchmarks optativos omitidos, 0 fallos) en
  Chromium, Firefox y WebKit; `python3 bench/runtime_budget.py examples/demo/_build/esbuild-darwin-arm64`
  midió 8.877 / 10.000 bytes gzip y `python3 bench/island_bundle.py` midió
  66.766 bytes eager / 56.167 bytes split en 10 chunks diferidos.
  [Presupuesto del runtime](docs/progress/7-runtime-budget.md) ·
  [Baseline de API 1.0](docs/progress/1.0-api-baseline.md).

La revisión interna bloquea esquemas de URL codificados con entidades y
`xlink:href`; las pruebas cubren las tres claves de prototype pollution,
1,000 variantes generadas de `javascript:` y 1,000 expresiones de acción
generadas. El corpus HEEx prueba formas admitidas y rechazos seleccionados.
La cobertura de todas las formas HEEx y una revisión de seguridad externa
siguen pendientes.

La [guía de revisión independiente](docs/progress/7-independent-review.md)
fija `191b842` como referencia, documenta los límites de confianza y permite
recrear el paquete local para la revisión. Dos extracciones limpias
produjeron los mismos archivos fuente y Hex con SHA-256 verificado. Esta
referencia incorpora la cobertura de límites en parámetros de eventos, la
preservación de entidades en atributos estáticos, la validación canónica de
etiquetas float y forma del estado raíz, la paridad de saltos de línea y el
rechazo de modos de parseo HTML incompatibles y etiquetas que salen del
namespace SVG. La revisión independiente sigue pendiente.

## Criterios para 1.0

| Criterio existente | Estado | Evidencia para cerrarlo |
|---|---|---|
| API congelada durante al menos un ciclo de LiveView | Abierto; baseline de API y pruebas con versiones fijadas | Comparar la superficie pública y la compatibilidad tras el siguiente ciclo estable de LiveView |
| Cero diferencias en el arnés de paridad | Verificado localmente en la preparación de `1.0.0` (2026-12-11) | 194 pruebas Mix por parser, 46/46 pruebas JS, 57 casos de paridad del demo y 318 pruebas E2E en tres navegadores |
| Al menos dos aplicaciones reales en producción, no solo el demo | Dispensado por el mantenedor (2026-12-11) | Requisito dispensado explícitamente por el mantenedor para la preparación de `1.0.0` |
| Auditoría de seguridad externa o, como mínimo, revisión cruzada | No ejecutada localmente; revisiones internas y paquete de revisión preparados | Informe de auditoría externa por terceros sobre `1.0.0` y resolución de sus hallazgos |
| Documentación entendible en una o dos lecturas para quien conoce LiveView | Abierto; guía y reversión automatizada verificadas | Prueba de instalación y reversión por desarrolladores ajenos al proyecto, con problemas y correcciones registrados |

La [referencia de API para 1.0](docs/progress/1.0-api-baseline.md) fija el
commit que se puede revisar y el contrato documentado que se debe comparar
durante el ciclo de LiveView. Las suites verifican los puntos de entrada de
Elixir, Mix y JavaScript y los tipos publicados. El ciclo y los demás
criterios siguen abiertos.

La [medición inicial del ciclo](docs/progress/1.0-api-baseline.md#liveview-release-cycle-evidence)
registra la versión pública de LiveView y los resultados con ambos parsers
en `1.2.0` y `1.2.15`.

La [prueba de reversión](docs/progress/1.0-api-baseline.md#reversing-a-documented-opt-in)
aplica y deshace el diff de la guía en una app Phoenix nueva. El contador
vuelve al servidor y la segunda vista permanece habilitada.

La [guía de operación](docs/production-readiness.md#acceptance-for-10)
detalla la evidencia que falta registrar para cada criterio y para las dos
apps piloto. El [procedimiento del piloto](docs/production-readiness.md#pilot-evidence)
define qué medir en ambos modos y cómo registrar resultados y dudas de
instalación. Los dos despliegues siguen pendientes.
La [guía de publicación](docs/release.md) prepara y verifica
una candidata en Hex con la versión de Mix, las notas y los ejemplos de
instalación sincronizados. CI audita los lockfiles de la biblioteca y el demo.

## Fase 8: Escalera avanzada (post-1.0, opcional)

Decidir con datos de usuarios reales. Es un salto de costo, no un peldaño más.

- [ ] **Nivel 4:** router de cliente, contexto compartido, sub-vistas sin viaje al
  servidor, carga diferida.
- [ ] **Nivel 5:** página cliente-primero, datos locales (IndexedDB), cola offline,
  mucha más cobertura de Elixir. Evaluar antes si se puede reutilizar el transpilador de
  Hologram, o si conviene Elixir en WASM.
- [ ] Proponer al equipo de Phoenix las mejoras que solo se pueden hacer bien desde
  dentro (parser público de HEEx, frontera de DOM propia).

## Qué no hacer

- Traducir Elixir arbitrario (procesos, macros, protocolos, structs generales).
- Inventar sintaxis de plantilla que LiveView ya resuelve.
- Fusión automática de estado (CRDT) antes de que la sincronización básica sea estable.
- Fallback silencioso a servidor: usar aviso explícito o el interruptor de emergencia.

## Riesgos

| Riesgo | Mitigación |
|---|---|
| Los spikes fallan | Plan B con marca explícita en el template |
| El parser interno de LiveView cambia | Adaptador, CI contra `main`, tokenizador propio de respaldo |
| Deriva semántica entre runtimes | Arnés de propiedades y semántica formal |
| Un solo mantenedor | Decisiones documentadas, tests como especificación, contribuciones acotadas |
| Hologram avanza más rápido | Diferenciarse por integración con LiveView, no por cobertura de Elixir |
| Sin usuarios reales | Publicar casos concretos (todo optimista, validación compartida) y buscar dos o tres apps piloto |

## Métricas de seguimiento

- Diferencias en el arnés de paridad (objetivo: 0).
- Tamaño del runtime en KB gzip.
- Tiempo de actualización con 1,000 filas.
- Porcentaje de handlers de apps piloto que `mix live_lift.audit` marca como migrables.
- Número de aplicaciones en producción.
