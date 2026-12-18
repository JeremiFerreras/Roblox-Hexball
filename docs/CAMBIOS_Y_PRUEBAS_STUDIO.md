# Simple Soccer Game: cambios recientes y pruebas en Roblox Studio real

Documento vivo. Cada vez que se cambie algo, se añade una entrada en **Registro de cambios** y, si hace falta,
se amplía la lista de **Pruebas en Studio**. Rama: `Phase-1.-Re-Born-(The-most-Update-branch)`.

> Lo que dice el simulador no sustituye a Studio. El simulador ejecuta los scripts reales sobre servicios
> emulados y dibuja una aproximación de la interfaz; no renderiza Parts, avatares R15, cámara ni red reales.
> Todo lo de abajo marcado como "Studio" está **sin comprobar** hasta que alguien lo marque.

## 1. Registro de cambios

### 17-dic-2026 — Cartas de efectos de gol
- Los 14 efectos de gol (más el Clásico) ya se pueden conseguir. En el lobby, a un lado, hay una barra discreta: cada 4 partidas completas (desde el saque inicial) llega una carta gratis que se abre sola al volver al lobby.
- También se compra por 750 monedas desde esa barra. El sorteo lo hace el servidor, sin repetidos; probabilidades visibles (60 % común, 30 % raro, 10 % épico, repartidas entre lo que falta).
- Cobro y premio se guardan en la misma escritura de la billetera. Se puede equipar cualquiera o el Clásico.
- Cuando marcas, todos ven tu efecto equipado.
- **Probar en Studio:** prueba 70.

### 17-dic-2026 — Efectos de gol (base) y efecto clásico
- El balón entra en la red, se desvanece y sale un destello con anillos y chispas del color del equipo. Los jugadores se siguen moviendo durante la pausa de gol (sin patear ni tocar el balón) y luego viene el saque de siempre.
- Efectos nuevos: `GoalEffects.register` en `GoalEffects` (ver el comentario del módulo). Sin `ballFade`, el balón se queda visible.
- Más efectos, todavía no obtenibles en el juego: `blackhole`, `cartoon`, `ufo`, `ghost`, `bomb`, `fireworks`, `shatter`, `lightning`. Para probar uno, cambiar `GoalEffects.DEFAULT`.
- Pendiente: elegir efecto por jugador (el servidor tendría que enviar el id con el gol).
- **Probar en Studio:** marcar en ambos arcos, moverse durante la pausa con ping alto, y un gol con repetición.

### 17-dic-2026 — Carga fiable del avatar 3D del perfil
- El servidor valida el rig R15/R6 y reintenta hasta 3 veces si el servicio de avatares falla o devuelve un modelo incompleto.
- El cliente espera la marca de publicación y la replicación de todas las piezas y articulaciones antes de clonar; reintenta al llegar descendientes, con comprobación agrupada.
- El retrato 2D permanece hasta que el modelo 3D está realmente montado. Cerrar el perfil cancela las esperas y conexiones pendientes.
- El solver solo acepta cadenas de articulaciones conectadas desde HumanoidRootPart; ya no puede mostrar un avatar parcialmente replicado.
- **Probar en Studio:** prueba 67. El simulador no representa el render 3D ni la replicación real.

### 17-dic-2026 — Mapas rehechos y primeras partidas más rápidas
- Actividad y goles juntos, en el estilo del perfil, con reparto Defensa / Medio / Ataque. Los goles son puntos.
- Las primeras 8 partidas suben hasta 3 veces más (baja poco a poco hasta el ritmo normal).
- **Probar en Studio:** prueba 66.

### 17-dic-2026 — Perfil animado en una sola página
- El hexágono pasa a la página de Atributos; se abre desde el centro y se deforma de los valores anteriores a los nuevos, con líneas más finas.
- Cada categoría crece al pasar el cursor o el dedo (un toque la deja fijada) y resalta su punta del hexágono.
- Números y barras van del valor anterior al actual: lo ganado en verde, lo perdido en rojo.
- Texto sin mayúsculas sostenidas, negrita solo en nombre y números. Se quitó "Destacado".
- El avatar hace un gesto solo tras 8 s quieto.
- **Probar en Studio:** prueba 65.

### 17-dic-2026 — Repetición de gol más frecuente y mejor presentada
- Antes solo salía con goles muy buenos (puntaje 45 o más y mucha seguridad): en una partida normal casi nunca. Ahora sale con cualquier gol de grado «normal» para arriba (30 o más; 22 con finta o pared), hasta 8 por partido y con 15 s de separación. Los goles de caramelo, regalados y los autogoles siguen sin repetición.
- Nueva presentación: bordes oscuros, punto rojo de grabación que parpadea, «Gol de X» (y «Asistencia de Y») arriba con una línea del color del equipo, línea de progreso, marca «Cámara lenta» y un destello al empezar.
- Simulador: la comprobación de discos solapados ignora la pausa de gol (los discos están congelados), los escenarios `bot_idle` y `bot_zone` solo miden con el balón en juego y `prediction_safety` lee el pronóstico de los demás discos de `visual`, donde ahora está. El `FreeKick2D` tenía los mismos identificadores que `UserCommandConfig` (rompía el build del lugar): ahora son únicos.
- **Probar en Studio:** prueba 64.

### 16-dic-2026 — Tiro libre (sin detección de faltas todavía)
- **/tr** (solo admin): te da un tiro libre donde estás. Necesita el balón en juego (no durante el saque ni las pausas).
- El balón queda fijo; un rival al azar hace de barrera (nunca el más cercano a su arco) y solo se mueve de lado. Los demás no entran al círculo. El reloj se detiene.
- 5 segundos para cobrar; si no, el balón se libera. Se puede tirar directo.
- El cobrador no pierde fuerza por estar quieto y gana hasta un 50 % según la distancia al arco.
- A menos de 150 unidades del arco rival, el balón se coloca más atrás.
- Pendiente: la detección de faltas y la ventaja.
- **Probar en Studio:** prueba 59.

### 16-dic-2026 — Perfil de jugador (issue #12) y estadísticas visibles (issue #13)
- Botón **PERFIL** en el lobby (arriba a la derecha, bajo Configuración). En el disco de otro jugador, el primer toque lo resalta y el segundo abre su perfil.
- La ventana muestra nombre, usuario, país con bandera dibujada, gráfica hexagonal, barras con sus subestadísticas, mapa de actividad, mapa de goles y «Me gusta» (uno por jugador, sin retirarlo; el total solo lo ve el dueño).
- Estilo oscuro con cabecera morada; los mapas pintan zonas difuminadas (rejilla de 28×16), no puntos.
- Los mapas empiezan vacíos: se llenan con los partidos **terminados** desde este cambio. El mapa de goles marca desde dónde se pateó.
- El club (#11) aún no existe; la ventana ya lo muestra si el servidor lo envía. El resumen posterior al partido (#13) no cambia.
- Código: `ProfileData`, `ProfileService`, `LikeStore` (servidor), `ProfilePanel`, `CountryFlags` (cliente), remoto `Profile`. DataStores `SimpleSoccerProfiles_v1` y `SimpleSoccerLikes_v1`. Pruebas: `run-profile-tests.luau` y escenario `profile`.
- **Probar en Studio:** pruebas 55 a 58.

### 15-dic-2026 — Novedades dentro del juego (bloc de notas en Configuración)
- En la franja de arriba de **Configuración**, junto a la X, hay un botón con un bloc de notas dibujado. Abre la ventana **Novedades**: el historial del juego de la 0.21.4 hacia atrás, una tarjeta por versión (la actual abierta, las demás plegadas).
- El texto vive en `ChangelogData` (una lista, la versión más nueva primero). Para una versión nueva: añadir un bloque arriba y cambiar `current`. Solo letras con tilde y signos básicos, nada de emojis.
- Atrás del mando cierra primero las Novedades y luego Configuración. Cerrar Configuración con las Novedades abiertas no es posible por debajo: la ventana nueva la cubre.
- Código: `ChangelogPanel` (ventana), `ChangelogData` (texto), `UiIcons.notepad`, `SettingsPanel:openChangelog`. Escenario del simulador: `changelog` (escritorio y celular horizontal).
- **Probar en Studio:** pruebas 53 y 54.

### 8-dic-2026 — Fluidez en cancha (fluidez 1/4 a 4/4)
- Antes, tras subir el ping o tras un tirón del servidor, la imagen se quedaba sin colchón y avanzaba a golpes hasta el siguiente saque. Ahora el reloj se recupera solo.
- Banco (12 semillas), fotogramas congelados antes → después: jitter 60 ms con 3 % de pérdida 0,69 → 0,04 %; ping 40 → 120 ms 1,30 → 0,25 %; tirones de 300 ms 4,96 → 3,76 % (el propio tirón no se puede ocultar).
- Coste: unos 5 ms más de retraso con red buena y 17 a 20 ms más con red mala.
- **Probar en Studio:** pruebas 50 a 52.

### 7 dic 2026 · Hub 3D: transición suave y cosas que hacer
- Cámara: al empezar a caminar ya no salta; vuela en ~1.3 s desde el plano de la plaza hasta detrás del avatar y entonces entrega el control. Al volver de una partida entra en ~0.9 s.
- Nuevas actividades (todas con gemelo en el lado opuesto): torres de escalada con trofeo y confeti (CELEBRAR), fuente central, quioscos, rayuela, carteles de consejos y dianas en las porterías; globos, destellos y gotas animados en cliente. `HubGeometryVersion` = 5.


### 7-dic-2026 — Auditoría de los cambios de la otra sesión y unificación de ramas
- Revisados (a mano, sin ejecutar Luau aquí) los 10 commits de carga perezosa (tienda, ajustes, renderer 2D, salas, visibilidad del avatar, estado legado del servidor) y los de Re-Born (buffer de 3 ticks, empuje visual del disco local, código muerto). No se encontró ningún fallo funcional: toda referencia a los elementos diferidos está protegida, el renderer perezoso se crea detrás de la cortina de transición, y el empuje visual no se acumula (se recalcula desde la pose predicha en cada fotograma).
- Se unieron Re-Born y AI-workspace-simulation en un solo commit. Encontrado y corregido en el simulador: `StarterGui` estaba definido dos veces (la definición estricta tapaba a la permisiva) y `class("StarterGui")` estaba registrada dos veces; en `hub_world` se prefirió la prueba de AI (escenografía v4) a una lista de nombres a mano.
- Tres suites de Luau (`run-physics-core-collision-tests`, `run-room-browser-tests`, `run-private-room-tests`) existían pero ningún workflow las ejecutaba; ahora corren en CI y pasan.
- Pendiente de medir en Studio (no se puede aquí): la primera apertura de la tienda construye unas 1.300 instancias de golpe; si se nota un tirón en móvil, construirla en un momento ocioso tras el arranque.

### 6-dic-2026 — Lobby de vuelta y limpieza (lobby 9/N)
- El botón **LOBBY** vuelve al Hub (abajo a la izquierda, junto a GESTOS) y abre la sala de espera compartida con balón de práctica y placas de equipo. VOLVER regresa al Hub.
- El intermedio entre partidas vuelve a ser una visita a esa sala, con el tablero MVP y la cuenta atrás; al terminar, todos regresan al Hub como antes.
- Se borró la pantalla de inicio vieja y la demo de jugadas del inicio (unas 240 líneas de `MainMenu`). La demo (y su física sellada) sigue solo en la tienda.
- No se borraron las carpetas de `src/` con solo `instance.json`: son los servicios y remotos del lugar y `tools/place.py` los necesita.
- **Probar en Studio:** pulsar LOBBY y pisar una placa; terminar un partido y ver la sala con el MVP; que VOLVER no deje la cámara o los controles raros en móvil.

### 6-dic-2026 — Optimización del lobby (lobby 8/N)
- La plaza pasó de 603 piezas a 413 (381 visibles): un banco y un respaldo por fila de grada en vez de uno por asiento, menos árboles, menos juntas del suelo y menos segmentos en el círculo central. Se ve igual (comparado con el dibujo previo).
- Solo las piezas grandes y macizas proyectan sombra (antes todas): se bajó de unas 600 a menos de 140. Es lo que más cuesta al dibujar.
- Pruebas nuevas en `hub_world`: tope de piezas y de sombras, y que ninguna pieza fina proyecte sombra.
- Ya estaba bien: el 3D se apaga durante partidos, la animación del lobby solo corre en el inicio y el contador de jugadores se actualiza una vez por segundo.
- Falta medir en Studio: abrir Stats (Shift+F2 o Ctrl+Shift+F2) en el lobby y mirar los FPS y los «Draw Calls».

### 6-dic-2026 — Revisión visual del reporte 6 (lobby 7/N)
- Revisadas las 65 capturas del simulador (inicio, salas, equipos, sala privada, tienda, partido, móviles).
- Corregido: en un móvil vertical (360 px) el engranaje del partido tapaba el reloj; ahora va en la esquina derecha cuando la pantalla es estrecha (con prueba en `score_feed`).
- Corregido: al volver al inicio el título se deslizaba desde fuera de la pantalla y se veía cortado («IMPLE SOCCER»); ahora el deslizamiento es de 14 px.
- Sin arreglar, anotado: durante la pantalla de carga se transparenta el inicio (título doble); en vertical el partido sale muy pequeño (el juego en móvil es horizontal).

### 5-dic-2026 — Lobby nuevo y pantalla de inicio (lobby 1/N y 2/N)
- El HUB de anillos y arcos se sustituye por una plaza de estadio: cancha rayada con porterías, gradas roja y azul, marcador «SIMPLE SOCCER», balón gigante giratorio, torres de luz, bancos, árboles y colinas. El suelo que colisiona es el que se ve; muros bajos y una barrera invisible evitan caerse. El modelo es `Persistent` para que llegue entero con streaming.
- Los 28 puntos de aparición están en dos filas en la entrada, mirando a la cancha.
- Detrás del menú hay una cámara de presentación; al dar el primer paso pasa a la cámara normal de Roblox, y vuelve al regresar de una partida.
- Inicio (lobby 4/N): sin tarjeta ni pistas de texto. Título libre arriba a la izquierda, un botón JUGAR verde grande abajo al centro que «respira», y debajo «N jugadores en línea» (se actualiza solo). VOLVER A TU PARTIDO y los avisos suben encima del botón. La cámara de presentación mira de frente a la cancha.
- Comprobado con el simulador y con un dibujo aproximado fuera de Roblox. Falta verlo en Studio (pruebas 12 a 16). Con vistas de Studio como «Wireframe Rendering» o «Show Decomposition Geometry» activas, el lobby se ve mal aunque el juego esté bien.

### 5-dic-2026 — Suelo del HUB 3D (hub 1/N)
- Visto en Studio: el HUB salía sin suelo y con los caminos convertidos en puntitos. Causa: se creaban como esferas aplastadas y Roblox mantiene redonda una esfera (`Part` con `Shape = Ball`). Ahora las terrazas, los caminos y el suelo que colisiona son discos (cilindros).
- Los colores al azar y los contornos de la captura no salen del código: son vistas de depuración de Studio. Apagarlas en **File → Studio Settings → Physics** (Show Decomposition Geometry y las opciones «Are … Shown»).
- El simulador no dibuja Parts: falta confirmarlo en Studio (pruebas 12 y 14).

### 5-dic-2026 — Iconos dibujados, sin emojis (icons 1/N y 2/N)
- Se quitaron los emojis y símbolos de texto (💵 🛒 ● ⚽ ↗ ↔ ✣ ◉ ◆ ✦), que algunas fuentes de Roblox muestran como cuadros vacíos.
- Ahora son iconos dibujados con marcos redondeados (módulo `UiIcons`): sin imágenes que descargar ni fuentes de emoji, unos 2 a 4 marcos cada uno. Moneda junto a la billetera (menú, tienda, lobby), bolsa en el botón TIENDA, punto verde en «jugadores en línea», y en los avisos de premios: balón (gol), balón tachado (autogol), flechas (pases y asistencias), rombos (intercepción, recuperación, corte, parada) y círculo con «!» (pérdidas).
- Ajustes tras el informe 5: la bolsa parecía un candado, ahora es una tiendita (toldo, mostrador, puerta); la moneda y el punto verde van pegados al texto, no al borde; en el botón TIENDA del menú (estrecho, con la tecla Z) el icono, el texto y la tecla se reducen para no pisarse; en los avisos de premio hay más aire entre icono y nombre.
- Iconos más parecidos a los emojis originales (sin el cuadro blanco): billete verde (💵) en las billeteras, carrito (🛒) en TIENDA, balón de fútbol clásico (⚽) para gol, flecha ↗ para pases y doble flecha ↔ para cambio de orientación.
- **Probar en Studio:** menú, tienda y lobby sin cuadros vacíos; el billete no tapa el importe; la bolsa y la palabra TIENDA caben en el botón (también en móvil); marcar un gol y revisar el icono del aviso de premio. Si algún icono sale desalineado o muy pequeño, mándame captura.

### 5-dic-2026 — Salas administradas por el servidor (rooms 1/N a 5/N)
- Diseño acordado: Sala 1 y Sala 2 las crea el servidor y nunca se apagan (partida siempre en marcha, sin anfitrión). Sala 3 y 4 se abren solas cuando todas las salas abiertas llegan a 6 jugadores y se cierran cuando quedan vacías. Si termina una partida de Sala 1 o 2, el servidor abre otra al instante.
- Los jugadores ya no crean salas públicas (el botón desaparece; se muestra «Crear o unirse a una privada»). La lista muestra todas las salas juntas, sin categorías.
- Código: `createManaged` (PublicRoomRegistry), `EnsureManaged` (RoomManager), escenario `managed_rooms`.
- **Privadas en la lista (private list 1/N a 4/N):** al crear una privada aparece en la lista de todos los servidores con candado («CONTRASEÑA», «SOLO AMIGOS» o «AMIGOS + CONTRASEÑA»; las de solo amigos se ven aunque no seas amigo, pero el servidor rechaza la entrada). Con contraseña, al pulsar abre la pantalla de código con el código ya escrito; sin contraseña (solo amigos) el servidor comprueba la amistad y te lleva. Ya dentro, estás en la espera de esa sala; cuando el anfitrión empieza la partida, la línea desaparece de la lista (la sala privada sigue jugándose). Si un servidor privado se cae, su línea expira sola en unos 45 s.
- Técnica: índice compartido `SimpleSoccerPrivateIndex` (MemoryStore, mapa ordenado); cada servidor público lo lee cada 8 s, y el servidor privado vuelve a publicar su línea cada 15 s. Solo se puede probar de verdad en el juego publicado (Studio no comparte MemoryStore entre servidores teletransportados).

### 5-dic-2026 — Pasada de GUI y orientación en móvil
| Commit | Cambio | Dónde |
|---|---|---|
| `bf594b8` | El móvil juega **solo en horizontal** (`LandscapeSensor`) también en el menú; antes el menú dejaba girar | `StarterGui` (ScreenOrientation = LandscapeSensor) y `LabClient` |
| `45e335a` | En pantallas bajas (móvil apaisado) el **reloj del partido** va al lado del marcador y no encima de la cancha | `LabClient` |
| `dfa171e` | En pantallas bajas los botones del Hub (Volver a tu partida, Jugar) **siguen al panel** en vez de quedar pegados abajo | `MainMenu` |
| `0e52e69` | La sala de espera respira en móvil: el texto de ayuda ya no toca los botones | `RoomWaitingView` |
| nuevo | El mensaje "No hay salas abiertas" queda centrado en la lista (antes quedaba arriba a la izquierda) | `RoomBrowserView` |
| nuevo | En la tienda, el nombre de una fila ya no se mete bajo el botón de precio al pasar el cursor | `ShopPanel` |

### 5-dic-2026 — Fase 7 (economía y tienda)
- Precios en monedas 400 a 9,999 (22 cosméticos) y pases de Robux (25 a 149 R$) en `ShopCatalog`.
- La tienda vende cada cosmético también con Robux y comprueba compras anteriores; el servidor entrega solo si el pase es del jugador.
- Se quitó la pestaña PODERES: el juego no tiene poderes.
- Ver `docs/FASE_7.md` y `docs/ROBUX_PRODUCTOS.md`.

### Fases 1 a 6
Ver `docs/FASE_2.md` a `docs/FASE_6.md`. Estado: terminadas en código y simulador.

## 2. Cómo preparar Studio
1. Abre el place construido desde la rama (artefacto `Build Roblox Studio place`, o `tools/place.py` desde `src/`).
2. **Game Settings → Security → Enable Studio Access to API Services** (necesario para DataStore).
3. Para varios clientes: pestaña **Test → Clients and Servers → Local Server**, 2 a 4 jugadores. Para probar 28 jugadores usa servidores publicados.
4. Para móvil: **Test → Device**, elige un teléfono (por ejemplo iPhone 14 apaisado, y uno de 360 px de ancho) y prueba también con un tablet.
5. Lo que **no** funciona en Studio y exige juego publicado: teletransporte a servidores reservados (salas privadas), pases de juego reales (compra de Robux), DataStore de producción, `FriendService` real.

## 3. Pruebas en Studio

Marca cada fila: ✅ bien / ❌ falla (anota qué pasó) / ➖ no probado.

### 3.1 Orientación y GUI en móvil (esta pasada)
| # | Prueba | Resultado esperado | Estado |
|---|---|---|---|
| 1 | Abrir el juego en un teléfono (Test → Device) sosteniéndolo vertical | La pantalla queda horizontal; no hay layout vertical estirado | ➖ |
| 2 | Girar el teléfono estando en el menú, en el navegador de salas, en la sala de espera y en el partido | Solo cambia entre las dos horizontales; nunca vertical | ➖ |
| 3 | Menú del Hub en 844×390 | Panel de marca arriba a la izquierda; Jugar justo debajo, sin hueco enorme; tienda/ajustes no se cortan | ➖ |
| 4 | Con la oferta "Volver a tu partida" visible | Aparece encima de Jugar, sin solaparse | ➖ |
| 5 | Partido en 844×390 | Reloj a la derecha del marcador; no tapa jugadores ni balón al inicio de cancha | ➖ |
| 6 | Partido en un teléfono estrecho (por ejemplo 640×360) | Marcador y reloj legibles; si no cabe al lado, el reloj vuelve debajo | ➖ |
| 7 | Sala de espera en móvil | Los 8 puestos, "IR AL ROJO/AZUL", el texto de ayuda y SALIR/EMPEZAR no se pisan | ➖ |
| 8 | Sala privada en móvil | Dos columnas (Crear y Entrar con código) caben sin scroll | ➖ |
| 9 | Tienda en móvil | La ventana se escala y cabe; la lista y el botón "COMPRAR CON ROBUX" son pulsables | ➖ |
| 10 | Zonas seguras (notch, barra inferior) | Nada importante queda bajo el notch; joystick y TIRO a distancia cómoda del borde | ➖ |
| 11a | Navegador de salas vacío | El mensaje está centrado en la lista | ➖ |
| 11b | Tienda: pasar el cursor/tocar una fila con nombre largo (Diadema deportiva, Gorrito de Navidad) | El nombre se recorta con "…" antes del botón de precio; nunca se pisan | ➖ |
| 11 | Escritorio: ventana grande y ventana estrecha | El reloj vuelve bajo el marcador; el menú no cambia respecto a antes | ➖ |

### 3.2 HUB y avatares (fases 0 y 1)
| # | Prueba | Resultado esperado | Estado |
|---|---|---|---|
| 12 | Entrar al juego | La plaza se ve completa y con cielo (cancha, gradas, marcador con texto, torres, árboles), encuadrada a la derecha de la tarjeta de inicio | ➖ |
| 13 | Avatar | Es R15 y usa el paquete de animación elegido por el usuario | ➖ |
| 14 | Moverse por la plaza | Al primer paso la cámara sigue al avatar; no se atraviesan gradas, bancos ni muros y no se puede salir de la plaza | ➖ |
| 15 | Entrar y salir de una partida | El avatar se oculta e inmoviliza al entrar y reaparece al volver | ➖ |
| 16 | Morir/reaparecer (respawn) en el HUB | El menú y el HUD siguen presentes | ➖ |
| 17 | Servidor publicado con 28 jugadores | Cada uno tiene su plaza de aparición; el 29 no entra | ➖ |

### 3.3 Salas y sesiones (fases 2 a 4)
| # | Prueba | Resultado esperado | Estado |
|---|---|---|---|
| 18 | Entrar al juego con 1 cliente | Hay «Sala 1» y «Sala 2» ya creadas por el servidor, sin botón de crear sala pública | ➖ |
| 18b | Llenar Sala 1 y 2 hasta 6 jugadores cada una (con bots de prueba o varios clientes) | Aparece «Sala 3»; con ella también llena, «Sala 4» | ➖ |
| 18c | Vaciar Sala 3 y 4 | Desaparecen unos 20 s después; Sala 1 y 2 siguen | ➖ |
| 18e | Con 2 cuentas: A crea una privada con contraseña; B abre la lista de salas | A aparece con candado «CONTRASEÑA» en ≤ 10 s | ➖ |
| 18f | B pulsa JUGAR en esa fila, escribe la contraseña | B viaja a la espera de esa sala; contraseña mala → «Contraseña incorrecta» | ➖ |
| 18g | A empieza la partida | La fila desaparece de la lista de B en ≤ 10 s | ➖ |
| 18h | Privada «solo amigos»: un no-amigo la ve con candado y pulsa | Mensaje «solo para amigos»; un amigo entra | ➖ |
| 18d | Terminar una partida de Sala 1 | El servidor abre otra «Sala 1» enseguida | ➖ |
| 19 | Dos partidas a la vez | Marcadores, relojes y bots independientes; nadie recibe estado de la otra sala | ➖ |
| 20 | Una sala no admite un noveno jugador | Mensaje claro | ➖ |
| 21 | Solo el anfitrión empieza; anfitrión se va antes de empezar | La propiedad pasa a otro o la sala vacía se cierra | ➖ |
| 22 | Anfitrión se va con la partida en marcha | La partida sigue | ➖ |
| 23 | Navegador de salas | Lista en vivo, vista previa real, ojo para observar | ➖ |

### 3.4 Espectador y reconexión (fase 5)
| # | Prueba | Resultado esperado | Estado |
|---|---|---|---|
| 24 | Observar una partida activa | Ve marcador, reloj, jugadores y balón en vivo; no puede mover ni chutar | ➖ |
| 25 | Un jugador cierra el juego en pleno partido | Un bot cubre su plaza y la partida sigue | ➖ |
| 26 | Vuelve antes de 60 s (mismo servidor y otro servidor) | Ve "Volver a tu partida" y recupera plaza | ➖ |
| 27 | Vuelve pasados 60 s o con la plaza ocupada | No recupera la plaza; entra a otra libre o como espectador | ➖ |
| 28 | Fin de partida con espectadores | Reciben el resultado y salen limpiamente | ➖ |

### 3.5 Salas privadas (fase 6) — solo en juego publicado
| # | Prueba | Resultado esperado | Estado |
|---|---|---|---|
| 29 | Crear sala privada con contraseña | No aparece en el navegador público; el código se muestra al crear | ➖ |
| 30 | Entrar con código y contraseña buenos / malos | Bien: entra; mal: rechazo claro desde el servidor | ➖ |
| 31 | "Solo amigos" con un amigo y con un no amigo | El amigo entra, el otro no | ➖ |
| 32 | Nombre de sala con texto que Roblox filtra | Se muestra filtrado a los demás | ➖ |
| 33 | Fallo de teletransporte (cortar red) | Mensaje de error; el usuario no queda bloqueado | ➖ |

### 3.6 Tienda, monedas y Robux (fase 7) — Robux solo en juego publicado
| # | Prueba | Resultado esperado | Estado |
|---|---|---|---|
| 34 | Comprar un cosmético con monedas | Se descuenta su precio exacto, se equipa, se ve en el disco y en la vista previa | ➖ |
| 35 | Comprar dos veces seguidas / pulsar rápido | Un solo cobro | ➖ |
| 36 | Comprar sin saldo | Rechazo, saldo intacto | ➖ |
| 37 | Salir y volver | Saldo y cosmético guardados | ➖ |
| 38 | Cerrar el juego durante una compra | No se pierde ni se duplica nada | ➖ |
| 39 | Compra con Robux de un cosmético barato (25 R$) | Se entrega solo ese cosmético, sin monedas extra | ➖ |
| 40 | Cancelar la ventana de compra de Robux | No se entrega nada | ➖ |
| 41 | Comprar con Robux algo que ya tienes | No cobra o no duplica | ➖ |
| 42 | "Revisar compras" en otra sesión (otro servidor) | Los pases del jugador se reconocen y entregan una vez | ➖ |
| 43 | Los 22 ids de pase | Cada cosmético apunta a su pase; el de Orejas de gato es el `2109678510` | ➖ |
| 44 | Pestañas de la tienda | Solo Cosméticos y Game Pass; no hay PODERES | ➖ |
| 45 | DataStore real caído (simular desactivando API Services) | El juego sigue; saldo en sesión; aviso en el log, sin errores rojos | ➖ |

### 3.7 Rendimiento y mando (fase 8)
| # | Prueba | Resultado esperado | Estado |
|---|---|---|---|
| 46 | Partido 4v4 en móvil de gama media | Fluido, cerca de 60 FPS, sin saltos en jugadores ni balón | ➖ |
| 47 | Dos partidas a la vez más HUB lleno | Sin picos de red ni de CPU del servidor | ➖ |
| 48 | Mando (Xbox/PlayStation) | Navegar menús, hover en Jugar, mover y chutar | ➖ |
| 49 | Latencia alta (Studio: Network → Incoming Replication Lag) | La predicción corrige sin tirones | ➖ |

### 3.8 Fluidez en cancha
| # | Prueba | Resultado esperado | Estado |
|---|---|---|---|
| 50 | Partido con 2 clientes y Incoming Replication Lag de 0,1 s | Discos y balón avanzan de forma continua | ➖ |
| 51 | Cambiar el lag a mitad de jugada (0 → 0,1 → 0) | Se recupera en un par de segundos, sin quedarse a golpes | ➖ |
| 52 | Con diagnósticos activos, mirar «underflows» y «saltos» | Los underflows no suben sin parar con la red estable | ➖ |
| 53 | Abrir Configuración y pulsar el bloc de notas de la franja (junto a la X); en PC y en celular horizontal | Se abre «Novedades» encima; la tarjeta 0.21.4 abierta, las demás plegadas; el texto cabe y se lee | ➖ |
| 54 | En «Novedades»: desplegar una versión vieja, bajar con la rueda o el dedo, cerrar con X; con mando, B | La tarjeta se abre sin superponerse a las demás; X y B cierran solo las Novedades y Configuración sigue abierta | ➖ |

### 3.9 Perfil de jugador
| # | Prueba | Resultado esperado | Estado |
|---|---|---|---|
| 55 | Pulsar PERFIL en PC, celular horizontal y con mando | Se abre el perfil propio a pantalla completa; X y B lo cierran | ➖ |
| 56 | Con 2 clientes, tocar dos veces el disco del otro (con el joystick activo en celular) | Primer toque: contorno y aviso; segundo: su perfil; el joystick no estorba | ➖ |
| 57 | Dar «Me gusta», salir y volver (juego publicado) | Sigue marcado y el dueño ve el total | ➖ |
| 58 | Terminar un partido con un gol (juego publicado) y revisar el perfil | País correcto, estadísticas actualizadas, mapa de actividad y marca del gol | ➖ |
| 59 | Con bots (`/v4`), balón en juego, escribir `/tr` lejos y cerca del arco; cobrar, y en otro dejar pasar 5 s | Aparece el círculo y la barrera; nadie más entra; el tiro lejano sale más fuerte; a los 5 s el juego sigue | ➖ |
| 60 | Abrir PERFIL en el juego publicado (PC y celular horizontal) | Pantalla completa; aparece tu avatar en 3D con su ropa y accesorios; hace un gesto | ➖ |
| 61 | Dejar que pasen varios gestos tocando el personaje; arrastrarlo (dedo, mouse, stick derecho) | Los brazos y piernas no se separan del cuerpo, los pies pisan el césped y gira | ➖ |
| 62 | Probar con un avatar con ropa en capas, pelo largo y accesorios grandes | Nada queda flotando ni fuera de la vista | ➖ |
| 63 | Terminar un partido y abrir el perfil | Cada estadística que cambió muestra su +/- | ➖ |
| 64 | Jugar un partido normal con bots y marcar varios goles de jugada (no solo remates perfectos) | Salen repeticiones en varios goles, no en todos; barras, nombre del goleador, punto rojo, línea de progreso y «Cámara lenta» se ven bien y no tapan la jugada; Saltar funciona | ➖ |
| 65 | Abrir el perfil tras un partido; pasar el cursor y tocar categorías; probar en teléfono | El hexágono se abre y se deforma, la categoría crece sin cortarse y las demás se apagan | ➖ |
| 66 | Cuenta nueva: jugar 3 partidas y abrir Perfil y Mapas | Subidas grandes al inicio; los dos mapas se animan al abrir la pestaña | ➖ |
| 67 | Tras entrar al servidor, abrir PERFIL por primera vez y no cerrarlo ni reabrirlo; repetir con dos clientes en Studio | El retrato 2D permanece mientras replica el avatar; el 3D aparece solo al completar el rig, sin tener que cerrar y abrir de nuevo; cerrar mientras carga y reabrir no muestra un avatar viejo | ➖ |
| 68 | Abrir PERFIL y observar varios gestos en PC; repetir con FPS variables y arrastrar el avatar mientras se anima | Conserva las mismas poses, giros, balón y duración; las transiciones no se frenan artificialmente en cada punto y el avatar se actualiza antes de cada cuadro, sin predicción ni saltos | ➖ |
| 69 | Abrir el perfil propio y el de otro jugador, en PC y móvil horizontal | El distintivo OVR queda debajo del país y a la izquierda de Partidos; el rombo y la flecha verde animan al entrar; cerrar el perfil detiene el pulso | ➖ |
| 70 | Con 750 monedas pulsar la barra de cartas y abrir una; equipar; marcar un gol; jugar 4 partidas completas | La carta gira y enseña el efecto; el gol lo muestra a todos; la cuarta partida da carta gratis al volver al lobby | ➖ |
| 71 | Como admin escribir /goalfx; pulsar el botón de la mochila junto a la lista de salas; abrir ambas pestañas; en la tienda abrir "Efectos de gol", comprar carta y equipar | /goalfx abre una carta con la animación; el inventario (fondo blanco, icono de mochila) lista efectos y cosméticos y permite equipar; la pestaña de la tienda compra y equipa | ➖ |

## 4. Cómo reportar un fallo
Número de prueba, dispositivo o tamaño (por ejemplo "iPhone 14 apaisado"), qué se esperaba, qué pasó y, si se puede, una captura del Output de Studio.

## Optimización: auditoría de teletransportes y lentitud (2026-12-06)

- Corregido: el rastro de la pelota guardaba cachés como campos de un Frame (lanza error en Roblox); ahora vive en `trailCache`.
- Optimizado: la IA de bots ya no simula 48 pasos del motor cuando la pelota está quieta.
- Revisado sin hallar defecto: servidor y predicción usan la misma configuración de substeps continuos; los efectos del HUB se destruyen al entrar a partida; el coste de servidor medido en el simulador es < 0,4 ms por frame.
- Pendiente de medir en Studio/servidor real: FPS, ping y Stats (Network → Data Ping, Heartbeat) durante un partido con bots.

## Revisión de física y errores en partida (2026-12-07)

- Prueba de estrés nueva (`tests/luau/run-physics-stress-tests.luau`, corre en CI): 30 000 ticks de juego aleatorio con 8 jugadores sobre el mismo mundo del servidor y la predicción. Resultado: sin NaN, la pelota nunca avanza más de 6,4 unidades por tick, penetración máxima entre jugadores 0,82, ningún disco sale de la cancha, dos corridas idénticas no divergen y un mundo restaurado como lo hace el cliente sigue al servidor sin diferencia. El motor de física, por sí solo, no muestra defectos.
- Interpolación de la pelota: colchón de 3 ticks (antes 2) para que un paquete tardío a 30 Hz no congele el dibujo.
- Superposición visual: el disco local se dibuja adelantado y los remotos con retraso; ahora el dibujo local se separa de los que toca (solo visual).
- Simulador y pruebas puestos al día con los cambios de otras sesiones (LoadCharacterAsync, StarterGui, equipamiento dinámico del Hub, sala de intermedio).
- Pendiente de Studio: capturas de Ctrl+Shift+F5/F7 (FPS, ping, Heartbeat) durante un partido con jugadores reales.


## Fluidez de animaciones del perfil 3D (2026-12-17)

- Las poses y sus tiempos originales se mantienen. La interpolación por segmento usa una curva cúbica monotónica con tangentes precalculadas al cargar el módulo; conserva cada keyframe, mantiene velocidad continua entre puntos cuando el movimiento sigue en la misma dirección y evita overshoot.
- El avatar actualiza sus CFrames en `RunService.PreRender`, sincronizado con el render de la vista 3D; no extrapola ni predice estados futuros.
- El cálculo del contacto con el césped usa la proyección exacta de los tres semiejes de cada caja orientada sobre el eje Y, equivalente a evaluar sus ocho esquinas, y solo recorre los pies detectados al leer el rig.
- CI añade comprobaciones de keyframes exactos, continuidad de velocidad y ausencia de overshoot. Pendiente: prueba visual 68 en Roblox Studio.


## Distintivo OVR del perfil (2026-12-17)

- Insignia compacta más cercana a la referencia de FC: rombo oscuro de doble capa, contorno metálico fino, número blanco dominante cruzando el centro y pequeño chevrón verde en el vértice superior. Sin placa rectangular ni halo cuadrado.
- La insignia entra con un rebote de escala corto; el número cuenta hasta el OVR y el chevrón aparece con un pulso muy leve. El rombo permanece fijo; el pulso se cancela al cerrar.
- Cálculo provisional, independiente de los datos guardados: 90% promedio ponderado (Movilidad 18%, Disparo 18%, Pase 17%, Regate 17%, Defensa 15%, Físico 15%) + 10% promedio de las tres estadísticas más bajas. El cálculo dinámico futuro puede reemplazar esta función sin rediseñar el badge ni migrar DataStore.
- Pendiente: prueba visual 69 en Roblox Studio, especialmente resolución compacta y móvil.
