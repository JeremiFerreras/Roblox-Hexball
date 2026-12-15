# Estilos de juego: reglas de la liga

Todos los estilos de pago compiten en la misma escala. Cada estadística tiene un precio por cada 1 % según cuánto
pesa en el partido, y la suma ponderada de cambios (el «neto») de cada estilo debe quedar cerca de 0.

| Estadística | Peso | Ejercicio del laboratorio |
|---|---|---|
| Velocidad punta | 3,0 | `topSpeed` |
| Arranque | 2,5 | `sprint150` |
| Giro | 1,5 | `reversal` |
| Patada en carrera | 1,2 | `kickRunning` |
| Frenada, patada parado, balón suelto | 1,0 | `stopping`, `kickStanding`, `looseBall` |
| Aguante en choques | 0,8 | `shoved` |
| Precisión de pase | 0,4 | `passError` |

Reglas:

1. Velocidad y arranque no se ganan: los estilos solo las pagan, y poco (máximo −6 % de velocidad punta).
2. Cada estilo tiene una ganancia principal y al menos un coste real; el neto queda entre −6 y +6.
3. El precio sigue lo deseable del estilo, no su fuerza.
4. `tests/luau/run-play-styles-tests.luau` imprime la tabla y falla si un estilo se sale de la banda.

Estado (cambio respecto a Equilibrado):

| Estilo | Precio | Neto | Ganancia principal | Costes |
|---|---|---|---|---|
| Firme | 500 | −2 | aguante +24 % | giro −14 % |
| Defensor | 500 | +1 | frenada +10 %, aguante +5 %, suelto +5 % | patadas −5 %, giro −3 %, arranque −1 % |
| Recuperador | 700 | +4 | balón suelto +15 % | patadas −5 % |
| Distribuidor | 900 | +1 | pase +62 % | arranque −3 %, giro −6 %, aguante −5 % |
| Conductor | 1100 | +4 | frenada +10 %, giro +7 % | velocidad punta −6 % |
| Rematador | 1200 | −2 | patada en carrera +13 % | patada parado −18 % |

Pendientes: Coloso (radio +15 %, masa mayor; el radio por jugador debe viajar en la instantánea de red) y Regateador
(necesita un ejercicio de retención del balón y una regla nueva en la física). Los pesos son un criterio de diseño:
si una prueba en partidas reales los contradice, se ajustan en el test.
