# Fase 4 — Navegador de salas y sala de espera

Rama: `Phase-1.-Re-Born-(The-most-Update-branch)`. Commits `phase4 …` (bases y fase). Cimientos: `FASE_4_BASES.md`.

## Qué hace
- `JUGAR` abre el navegador: salas reales (estado, aforo, anfitrión, equipos), crear sala pública y `VOLVER`.
- Sala de espera: 8 plazas en dos equipos, anfitrión marcado, cambiar de equipo, salir, y empezar (solo anfitrión).
  El servidor asigna el equipo menos lleno al entrar (`roomTeam` para cambiar, máximo 4 por lado).
- Al empezar, cada miembro entra a la cancha de su sala con el equipo elegido. Quien llega a una partida en
  curso elige equipo con el aforo de esa sala.
- Botón del ojo: **vista en vivo** pequeña (marcador, reloj, fase, jugadores y balón reales, 10 imágenes por
  segundo interpoladas). No ocupa plaza ni registra espectador (`roomWatch` / `roomPreview`).
- El nombre de la sala sale del nombre visible de Roblox. El servidor ignora texto libre del cliente: un campo de
  nombre necesita antes el filtro de texto de Roblox.

## Módulos
`RoomBrowserModel` (estado), `RoomBrowserNet` (órdenes), `RoomBrowserView`, `RoomWaitingView`,
`RoomPreviewView`; `MainMenu` los monta y `LabClient` entrega los mensajes.

## Pruebas
`tests/luau/run-room-browser-tests.luau` y el escenario `room_browser` (solo botones: crear, unirse, cambiar de
equipo, empezar, vista en vivo, entrada tardía, móvil vertical y horizontal). El resto de escenarios del motor
usan la partida por defecto abriendo su página de equipos directamente: ya no tiene botón.

## Pendiente
- Revisar las capturas (`simulation-report`) y probar en Roblox Studio con varios clientes.
- Modo espectador a pantalla completa y reconexión: Fase 5.
- Pruebas intermitentes en el simulador: `bot_play` (separación de la IA, umbral 50 %) falló en `54e9a60` y
  `e8a6613`; `full_4v4` (solape de jugadores) falló una vez en `29552ec`, y al relanzar ese mismo commit pasaron
  todos los escenarios. Causa sin confirmar; hipótesis: recorridos con `pairs` en `MatchBotAI`.

## Estado de CI
`29552ec`: build correcto; simulación en verde al segundo intento (ejecución 47253314281).
