# Fase 4 — Interfaz del navegador y sala de espera: BASES (no es la fase completa)

Rama: `Phase-1.-Re-Born-(The-most-Update-branch)`. Los commits `phase4 base N/N` son el mismo grupo.

## Regla de estilo
La interfaz de salas debe parecerse a la GUI actual del menú (`MainMenu`), no inventar otro lenguaje:
- Paleta: la misma `MainMenu.Palette` (verdes suaves del campo, texto crema, botón claro con texto oscuro,
  botón "quiet" verde apagado, rojo/azul solo para equipos y estados). La vista la recibe por parámetro para
  que ambas pantallas compartan siempre una sola paleta.
- Paneles con esquinas redondeadas y borde fino claro semitransparente; fondo del campo visible detrás.
- Texto Gotham en mayúsculas, escalado (`TextScaled`) con tope de tamaño, para que funcione en móvil y en monitor ancho.
- Botones con los mismos estados que el menú (normal, hover, deshabilitado plano); transiciones suaves.
- Una acción de jugar y otra de observar claramente distintas (JUGAR / VER).

## Qué hay (cimientos)
| Pieza | Estado |
|---|---|
| `RoomBrowserModel` | Estado puro del navegador: filas, aforo `3/8`, estado EN ESPERA/JUGANDO, `canCreate`, mensajes en español por código de error. Con tests. |
| `RoomBrowserNet` | Peticiones del cliente (`roomList/roomCreate/roomJoin/roomLeave/roomStart`) con límite local y enrutado de `roomList`/`roomResult` al modelo. Con tests. |
| `RoomBrowserView` | Esqueleto de la página en el estilo del menú. Oculta y sin conectar. **Todavía sin probar visualmente.** |

## Qué falta (la fase en sí)
1. Montar la página dentro de `MainMenu` y cambiar el destino de `Jugar` al navegador.
2. Conectar `RoomBrowserNet.handle` al evento `Control` del cliente y pedir la lista al abrir.
3. Crear sala pública (nombre) y sala de espera de ocho plazas con botón de empezar para el anfitrión.
4. Elegir equipo al entrar a una sala (el `join` ya envía `SimpleSoccerRoomId`).
5. Previsualización pequeña y real de partidas activas, y observar de verdad (cliente espectador: Fase 5).
6. Escenario de simulador con capturas (`smoke` y `mobile`) y revisarlas.
