# Guía de trabajo para personas y agentes de IA

Proyecto: **Simple Soccer Game**, fútbol 2D 4 contra 4 en Roblox, con física propia en el servidor,
predicción en el cliente y toda la imagen hecha con ScreenGui.

## Ramas

| Rama | Uso |
|---|---|
| `Sound-Effects-phase-7-(not-finished-phase-6-yet)` | Desarrollo del juego: aquí está lo más reciente. |
| `AI-workspace-simulation` | Entorno de trabajo: la rama de fase 7 más el simulador (`sim/`). |
| `main` | Atrasada. No partir de ella ni mezclarla sin pedirlo. |

Antes de trabajar: `git fetch --all` y comprobar cuál de las dos primeras tiene commits nuevos. Para
actualizar el entorno: `git merge origin/<rama de fase 7>` dentro de `AI-workspace-simulation`.

## Dónde está cada cosa

El archivo de Roblox está extraído en `src/` (un directorio por instancia: `instance.json` con sus
propiedades y, si es un script, `init.luau`, `init.server.luau` o `init.client.luau`).
`src/` es la fuente de verdad; los `.rbxlx`/`.rbxl` de la raíz son copias antiguas. El lugar actual se
genera con `place.py build` y los workflows lo publican como artefacto. `export` no borra las carpetas de
instancias eliminadas: revisar `git status` después de extraer.

| Carpeta en `src/` | Nombre en Roblox | Contenido |
|---|---|---|
| `ReplicatedFirst/SimpleSoccerBoot` | igual | Pantalla de carga |
| `ServerScriptService/HaxballLab` | `SimpleSoccerServerCore` | Servidor: `LabServer`, reglas, partido, red |
| `ReplicatedStorage/HaxballLab` | `SimpleSoccerGame` | Cliente, menú, render, audio, física y predicción compartidas |
| `ReplicatedStorage/HaxballLab/LabClient` | `SimpleSoccerClient` | Script principal del cliente |
| `ReplicatedStorage/Inputs/HaxballGameplay` | `SimpleSoccerControls` | Acciones de entrada |

Los nombres de carpeta se conservan porque las pruebas y los workflows los usan; en el código se
usan los nombres de Roblox.

## Comandos

```bash
python3 tools/place.py build build/game.rbxlx      # reconstruir el lugar para Roblox Studio
python3 tools/place.py export <archivo.rbxlx>       # extraer sobre src/ un lugar .rbxlx de Studio
python3 tools/showcase_seal.py                      # la física de las demostraciones sigue sellada
luau tests/luau/run-gui-stadium-tests.luau          # pruebas unitarias
luau tests/luau/run-stadium-audio-tests.luau
python3 sim/run.py                                  # simulación completa (ver sim/README.md)
python3 sim/run.py smoke mobile                     # solo algunos escenarios
```

Sin Luau instalado: hacer push; el workflow **Simulate game** ejecuta todo en GitHub Actions y deja el
informe en el resumen de la ejecución, con capturas, videos y gráficas en el artefacto
`simulation-report`. El botón *Run workflow* (lanzarlo a mano eligiendo escenarios) solo aparece en
GitHub cuando `simulate.yml` existe también en `main`, la rama por defecto.

## Reglas

- No editar `ReplicatedStorage/HaxballLab/ShowcasePhysics/{Core,Profile,Reference}` (física sellada de
  las demostraciones). El procedimiento para actualizarla está en `README.md`.
- No escribir las marcas que prohíbe el control de nombres de CI (ver `gui-stadium-tests.yml`) en los
  scripts.
- Cambios de `PhysicsCore2D` o `StadiumReference2D` afectan a servidor y predicción: ejecutar los
  escenarios `physics`, `bad_network` y `match_cycle`.
- Interfaz: ejecutar `smoke` y `mobile`, y **mirar las capturas**.
- Si el simulador no conoce una clase, propiedad o método de Roblox, falla igual que un nombre mal
  escrito: añadirlo en `sim/runtime/` solo si existe en Roblox (CI lo contrasta con el volcado de la API).
- El simulador no sustituye una prueba en Roblox Studio antes de publicar.
