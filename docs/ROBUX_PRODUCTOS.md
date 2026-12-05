# Productos de Robux de los cosméticos (borrador)

Solo documentación: nada de esto está conectado al juego. Los precios son una **propuesta pendiente de aprobación**.
Los ids los dio el dueño del proyecto; no se ha comprobado en Roblox qué tipo de producto es cada uno
(pase de juego o producto de desarrollador) ni que su precio coincida.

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

## Puntos por aclarar antes de conectar nada
1. **"Sombrero de copa" aparece dos veces** (`2109678510` y `2111089507`) y **no aparece "Orejas de gato"**. Lo más probable es que
   uno de los dos sea el de las orejas de gato, pero no se sabe cuál; no se adivina.
2. **Tipo de producto:** un pase de juego se compra una vez y se concede por `UserOwnsGamePassAsync`; un producto de
   desarrollador se procesa con un recibo (`ProcessReceipt`) y exige guardar el recibo para no entregar dos veces.
3. **Precios de Robux:** deben ser los mismos que en el panel del creador; el precio real lo manda Roblox, no el juego.
