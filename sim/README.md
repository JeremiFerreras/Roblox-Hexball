# Simulador

Ejecuta **el juego real** (los scripts de `src/`, sin reescribirlos) en la línea de comandos de Luau:
un servidor y varios clientes, cada uno con su propio árbol de instancias, a 60 Hz virtuales.

```bash
python3 sim/run.py                 # todos los escenarios; informe en build/sim/report/
python3 sim/run.py physics         # uno
python3 sim/run.py --luau /ruta/a/luau --no-render
```

Requisitos: `luau` 0.748; para las imágenes, Pillow, `ffmpeg` y (opcional) la fuente Montserrat.

## Qué es real y qué es emulado

| Real (código del juego) | Emulado (`sim/runtime`) | Fuera del alcance |
|---|---|---|
| Física, reglas, partido, intermedio | Instancias, señales diferidas, `task`, atributos | Rendimiento en el motor de Roblox |
| Red: códec, entradas, predicción, búfer | Remotos con latencia, fluctuación y pérdida | Protocolo y ancho de banda reales |
| HUD del HUB 3D, menú y partido 2D | Árbol Parts/Models, R15 emulado y movimiento por frame | Render 3D real, iluminación, físicas del motor y apariencia R15 final |
| Lógica de audio | Carga, duración y fin de cada `Sound` | Cómo suena |
| Controles táctiles y de teclado | Pulsaciones y dedos de jugadores automáticos | Dispositivos reales, mando |

Es una aproximación fiel de la API que usa el juego, no el motor. Algo que pasa aquí puede fallar en
Studio; la prueba final sigue siendo en Studio.

Detalles que conviene saber:

- Los bytes de red son una estimación del contenido de cada mensaje.
- El tiempo de CPU se mide en Luau fuera de Roblox: sirve para comparar entre commits, no como dato del juego.
- Las capturas dibujan solo la interfaz 2D con Pillow (Montserrat en lugar de Gotham). El HUB 3D se
  comprueba estructuralmente; el simulador no renderiza Parts ni la apariencia real de avatares R15.
- `Random` es repetible pero no es el generador de Roblox; `math.random` usa el de Luau.
- Los jugadores automáticos son sencillos: sirven para mover el partido, no para juzgar la jugabilidad.

## Informe

En `build/sim/report/`: `report.md`, capturas, videos y gráficas. Además:

- `resumen.csv`, `comprobaciones.csv`, `medidas.csv`, `trafico.csv`: se importan en Google Sheets o Excel.
- `*-hoja.png`: una imagen por video con un fotograma por segundo y su tiempo.

## Qué comprueba

- Física en cada tick: valores finitos, discos dentro del estadio, velocidades plausibles, sin solapes.
- Reglas: goles que cruzan la línea, marcador coherente, pausas, intermedio y reinicio.
- Red: el estado que decodifica cada cliente es idéntico al del servidor en ese tick; nada que Roblox
  descartaría (tablas mixtas, mensajes no fiables de más de 1000 bytes, avalanchas).
- Interfaz: botones visibles y pulsables, marcador igual al estado, elementos visibles sin tamaño.
- Fluidez, sobre lo que dibuja cada cliente en partido: fotogramas congelados (≤ 0,5 %), saltos (≤ 0,2 %),
  retraso p95 (≤ 70 ms) y distancia p95 entre el balón dibujado y el del servidor (≤ 0,5). Un escenario con peor
  red declara sus límites en `options().smoothness`. Con menos de 300 fotogramas solo se mide.
- Estados de red de 258 bytes como máximo.
- Scripts: ningún error, ningún `warn`, ningún `WaitForChild` colgado.
- API: cada propiedad escrita y cada `Enum` usado existen en Roblox (`validate_api.py`, en CI).

Una **comprobación** que falla pone el workflow en rojo. Un **hallazgo** (`sim:finding`, elementos sin
tamaño) se lista en el informe sin fallar.

## Escenarios (`sim/scenarios/`)

| Nombre | Qué recorre |
|---|---|
| `smoke` | Carga, menú, configuración, HUB, JUGAR, selección de equipo y un 1 contra 1 |
| `hub_world` | Curvas y simetría, 28 spawns, R15 emulado y movimiento suave |
| `managed_rooms` | Sala 1-2 fijas del servidor, Sala 3-4 por demanda, reposición al terminar |
| `public_rooms` | Límite de salas, plazas, espectadores, anfitrión, entrada tardía y cierre |
| `two_sessions` | Fase 2: dos partidas a la vez sin compartir estado, roster, reloj, balón ni tráfico |
| `room_lifecycle` | Fase 3: `RoomManager` sobre sesiones reales (crear, unirse, espectar, iniciar, sentarse, salir, límite de 4 salas, limpieza, fin de partida) |
| `room_browser` | Fase 4: navegador, crear, sala de espera, cambiar de equipo, empezar, entrada tardía y móvil, solo con botones |
| `reconnect` | Fase 5: desconexión en pleno partido, cobertura con bot, plaza guardada 60 s, vuelta desde el HUB y caducidad |
| `robux_passes` | Fase 7: pases de Robux solo para cosméticos (propiedad comprobada en el servidor), desconexión en plena compra, fallos del Marketplace y del DataStore, gasto en otro servidor |
| `private_rooms` | Fase 6: crear sala privada, entrar con código (solo amigos y contraseña) y servidor reservado (teletransporte y MemoryStore emulados) |
| `match_cycle` | Dos partidos completos con reglas acortadas, intermedio y reinicio |
| `full_4v4` | 8 jugadores, espectador, equipo lleno, relevo; video |
| `bot_balance` | 1v0, movimiento, equilibrio automático, reemplazo humano y retirada de bots |
| `bot_play` | Partido simulado para medir movilidad, separación de compañeros y participación en el balón |
| `bot_squad` | 1v3 con dos bots, apoyo a un humano, separación, persecución del balón y contactos físicos |
| `bot_admin_commands` | permisos de chat y comandos `/v4`, `/v4 a` y `/v4 b` para completar equipos |
| `bad_network` | 120 ms ± 60 ms por sentido y 8 % de pérdida |
| `mobile` | Pantalla vertical y horizontal, joystick y botón de tiro |
| `network_changes` | El ping sube y baja y el servidor da dos tirones de 300 ms; el menú no recibe estados |
| `physics` | Velocidad, aceleración, frenado, tiro, gol y rebote, con gráficas |

## Escribir un escenario

```lua
local Scenario = { title = "Mi prueba" }

-- Opcional: red, semilla o cambios de texto en bundle.sources antes de arrancar.
function Scenario.options(bundle)
	return { network = { delay = 80, jitter = 20, loss = 0.02 }, seed = 7 }
end

function Scenario.run(sim)
	local ana = sim:addPlayer("Ana", { viewport = { 1280, 720 }, touch = false })
	sim:join(ana, "red", "play")          -- o "lobby"
	ana.bot = true                        -- o sim:keyboardDrive / sim:touchDrive
	sim:run(10)                           -- segundos virtuales
	sim:screenshot(ana, "partido")
	sim:record("jugada", ana, 5, 15)      -- video: segundos, fps
	sim:check("mi comprobación", sim.stats.kicks > 0, "detalle si falla")
	sim:metric("physics", "algo", 1.5, "u")
end

return Scenario
```

`sim.match.state` es el estado autoritativo del servidor (para preparar situaciones y medir);
`cliente.state` es lo que ese cliente ha decodificado; `sim:tap(cliente, "NombreDelBotón")` pulsa un botón
solo si está visible y nada lo tapa.

## Archivos

`bundle.py` empaqueta `src/` · `runtime/harness.luau` bucle y comprobaciones · `runtime/world.luau`
un entorno por servidor o cliente · `runtime/{classes,instance,datatypes,layout,services,network,
scheduler}.luau` la API emulada · `render.py` dibujo · `report.py` informe · `validate_api.py`.
El código de `runtime/` evita sintaxis exclusiva de Luau para poder revisarlo también con Lua 5.3.
