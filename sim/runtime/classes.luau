-- The part of the Roblox class API the game uses. A script that touches a member missing here
-- fails exactly like in Studio ("X is not a valid member of Y"); if the member does exist in
-- Roblox, add it here. sim/validate_api.py checks these names against Roblox's API dump.
local Classes = {}

-- `NONE` declares a property whose default is nil (instance references and the like).
local NONE = setmetatable({}, { __tostring = function() return "nil" end })
Classes.NONE = NONE

function Classes.build(types, enum)
	local Vector2, Color3, UDim, UDim2 = types.Vector2, types.Color3, types.UDim, types.UDim2
	local list = {}
	local function class(name, super, props, events)
		list[name] = { name = name, super = super, props = props or {}, events = events or {} }
	end

	class("Object", nil)
	class("Instance", "Object", { Archivable = true },
		{ "ChildAdded", "ChildRemoved", "DescendantAdded", "DescendantRemoving",
			"Destroying", "AncestryChanged", "AttributeChanged", "Changed" })
	class("Folder", "Instance")
	class("Configuration", "Instance")
	class("DataModel", "Instance", { JobId = "simulation-server", PlaceId = 1000, PrivateServerId = "", PrivateServerOwnerId = 0 })
	class("Workspace", "Instance", { CurrentCamera = NONE })
	class("Lighting", "Instance", {
		ClockTime = 14, Brightness = 2, Ambient = Color3.new(0, 0, 0),
		OutdoorAmbient = Color3.fromRGB(70, 70, 70), GlobalShadows = true, ShadowSoftness = 0.2,
		LightingStyle = enum.LightingStyle.Realistic, PrioritizeLightingQuality = true,
		ColorShift_Top = Color3.new(0, 0, 0), ColorShift_Bottom = Color3.new(0, 0, 0),
	})
	class("Camera", "Instance", {
		CameraType = enum.CameraType.Custom, CameraSubject = NONE, CFrame = NONE, FieldOfView = 70,
	})
	class("PostEffect", "Instance", { Enabled = true })
	class("ColorCorrectionEffect", "PostEffect", {
		Brightness = 0, Contrast = 0, Saturation = 0, TintColor = Color3.new(1, 1, 1),
	})
	class("BloomEffect", "PostEffect", { Intensity = 1, Size = 24, Threshold = 2 })
	class("SunRaysEffect", "PostEffect", { Intensity = 0.25, Spread = 1 })
	class("Atmosphere", "Instance", {
		Density = 0.3, Offset = 0, Color = Color3.fromRGB(199, 199, 199),
		Decay = Color3.fromRGB(106, 112, 125), Glare = 0, Haze = 0,
	})
	class("ReplicatedStorage", "Instance")
	class("ReplicatedFirst", "Instance")
	class("ServerScriptService", "Instance")

	class("LuaSourceContainer", "Instance")
	class("BaseScript", "LuaSourceContainer", { Enabled = true, Disabled = false, RunContext = enum.RunContext.Legacy })
	class("Script", "BaseScript")
	class("LocalScript", "Script")
	class("ModuleScript", "LuaSourceContainer")

	class("BaseRemoteEvent", "Instance")
	class("RemoteEvent", "BaseRemoteEvent", {}, { "OnServerEvent", "OnClientEvent" })
	class("UnreliableRemoteEvent", "BaseRemoteEvent", {}, { "OnServerEvent", "OnClientEvent" })
	class("BindableFunction", "Instance", { OnInvoke = NONE })

	class("InputContext", "Instance", { Enabled = true, Priority = 1000, Sink = false })
	class("InputAction", "Instance", { Enabled = true, Type = NONE }, { "Pressed", "Released", "StateChanged" })
	class("InputBinding", "Instance", { KeyCode = NONE, Up = NONE, Down = NONE, Left = NONE, Right = NONE })

	-- Services ------------------------------------------------------------------
	class("Players", "Instance", { LocalPlayer = NONE, CharacterAutoLoads = true }, { "PlayerAdded", "PlayerRemoving" })
	class("DataStoreService", "Instance")
	class("HttpService", "Instance")
	class("MemoryStoreService", "Instance")
	class("LocalizationService", "Instance")
	class("MarketplaceService", "Instance", {}, { "PromptGamePassPurchaseFinished" })
	class("TeleportService", "Instance", {}, { "TeleportInitFailed" })
	class("TeleportOptions", "Instance", { ReservedServerAccessCode = "", ServerInstanceId = "" })
	class("Player", "Instance", { UserId = 0, DisplayName = "", Character = NONE },
		{ "Chatted", "CharacterAdded", "CharacterRemoving" })
	class("PlayerGui", "Instance", { ScreenOrientation = NONE, CurrentScreenOrientation = NONE })
	class("PlayerScripts", "Instance")
	class("RunService", "Instance", {}, { "Heartbeat", "RenderStepped", "Stepped", "PreSimulation", "PostSimulation", "PreRender" })
	class("TweenService", "Instance")
	class("Tween", "Instance", {}, { "Completed" })
	class("UserInputService", "Instance",
		{ TouchEnabled = false, KeyboardEnabled = true, GamepadEnabled = false, MouseEnabled = true },
		{ "TouchStarted", "TouchMoved", "TouchEnded", "InputBegan", "InputChanged", "InputEnded",
			"WindowFocused", "WindowFocusReleased", "LastInputTypeChanged", "GamepadConnected", "GamepadDisconnected" })
	class("GuiService", "Instance", { AutoSelectGuiEnabled = true, GuiNavigationEnabled = true, SelectedObject = NONE })
	class("StarterGui", "Instance")
	class("TextService", "Instance")
	class("TextChatService", "Instance")
	class("ContentProvider", "Instance")
	class("SoundService", "Instance")
	class("SoundGroup", "Instance", { Volume = 0.5 })
	class("Sound", "Instance", {
		SoundId = "", Volume = 0.5, Looped = false, PlaybackSpeed = 1, PlaybackRegionsEnabled = false,
		PlaybackRegion = types.NumberRange.new(0, 60000), SoundGroup = NONE, TimePosition = 0,
		RollOffMaxDistance = 10000,
	}, { "Ended", "Loaded", "Stopped", "Played" })

	-- Structural 3D classes; the simulator verifies the tree and movement, not rendering.
	class("Model", "Instance", { ModelStreamingMode = enum.ModelStreamingMode.Default })
	class("BasePart", "Instance", {
		Anchored = false, CanCollide = true, CanTouch = true, CanQuery = true, CastShadow = true,
		CFrame = types.CFrame.new(), Position = types.Vector3.new(0, 0, 0), Size = types.Vector3.new(4, 1, 2),
		Orientation = types.Vector3.new(0, 0, 0),
		Color = Color3.fromRGB(163, 162, 165), Transparency = 0,
		Material = enum.Material.Plastic, TopSurface = enum.SurfaceType.Smooth,
		BottomSurface = enum.SurfaceType.Smooth, AssemblyLinearVelocity = types.Vector3.new(0, 0, 0),
		AssemblyAngularVelocity = types.Vector3.new(0, 0, 0),
	})
	class("Part", "BasePart", { Shape = enum.PartType.Block })
	class("MeshPart", "BasePart")
	class("Attachment", "Instance", { CFrame = types.CFrame.new() })
	class("Motor6D", "Instance", { Part0 = NONE, Part1 = NONE, C0 = types.CFrame.new(), C1 = types.CFrame.new() })
	class("Weld", "Instance", { Part0 = NONE, Part1 = NONE, C0 = types.CFrame.new(), C1 = types.CFrame.new() })
	class("AnimationConstraint", "Instance", { Attachment0 = NONE, Attachment1 = NONE })
	class("RigidConstraint", "Instance", { Attachment0 = NONE, Attachment1 = NONE })
	class("WorldModel", "Model")
	class("ProximityPrompt", "Instance", {
		ActionText = "", ObjectText = "", HoldDuration = 0, MaxActivationDistance = 10,
		RequiresLineOfSight = true, Enabled = true,
	}, { "Triggered", "TriggerEnded", "PromptButtonHoldBegan", "PromptButtonHoldEnded" })
	class("Humanoid", "Instance", {
		AutoRotate = true, WalkSpeed = 16, Health = 100, MaxHealth = 100,
		RigType = enum.HumanoidRigType.R15, MoveDirection = types.Vector3.new(0, 0, 0),
	}, { "Died", "Running", "Jumping", "StateChanged" })

	-- GUI -----------------------------------------------------------------------
	class("GuiBase2d", "Instance", { AutoLocalize = true })
	class("LayerCollector", "GuiBase2d", {
		Enabled = true, ResetOnSpawn = true, ZIndexBehavior = enum.ZIndexBehavior.Sibling,
	})
	class("SurfaceGui", "LayerCollector", {
		Face = enum.NormalId.Front, SizingMode = enum.SurfaceGuiSizingMode.FixedSize, PixelsPerStud = 50,
		LightInfluence = 1,
	})
	class("ScreenGui", "LayerCollector", {
		DisplayOrder = 0, IgnoreGuiInset = false, ScreenInsets = enum.ScreenInsets.CoreUISafeInsets,
		ClipToDeviceSafeArea = true,
	})
	class("GuiObject", "GuiBase2d", {
		Active = false, AnchorPoint = Vector2.new(0, 0), AutomaticSize = enum.AutomaticSize.None,
		BackgroundColor3 = Color3.fromRGB(163, 162, 165), BackgroundTransparency = 0,
		BorderColor3 = Color3.fromRGB(27, 42, 53), BorderSizePixel = 1, ClipsDescendants = false,
		Interactable = true, LayoutOrder = 0, Position = UDim2.new(0, 0, 0, 0), Rotation = 0, Selectable = false,
		Size = UDim2.new(0, 0, 0, 0), SizeConstraint = enum.SizeConstraint.RelativeXY, Visible = true, ZIndex = 1,
	}, { "InputBegan", "InputChanged", "InputEnded", "MouseEnter", "MouseLeave", "MouseMoved",
		"SelectionGained", "SelectionLost" })
	class("Frame", "GuiObject")
	class("ViewportFrame", "GuiObject", {
		CurrentCamera = NONE, Ambient = Color3.fromRGB(200, 200, 200), LightColor = Color3.fromRGB(140, 140, 140),
		LightDirection = types.Vector3.new(-1, -1, -1), ImageColor3 = Color3.new(1, 1, 1), ImageTransparency = 0,
	})
	class("CanvasGroup", "GuiObject", { GroupTransparency = 0, GroupColor3 = Color3.new(1, 1, 1) })
	class("ScrollingFrame", "GuiObject", {
		Active = true, CanvasSize = UDim2.new(0, 0, 2, 0), CanvasPosition = Vector2.new(0, 0),
		AutomaticCanvasSize = enum.AutomaticSize.None, ScrollingEnabled = true, ScrollBarThickness = 12,
		ScrollBarImageColor3 = Color3.new(1, 1, 1), ScrollBarImageTransparency = 0,
		ScrollingDirection = enum.ScrollingDirection.XY,
	})
	local text = {
		Text = "Label", TextColor3 = Color3.fromRGB(27, 42, 53), TextSize = 14, Font = enum.Font.Legacy,
		TextScaled = false, TextWrapped = false, RichText = false, TextTransparency = 0,
		TextStrokeColor3 = Color3.new(0, 0, 0), TextStrokeTransparency = 1, LineHeight = 1,
		TextXAlignment = enum.TextXAlignment.Center, TextYAlignment = enum.TextYAlignment.Center,
		TextTruncate = enum.TextTruncate.None,
	}
	local function with(extra)
		local merged = {}
		for key, value in pairs(text) do
			merged[key] = value
		end
		for key, value in pairs(extra) do
			merged[key] = value
		end
		return merged
	end
	class("GuiLabel", "GuiObject")
	class("TextLabel", "GuiLabel", with({}))
	class("ImageLabel", "GuiLabel", {
		Image = "", ImageColor3 = Color3.new(1, 1, 1), ImageTransparency = 0, ScaleType = enum.ScaleType.Stretch,
	})
	class("GuiButton", "GuiObject", { Active = true, Selectable = true, AutoButtonColor = true, Modal = false },
		{ "Activated", "MouseButton1Down", "MouseButton1Up", "MouseButton1Click", "MouseButton2Click" })
	class("TextButton", "GuiButton", with({ Text = "Button" }))
	class("TextBox", "GuiObject", with({
		Active = true, Selectable = true, Text = "TextBox", PlaceholderText = "",
		PlaceholderColor3 = Color3.fromRGB(178, 178, 178), ClearTextOnFocus = true, MultiLine = false,
		TextEditable = true,
	}), { "Focused", "FocusLost" })

	class("UIBase", "Instance")
	class("UIComponent", "UIBase")
	class("UICorner", "UIComponent", { CornerRadius = UDim.new(0, 8) })
	class("UIStroke", "UIComponent", {
		Color = Color3.new(0, 0, 0), Thickness = 1, Transparency = 0, Enabled = true,
		ApplyStrokeMode = enum.ApplyStrokeMode.Contextual, LineJoinMode = enum.LineJoinMode.Round,
	})
	class("UIScale", "UIComponent", { Scale = 1 })
	class("UIGradient", "UIComponent", {
		Color = types.ColorSequence.new(Color3.new(1, 1, 1)), Transparency = types.NumberSequence.new(0),
		Rotation = 0, Offset = Vector2.new(0, 0), Enabled = true,
	})
	class("UIPadding", "UIComponent", {
		PaddingLeft = UDim.new(0, 0), PaddingRight = UDim.new(0, 0),
		PaddingTop = UDim.new(0, 0), PaddingBottom = UDim.new(0, 0),
	})
	class("UIConstraint", "UIComponent")
	class("UIAspectRatioConstraint", "UIConstraint", {
		AspectRatio = 1, AspectType = enum.AspectType.FitWithinMaxSize, DominantAxis = enum.DominantAxis.Width,
	})
	class("UITextSizeConstraint", "UIConstraint", { MinTextSize = 1, MaxTextSize = 100 })
	class("UISizeConstraint", "UIConstraint", {
		MinSize = Vector2.new(0, 0), MaxSize = Vector2.new(math.huge, math.huge),
	})
	class("UILayout", "UIComponent")
	class("UIListLayout", "UILayout", {
		FillDirection = enum.FillDirection.Vertical, HorizontalAlignment = enum.HorizontalAlignment.Left,
		VerticalAlignment = enum.VerticalAlignment.Top, SortOrder = enum.SortOrder.Name, Padding = UDim.new(0, 0),
	})

	-- Flatten inheritance once.
	local flat = {}
	local function resolve(name)
		if flat[name] then
			return flat[name]
		end
		local own = assert(list[name], "unknown simulator class " .. tostring(name))
		local entry = { name = name, props = {}, events = {}, isa = {} }
		if own.super then
			local parent = resolve(own.super)
			for key, value in pairs(parent.props) do
				entry.props[key] = value
			end
			for key in pairs(parent.events) do
				entry.events[key] = true
			end
			for key in pairs(parent.isa) do
				entry.isa[key] = true
			end
		end
		for key, value in pairs(own.props) do
			entry.props[key] = value
		end
		for _, event in ipairs(own.events) do
			entry.events[event] = true
		end
		entry.isa[name] = true
		flat[name] = entry
		return entry
	end
	for name in pairs(list) do
		resolve(name)
	end
	return flat
end

return Classes
