# Replay de gol

Cuando el juez de goles (`MatchGoalQuality`) marca un gol como `highlight`, el partido se pausa y se muestra
la repetición exacta de la jugada, como en una película.

## Cómo funciona

1. **Servidor** (`MatchSession.announceReplay`): con el veredicto, calcula el tramo con
   `ReplayDirector.clipTicks` (mínimo 2,5 s de carrera previa, máximo 5 s, más 0,7 s tras el gol), alarga la pausa
   de gol (`ReplayDirector.holdTicks`) para que quepa la película y emite el evento `goalReplay` a la sala.
2. **Cliente** (`LabClient`): cada cliente guarda las últimas 16 s de snapshots que ya recibe
   (`ReplayDirector.newRecorder`), así que no viaja ningún dato extra. Al llegar el último tick del tramo copia los
   fotogramas, apaga el HUD (`SimpleSoccerHUD`), quita los controles táctiles y enseña `ReplayView` (dos barras
   negras arriba y abajo, bordes oscuros, el rótulo "Repetición" con un punto rojo que parpadea, «Gol de X» y la
   asistencia arriba, las etiquetas de la jugada, una línea de progreso y la marca «Cámara lenta» cuando toca).
   Un destello corto marca el corte a la película.
3. **Cámara y ritmo** (`ReplayDirector.plan`, `Player:zoom`): velocidad normal en la carrera previa, 0,4× en los
   últimos instantes y 0,7× tras el gol.
   - *Disparo* (hay un golpe al balón en el último 1,5 s): acercamiento brusco en el golpe que se asienta mientras
     el balón vuela a la portería.
   - *Sin disparo* (el balón llega rodando, regate o desvío): acercamiento suave hacia el balón.
4. Se muestra una repetición por gol que merezca (`score ≥ 20`, o ≥ 15 si hubo finta o pared), hasta 8 por partido y con 15 s entre una y otra; la confianza mínima del juez sigue siendo 0,5.
5. Al terminar las barras salen, el HUD vuelve y el partido sigue hacia el saque.

Si el cliente no tiene al menos 2,5 s de carrera grabada (se acaba de unir, por ejemplo) no muestra el replay.

## Pruebas

`luau tests/luau/run-replay-director-tests.luau` y el escenario `python3 sim/run.py goal_replay` (baja el umbral del
juez para que cualquier gol cuente).
