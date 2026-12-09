local Scenario={title="Hub 3D · plaza compacta, R15 y cámara"}
function Scenario.run(sim)
 local hub=sim.server.service("Workspace"):FindFirstChild("SimpleSoccerHub");sim:check("hub: plaza built",hub~=nil);if not hub then return end
 local f=hub:FindFirstChild("SpawnPoints");local spawns=f and f:GetChildren() or {}
 sim:check("hub: 28 arrival positions",#spawns==28)
 sim:check("hub: persistent model",hub.ModelStreamingMode==sim.enum.ModelStreamingMode.Persistent)
 sim:check("hub: server publishes the 28-slot/one-ball budget",hub:GetAttribute("SpawnCount")==28 and hub:GetAttribute("DynamicPropCount")==1)
 sim:check("hub: one pitch",hub:FindFirstChild("PracticePitch")~=nil)
 local details=hub:FindFirstChild("PlazaDetails");sim:check("hub: two benches and trees",details~=nil and #details:GetChildren()==14)
 sim:check("hub: no park/fountain/scoreboard/grandstands",hub:FindFirstChild("Activities")==nil and hub:FindFirstChild("Fountain")==nil and hub:FindFirstChild("Scoreboard")==nil and hub:FindFirstChild("RedStand")==nil and hub:FindFirstChild("BlueStand")==nil)
 local parts,dynamic,shadows=0,0,0
 for _,v in ipairs(hub:GetDescendants()) do if v:IsA("BasePart") then parts+=1;if not v.Anchored then dynamic+=1 end;if v.CastShadow then shadows+=1 end
  sim:check("hub: no touch overhead",v.CanTouch==false,v.Name)
 end end
 sim:check("hub: compact part count",parts>=90 and parts<=120,"parts="..parts);sim:check("hub: one dynamic ball",dynamic==1)
 sim:check("hub: limited shadow casters",shadows<=90,tostring(shadows));sim:check("hub: geometry version 6",hub:GetAttribute("HubGeometryVersion")==6)
 local ball=hub:FindFirstChild("PracticeBall");local prompt=ball and ball:FindFirstChildOfClass("ProximityPrompt")
 sim:check("hub: separate physical practice ball",ball~=nil and not ball.Anchored and ball.CanCollide and not ball.CanTouch)
 sim:check("hub: instant short kick prompt",prompt~=nil and prompt.ActionText=="PATEAR" and prompt.HoldDuration==0 and prompt.MaxActivationDistance==8)
 local q={["-1,-1"]=0,["1,-1"]=0,["-1,1"]=0,["1,1"]=0};local sum=0
 for _,m in ipairs(spawns) do local p=m.Position;sum+=p.X;local k=tostring(p.X<0 and -1 or 1)..","..tostring(p.Z<0 and -1 or 1);q[k]+=1;sim:check("hub: spawn in corner",math.abs(p.X)>=40 and math.abs(p.Z)>=40) end
 for k,n in pairs(q) do sim:check("hub: seven slots per corner",n==7,k.."="..n) end
 sim:check("hub: balanced spawn groups",math.abs(sum)<1e-6)
 for i=1,#spawns do for j=i+1,#spawns do sim:check("hub: spawn gap",(spawns[i].Position-spawns[j].Position).Magnitude>=3.9) end end
 local runner=sim:addPlayer("HubRunner");sim:run(.8);local char=runner.serverPlayer.Character
 sim:check("hub: manual character loading",sim.server.service("Players").CharacterAutoLoads==false);sim:check("hub: R15 avatar created",char~=nil)
 sim:check("hub: avatar ready attribute",runner.serverPlayer:GetAttribute("SimpleSoccerHubCharacterReady")==true)
 if char then
  local h=char:FindFirstChildOfClass("Humanoid");local root=char:FindFirstChild("HumanoidRootPart")
  sim:check("hub: normal R15 speed",char:GetAttribute("SimulationAvatarRig")=="R15" and h~=nil and h.RigType==sim.enum.HumanoidRigType.R15 and h.WalkSpeed==16)
  sim:check("hub: avatar spawns in allocated corner",root~=nil and math.abs(root.Position.X)>=40 and math.abs(root.Position.Z)>=40 and root.Position.Y>2)
  local tr,an=root and root.Transparency,root and root.Anchored
  runner.serverPlayer:SetAttribute("SimpleSoccerInMatch",true);sim:run(.15)
  sim:check("hub: avatar hidden/frozen in match",root~=nil and root.Transparency==1 and root.Anchored==true and not root.CanCollide)
  runner.serverPlayer:SetAttribute("SimpleSoccerInMatch",nil);sim:run(.15)
  sim:check("hub: avatar restored after match",root~=nil and root.Transparency==tr and root.Anchored==an)
 end
 local copy=runner.service("Workspace"):FindFirstChild("SimpleSoccerHub");sim:check("hub: pitch replicates to client",copy~=nil and copy:FindFirstChild("PracticePitch")~=nil)
 local cam=runner.service("Workspace").CurrentCamera;local grade=cam and cam:FindFirstChildOfClass("ColorCorrectionEffect")
 local bloom=cam and cam:FindFirstChildOfClass("BloomEffect");local rays=cam and cam:FindFirstChildOfClass("SunRaysEffect")
 local lighting=sim.server.service("Lighting");local atmosphere=lighting:FindFirstChildOfClass("Atmosphere")
 sim:check("hub: subtle colour grade",grade~=nil and grade.Contrast>=.03 and grade.Contrast<=.06 and grade.Saturation>=-.06 and grade.Saturation<0)
 sim:check("hub: no bloom/rays",bloom==nil and rays==nil)
 sim:check("hub: restrained warm light",lighting.ClockTime>=16 and lighting.ClockTime<=17 and atmosphere~=nil and atmosphere.Density>=.08 and atmosphere.Density<=.14 and atmosphere.Glare<=.1 and atmosphere.Haze<=.5)
 sim:check("hub: opening camera points to pitch",cam~=nil and cam.CameraType==sim.enum.CameraType.Scriptable and cam.CFrame.LookVector.Z<-.8 and cam.CFrame.LookVector.Y<-.2)
 local lp=runner.service("Players").LocalPlayer;local avatar=sim.system.create(runner,"Model","LocalAvatar")
 local walker=sim.system.create(runner,"Humanoid","Humanoid");walker.Parent=avatar;avatar.Parent=runner.service("Workspace");sim.system.setProperty(lp,"Character",avatar);sim:fireOn(lp,"CharacterAdded",avatar);sim:run(.25)
 sim:check("hub: idle camera holds overview",cam.CameraType==sim.enum.CameraType.Scriptable);sim.system.setProperty(walker,"MoveDirection",sim.types.Vector3.new(0,0,-1));sim:run(.3)
 sim:check("hub: moving switches to avatar camera",cam.CameraType==sim.enum.CameraType.Custom and cam.CameraSubject==walker)
 for _,setup in ipairs({{"desktop",{1368,604},false},{"mobile",{844,390},true}}) do
  local v=sim:addPlayer("Home"..setup[1],{viewport=setup[2],touch=setup[3]});local ready=sim:waitUntil(15,function() return v.menu~=nil and sim:findGui(v,"SimpleSoccerBoot")==nil end)
  sim:check("hub gui: Home ready "..setup[1],ready);sim:run(.4)
  local brand=sim:findGui(v,"HubBrandPanel");local play=sim:findGui(v,"PlayButton");local online=sim:findGui(v,"PlayersOnline");local pos,size=play.AbsolutePosition,play.AbsoluteSize
  local centerError=math.abs(pos.X+size.X/2-setup[2][1]/2)
  local bottom=pos.Y+size.Y
  -- The simulator reports AbsolutePosition relative to the top-bar inset even on IgnoreGuiInset screens.
  sim:check("hub gui: JUGAR centered near bottom "..setup[1],centerError<4 and bottom>setup[2][2]-112,
   string.format("centerError=%.1f bottom=%.1f pos=(%.1f,%.1f) size=(%.1f,%.1f)",
    centerError,bottom,pos.X,pos.Y,size.X,size.Y))
  sim:check("hub gui: JUGAR target usable "..setup[1],size.X>=220 and size.Y>=48)
  sim:check("hub gui: title/button separation "..setup[1],brand.AbsolutePosition.Y+brand.AbsoluteSize.Y<pos.Y)
  sim:check("hub gui: online count below JUGAR "..setup[1],online.AbsolutePosition.Y>=pos.Y+size.Y-2 and string.find(online.Text,"en línea")~=nil)
  sim:check("hub gui: old 2D home absent "..setup[1],sim:findGui(v,"LobbyRoomHost")==nil and sim:findGui(v,"LobbyRoomView")==nil)
  sim:check("hub gui: Gestos button absent "..setup[1],sim:findGui(v,"GesturesButton")==nil)
  sim:screenshot(v,"hub-home-"..setup[1]);sim:removePlayer(v)
 end
 sim:metric("hub","geometry_parts",parts,"parts");sim:metric("hub","spawn_points",#spawns,"positions")
 sim:finding("Simulator checks the model and emulated avatar/camera lifecycle, not Roblox 3D rendering.")
end
return Scenario
