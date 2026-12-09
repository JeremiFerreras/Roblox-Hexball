# Guía de trabajo para personas y agentes de IA

Proyecto: **Simple Soccer Game**, fútbol 2D 4 contra 4 en Roblox, con física propia en el servidor,
predicción en el cliente y toda la imagen hecha con ScreenGui.

## Ramas

| Rama | Uso |
|---|---|
| `Phase-1.-Re-Born-(The-most-Update-branch)` | Desarrollo del juego: aquí está lo más reciente. |
| `AI-workspace-simulation` | Entorno de pruebas: la rama de desarrollo más las mejoras del simulador y de CI. |
| `main` | Atrasada. No partir de ella ni mezclarla sin pedirlo. |

Antes de trabajar: `git fetch --all` y comparar las dos primeras. Para actualizar el entorno:
`git merge origin/<rama de desarrollo>` dentro de `AI-workspace-simulation`.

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
python3 tools/run_tests.py                          # todo lo estático y todas las suites Luau (la lista de CI)
luau tests/luau/run-gui-stadium-tests.luau          # una sola suite
python3 tools/source_checks.py                      # comprobaciones de texto que ningún comportamiento cubre
luau tests/luau/smoothness-bench.luau               # medir fluidez del buffer de interpolación (no falla)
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
- Red o interpolación: ejecutar `network_changes` y `bad_network`; sus límites de fluidez están en `sim/README.md`.
- Una suite nueva se llama `tests/luau/run-<nombre>.luau`: `tools/run_tests.py` la encuentra sola, no hay que
  tocar ningún workflow. Antes de añadir una línea a `tools/source_checks.py`, ver si un escenario lo puede probar.
- Si el simulador no conoce una clase, propiedad o método de Roblox, falla igual que un nombre mal
  escrito: añadirlo en `sim/runtime/` solo si existe en Roblox (CI lo contrasta con el volcado de la API).
- El simulador no sustituye una prueba en Roblox Studio antes de publicar.
