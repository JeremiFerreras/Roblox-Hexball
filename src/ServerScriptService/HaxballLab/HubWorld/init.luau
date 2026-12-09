-- Compact 3D club plaza. Match gameplay remains in the separate 2D renderer.
local Lighting=game:GetService("Lighting")
local HubWorld={}
local SPAWN_COUNT,SPAWN_HEIGHT,HALF,FLOOR_TOP=28,5.05,66,2
local rgb=Color3.fromRGB
local C={grass=rgb(91,122,82),paving=rgb(180,173,154),edge=rgb(147,139,119),pitch=rgb(83,119,75),
 pitchAlt=rgb(76,111,69),line=rgb(226,230,212),wood=rgb(119,88,64),woodDark=rgb(87,67,51),
 dark=rgb(38,47,40),leaf=rgb(94,120,80),leafLight=rgb(111,135,92),trunk=rgb(104,77,56),
 ball=rgb(241,240,224),red=rgb(164,91,80),blue=rgb(93,120,141)}
local function folder(p,n) local v=Instance.new("Folder");v.Name=n;v.Parent=p;return v end
local function part(p,n,shape,pos,size,color,material,anchored,collidable)
 local v=Instance.new("Part");v.Name=n;v.Shape=shape;v.Position=pos;v.Size=size;v.Color=color
 v.Material=material or Enum.Material.SmoothPlastic;v.Anchored=anchored~=false
 v.CanCollide=collidable==true;v.CanTouch=false;v.CanQuery=collidable==true;v.CastShadow=true
 v.TopSurface=Enum.SurfaceType.Smooth;v.BottomSurface=Enum.SurfaceType.Smooth;v.Parent=p;return v
end
local function block(p,n,x,y,z,sx,sy,sz,c,m,yaw,col)
 local v=part(p,n,Enum.PartType.Block,Vector3.new(x,y,z),Vector3.new(sx,sy,sz),c,m,true,col)
 if yaw then v.Orientation=Vector3.new(0,yaw,0) end;return v
end
local function cylinder(p,n,x,y,z,d,h,c,m)
 local v=part(p,n,Enum.PartType.Cylinder,Vector3.new(x,y,z),Vector3.new(h,d,d),c,m,true,false);v.Orientation=Vector3.new(0,0,90);return v
end
local function solid(v) v.CanCollide=true;v.CanQuery=true;return v end
local function ground(hub)
 local g=folder(hub,"Ground");block(g,"Meadow",0,0,0,260,2,260,C.grass,Enum.Material.Grass,nil,true)
 solid(block(hub,"HubFloor",0,1.5,0,132,1,132,C.paving,Enum.Material.Concrete))
 for _,o in ipairs({-42,-14,14,42}) do
  block(g,"PavingJoint",o,FLOOR_TOP+.505,0,.12,.025,126,C.edge)
  block(g,"PavingJoint",0,FLOOR_TOP+.51,o,126,.025,.12,C.edge)
 end
end
local function pitch(hub)
 local p=folder(hub,"PracticePitch")
 block(p,"PitchBorder",0,2.08,0,51,.16,79,C.edge,Enum.Material.Concrete)
 block(p,"PitchGrass",0,2.19,0,44,.12,72,C.pitch,Enum.Material.Grass)
 local stripe=72/8
 for i=0,7 do if i%2==0 then block(p,"PitchStripe",0,2.255,-36+(i+.5)*stripe,44,.018,stripe,C.pitchAlt,Enum.Material.Grass) end end
 local function line(n,x,z,sx,sz,yaw) block(p,n,x,2.275,z,sx,.045,sz,C.line,nil,yaw) end
 line("TouchlineNorth",0,-35.3,43,.22);line("TouchlineSouth",0,35.3,43,.22)
 line("TouchlineWest",-21.4,0,.22,70.6);line("TouchlineEast",21.4,0,.22,70.6);line("HalfwayLine",0,0,43,.2)
 for i=1,24 do local a=(i-.5)*math.pi*2/24;line("CentreArc"..i,math.cos(a)*7,math.sin(a)*7,.16,1.85,-math.deg(a)) end
 part(p,"CentreSpot",Enum.PartType.Ball,Vector3.new(0,2.34,0),Vector3.new(.55,.55,.55),C.line,nil,true,false)
 local function goal(n,sign,accent)
  local z,b=sign*35.5,sign*39
  for i,x in ipairs({-6,6}) do solid(cylinder(p,n.."Post"..i,x,4.25,z,.48,4.2,C.line,Enum.Material.Metal));solid(cylinder(p,n.."BackPost"..i,x,4,b,.28,3.7,accent,Enum.Material.Metal)) end
  solid(block(p,n.."Crossbar",0,6.35,z,12.4,.42,.42,C.line,Enum.Material.Metal))
  solid(block(p,n.."BackBar",0,5.85,b,12,.24,.24,accent,Enum.Material.Metal))
 end
 goal("NorthGoal",-1,C.red);goal("SouthGoal",1,C.blue)
 local ball=part(hub,"PracticeBall",Enum.PartType.Ball,Vector3.new(0,3.7,-11),Vector3.new(2.6,2.6,2.6),C.ball,nil,false,true)
 local prompt=Instance.new("ProximityPrompt");prompt.Name="KickPrompt";prompt.ActionText="PATEAR";prompt.ObjectText="BALÓN DE PRÁCTICA"
 prompt.HoldDuration=0;prompt.MaxActivationDistance=8;prompt.RequiresLineOfSight=false;prompt.Parent=ball
end
local function bench(p,n,x)
 solid(block(p,n.."Seat",x,2.78,0,9,.42,1.8,C.wood,Enum.Material.Wood))
 solid(block(p,n.."Back",x,3.55,-.78,9,1.25,.32,C.wood,Enum.Material.Wood))
 for _,o in ipairs({-3.5,3.5}) do solid(block(p,n.."Leg",x+o,2.36,0,.48,.85,1.35,C.woodDark,Enum.Material.Wood)) end
end
local function details(hub)
 local d=folder(hub,"PlazaDetails");bench(d,"BenchWest",-51);bench(d,"BenchEast",51)
 for _,s in ipairs({-1,1}) do local x=s*57
  cylinder(d,"TreeTrunk",x,5.2,0,1.1,6.2,C.trunk,Enum.Material.Wood)
  part(d,"TreeCanopy",Enum.PartType.Ball,Vector3.new(x,9.5,0),Vector3.new(9,9,9),C.leaf,Enum.Material.Grass,true,false)
  part(d,"TreeCanopyLight",Enum.PartType.Ball,Vector3.new(x-s*2,11,1.2),Vector3.new(5.5,5.5,5.5),C.leafLight,Enum.Material.Grass,true,false)
 end
end
local function boundary(hub)
 local b=folder(hub,"Boundary")
 for _,s in ipairs({{0,-1},{0,1},{-1,0},{1,0}}) do local along=s[1]==0;local x,z=s[1]*HALF,s[2]*HALF
  local sx=along and HALF*2 or 1;local sz=along and 1 or HALF*2
  solid(block(b,"BoundaryWall",x,FLOOR_TOP+.55,z,sx,1.1,sz,C.edge,Enum.Material.Concrete))
  local invisible=solid(block(b,"Barrier",x,FLOOR_TOP+12,z,sx,22,sz,C.dark));invisible.Transparency=1;invisible.CastShadow=false
 end
end
local OFFSETS={{-4,-4},{0,-4},{4,-4},{-4,0},{0,0},{4,0},{0,4}}
local CORNERS={{-47,-47},{47,-47},{-47,47},{47,47}}
local function spawn(slot)
 local group=math.floor((slot-1)/#OFFSETS)+1;local idx=(slot-1)%#OFFSETS+1;local c,o=CORNERS[group],OFFSETS[idx]
 local sx=c[1]<0 and -1 or 1;local sz=c[2]<0 and -1 or 1
 return Vector3.new(c[1]+o[1]*sx,SPAWN_HEIGHT,c[2]+o[2]*sz)
end
function HubWorld.getSpawnPosition(slot) slot=math.clamp(math.floor(tonumber(slot) or 1),1,SPAWN_COUNT);return spawn(slot) end
local function lightScene()
 Lighting.ClockTime=16.2;Lighting.Brightness=2;Lighting.Ambient=rgb(86,91,82);Lighting.OutdoorAmbient=rgb(146,147,129)
 Lighting.ColorShift_Top=rgb(255,242,222);Lighting.ColorShift_Bottom=rgb(167,181,160);Lighting.GlobalShadows=true;Lighting.ShadowSoftness=.28
 local a=Lighting:FindFirstChildOfClass("Atmosphere")
 if not a then a=Instance.new("Atmosphere");a.Name="SimpleSoccerHubAtmosphere";a.Parent=Lighting end
 a.Density=.11;a.Offset=.12;a.Color=rgb(230,226,204);a.Decay=rgb(126,141,115);a.Glare=.08;a.Haze=.45
end
function HubWorld.build()
 local old=workspace:FindFirstChild("SimpleSoccerHub");if old then return old end
 local hub=Instance.new("Model");hub.Name="SimpleSoccerHub";hub.ModelStreamingMode=Enum.ModelStreamingMode.Persistent
 ground(hub);boundary(hub);pitch(hub);details(hub);folder(hub,"Motion")
 local spawns=folder(hub,"SpawnPoints")
 for i=1,SPAWN_COUNT do local p=spawn(i);local marker=block(spawns,string.format("Spawn%02d",i),p.X,FLOOR_TOP+.05,p.Z,.2,.1,.2,C.paving);marker.Transparency=1;marker.CastShadow=false end
 hub:SetAttribute("SpawnCount",SPAWN_COUNT);hub:SetAttribute("HubGeometryVersion",6);hub:SetAttribute("DynamicPropCount",1)
 local ok,err=pcall(lightScene);if not ok then warn("Hub lighting skipped: "..tostring(err)) end
 hub.Parent=workspace;return hub
end
HubWorld.SPAWN_COUNT=SPAWN_COUNT
return HubWorld
