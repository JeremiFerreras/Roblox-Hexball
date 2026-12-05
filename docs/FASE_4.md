# Fase 4 — Navegador de salas y sala de espera

> ✅ **CERRADA en simulador (4-dic-2026).** Criterio de salida cumplido ahí: del HUB a una sala real solo con
> botones. CI verde en `d25a38f` (17 escenarios, build y pruebas GUI) y capturas revisadas. La prueba en Roblox
> Studio con clientes reales sigue pendiente.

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

## Correcciones tras revisar las capturas (commits 25-28)
- La cancha y la página de equipos usan los colores de la sala (el cliente no aplicaba el tema).
- La fila de una sala en espera cuenta los equipos elegidos (mostraba "0 vs 0").
- Cabecera del HUB: CONFIGURACIÓN ya no se desborda sobre otras páginas, TIENDA no pisa la cartera y el panel del
  título cabe en móvil vertical.

## `bot_play` (commits 29-31)
El bot que acompaña a su compañero humano ante un balón suelto se quedaba en su línea de conducción. Ahora toma
una salida adelantada y abierta. El umbral de la prueba no se cambió.

## Estado de CI en `f571b5d`
Simulación: 16 de 16 escenarios en verde. Build y pruebas GUI en verde en el último cambio que los dispara.
`room_browser` pasa 49/49; una corrida anterior contó 50. El total varía porque algunas comprobaciones de
invariantes solo se registran si ocurre el evento (por ejemplo, un gol).

## Revisión de capturas del 4-dic (commit 34)
Revisadas las capturas posteriores a los commits 25-31. Dos retoques: la sala de espera explica que los colores se
votan al jugar y los botones `UNIRME` tienen margen en móvil vertical.

## Pendiente
- Prueba real en Roblox Studio con varios clientes: el simulador no la sustituye.
- Navegación con mando: sin revisar (Fase 8).
- Visto y fuera de esta fase: en móvil vertical el engranaje del partido pisa el reloj.
