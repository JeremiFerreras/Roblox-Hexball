# Simple Soccer Game

An original small-sided 2D football game with an **eight-player roster (4v4)**, fixed-tick server authority, client prediction, and a fully GUI-rendered pitch.

## Design direction

Simple Soccer Game is a **faithful inspiration** from the pace and readability of classic browser-based arcade football: compact top-down play, immediate movement, circular players, a responsive ball, short passing combinations, and a clean field. It is an independent implementation. The project does not distribute copied game code, artwork, player identities, or recorded match footage.

## Gameplay and architecture

- **4v4:** exactly eight player slots, four per side. Blue begins at slot five.
- **Balanced entry:** a separately tested pure roster allocator alternates arrivals while teams are tied, fills the smaller team first, and rejects a ninth player without overwriting an owner. Unowned slots are physically disabled, then reset and activated on join/leave; they cannot create invisible ball collisions.
- **Server authority:** fixed-tick simulation, player allocation, collision/rule processing, goals, score and state publication.
- **Client prediction:** local input prediction and snapshot reconciliation remain separate from match authority.
- **GUI presentation:** a 2D ScreenGui pitch with reusable circular player tokens, ball, lines, goals, posts and a compact scoreboard.
- **Visual consistency (presentation only, no gameplay change):** the centre-circle stroke is scaled with the zoom so it weighs the same as the pitch lines; player numbers are white on dark discs and dark on light ones (the white side of the black-white theme); the scoreboard carries two team-colour bars painted from the scene palette; the local player's disc shows the small *TÚ* pointer; and keyboard players get a one-time `WASD mover · X patear` reminder that fades out after eight seconds.
- **Main menu:** a soft pitch-green title panel with **Jugar**, **Lobby** and **Configuración** in that order, beside a live showcase of bot plays. Opening either entry releases the showcase renderer and its local simulation.
- **Waiting room (Lobby):** one real room shared by the whole server, up to 8 players. Everyone inside sees everyone else walk around a plain wood-floor rectangle and play with a practice ball on a small green court that keeps the match pitch's proportions (0.45 scale, two goal pockets, scored goals tint the net). Discs and ball look like the match's. Two equal floor plates (red/blue, or black/white per the vote) sit at the top centre: standing on one for a quarter of a second asks for a place on that team, and shows its count and *PISA PARA UNIRTE*. **VOLVER** returns to the home page and **Configuración** stays at the top right. Joining the match removes you from the room automatically. When a match ends, about 6 s after the result every human is sent back to this same room (nobody is placed in the next match); whoever wants to play steps on a plate again.
  - Code: `LobbyWorld` (shared layout + physics world), `LobbyRoom` (authoritative state, no Roblox services) and `LobbyServer` on the server; `LobbyClient` (decode, local prediction, interpolation) and `LobbyView` (drawing) on the client. It reuses the match's NetCodec / NetServer / NetInputClient / NetPrediction / SnapshotBuffer, with its own remotes (`LobbyControl`, `LobbyInput`, `LobbyState`; ball sounds reuse `StadiumCue`). It simulates only while somebody is inside and sends traffic only to the people inside. The intermission is this same room: the in-match intermission room only shows the result for a few seconds before `LabServer` sends everybody to the lobby (`matchLeft`).
  - Tests: `tests/luau/run-lobby-tests.luau` (layout, containment under 20 000 ticks of random kicks, goals, 8-player cap, wire format, server/client world determinism), `run-lobby-view-tests.luau` (headless view with a fake UI) and `run-lobby-client-tests.luau` (enter/leave/eviction/timeout flow).
- **Juego rápido:** the lobby's bottom-centre dock has a 16:9 **Juego rápido** button (also `E`) and a square **Seleccionar sala** button with a list icon. Juego rápido refreshes the room list and sends the player straight into the best public room, without showing the list: more *people* first (bots do not count), then the best balance between the sides, then the lowest slot, so Sala 1 wins ties and empty servers; the player takes the side with fewer people. With no room that fits (all full) or on a private server it opens the list instead. The choice is `RoomBrowserModel:quickPlayChoice` (tested in `run-room-browser-tests.luau`; the `quick_play` simulator scenario plays it end to end).
- **Novedades:** the header strip of **Configuración** (beside the X) has a drawn notepad button that opens the changelog window: one card per version from 0.21.4 back to 0.1.0, the current one open. The text is `ChangelogData` (newest first; add a block and update `current` for each release); `ChangelogPanel` draws it with explicit, measured heights. The `changelog` simulator scenario opens it on desktop and on a landscape phone.
- **Team selection:** Jugar slides into a page with Rojo and Azul cards showing how many of the four places are taken. The server honours the chosen side and rejects it when full.
- **Showcase:** six moves (tiki-taka, one-two, build-up goal, wall self-pass, wing cross and counterattack). `ShowcasePlays` only describes intentions (who passes where, off-ball runs, defender behaviour); `MenuPreview` turns them into movement and kick inputs and simulates them at a fixed 60 Hz on their own sealed physics (below). Only rendering is interpolated between physics ticks.
- **Sealed showcase physics:** `ShowcasePhysics` holds a private copy of the physics core (`Core`), stadium parameters (`Profile`) and collision geometry (`Reference`). You can change `PhysicsCore2D`, `StadiumReference2D` or `ClassicReference230` for the match and the demos keep playing exactly as before. `python tools/showcase_seal.py` (also run by CI) fails if a sealed file is edited.
- **Editing plays:** the parameters of each play are tuned together. After changing them, run the tests: each play must end in a goal without an unplanned touch.
- **Breakaway recovery assist (live match only):** when the ball carrier runs past the *last* defender while still far from goal (`Profile.BreakawayAssist`), the one or two nearest beaten defenders get up to +16% acceleration, applied only along the direction towards the carrier. It is a catch-up that rewards the attacker and demands effort from the defender: the help shrinks continuously as the gap grows (a great pass or dribble earns less help, a clear breakaway none), and a defender who reacts late, is still turning or runs the wrong way gets nothing because he must already be moving towards the carrier. It also requires the carrier to be on the ball and running at goal, and fades out as the shot gets close. It is a pure function of disc positions and velocities (no replicated state), computed by `PhysicsCore2D` and enabled identically in `LabServer` and `NetPrediction`. The sealed showcase never uses it.
- **Moving the demos to new physics (optional):** copy the live sources over the three sealed `init.luau` files, run `python tools/showcase_seal.py --reseal` and then the tests; plays that no longer score need to be retuned.
- **Loading screen:** a short ReplicatedFirst loader in the menu palette that closes as soon as the menu is ready.

### Match length and ending

`Profile.MatchRules` (seconds): 4:00 of ball-in-play time, golden goal for 40 s if tied, a 5-goal lead wins at once, then both teams return to the wood-floor lobby for a 20 s intermission before the next match (kickoff alternates). During intermission the ball is disabled, player discs respawn in the room and keep moving and colliding with reduced bounce, their profile headshots remain visible, and shirt numbers are hidden. A smaller green practice court is drawn at the right side of the room without a ball. The decision logic is the pure `MatchTiming` module (server: `LocalMatch2D` via `MatchRules2D.evaluateEnd`; HUD: clock pill under the scoreboard), covered by the plain-Luau tests. The clock only runs once the kickoff has been taken. Each goal is tinted with the colour of the team that defends it (posts, a line across the mouth, a faint net floor): attack the other team's colour.

### Settings window

A gear button below **LOBBY** (menu) and beside the chat icon (match HUD) opens an animated settings window (`SettingsPanel`): the home page recedes behind a dimming scrim, the window scales/fades in. **Sonidos** expands to a master slider plus Ambiente, Goles, Silbato, Toque de balón and Hinchada sliders. These drive `SoundGroup`s created in `StadiumAudio` (`Audio:SetMixVolume`), so cue fades are untouched. A **Códigos** footer is always last; the only code today is `test` ("¡Ha funcionado!", see `SettingsModel.Codes`). Settings are saved between sessions: the client asks the server for them once (`SettingsSync` remote, `SettingsServer` script, `SettingsStore` module over the `SimpleSoccerSettings_v1` DataStore) and sends every change a moment after it happens. `SettingsModel.sanitize` filters everything the server stores, so a client can only save known options with valid values. Studio runs session-only, like the emote recents. The window also has an **Arco** toggle: when the ball is within kick reach, a thin white arc appears on that side of your disc, pointing where a kick would send the ball (the line from your disc to the ball, as the physics uses it; softer while the ball is about to be in range, nothing when it is far). It never shows your own movement, which lagged behind the input and felt dizzying. Drawn only for the local player (`Renderer.kickAim`, tested in `run-gui-stadium-tests.luau`).

- **Controles configurables:** the settings window's **Controles** section lists every action for keyboard (move, kick, scoreboard, leave, shop) and gamepad (kick on A, X and R2, scoreboard on L2, settings on Y). Click one, press the new key (Escape cancels); a key already used swaps with its owner, so none is left without one, and **Restablecer** restores the defaults. Bindings live in `SettingsModel` (tested in `run-settings-tests.luau`), are saved with the other settings and are written into the Input Action System bindings and read everywhere keys are checked. Escape, B, the D-pad and the sticks stay reserved. The gamepad part also has a short console help text and an optional short vibration when kicking (`Vibrar` toggle, `HapticService`).
- **Tab / marcador:** holding the scoreboard key (Tab, L2 on a pad) shows `ScoreboardPanel`: your connection quality (`ConnectionQuality`: buena / inestable / mala from ping and jitter, plus the ping in ms) and goals, assists and passes of every player.
- **Resumen final:** the end-of-match card (`MatchStatsTable`) shows the result and goals, assists, passes, shots on target (`MatchPerformance`) and points of each player.
- **Controles táctiles:** on phones and tablets the settings window has size sliders for the joystick and the kick button, an opacity slider and **Mover joystick y botón de tiro**, a drag editor (`TouchInput:beginEdit`). A parked joystick shows its ring at the chosen place and still floats when you touch elsewhere. Positions are saved as screen fractions and clamped on screen.

The window also holds the team colour preference (red–blue, black–white or either), sent when joining a team. The pitch, HUD and menu use the colours most players on the pitch voted for; a tie keeps the colours already in play (the first draw is random), and with nobody playing the menu returns to red–blue. Roblox cannot blur GUI layers, so the background is dimmed and shrunk instead.

### Mobile / touch

On touch-only devices (`TouchEnabled` and no keyboard) `TouchInput` adds a floating thumbstick (left 55% of the screen) and a large kick button (bottom right, inside the device safe area). The stick is quantized to the same 8 directions as the keyboard (deadzone + hysteresis, so the wire format and prediction are unchanged); keyboard/gamepad and touch are merged. The default Roblox touch controls are disabled, the match forces landscape, and the scoreboard shrinks on narrow screens. The direction math is covered by the plain-Luau tests; try the GUI in Studio's device emulator.

## Startup and connection

The client waits for typed RemoteEvent/UnreliableRemoteEvent instances, connects all OnClientEvent listeners, builds the main menu and its locally simulated showcase, then reports the menu as ready. A player does not consume one of the eight match slots while browsing the menu. Picking a team sends a join request; the server allocates a slot on that side only then and sends a reliable bootstrap snapshot. The live stadium and HUD are enabled after ownership is confirmed.

The loader reports the actual preparation stages: local simulation/rule/prediction modules, GUI pitch geometry, initial server snapshot and first render. Avatar thumbnails are requested only for occupied player slots and do not block the match.

## Performance policy

Each showcase play is simulated once, cached and sampled on every rendered frame (`RenderStepped`); the following play is prepared ahead of time. It reuses eight circular player markers, one ball marker, a fixed pool of trail dots and pre-created pitch geometry. It does not download 3D models or stream video, and it stops updating while the team page covers it. Live match rendering reuses the same GUI tokens.

In match, the static pitch (grass, stripes, lines, posts) lives in a single `World` container: following the camera moves one Frame instead of re-laying out dozens of them every frame, and geometry is only rebuilt when the zoom changes. HUD and token properties are written only when their value changes, the diagnostics text is built only when diagnostics are enabled, and the client turns the 3D renderer off (`RunService:Set3dRenderingEnabled(false)`) because the GUI pitch covers the whole screen.

The camera follows the player's disc (the ball for spectators) with a short frame-rate-independent ease, and is clamped to the 840x400 stadium bounds so it never shows empty space beyond the walls. The server drops its catch-up backlog after eight consecutive ticks instead of carrying it forever.

Diagnostics are opt-in through the `EnableSimpleSoccerDiagnostics` attribute on `ReplicatedStorage.SimpleSoccerGame`.

The loader does not claim a fabricated CPU percentage. It reports which local components are being prepared; performance measurements can be collected separately with Roblox profiling tools.

## Network traffic

- Live match traffic (30 Hz state stream, reliable snapshots and stadium audio) is sent only to players who hold a slot. Players in the menu watch the local showcase and receive nothing. With nobody on the pitch the server rewinds the match once and stops simulating it.
- Ball sounds travel as two values (kick or touch, ball speed) on the `StadiumCue` UnreliableRemoteEvent: a lost cue is simply not heard and never delays match events.
- The server builds a full snapshot only when a state packet is due. Latency probes, the event log, laboratory counters and the debug panel exist only with diagnostics enabled; with diagnostics the server broadcasts to everyone, as before.

## Offline verification

GitHub Actions uses the pinned Luau CLI to analyze the pure geometry module, verify remote-listener order and 4v4 wire invariants, then run headless scene, GUI-adapter and network-codec tests. A second workflow reconstructs an editable Roblox Studio .rbxlx place and uploads it as a build artifact.

Local tests (Luau CLI 0.748):

    luau-analyze tests/luau/run-gui-stadium-tests.luau
    luau tests/luau/run-gui-stadium-tests.luau

Open the generated Simple-Soccer-Game-4v4.rbxlx artifact in Roblox Studio using File → Open from File.

## Admin bot commands

Server-only chat commands for authorized users are configured in
`src/ServerScriptService/HaxballLab/AdminCommandConfig/init.luau`. Edit the
`AUTHORIZED_USERNAMES` array there to grant or revoke access. Usernames are matched
case-insensitively against the Roblox username (`Player.Name`), not the display name.
The initial allowlist contains only `zeozatoyt`.

- `/v1`, `/v2`, `/v3` add exactly 1, 2 or 3 bots to the opponent's team, based on the administrator's current side.
- `/v1 a`, `/v2 a`, `/v3 a` add that many bots to the left/red team.
- `/v1 b`, `/v2 b`, `/v3 b` add that many bots to the right/blue team.
- `/v4` fills the opponent's team to four players, based on the administrator's current side.
- `/v4 a` fills the left/red team to four; `/v4 b` fills the right/blue team to four.
- `/nobot` removes all bots from both teams and disables automatic bot balancing. A later `/v1`–`/v4` command enables bot balancing again.

For `/v1`–`/v3`, only open slots on the selected team are filled, up to the requested number.
Bots occupy open slots; a human joining a full team replaces a bot in that same slot.
A team explicitly filled with `/v4` stays full as humans join or leave: a departing human's
vacated slot is restored with a bot. Bot decisions and physics inputs run on the server;
clients only receive and render the authoritative player positions.

## Dynamic stadium audio

### Server-synchronized lobby music

The server plays four user-provided background tracks in the menu and lobby, at a low volume of 0.10. The playlist shuffles the tracks in cycles without repeating the same track at the boundary, and two server-created Sound instances under SoundService crossfade between tracks over 2.4 seconds. All lobby listeners on a server hear the same server-controlled track; players who are in or spectating a match mute this music group locally. Music stops when no lobby listeners remain and resumes when a player returns to the menu or lobby.

Track asset IDs: 140478223956093, 72812971093957, 74253903566892 and 138093472752444.

The soundtrack is client-rendered from eight uploaded audio assets. The continuous ambience alternates among the six curated normal-bed regions and the separately uploaded Stadium Ambient Loop 7 (asset ID 89486278963713); the Soccer ball sound upload (asset ID 105073190508472) supplies ball-kick and player-ball contact impacts. The server remains authoritative for match outcomes and sends compact StadiumEvent and StadiumCue messages to the players in the match; clients never send audio or gameplay decisions back to the server.

- StadiumAudioCatalog stores asset IDs and curated playback regions in seconds. Its ambient playlist contains exactly seven choices: six regions from the original normal-crowd upload plus the full 45.035-second Stadium Ambient Loop 7.
- StadiumAudio randomly rotates through those seven ambience choices on two SoundService tracks with a 2.2-second crossfade. It avoids selecting the same playlist entry twice in a row, clamps each region to the loaded Sound.TimeLength, and falls back to another available ambient asset if one fails to load.
- MatchAudioEvents emits conservative context events (fastBreak, dangerousAttack, nearMiss, sustainedPressure) from authoritative ball position and velocity. Confirmed goalScored, kickoffReset, kickoffComplete and matchFinished events come from match rules.
- CrowdChantDirector is an extension point for verified chant recordings. No clip in the current eight-asset set is registered as a chant: generic crowd reactions are deliberately not mislabeled as organized chanting.

Playback uses Sound.PlaybackRegionsEnabled and Sound.PlaybackRegion, so each curated region is played from its uploaded ID without a separate asset for every moment. The client applies fades, event cooldowns and region variation to avoid abrupt changes or repetitive crowd bursts.

### Soccer-ball impact selection and dispatch

The source MP3 is 8.594286 s long, stereo at 44.1 kHz. Seven isolated transient regions were measured; the playback windows include short pre-roll and decay margins.

| Clip | Playback region (s) | Active transient (s) | RMS | Peak | Decision |
|---|---:|---:|---:|---:|---|
| 1 | 0.420–0.565 | 0.457–0.523 | 0.155 | 0.846 | Use |
| 2 | 1.525–1.665 | 1.566–1.624 | 0.082 | 0.448 | Skip: quieter and similar to clip 1 |
| 3 | 3.415–3.845 | 3.454–3.725 | 0.225 | 0.995 | Use |
| 4 | 4.075–4.215 | 4.112–4.177 | 0.072 | 0.376 | Use: distinct lower-frequency profile |
| 5 | 4.515–4.705 | 4.553–4.665 | 0.173 | 0.784 | Use |
| 6 | 6.905–7.145 | 6.946–7.094 | 0.237 | 0.973 | Use |
| 7 | 8.015–8.125 | 8.051–8.068 | 0.038 | 0.121 | Skip: only about 20 ms of detected active audio |

These are acoustic descriptions, not labels such as “header”, “volley” or “bounce”: the source contains no annotations proving those categories.

A match ball sound is published only after PhysicsCore2D reports either an accepted kick or a real player-ball discContact. Pressing the kick button without reaching the ball remains silent. Because a player pushing the ball collides with it on almost every tick, `BallSoundGate` (shared by the server and the menu showcase) decides what is audible:

- a kick, unless another kick sounded less than 8 ticks ago (133 ms at 60 Hz); a preceding touch never silences it, and on the client it cuts whatever is still playing (a touch, or the tail of an earlier kick);
- a touch at least 8 ticks after the last ball sound that is a new contact (none from that player in the previous 6 ticks), a firm bounce (closing speed of 0.8 units per tick or more), or the next tap of a travelling dribble (ball speed 1.0 or more, at most one tap every 20 ticks).

The client uses a dedicated SoccerBallImpact SoundService channel, preloads it, and never overlaps one-shots. Kicks choose among clips 1, 3, 4, 5 and 6; dribble touches use the shorter, stronger clips 1, 5 and 6. Both paths avoid immediate clip repetition. Ball-touch volume is 0.25–0.34 and kick volume is 0.30–0.38, scaled by ball speed. Touch clips are kept to roughly 0.18–0.28 seconds of channel occupancy; kick clips retain longer occupancy against touches where their measured regions require it. The menu showcase uses the same playback controller and gate, driven by the kick and contact ticks recorded in its deterministic 60 Hz physics replay, not by guessed animation timing.

### Verified event-to-sound dispatch

All playback is performed locally by `StadiumAudio` after the client receives the server's `StadiumEvent` (match events) or `StadiumCue` (ball sounds). `matchSync` starts the continuous ambience at a fixed resting volume; match events below map to the actual runtime branches in `StadiumAudio:HandleEvent`.

| Server event | SoundService channel | Catalog asset / behavior |
|---|---|---|
| `matchSync` | `StadiumCrowd_A/B` | Randomly selects one of six `Normal` regions or `AmbientLoop7`; crossfades continuously |
| `StadiumCue` | `SoccerBallImpact` | One region from clips 1, 3, 4, 5 or 6 for kicks, 1, 5 or 6 for audible touches |
| `kickoffReset` | `StadiumTransition` | `Falling` region |
| `kickoffComplete` | `StadiumWhistleCandidate` | `Whistles` region |
| `kickoffTimeout` | `StadiumWhistleCandidate` + `StadiumTransition` | `Whistles` + `Rising` |
| `goalScored` | `StadiumGoalReaction` + `StadiumTransition` | `Sustained` + `Rising`; falls back to `ShortReaction` on the shot channel if the goal cue cannot be queued |
| `shotOnTarget` | `StadiumShotReaction` | `ShortReaction` |
| `shotAttempt` | `StadiumTransition` | `Rising` |
| `fastBreak` | `StadiumTransition` + `StadiumCrowdReaction` | `Rising` + `ShortReaction` |
| `dangerousAttack` / `boxThreat` | `StadiumTransition` | `Rising` |
| `nearMiss` | `StadiumShotReaction` | `ShortReaction` |
| `sustainedPressure` | `StadiumCrowdReaction` | `Sustained` |
| `matchFinished` | `StadiumWhistleCandidate` + `StadiumGoalReaction` | `Whistles` + `Sustained` |

A crowd reaction holds the ambient volume for a few seconds; a smaller reaction cannot cut a bigger one short (goal and final whistle first, then the kickoff timeout, then ordinary play).

`CrowdChantDirector` remains an unconfigured extension point, so it does not play any chant. Ambient Loop 7 is background ambience only; no goal or match event directly fires it.

The whistle asset is treated as a set of whistle-like candidates, not certified referee-only recordings. Crowd reactions and sustained swells are contextual crowd sounds, not goal-specific recordings.

## Stadium reactions and kickoff possession

The match server publishes confirmed goal, kickoff and final-phase events, plus contextual shot-on-target, shot-attempt, box-threat, near-miss, fast-break and sustained-pressure cues. Shot classification is based on accepted ball-kick events and a projected ball path; it is a presentation hint, not a claim that a goal was scored.

A goal has a dedicated priority audio channel so it cannot be silently blocked by an overlapping near-miss or crowd-reaction clip. Cue assets are loaded before playback (immediately when already decoded), the playback region is re-applied after loading, and with diagnostics enabled SoundService attributes record the last event/cue state to help diagnose permission or load failures.

Kickoff possession is restricted to the assigned team until it takes the first touch that moves the ball. If it does not do so within 420 playing ticks (7 seconds at the 60 Hz simulation rate), the server clears the kickoff restriction and permits the opponent to kick/take the ball. If the assigned team has nobody on the pitch, the kickoff passes to the team that does. The countdown does not run during the goal pause or the pre-kickoff phase. The existing whistle-like and transition assets cover the timeout; no seventh upload is required.

## Stat ratings (issue #13)

Every human has six stat ratings between 40 and 99 (movilidad, disparo, pase, regate, defensa, físico), kept between matches in the `SimpleSoccerRatings_v1` DataStore (session-only in Studio). Each stat is the average of its sub-stats, which are what is really rated and saved (`PlayerRatings.Subs`): ritmo and constancia; definición, tiros lejanos, potencia de disparo and posicionamiento; precisión and creación; eficacia and conducción; anticipación and recuperación; duelos ganados and intervención. A match raises a sub-stat by 6 at most (only a perfect match in it), lowers it by 5 at most, and leaves it alone when there is no evidence. Near 99 the same match is worth much less, so 99 takes roughly a hundred matches of 80% performance. Each play style multiplies the gain of the stats it is made for (never past +6). There is no interface yet: the profile (issue #12) will read the saved ratings. All thresholds live in `PlayerRatings.Tuning` and `MatchPerformance.Contest`; they are first values, to be tuned with real matches.
