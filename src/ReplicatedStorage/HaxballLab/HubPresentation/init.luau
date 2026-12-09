-- Gentle presentation camera and smooth avatar handoff for the 3D Hub.
local HubPresentation={}
HubPresentation.__index=HubPresentation
local EYE=Vector3.new(0,40,88);local TARGET=Vector3.new(0,4,0);local FOV=58
local SWAY,SWAY_SPEED=1.4,.065;local BACK,UP,FOCUS=11,4.6,1.8;local LEAVE,RETURN=1.15,.85
local function smooth(a) a=math.clamp(a,0,1);return a*a*(3-2*a) end
local function mix(a,b,t) return Vector3.new(a.X+(b.X-a.X)*t,a.Y+(b.Y-a.Y)*t,a.Z+(b.Z-a.Z)*t) end
local function walking(p) local c=p and p.Character;local h=c and c:FindFirstChildOfClass("Humanoid");if h and h.MoveDirection.Magnitude>.1 then return h end end
function HubPresentation:_clear()
 for _,e in ipairs(self.effects) do if e.Parent then e:Destroy() end end;table.clear(self.effects)
 if self.camera and self.baseFov then self.camera.FieldOfView=self.baseFov end;self.camera=nil;self.baseFov=nil
end
function HubPresentation:_attach(c)
 if not c or self.camera==c then return end;self:_clear();self.camera=c;self.baseFov=c.FieldOfView;c.FieldOfView=FOV
 local fx=Instance.new("ColorCorrectionEffect");fx.Name="SimpleSoccerHubColorGrade";fx.Brightness=0;fx.Contrast=.045
 fx.Saturation=-.035;fx.TintColor=Color3.fromRGB(255,249,237);fx.Parent=c;self.effects[#self.effects+1]=fx
end
function HubPresentation.new(rs,world,player)
 local hub=world:WaitForChild("SimpleSoccerHub",15);assert(hub,"Hub did not replicate");assert(hub:WaitForChild("Motion",10),"Hub motion folder missing")
 local self=setmetatable({active=true,elapsed=0,world=world,player=player,runService=rs,presenting=true,blend=nil,connection=nil,camera=nil,baseFov=nil,effects={}},HubPresentation)
 self:_attach(world.CurrentCamera);self:_connect();return self
end
function HubPresentation:_connect() if not self.active or self.connection then return end
 self.connection=self.runService.RenderStepped:Connect(function(dt) local step=math.min(dt,1/20);self.elapsed+=step;self:_present(step) end) end
function HubPresentation:_disconnect() if self.connection then self.connection:Disconnect();self.connection=nil end end
function HubPresentation:_begin(c,duration,toAvatar)
 local cf=c.CFrame;local ahead=cf.Position+cf.LookVector;local x,z=cf.LookVector.X,cf.LookVector.Z;local d=math.sqrt(x*x+z*z)
 self.blend={time=0,duration=duration,eye=cf.Position,target=Vector3.new(cf.Position.X+(ahead.X-cf.Position.X)*40,cf.Position.Y+(ahead.Y-cf.Position.Y)*40,cf.Position.Z+(ahead.Z-cf.Position.Z)*40),
  toAvatar=toAvatar,heading=d>.01 and Vector3.new(x/d,0,z/d) or Vector3.new(0,0,-1)}
end
function HubPresentation:_present(dt)
 local c=self.world.CurrentCamera;if not c then return end;self:_attach(c);local b=self.blend
 if b and b.toAvatar then
  local h=b.humanoid;local char=h and h.Parent;local root=char and char:FindFirstChild("HumanoidRootPart");b.time+=dt
  if not root or b.time>=b.duration then self.blend=nil;c.CameraType=Enum.CameraType.Custom;c.CameraSubject=h;return end
  local p=root.Position;local eye=Vector3.new(p.X-b.heading.X*BACK,p.Y+UP,p.Z-b.heading.Z*BACK);local focus=Vector3.new(p.X,p.Y+FOCUS,p.Z);local a=smooth(b.time/b.duration)
  c.CameraType=Enum.CameraType.Scriptable;c.CFrame=CFrame.lookAt(mix(b.eye,eye,a),mix(b.target,focus,a));return
 end
 if not self.presenting then return end
 local h=walking(self.player)
 if h then self.presenting=false;local char=h.Parent
  if char and char:FindFirstChild("HumanoidRootPart") then self:_begin(c,LEAVE,true);self.blend.humanoid=h;c.CameraType=Enum.CameraType.Scriptable
  else c.CameraType=Enum.CameraType.Custom;c.CameraSubject=h end;return
 end
 local eye=Vector3.new(EYE.X+math.sin(self.elapsed*SWAY_SPEED)*SWAY,EYE.Y,EYE.Z);local target=TARGET
 if b then b.time+=dt;local a=smooth(b.time/b.duration);if b.time>=b.duration then self.blend=nil else eye,target=mix(b.eye,eye,a),mix(b.target,target,a) end end
 c.CameraType=Enum.CameraType.Scriptable;c.CFrame=CFrame.lookAt(eye,target)
end
function HubPresentation:setActive(active)
 local wanted=active==true;if wanted==self.active then return end
 if wanted then self.active=true;self.presenting=true;self.blend=nil;local c=self.world.CurrentCamera;self:_attach(c);if c then self:_begin(c,RETURN,false) end;self:_connect()
 else self.active=false;self:_disconnect();local c=self.world.CurrentCamera;self:_clear()
  if c then c.CameraType=Enum.CameraType.Custom;local char=self.player and self.player.Character;local h=char and char:FindFirstChildOfClass("Humanoid");if h then c.CameraSubject=h end end
 end
end
function HubPresentation:Destroy() self:_disconnect();self:_clear() end
return HubPresentation
