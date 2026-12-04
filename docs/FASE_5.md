# Fase 5 — Espectador, reconexión y resiliencia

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

## Verificación
Simulación en verde en `c148052` (17 escenarios; nuevo `reconnect`, `room_browser` ampliado). Build y pruebas GUI en
verde en `d8be8bb`, último cambio de `src/`. Commit 9: la prueba de `match_cycle` miraba el 0-0 después de dejar
jugar a los primeros en volver a entrar.

## Límites y pendiente
- **Roblox no garantiza que quien reconecta caiga en el mismo servidor.** La reserva solo sirve si vuelve a ese
  servidor. Llevarlo de vuelta necesitaría `TeleportService` y almacenamiento entre servidores: no está hecho.
- Sin probar en Roblox Studio con varios clientes, y sin revisar capturas de las pantallas nuevas.
- Límite propio de espectadores por sala: decisión abierta del plan, no se ha fijado.
- Reconexión en la partida por defecto (sin botón en la interfaz): no aplica.
