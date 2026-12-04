# Fase 3 — Registro y flujo completo de salas públicas

Rama: `Phase-1.-Re-Born-(The-most-Update-branch)`.
**Estado: terminada en servidor y simulador (CI verde en `96645d0`: build, tests GUI y todos los escenarios, incluido `room_lifecycle`).** Pendiente solo lo que depende de Studio y de las fases 4–5.
 Todos los commits `phase3 N/N` son el mismo grupo de trabajo.

## Qué hay (servidor)
| Pieza | Qué hace |
|---|---|
| `RoomManager` (nuevo) | Une `PublicRoomRegistry` con `MatchSessionManager`: crear, unirse (jugador o espectador), salir, iniciar, listar. Solo los jugadores registrados de una sala pueden sentarse en su partida. Una partida terminada cierra su sala una sola vez; una sala en espera que se vacía se elimina; una sala activa sin jugadores se termina tras 20 s; los registros terminados caducan. Guarda roster y tema de cada sala. |
| `MatchSession` | Hook `onMatchFinished`; espectadores (`AddSpectator`, `RemoveSpectator`, `IsSpectator`): reciben el tráfico de su partida, sin plaza y sin entradas. |
| `LabServer` | Órdenes de control `roomList`, `roomCreate`, `roomJoin`, `roomLeave`, `roomStart` → respuestas `roomList` / `roomResult`. Los suscritos reciben la lista en cada cambio. Un `join` con id de sala se admite solo para jugadores de esa sala. Al salir del servidor se sale de la sala. Atributo del jugador `SimpleSoccerRoomId`. |
| Cliente | El `join` envía `SimpleSoccerRoomId` (nil = partida por defecto, como antes). |
| `sim/scenarios/room_lifecycle.luau` | Ciclo completo sobre sesiones reales, incluido límite de 4 salas, espectadores, traspaso de anfitrión, limpieza, fin de partida y roster por sala. |

## Reglas que se mantienen
- La partida por defecto (`main`) sigue siendo el destino de `Jugar` mientras no exista el navegador (Fase 4).
- El roster y tema de una sala viajan en su entrada de la lista, nunca en los atributos globales del lab.
- Los espectadores no pueden enviar entradas ni ocupar plaza.

## Qué NO está hecho (fases siguientes)
- Interfaz: navegador de salas, creación y sala de espera, botón de observar, previsualización (Fase 4).
- Cliente de espectador: pintar el partido sin plaza y sincronizar con el estado más reciente (Fase 5).
- Reconexión, reemplazo por bots al desconectarse, reintentos (Fase 5).
- Prueba real con varios clientes en Studio (Fase 8).
