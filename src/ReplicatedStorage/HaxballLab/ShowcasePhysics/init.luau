-- Sealed physics of the main-menu showcase.
--
-- The demonstration plays are tuned to one exact simulation, so they run on this private copy of the
-- physics core (Core), the stadium parameters (Profile) and the collision geometry (Reference).
-- Changing PhysicsCore2D, StadiumReference2D or ClassicReference230 changes the match, never the demos.
-- Do not edit the three children by hand; tools/showcase_seal.py verifies them. See README.md.
return table.freeze({
	version = "classic-1",
	Core = require(script:WaitForChild("Core")),
	Profile = require(script:WaitForChild("Profile")),
	Reference = require(script:WaitForChild("Reference")),
})
