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

## Correcciones posteriores (commits 18-23)
- El simulador repartía atributos en orden de direcciones de memoria; ahora usa el orden de entrada y las corridas
  se repiten.
- Pedir la lista o la vista previa ya no se come una pulsación hecha justo después.
- Las filas sin cambios no se reconstruyen; botones más grandes y paneles ajustados a móvil.
- Al terminar una partida de sala, sus jugadores quedan libres de inmediato para crear o entrar en otra.

## Estado de CI en `c7a5a37`
Build correcto. Simulación: 14 de 15 escenarios en verde (`room_browser` 47/47). `bot_play` falla de forma
repetible: "AI does not constantly crowd its teammate", 58 % de las muestras a menos de 44 unidades (límite
50 %). Es comportamiento de la IA, fuera de esta fase; no se cambió ni la IA ni el umbral.

## Pendiente
- Arreglar `bot_play` (IA de apoyo).
- Revisar las capturas (`simulation-report`) y probar en Roblox Studio con varios clientes.
- Modo espectador a pantalla completa y reconexión: Fase 5.
- Navegación con mando: sin revisar (Fase 8).
