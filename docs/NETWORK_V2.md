# Red v2: formato de paquetes, predicción y reloj

## Estado actual de la cancha (8-dic-2026)

Esto manda sobre las tablas de abajo en lo que difieran.

* El servidor envía el estado a 60 Hz.
* El partido **no usa predicción**: tu disco, los demás y el balón se dibujan interpolados en la misma línea de tiempo
  (`SnapshotBuffer`). La sala de espera sí predice. Los atributos `PredictionLeadSeconds` y `PredictionBallBlend` ya no
  afectan al partido.
* Reloj: se ancla en la entrega más rápida de los últimos 0,75 s y se mueve a pasos pequeños. Doce paquetes seguidos
  igual de atrasados se toman como un salto (subida de ping o ticks descartados por el servidor).
* Colchón: de 2 a 10 ticks, según el tercer paquete más atrasado de los últimos 3 s. Se conserva entre rondas.
* El cursor corrige cambiando de velocidad entre 0,85x y 1,15x.
* Medición: `luau tests/luau/smoothness-bench.luau`. Pruebas: `tests/luau/run-smoothness-tests.luau`.

## Qué cambió

| Área | Antes | Ahora |
|---|---|---|
| Estado servidor → cliente | 400 B fijos, f64, siempre los 8 slots | f32 y solo los slots ocupados (bots incluidos): 56 B de cabecera + 25 B por slot, 256 B máx. |
| Input cliente → servidor | 12 B de cabecera + 9 B por comando (con `tick` que el servidor no usaba) | 8 B de cabecera + 5 B por comando |
| Fallback fiable de inputs | fijo a 150 ms | `1.5 × RTT medido + 50 ms` (entre 150 y 600 ms) |
| RTT en producción | 0 (el ping solo existía con diagnósticos) | estimado desde los acks, sin tráfico extra |
| Servidor, límite de paquetes | solo presupuesto de comandos | además tope de paquetes por jugador antes de decodificar |
| Reloj de predicción | último paquete + tiempo desde que llegó (se mueve con el jitter) | ancla suavizada de `SnapshotBuffer` (filtro de máximo) |
| Predicción | simulaba solo hasta el tick del último paquete | repite los inputs que el servidor aún no aplicó y se adelanta el RTT medido |
| Reconciliación | el residuo de la corrección anterior se descartaba (salto en cada paquete) | el residuo se arrastra y se desvanece (continuidad visual) |
| Render del jugador local y balón | ticks enteros: 0, 1 o 2 por frame | interpolado entre los dos últimos ticks simulados |
| Balón | siempre el predicho | predicho solo mientras tu jugador puede tocarlo; si no, línea de tiempo interpolada de los demás |

El formato v1 (400 B, f64) sigue en `NetCodec` para los tests y herramientas; `decodeState` lee v1 y v2.

## Ajustes en tiempo de ejecución

Atributos de `ReplicatedStorage.SimpleSoccerGame` (el cliente los lee cada frame):

* `PredictionLeadSeconds` (número): fuerza el adelanto de la predicción. `0` lo desactiva; sin atributo se usa el RTT medido (máx. 0.25 s).
* `PredictionBallBlend` (booleano): `false` vuelve a dibujar siempre el balón predicho.

## Cómo comprobarlo

1. Activa `EnableSimpleSoccerDiagnostics` y mira la línea `NET v3` (ahora incluye `lead`).
2. Con los botones de delay sintético (ahora sí llegan a la ruta de input), mantén una tecla desde reposo: el disco debe arrancar de inmediato en vez de esperar el delay.
3. `PlayerGui.SimpleSoccerDebug.NetworkDiagnostics:Invoke()` devuelve además `predictionLeadMs` e `inputRttMs`.
4. Compara `correction p95` y los saltos del balón con `PredictionLeadSeconds = 0`.

## Compatibilidad y despliegue

* Servidor y clientes deben ser de la misma versión: un servidor viejo no entiende los inputs v2. Al publicar, reinicia los servidores.
* El cambio en `LabClient` también quita unas declaraciones `local` duplicadas que desconectaban los botones de delay sintético del camino de input.

## No cambiado a propósito

* El servidor aplica los inputs por orden de llegada, un comando por tick (no por el tick del cliente).
* `SnapshotBuffer` mantiene su retardo mínimo de 2 ticks.
* La simulación del servidor sigue asignando tablas de input por tick (`PhysicsCore2D` podría conservar referencias).
* `LabServer` sigue construyendo un snapshot completo cada 30 Hz para publicar.
