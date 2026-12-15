#!/usr/bin/env python3
"""Source-text invariants that no behaviour test covers yet. Every failure is listed, not only the first.

Prefer a Luau test or a simulator check; add a line to INVARIANTS only when neither can see the rule.
"""
import ast
import os
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent

INVARIANTS = r"""
from pathlib import Path
import json
client = Path("src/ReplicatedStorage/HaxballLab/LabClient/init.server.luau").read_text()
prediction = Path("src/ReplicatedStorage/HaxballLab/NetPrediction/init.luau").read_text()
server = Path("src/ServerScriptService/HaxballLab/LabServer/init.server.luau").read_text()
session = Path("src/ServerScriptService/HaxballLab/MatchSession/init.luau").read_text()
server += "\n" + session  # Phase 2 moves per-match logic into MatchSession
codec = Path("src/ReplicatedStorage/HaxballLab/NetCodec/init.luau").read_text()
net_server = Path("src/ServerScriptService/HaxballLab/NetServer/init.luau").read_text()
allocator = Path("src/ReplicatedStorage/HaxballLab/RosterAllocator/init.luau").read_text()
profile = Path("src/ReplicatedStorage/HaxballLab/StadiumReference2D/init.luau").read_text()
menu = Path("src/ReplicatedStorage/HaxballLab/MenuPreview/init.luau").read_text()
boot = Path("src/ReplicatedFirst/SimpleSoccerBoot/init.client.luau").read_text()
main_menu = Path("src/ReplicatedStorage/HaxballLab/MainMenu/init.luau").read_text()
match = Path("src/ServerScriptService/HaxballLab/LocalMatch2D/init.luau").read_text()
profile_rules = Path("src/ReplicatedStorage/HaxballLab/StadiumReference2D/init.luau").read_text()
renderer = Path("src/ReplicatedStorage/HaxballLab/GuiStadiumRenderer/init.luau").read_text()
players_config = json.loads(Path("src/Players/instance.json").read_text())
lighting_config = json.loads(Path("src/Lighting/instance.json").read_text())
lighting_properties = next(field["children"] for field in lighting_config["fields"] if field["tag"] == "Properties")
lighting_values = {prop["attributes"].get("name"): prop.get("text") for prop in lighting_properties}
assert "local studsPerUnit = StadiumProfile2D.Presentation.studsPerUnit" in client
assert "SCALE\n)" not in client, "undefined legacy SCALE format argument remains"
for remote in ("snapshotRemote.OnClientEvent:Connect", "stateStream.OnClientEvent:Connect", "controlRemote.OnClientEvent:Connect"):
    assert remote in client, f"missing event listener: {remote}"
assert client.index("snapshotRemote.OnClientEvent:Connect") < client.index("local NetCodec = require")
assert client.index("stateStream.OnClientEvent:Connect") < client.index('WaitForChild("SimpleSoccerControls"')
assert "SimpleSoccerControls" in client and "Simple SoccerGameplay" not in client
assert client.index("stateStream.OnClientEvent:Connect") < client.index("GuiStadiumRenderer.new")
# Local prediction is isolated to the player's own disc and guarded before it is drawn.
assert "pred.model = NetPrediction.new(pred.options)" in client
assert "model:advance(" in client and "gate:resolve(" in client
assert "styleOf = function()" in client and "styleState.equipped" in client
assert 'lab:GetAttribute("PredictionEnabled") == false' in client
assert "model:setTiming(estimatedTick and presentation.offset or nil, inputLead)" in client
assert "local lead = math.min(inputLead, pred.maxLead)" in client
assert "if now - lastAuthorityAt > 0.2 then" in client and "errorUnits = math.huge" in client
gate = Path("src/ReplicatedStorage/HaxballLab/PredictionGate/init.luau").read_text()
assert "function Gate:resolve(" in gate and "smallestGap(x, y, radius, others, count) < 0" in gate
assert "PlayStyles.apply(self.world.discs[1 + self.playerBase + slot], self.worldStyle)" in prediction
assert "continuousCollisionSubsteps = true" in session
assert "continuousCollisionSubsteps = true" in prediction
# Match all actors on one timestamp to prevent future-predicted local discs overlapping buffered remotes.
assert "while world.tick < goal do" in prediction
assert "local maxSteps = clocked and 3 or math.huge" not in prediction
assert "Push the drawn local disc out" not in client
assert "own.x += dx * push" not in client
# Catch-up remains bounded relative to the latest authoritative state.
assert "confirmedTick + (clocked and MAX_AHEAD_TICKS or LEGACY_MAX_AHEAD_TICKS)" in prediction
assert client.index("controlRemote.OnClientEvent:Connect") < client.index("GuiStadiumRenderer.new")
assert client.index("GuiStadiumRenderer.new") < client.index('controlRemote:FireServer("ready")')
assert 'WaitForChild("Remotes"' in client and 'WaitForChild("Remotes"' in server
assert "PlayerCount = 8" in profile and "PlayersPerTeam = 4" in profile
assert "STATE_BYTES = 72 + 8 * 41" in codec and "4v4 state required" in codec
assert "RosterAllocator.nextSlot" in client or "RosterAllocator.nextSlot" in server
assert "two equal teams" in allocator
assert 'userId ~= 0 and userId % 1 == 0' in allocator
assert "persistent = userId > 0" in server
assert "ownSlot = nonce" in client
assert "function MainMenu:onBusy()" in main_menu and "function MainMenu:onRejected()" in main_menu
assert "RunService.RenderStepped:Connect" in boot
assert "task.wait(frameDuration)" not in boot
assert "keyframes" not in boot, "the loader must not ship a hand-keyframed match"
assert "task.wait(0.1)" not in boot, "boot screen must not poll attributes"
assert "Set3dRenderingEnabled(false)" in client and "clampCamera" in Path("src/ReplicatedStorage/HaxballLab/GuiStadiumRenderer/init.luau").read_text()
assert "EnableSimpleSoccerDiagnostics" in client and "EnableSimpleSoccerDiagnostics" in server
assert 'controlRemote:FireServer("join", team, preference, player:GetAttribute("SimpleSoccerRoomId"))' in client and "pcall(assignMatchSlot, player, nonce)" in server
assert 'SetAttribute("RosterRed"' in server and 'GetAttribute("RosterRed")' in main_menu
assert "MainMenu.new" in client and "showTeams" in main_menu and "options.Preview" not in main_menu, "the home page no longer runs the demo; the shop does"
assert 'menuButton(home, 0.94' in main_menu and 'options.shop:button(home' in main_menu
# The 2D lobby is the home page: JUGAR (button or E) leaves it, E/Q drive the treadmill; no LOBBY page or plates.
assert '"LobbyRoomHost"' in main_menu and "function MainMenu:_play()" in main_menu and "Enum.KeyCode.E" in main_menu
assert "Enum.KeyCode.Q" in main_menu and "requestBelt" in main_menu and "_onTreadmill" in main_menu
assert "LobbyButton" not in main_menu and "LobbyPage" not in main_menu and "openLobby" not in main_menu and "Plates" not in main_menu
lobby_view = Path("src/ReplicatedStorage/HaxballLab/LobbyView/init.luau").read_text()
lobby_server = Path("src/ServerScriptService/HaxballLab/LobbyServer/init.server.luau").read_text()
lobby_client = Path("src/ReplicatedStorage/HaxballLab/LobbyClient/init.luau").read_text()
assert '"LobbyFloor"' in lobby_view and '"PracticeCourt"' in lobby_view
# The lobby has a treadmill, Ronaldo/Messi statues and a practice court. Team plates are gone: JUGAR leads to the rooms.
assert '"TreadmillBelt"' in lobby_view and '"RonaldoStatue"' in lobby_view and '"MessiStatue"' in lobby_view and "setBeltLevel" in lobby_view
# Emotes are selected client-side and persisted/relayed through server-side validation.
assert '"EmotePanel"' in main_menu and "requestEmote" in main_menu and "LobbyWorld.EmoteGroups" in main_menu
assert "EmoteStore" in lobby_server and "SimpleSoccerEmotes_v1" in lobby_server and "onRecents" in main_menu
assert 'sendToRoom(controlRemote, "emote"' in lobby_server and "LobbyWorld.Emotes[value]" in lobby_server
assert "setPlates" not in lobby_view and "onPlate" not in client and '"plate"' not in lobby_server
assert 'sendToRoom(controlRemote, "belt"' in lobby_server and "changeBelt" in lobby_server
assert '"matchLeft"' in server and "sendHumansToLobby" in server and "releaseMatchSlot" in server
assert 'kind == "matchLeft"' in client and "returnToLobby" in client and "mainMenu:showLobby(notice)" in client
# The waiting room is a real shared room: a mounted view, a client, and a server that simulates it.
assert "self:_mountLobby()" in main_menu and "lobby:enter()" in main_menu and "lobby:leave()" in main_menu
assert "lobbyClient = client" in client and "lobbyClient:update(dt, move, kick)" in client
assert 'SetAttribute("SimpleSoccerInMatch", matchState.phase ~= "finished")' in server
assert 'participant:SetAttribute("SimpleSoccerInMatch", not isIntermission)' in server
assert 'IN_MATCH = "SimpleSoccerInMatch"' in lobby_server
assert 'local LobbyViewModule = require(lab:WaitForChild("LobbyView"))' in client
assert 'intermissionLobbyView = LobbyViewModule.new(lobbyRoomHost' in client
assert "showIntermissionRoom()" in client and "hideIntermissionRoom()" in client.split("returnToLobby = function")[1]
assert 'local intermissionActive = latest ~= nil and ownSlot ~= nil and latest.matchPhase == "finished"' in client
assert 'lobbyClient:enter()' in client and 'lobbyClient:leave()' in client
assert "if room:count() == 0 then" in lobby_server, "the lobby must not simulate an empty room"
assert ":FireAllClients(" not in lobby_server, "lobby traffic goes only to the people inside"
assert "playerBase = 0" in lobby_client and "LobbyWorld.newWorld" in lobby_client
assert 'Name = "LobbyRoomFrame"' in renderer and 'CANCHA DE PRÁCTICA' in renderer
assert "LOBBY_SPAWNS" in match and "player.x, player.y = spawn.x, spawn.y" in match
assert "restartSeconds = 20" in profile_rules and "self.endRules.restartTicks - self.finishedTicks" in match
assert "Core.stepWorld(s.coreWorld, inputs)" in match and "state.ball.enabled = not active" in match
assert "player.bCoef = active" in match and "setLobbyMode" in renderer
assert 'Name = "SimpleSoccerLobby"' in client and 'label = latest.matchPhase == "finished" and ""' in client
assert "Core.stepWorld(world, inputs)" in menu and "TICK_RATE = 60" in menu
audio = Path("src/ReplicatedStorage/HaxballLab/StadiumAudio/init.luau").read_text()
audio_catalog = Path("src/ReplicatedStorage/HaxballLab/StadiumAudioCatalog/init.luau").read_text()
assert "stadiumAudio:PlayBallImpact(" in client
assert "ballImpacts = ballImpacts" in menu and "impact.ballSpeed" in menu
assert "publishAll(matchAudioEvents:ObserveBallKick" in server and "ObserveBallContact" in server
assert "ballSoundGate = BallSoundGate" in server and "ballSoundGate = require" in client
# Network budget is checked by behaviour in the network_changes scenario.
assert "stadiumCueRemote.OnClientEvent:Connect" in client
assert "elseif showDiagnostics then" in client and "showDiagnostics and buildDiagnostics()" in client
assert "PlayBallImpact" in audio and "BallTouchSelections" in audio
assert "105073190508472" in audio_catalog
assert "BallTouchSelections = { 1, 5, 6 }" in audio_catalog
assert "BallImpactSelections = { 1, 3, 4, 5, 6 }" in audio_catalog
tree = Path("src/ReplicatedStorage/HaxballLab/instance.json").read_text()
assert all(name in tree for name in ("MenuPreview", "ShowcasePlays", "MainMenu", "ShowcasePhysics"))
assert 'physics = require(lab:WaitForChild("ShowcasePhysics"))' in client
sealed = Path("src/ReplicatedStorage/HaxballLab/ShowcasePhysics/init.luau").read_text()
assert all(f'require(script:WaitForChild("{name}"))' in sealed for name in ("Core", "Profile", "Reference"))
assert "hostFrame" in Path("src/ReplicatedStorage/HaxballLab/GuiStadiumRenderer/init.luau").read_text()
performance = Path("src/ServerScriptService/HaxballLab/MatchPerformance/init.luau").read_text()
assert "function Performance.CalculateMoney" in performance
assert "playedFullMatch" in performance and "ownGoals" in performance
assert 'DataStoreService:GetDataStore("SimpleSoccerWallet_v1")' in server
assert 'if event.kind == "matchFinished" then' in server and "awardMatchMoney(result)" in server
assert "recentTransactions" in server and "UpdateAsync" in server
assert 'label(home, "HubWallet"' in main_menu and "function MainMenu:_refreshMoney()" in main_menu
assert 'Name = "LobbyWalletBalance"' in client and "lobbyWalletLabel.Parent = lobbyGui" in client
assert "player = player," in client
# The client must wait until the server's authoritative join handler is ready.
assert 'lab:SetAttribute("SimpleSoccerServerReady", false)' in server
assert 'lab:SetAttribute("SimpleSoccerServerReady", true)' in server
assert "serverReadyDeadline" in client
assert client.index('SimpleSoccerServerReady') < client.index('local MainMenu = require(lab:WaitForChild("MainMenu"))')
# Wallet sync must use the Player instance so negative Studio UserIds also update.
assert "local target = profile and profile.player" in server
assert "Players:GetPlayerByUserId(userId)" not in server
# A successful slot allocation is acknowledged before optional sync work can fail.
join_handler = session[session.index("function session:HandleControl"):]
assert "pcall(assignMatchSlot, player, nonce)" in join_handler
assert join_handler.index('controlRemote:FireClient(player, "joined", slot)') < join_handler.index("reconcileBots()")
# The starting wallet value is displayed as $0 rather than a loading placeholder.
assert '"💵 CARGANDO..."' not in client and '"💵 CARGANDO..."' not in main_menu
assert "formatWalletMoney(balance)" in client and "formatMoney(balance)" in main_menu
print("PASS: server-authoritative match rewards and lobby-only USD wallet")
print("PASS: robust join acknowledgement and Studio wallet synchronization")
print("PASS: early event listeners, correct input path, 4v4 roster and state codec")
player_props = next(field["children"] for field in players_config["fields"] if field["tag"] == "Properties")
player_values = {prop["attributes"].get("name"): prop.get("text") for prop in player_props}
assert player_values.get("MaxPlayersInternal") == "28"
assert player_values.get("PreferredPlayersInternal") == "28"
# LightingStyle and PrioritizeLightingQuality are serialized in the place, not assigned
# by runtime Luau (Roblox guards these writes with PluginOrOpenCloud).
assert lighting_values.get("LightingStyle") == "0", "Lighting must be authored as Realistic in Studio"
assert lighting_values.get("PrioritizeLightingQuality") == "true"
menu_constructor = main_menu[main_menu.index("function MainMenu.new"):main_menu.index("function MainMenu:_refreshCards()")]
assert "self:_buildHubHome()" in menu_constructor
assert "self:_mountLobby()" in menu_constructor, "the returned lobby page must be mounted with the Hub menu"
assert "self:_startShowcase()" not in menu_constructor, "the showcase must not start from the menu"
print("PASS: 28-player cap, standard R15 avatar loading, stadium plaza and smooth Hub motion")
print("PASS: render-frame loader, team selection and physics-driven showcase")
"""

# Text that must not appear in any runtime script.
FORBIDDEN = [
    (r"predictionGhost|CurrentCamera|fitCamera|CFrame\.lookAt|Instance\.new\(\"Part\"\)|playerDisc|ballDisc|"
     r"geometryVisuals|renderLine", ["src/ReplicatedStorage/HaxballLab/LabClient"], 0, "legacy 3D renderer"),
    (r"Haxball|Node-", ["src/ReplicatedStorage/HaxballLab", "src/ServerScriptService/HaxballLab"], re.I,
     "legacy branding"),
    (r"WaitForChild\(\"HaxballLab\"|\.HaxballLab", ["src/ReplicatedStorage", "src/ServerScriptService"], re.I,
     "old ReplicatedStorage folder"),
]


def main():
    os.chdir(ROOT)
    failures, total = [], 0
    scope = {"__name__": "invariants"}
    for node in ast.parse(INVARIANTS).body:
        total += isinstance(node, (ast.Assert, ast.For))
        try:
            exec(compile(ast.Module([node], []), "invariants", "exec"), scope)
        except Exception as problem:  # a missing marker raises ValueError, not AssertionError
            failures.append("%s  (%s: %s)" % (ast.unparse(node)[:200], type(problem).__name__, problem))
    for pattern, folders, flags, label in FORBIDDEN:
        total += 1
        for folder in folders:
            for path in sorted(pathlib.Path(folder).rglob("*.luau")):
                for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
                    if re.search(pattern, line, flags):
                        failures.append("%s: %s:%d" % (label, path, number))
    for failure in failures:
        print("FAIL " + failure)
    print("%d source checks, %d failures" % (total, len(failures)))
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
