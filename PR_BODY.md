# ESTADÍSTICAS #13 → Phase 1 Re-Born (feature/stat-ratings)

Merge de `feature/stat-ratings` en `Phase-1.-Re-Born-(The-most-Update-branch)` para fusionar el sistema de ratings de jugador con la rama principal.

## Qué aporta este PR (4 commits desde el merge-base `4d55987`)

1. **`PlayerRatings`** (`src/ServerScriptService/HaxballLab/PlayerRatings/`): calificación por stat de 40 a 99, seis stats (remate, pase, conducción, físico, defensa, portero/anticipación según diseño), cada una con al menos dos subestadísticas. Sin "overall": las stats se recalculan siempre desde las sub-stats. Curva hacia el 99 (partidos perfectos tardan más cuanto más alto es el rating; techo +6/subida por partido).
2. **`MatchPerformance`**: mide movilidad, regates superados, duelos físicos útiles, tiros a puerta, pases progresivos/clave, intercepciones, recuperaciones y tiempo en zona de ataque — alimenta las entradas de rating separadas del snapshot de red.
3. **`RatingsKeeper`** (`src/ServerScriptService/HaxballLab/RatingsKeeper/`): guarda las calificaciones (DataStore `SimpleSoccerRatings_v1` con versionado v1→v2 de sub-stats), las aplica al terminar el partido, tolera lecturas/escrituras fallidas y datos corruptos, ignora bots e ids inválidos, y exige un stint mínimo (~45 s) para contar.
4. **Bonus por estilo de juego**: los estilos (`PlayStyles`: Firme, Defensor, Recuperador, Distribuidor, Conductor, Rematador) aceleran la subida de la stat para la que están hechos sin suavizar las bajadas.
5. **Arco de tiro**: apunta al balón cuando está al alcance, en vez del rumbo del disco (commit base incluido en la serie).

## Integración con Phase 1 Re-Born

- Merge limpio: **sin conflictos**. Phase 1 aporta 65 commits (HUD: `MatchHudStatus`, `HudInsets`, `UiFeedback`, botones redondos alineados con la barra de Roblox; `PredictionGate`; temperamento de bots; CI de compilación Luau) y esta rama aporta los 4 commits de estadísticas.
- El workflow `gui-stadium-tests.yml` ya incluye las rutas y pruebas de ratings (`run-player-ratings-tests.luau`, `run-ratings-keeper-tests.luau`, `run-match-performance-tests.luau`).

## Verificación local (Luau CLI 0.748, igual que CI)

- ✅ `luau tests/luau/run-*.luau` — **todas las suites pasan**, incluidas:
  - 59 checks de `PlayerRatings`
  - 16 checks de `RatingsKeeper`
  - 71 checks de `MatchPerformance`
  - suites de Phase 1: `run-prediction-gate-tests`, `run-match-hud-status-tests`, `run-bot-temperament-tests`, `run-smoothness-tests`
- ✅ `luau-compile --null` sobre todos los `.luau` de `src/` y `tests/` (sintaxis y límites de registro)
- ✅ `python3 tools/showcase_seal.py` — física sellada intacta
- ✅ Comprobaciones grep del job CI (sin referencias legacy / branding antiguo)
- ✅ Aserciones del paso "Verify client handshake and 4v4 invariants" ejecutadas localmente: todas pasan

## Commits incluidos

```
e00f711 ESTADÍSTICAS #13 (4/5): subestadísticas, métricas nuevas, bonus por estilo y curva hacia el 99
660b4a0 ESTADÍSTICAS #13 (3/5): RatingsKeeper guarda las calificaciones y se aplican al terminar el partido
80a0647 ESTADÍSTICAS #13 (2/5): MatchPerformance mide movilidad, regates superados y duelos físicos útiles
465aee2 ESTADÍSTICAS #13 (1/5): PlayerRatings, calificación por stat de 40 a 99 con pruebas
+ 65 commits de Phase-1.-Re-Born (merge)
```
### Comparación directa (sin merge)

GitHub puede comparar ambas ramas aquí:
https://github.com/JeremiFerreras/Roblox-Hexball/compare/Phase-1.-Re-Born-(The-most-Update-branch)...feature/stat-ratings

Si al abrir el PR GitHub marca conflictos, usa la rama `pr/stat-ratings-into-phase1` (ya contiene el merge resuelto y verificado) como base del PR hacia `Phase-1.-Re-Born-(The-most-Update-branch)`.
