# Fase 7 — Economía y tienda

> ✅ **CERRADA en código y simulador (5-dic-2026).** Falta comprobarla en un juego publicado.
> **No hay poderes ni habilidades** (decisión del propietario, 5-dic-2026).

Rama: `Phase-1.-Re-Born-(The-most-Update-branch)`. Commits `phase7 …`.

## Qué incluye
- Billetera en DataStore (`UpdateAsync`, transacciones con id), recompensas por partido y `/mn`.
- Tienda validada en el servidor, 22 cosméticos (400 a 9,999 monedas) y reembolso de retirados.
- Los mismos cosméticos por Robux (pases de juego, `ShopCatalog.Passes`). Solo cambian la apariencia.

## Compras con Robux
- `PassGrants` entrega y guarda un cosmético solo si `GetPassOwnershipAsync` devuelve `Owned`. El aviso de compra
  por sí solo no prueba nada, y una prueba gratuita no entrega nada permanente.
- Se revisa al entrar (recupera compras hechas en la web o cortadas por una desconexión) y desde
  `GAME PASS` → `REVISAR MIS COMPRAS`.
- El precio mostrado sale del catálogo; el que cobra es el de la ventana de Roblox.

## Billetera: casos cubiertos
- Si la billetera no se puede leer, no se compra nada y se reintenta cada 15 s.
- Al volver a un servidor se lee otra vez lo guardado (pudo cambiar en otro servidor).
- Un gasto que lo guardado no cubre (dinero ya gastado u objeto ya propio) no cobra ni entrega.

## Verificación
CI verde en `74390c5`: 21 escenarios (`wallet_shop` 17/17, `wallet_recovery` 13/13, `robux_passes` 20/20).
Build y pruebas GUI en verde en `e59dd1e` (después solo cambió el simulador). `MarketplaceService` y DataStore
están emulados.

## Comprobar en el juego publicado
- Una compra real por cada tipo de caso: dentro del juego, desde la web y saliendo a mitad.
- Que cada pase abra el objeto correcto, sobre todo `cat` (`2109678510`): ese id se asignó dando por corregido
  su nombre y precio en el panel. Ver `docs/ROBUX_PRODUCTOS.md`.
- Mantener las pruebas gratuitas de pases desactivadas.
- Mirar las capturas de `robux_passes`.

## Límites
Cuatro fallos seguidos al guardar dejan el cambio pendiente en ese servidor; si se cierra sin poder guardar, se
pierde. La pestaña `PODERES` de la tienda sigue mostrando `COMING SOON`.
