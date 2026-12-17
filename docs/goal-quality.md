# Calidad de gol (`MatchGoalQuality`)

Juzga **qué tan bueno fue un gol** a partir de la jugada que lo originó. Solo lee el partido: no cambia el
marcador, ni el dinero, ni las reglas, y un fallo suyo se ignora. Pensado para que la mecánica de replay
decida qué goles vale la pena mostrar.

## Uso

- `MatchSession` lo alimenta cada tick (junto a `MatchPerformance`) y guarda el último veredicto:
  `session:GetLastGoalQuality()`. Si la sesión recibe `hooks.goalQuality(verdict)`, se llama con cada veredicto.
- Módulo puro: `GoalQuality.new(profile):Observe(result, state)` devuelve los veredictos de los goles de ese tick.

## Veredicto

| Campo | Significado |
|---|---|
| `score` | 0–100, entero |
| `grade` | `epico` (≥75), `bueno` (≥55), `normal` (≥20), `caramelo` |
| `highlight` | `true` si merece replay (`score ≥ 20`, grado «normal» para arriba, o ≥ 15 con finta o pared; siempre con confianza ≥ 0,5) |
| `tags` | `jugada_colectiva`, `regate`, `finta`, `pared`, `remate_lejano`, `esquinado`, `bajo_presion`, `entre_defensas`, `desvio`, `autogol`, `regalo`, `porteria_vacia` (`GoalQuality.TagLabels` los traduce) |
| `factors` | `team`, `skill`, `shot`, `overcame`, `gift` (0–1) |
| `details` | goleador, asistente, pases, regates, fintas, distancia y velocidad del remate, defensores... |
| `window` | `fromTick` (0,75 s antes de empezar la jugada) y `goalTick` |

## Cómo puntúa

`score = 100 · (0,35·ataque + 0,35·remate + 0,30·defensa superada) − regalo` (el regalo resta como máximo 25).

- **Ataque**: lo mejor entre el esfuerzo de equipo (pases, jugadores, terreno, tiempo) y la habilidad
  individual (defensores superados, fintas, pared, remate lejano), más una parte de lo otro.
- **Remate**: distancia, colocación, velocidad, si pasó entre defensas y si fue bajo presión.
- **Defensa superada**: defensores cerca, del lado de la portería y en la línea de tiro. Solo cuenta lo que el
  ataque realmente superó. Contra un solo rival, ese rival es toda la defensa.
- **Regalo**: portería vacía de cerca, gol "de empujón", balón que el rival regala al atacante.
- Autogol: 0. Desvío de un tiro que ya iba a puerta: gol del tirador, máximo 40.

Pruebas: `luau tests/luau/run-goal-quality-tests.luau`.

## Anti-false-positive rules (precision pass)

- Only live play is recorded (the goal pause no longer leaks into the next attack).
- The rules' `lastTouch` wins over the contact log: team mismatch → rival last (own goal) or rival contact discarded; different scorer slot → trusts the rules.
- A pass counts only if the ball travelled ≥35 units between two players (ping-pong does not).
- Rivals that barely moved during the attack are "idle": they cannot be beaten, add no resistance and cannot be feinted.
- A defender is "beaten" only while we hold the ball (touch within 1 s), after being ahead of it and ending clearly behind.
- Feint: ball at the carrier's feet, ≥60° turn, rival closing in, rival goes on the old way, carrier gains ≥18 units on him.
- Wall play: same player before and after, ball moving ≥2 before the bounce, a rival near the pass line who ends behind the ball.
- The goal-line crossing y comes from the recorded path (bank shots).
- The verdict has `confidence` (0-1); `highlight` requires ≥0.5.
