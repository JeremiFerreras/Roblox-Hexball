# Fase 5 — Espectador, reconexión y resiliencia

> ✅ **CONCLUIDA en simulador (4-dic-2026).** Entradas tardías, espectadores y desconexiones probados sin romper
> el partido. El regreso desde otro servidor se añadió el 5-dic-2026. Queda verificar en Roblox Studio y en un
> juego publicado.

Rama: `Phase-1.-Re-Born-(The-most-Update-branch)`. Commits `phase5 …`.

## Espectador (commits 2-5)
- En la vista previa, `VER PARTIDO COMPLETO` entra a la cancha real de la sala sin plaza ni controles.
- Barra inferior con la sala, el estado de la imagen y `DEJAR DE MIRAR` (vuelve a la lista).
- Si la imagen falta o lleva 1,5 s sin cambiar, el cliente pide el estado de nuevo una vez por segundo.
- Recibe los colores de la sala y, si el partido termina jugado, el resultado; vuelve al HUB.

## Reconexión (commits 1, 6-8)
Decisión del propietario (4-dic-2026): la plaza se guarda **60 segundos**.
- Solo se reserva tras una desconexión en plena partida de sala. Salir a propósito no reserva.
- El partido sigue; los bots cubren según el balance existente. Nadie más puede tomar la plaza reservada, y la
  sala no se cierra por vacía mientras haya alguien con plaza guardada.
- Al volver, el HUB muestra `VOLVER A TU PARTIDO` con la cuenta atrás. El servidor valida identidad, sala,
  partido y vigencia, y devuelve la misma plaza.
- Entrar o crear otra sala libera la reserva.

## Correcciones tras el repaso (commits 11-13)
- Volver por la lista y elegir el otro equipo se respeta (antes forzaba la plaza anterior).
- Salir a propósito libera la plaza guardada; quien ya volvió no se cuenta dos veces en el aforo.
- La lista no ofrece como libre una plaza guardada.

## Regreso desde otro servidor (commit 16)
- Al desconectarse con plaza guardada, el servidor deja una nota en `MemoryStore` (caduca con la reserva).
- Si el jugador cae en otro servidor, el HUB ofrece volver y lo teletransporta (3 intentos; si falla se avisa y
  se puede repetir). La plaza se valida otra vez en el servidor de destino.
- `RejoinDirectory` decide; `TeleportGate` es el único módulo que toca `TeleportService` y `MemoryStoreService`.

## Verificación
CI verde en `cbdee07` (5-dic-2026): 20 escenarios (`reconnect` 39/39) y pruebas unitarias. Capturas de
espectador y reconexión revisadas sobre `c148052`; las del espectador en móvil y del regreso entre servidores
faltan por mirar.

## Límites y pendiente
- El regreso entre servidores solo está probado con `MemoryStore` y teletransporte emulados. Roblox no
  teletransporta desde Studio: hace falta un juego publicado.
- Sin probar en Roblox Studio con varios clientes.
- Límite propio de espectadores por sala: decisión abierta del plan, no se ha fijado.
- Reconexión en la partida por defecto (sin botón en la interfaz): no aplica.
