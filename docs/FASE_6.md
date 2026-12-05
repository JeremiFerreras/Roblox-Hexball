# Fase 6 — Salas privadas

> 🟡 **Implementada y en verde en el simulador (5-dic-2026).** Falta mirar las capturas, probar en un juego
> publicado y filtrar texto libre si algún día se permite.

Rama: `Phase-1.-Re-Born-(The-most-Update-branch)`. Commits `phase6 …`.

## Decisiones
- Propietario: mismo place, en un **servidor reservado**; el creador elige **solo amigos, contraseña o ambas**.
- Técnica (cambiable): cada sala se identifica con un **código de 6 caracteres** que se comparte para invitar.

## Cómo funciona
1. `JUGAR` → `PRIVADA`: crear (con al menos una restricción) o entrar con código.
2. El servidor valida, reserva un servidor y teletransporta. El código de acceso de Roblox nunca llega al cliente.
3. En el servidor reservado solo entra quien fue admitido; los demás vuelven a un servidor público.
4. El primero abre la sala y los siguientes se unen. El código se ve en la sala de espera y en la lista.
5. `SALIR AL HUB` devuelve a un servidor público.

Las salas privadas nunca salen en el navegador público: cada servidor tiene su propio registro.

## Seguridad
- Contraseña de 4 a 24 caracteres, guardada con sal y resumen repetido. **No es un resumen criptográfico.**
- 5 intentos fallidos por minuto; 10 s entre creaciones.
- El nombre de la sala sale del nombre visible ya moderado por Roblox; no se muestra texto libre a otros.

## Módulos
`PrivateRoomService` (reglas), `PrivateGateway` (servidor), `TeleportGate` (servicios de Roblox),
`PrivateRoomView` (pantalla).

## Verificación
CI verde en `cbdee07`: escenario `private_rooms` 31/31, `run-private-room-tests` 24/24, 20 escenarios en total.
Build y pruebas GUI en verde en `934f84e` (después solo cambiaron escenarios del simulador).
`MemoryStore`, teletransporte y amistad están emulados.

## Pendiente
- Mirar las capturas de `private_rooms` (escritorio y móvil).
- Probar en un juego publicado con dos o más cuentas: teletransporte, servidor reservado, amistad real.
- El límite de intentos es por servidor: cambiar de servidor lo reinicia.
- La contraseña se ve mientras se escribe.
