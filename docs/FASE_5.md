# Fase 5 — Espectador, reconexión y resiliencia

> ✅ **CONCLUIDA en simulador (4-dic-2026).** Entradas tardías, espectadores y desconexiones probados sin romper
> el partido. Queda la verificación en Roblox Studio y el límite entre servidores descrito abajo.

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

## Verificación
CI verde en `d25a38f`: 17 escenarios (`reconnect` 33/33), build y pruebas GUI. El commit 14 amplía `reconnect`:
entrada tardía junto a una plaza guardada, espectador en móvil, desconexión de un espectador, cambio de equipo al
volver y sala en espera. Capturas de espectador y reconexión revisadas sobre `c148052`; la del espectador en móvil
es nueva y falta mirarla.

## Límites y pendiente
- **Roblox no garantiza que quien reconecta caiga en el mismo servidor.** La reserva solo sirve si vuelve a ese
  servidor. Llevarlo de vuelta necesitaría `TeleportService` y almacenamiento entre servidores: no está hecho.
- Sin probar en Roblox Studio con varios clientes.
- Límite propio de espectadores por sala: decisión abierta del plan, no se ha fijado.
- Reconexión en la partida por defecto (sin botón en la interfaz): no aplica.
