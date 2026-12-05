# Fase 6 — Salas privadas

> ✅ **CERRADA en código y simulador (5-dic-2026).** Falta probarla en un juego publicado.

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
CI verde en `74390c5`: `private_rooms` 32/32, `run-private-room-tests` 24/24, 21 escenarios. Capturas de escritorio
y móvil revisadas; se corrigió el título «SALA PúBLICA». `MemoryStore`, teletransporte y amistad están emulados.

## Pendiente
- Probar en un juego publicado con dos o más cuentas: teletransporte, servidor reservado, amistad real.
- El límite de intentos es por servidor: cambiar de servidor lo reinicia.
- La contraseña se ve mientras se escribe.
