# Fase 7 — Economía y tienda (adelanto aislado)

Rama: `Phase-1.-Re-Born-(The-most-Update-branch)`. Commits `phase7 …`.

## Regla de este adelanto
Solo se añaden archivos nuevos. No se edita `LabServer`, `MatchSession`, `NetCodec`, `LabClient`, `MainMenu` ni nada
que las Fases 5, 6 y 8 estén tocando. Lo nuevo no se conecta al juego hasta que se decida en un commit aparte.

## Fuera de alcance por ahora
- **Habilidades ("Poderes"):** siguen en COMING SOON. No se diseña ni se toca su código.
- Compras reales con Robux: faltan los ids y precios de los productos (decisión del proyecto).

## Qué ya existía (ver plan, sección 9)
Billetera con DataStore (`UpdateAsync`, transacciones con id), tienda validada en servidor, 22 cosméticos,
reembolso de retirados, recompensas por partido, `/mn`.

## Qué se adelanta aquí
| Commit | Qué | Toca el juego |
|---|---|---|
| 1 | Este documento | No |
| 2-3 | Escenario `wallet_shop` del simulador: compra, doble cobro, fondos insuficientes, ids desconocidos, equipar, guardado en el DataStore emulado y vuelta del mismo jugador | No (archivo nuevo en `sim/`) |

## Estado de CI
Simulación en verde en `8355836`: `wallet_shop` pasa 17 de 17 comprobaciones. El primer intento (`144b51a`) falló solo
por una limitación del simulador (el remoto `Shop`, creado por el servidor al arrancar, no existía en el cliente
simulado); el escenario ya lo añade al cliente. No fue un fallo del juego.

## Límites de esta prueba
Es simulación, no Studio ni un DataStore real. No cubre aún fallos de DataStore ni dos servidores a la vez.

## Pendiente de Fase 7 (sin cambios)
Habilidades (COMING SOON), compras con Robux, catálogo/precios finales, y pruebas de fallos de DataStore.
