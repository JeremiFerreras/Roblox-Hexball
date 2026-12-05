# Productos de Robux de los cosméticos (borrador)

Solo documentación: nada de esto está conectado al juego. Los precios en monedas y Robux fueron aprobados por el dueño del proyecto (4 dic 2026).
Los ids son **pases de juego** y los dio el dueño del proyecto. Su captura del panel (precios en Robux) coincide con
esta tabla en 21 de 22 filas; la excepción está explicada abajo.

| Objeto | id interno | Monedas | Robux | id de Roblox | Aviso |
|---|---|---|---|---|---|
| Diadema deportiva | `headband` | 400 | 25 | `2109384600` |  |
| Brote | `sprout` | 450 | 25 | `2111201584` |  |
| Gorro de lana | `beanie` | 550 | 29 | `2108545485` |  |
| Gorra azul | `cap` | 650 | 29 | `2107801580` |  |
| Gorro de fiesta | `party` | 800 | 35 | `2110979504` |  |
| Cono de tráfico | `cone` | 950 | 35 | `2108875389` |  |
| Gorrito de Navidad | `santa` | 1,100 | 39 | `2109522512` |  |
| Orejas de conejo | `bunny` | 1,300 | 45 | `2110717544` |  |
| Orejas de gato | `cat` | 1,300 | 45 | — | **Falta el id** (ver abajo) |
| Aureola | `halo` | 1,600 | 55 | `2109822410` |  |
| Gorro de chef | `chef` | 1,800 | 59 | `2109840399` |  |
| Balón en la cabeza | `ball` | 2,000 | 65 | `2111137499` |  |
| Cuernitos | `devil` | 2,300 | 69 | `2107765644` |  |
| Sombrero vaquero | `cowboy` | 2,700 | 75 | `2107855531` |  |
| Cresta punk | `mohawk` | 3,100 | 85 | `2110603597` |  |
| Sombrero de mago | `wizard` | 3,600 | 89 | `2108383513` |  |
| Sombrero pirata | `pirate` | 4,100 | 99 | `2111113559` |  |
| Casco vikingo | `viking` | 4,700 | 105 | `2109468451` |  |
| Sombrero de copa | `tophat` | 5,400 | 115 | `2109678510` | **Duplicado:** también aparece `2111089507` con este nombre |
| Gorra con hélice | `propeller` | 6,300 | 125 | `2107286070` |  |
| Copa dorada | `trophy` | 7,800 | 139 | `2111257515` |  |
| Corona del rey | `crown` | 9,999 | 149 | `2109558472` |  |

## Comparación con el panel de Roblox (captura del 4 dic 2026)
- Coinciden precio e id en 21 filas.
- **Diferencia:** el pase `2109678510` está nombrado "Sombrero de copa" y cuesta **139 R$**. El sombrero de copa
  correcto (`2111089507`) cuesta 115 R$, como aquí. Y **no hay ningún pase "Orejas de gato" (45 R$)**.
- Lo más probable es que `2109678510` sea el pase de las orejas de gato, con nombre y precio mal puestos
  (139 es el precio de la Copa dorada). Es una suposición: hay que confirmarlo en el panel.

## Estado tras los commits 10 y 11 (CI verde en `6434a81`)
- Los precios en monedas (400 a 9,999) ya están en `ShopCatalog`.
- `ShopCatalog.Passes` guarda el id de pase y el precio en Robux de cada cosmético, con `passFor` y `cosmeticForPass`.
  Nadie los usa todavía. Se asumió que `2109678510` es "Orejas de gato" tras la corrección hecha en el panel.

## Pendiente (toca archivos compartidos y solo se prueba en Studio publicado)
1. Servidor (`LabServer`): al terminar la compra de un pase (`PromptGamePassPurchaseFinished`) entregar el cosmético con
   una transacción de id `pass:<id>` (idempotente), y al cargar la billetera revisar con `UserOwnsGamePassAsync` los
   pases que ya tenga el jugador. Un pase entrega solo su cosmético: sin monedas ni ventaja de juego.
2. Cliente (`ShopPanel`): botón con el precio en Robux en cada tarjeta, y quitar el COMING SOON de la pestaña GAME PASS.
3. El simulador no emula `MarketplaceService`; habría que añadirlo para probar el flujo sin Studio.
