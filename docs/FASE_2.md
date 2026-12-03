# Fase 2 — Sesiones de partido independientes

Rama de destino: `Phase-1.-Re-Born-(The-most-Update-branch)`.
**Estado: sin ejecutar.** Revisión de sintaxis hecha con Lua 5.4 (con adaptaciones para sintaxis Luau); no se han corrido ni
el build de Studio, ni las suites Luau, ni el simulador. Primero aplica, luego ejecuta `sim/run.py` y los tests.

## Qué cambia
| Archivo | Cambio |
|---|---|
| `MatchSession/init.luau` (nuevo) | Todo el estado de **una** partida (física, reglas, reloj, roster, bots, rendimiento, cola de red, audio, snapshots, debug) dentro de una fábrica. Código del partido movido desde `LabServer` sin cambiar su lógica. |
| `MatchSessionManager/init.luau` (nuevo) | Crea/destruye/avanza sesiones, sabe a qué sesión pertenece cada jugador, límite de sesiones (5 = partida por defecto + 4 salas) y `RegistryHooks()` con la forma que espera `PublicRoomRegistry`. |
| `LabServer/init.server.luau` | Queda con cartera, tienda y cableado. Crea la sesión `"main"` (la que usa el flujo actual del HUB) y enruta remotos por jugador. |
| `HaxballLab/instance.json` | Registra los dos módulos nuevos. |
| `sim/scenarios/two_sessions.luau` (nuevo) | Dos partidas a la vez: estados, rosters, relojes, balón, tráfico y cierre independientes; límite de sesiones; hooks del registro. |
| `tools/patch_sim_harness.py` (nuevo) | Parche de una sola vez para `sim/runtime/harness.luau` (ver abajo). |

## Cómo aplicarlo
1. Copia las carpetas `src/`, `sim/` y `tools/` encima del repo (sobrescribe `LabServer/init.server.luau` e `instance.json`).
2. `python3 tools/patch_sim_harness.py` (una vez). El harness guardaba solo el *último* partido enlazado y comparaba todos los
   clientes con un único historial; con dos sesiones daría fallos falsos. El parche no cambia nada si solo hay un partido.
3. `python3 sim/run.py` y las suites de `tests/luau`. Los 13 escenarios anteriores deben seguir pasando; `two_sessions` es nuevo.

## Reglas de aislamiento que quedan garantizadas por construcción
- Cada sesión tiene su propia tabla de estado (closure); no hay variables compartidas entre sesiones.
- Los mensajes de partido solo van a `participants` de esa sesión (`FireAllClients` solo se usa con diagnóstico activado y solo en `"main"`).
- Las entradas del cliente se enrutan por **quién es el remitente** (`manager:SessionOf(player)`), nunca por un dato que mande el cliente.
- Una petición `join` repetida nunca mueve a un jugador de sesión; un id de sala desconocido responde `"invalid"`.
- Un error dentro de una sesión se captura (`pcall`) y se avisa una vez; las demás siguen avanzando.
- Los ids de transacción de cartera de las sesiones que no son `"main"` incluyen el id de sesión.
- Los atributos globales del HUB (`RosterRed…`, `TeamColorTheme`) solo los escribe la sesión principal.

## Qué NO está hecho (fases siguientes)
- Conectar `PublicRoomRegistry` al manager con el flujo completo (Fase 3); los hooks ya existen pero no están enchufados.
- Espectadores y entrada tardía por sala (Fase 3/5), navegador y sala de espera (Fase 4).
- El cliente todavía no envía un id de sala: el cuarto argumento opcional de `Control("join", team, pref, roomId)` ya se acepta en el servidor.
- Roster/tema de salas distintas de `"main"` no se publican por atributos del lab; el tema va en el atributo del jugador `SimpleSoccerRoomTheme`.
- Pruebas reales con varios clientes en Studio.
