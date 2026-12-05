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

| 5 | Escenario `wallet_recovery`: lectura que falla una vez, dos escrituras fallidas con compra en medio (saldo exacto, sin pérdida ni duplicado) y reembolso único de cosméticos retirados | No (archivo nuevo en `sim/`) |
| 6 | El DataStore emulado del simulador devuelve copias, como el real | No (solo `sim/runtime`) |

| 8-9 | `docs/ROBUX_PRODUCTOS.md`: tabla de precios e ids de pases, revisada contra el panel | No |
| 10 | Precios en monedas aprobados (400 a 9,999) y pruebas ajustadas | Sí: datos del catálogo |
| 11 | `ShopCatalog.Passes` (id de pase y Robux por cosmético) con pruebas; sin uso todavía | No se llama desde ningún sitio |

## Estado de CI
Último verde: simulación, pruebas y build en `6434a81`. Antes, simulación en verde en `66e8eca`: 19 de 19 escenarios; `wallet_shop` 17/17 y `wallet_recovery` 13/13.
Dos fallos intermedios fueron del simulador, no del juego: el remoto `Shop` no existía en el cliente simulado
(`144b51a`) y el DataStore emulado compartía tablas, por lo que el bucle de reembolso se saltaba un cosmético
(`107f583`). Los dos se corrigieron en `sim/`.

## Límites de estas pruebas
Son simulación, no Studio ni un DataStore real. No cubren cuatro fallos seguidos de lectura o escritura (el juego
emite un aviso y deja el saldo pendiente) ni dos servidores a la vez.

## Lo que queda de Fase 7 y por qué no se hizo aquí
- Habilidades: COMING SOON, fuera de alcance a petición.
- Compras con Robux: faltan ids y precios, y solo se prueban en Studio con el juego publicado. Añadir un módulo
  nuevo al lugar también obliga a editar el árbol de instancias; se deja para cuando haya datos.
- Catálogo y precios finales: decisión del proyecto.
- Prueba real en Studio con un DataStore publicado.
