local stream=pr_lib.fivem.streaming
local reservations,claim={},nil
local entering=false
local attemptId=0
local posePhysics
local function sq(a,b)return (a.x-b.x)^2+(a.y-b.y)^2+(a.z-b.z)^2 end
local function point(p)return {x=p.x,y=p.y,z=p.z}end
local function animations(row,slot)return row.multiSeat and row.Animations[slot]or row.Animations end
local function protectPose(ped)
 -- Match the editor's frozen, non-colliding preview before aligning/starting.
 -- Otherwise the chair can push the player during the first animation frame.
 if not posePhysics then posePhysics={ped=ped,collision=not GetEntityCollisionDisabled(ped)}end
 SetEntityCollision(ped,false,false)
 FreezeEntityPosition(ped,true)
end
local function restorePosePhysics()
 local state=posePhysics;posePhysics=nil
 if state and DoesEntityExist(state.ped)then
  SetEntityCollision(state.ped,state.collision,false)
  FreezeEntityPosition(state.ped,false)
 end
end
-- Seat-specific orchestration around the existing, unmodified PR contract.
function SynSit.playPose(ped,a,p,h,options)
 options=options or {}
 local anim=a.dict and {dict=a.dict,clip=a.anim,flags=1,duration=-1,wait=false,timeout=5000,advanced=false,lockX=false,lockY=false,lockZ=false}
  or {scenario=a.anim,atPosition=true,sitting=options.enter==true,teleport=true,duration=-1,wait=false}
 local position=options.position or {coords=p,heading=h,moveTo=false}
 local ok,why=stream.playInteraction({pedEntity=ped,anim=anim,position=position,cleanup={clearTasks=false},onBeforeStart=options.onBeforeStart})
 if not ok then return false,why end
 local expires=GetGameTimer()+2500
 repeat
  if not DoesEntityExist(ped)or(options.active and not options.active())then return false,'cancelled'end
  if a.dict and IsEntityPlayingAnim(ped,a.dict,a.anim,3)or not a.dict and IsPedUsingScenario(ped,a.anim)then return true end
  Wait(0)
 until GetGameTimer()>=expires
 return false,'animation_start_timeout'
end
function SynSit.seatTransform(row,slot,entity,a)
 a=a or animations(row,slot)[1]
 if entity and entity~=0 then
  return GetOffsetFromEntityInWorldCoords(entity,a.right_left_X or 0,a.forward_backwards_Y or 0,a.up_down_z or 0),
   a.DynamicHeading and GetEntityHeading(entity)or GetEntityHeading(entity)-(a.Heading or 0)
 end
 local p=row.Seats and row.Seats[slot]or row.coords
 return vector3(p.x+(a.right_left_X or 0),p.y+(a.forward_backwards_Y or 0),p.z+(a.up_down_z or 0)),a.Heading or 0
end
function SynSit.interactionOffset(row,slot)
 local custom=row.interactionOffsets and row.interactionOffsets[tostring(slot)]
 if custom then return vector3(custom.x,custom.y,custom.z)end
 local a=animations(row,slot)[1]
 return vector3(a.right_left_X,a.forward_backwards_Y,a.up_down_z+.02)
end
function SynSit.interactionPoint(row,slot,entity)
 local offset=SynSit.interactionOffset(row,slot)
 if entity and entity~=0 then return GetOffsetFromEntityInWorldCoords(entity,offset.x,offset.y,offset.z)end
 local p=row.Seats and row.Seats[slot]or row.coords
 return vector3(p.x,p.y,p.z)+offset
end
local peds,pedScan,scenarioRevision,scenarios={},-1000,nil,{}
local function seated(ped,row,slot)
 if scenarioRevision~=SynSit.revision then
  scenarios={};for _,a in ipairs(SynSit.animationCatalog(true))do if not a.dict then scenarios[#scenarios+1]=a.anim end end
  scenarioRevision=SynSit.revision
 end
 if IsPedUsingAnyScenario(ped)then
  for _,name in ipairs(scenarios)do if IsPedUsingScenario(ped,name)then return true end end
 end
 for _,a in ipairs(animations(row,slot))do if a.dict and IsEntityPlayingAnim(ped,a.dict,a.anim,3)then return true end end
 return false
end
function SynSit.seatOccupied(row,slot,entity,fresh)
 if Config.BlockOccupiedSeats==false then return false end
 local target=SynSit.seatTransform(row,slot,entity)
 local own=GetPlayerServerId(PlayerId())
 for _,entry in ipairs(reservations)do if entry.owner~=own and sq(entry.coords,target)<.16 then return true end end
 local now=GetGameTimer()
 if fresh or now-pedScan>=250 then peds=pr_lib.fivem.objects.getPool('CPed');pedScan=now end
 for _,ped in ipairs(peds)do if ped~=PlayerPedId()and DoesEntityExist(ped)and not IsPedDeadOrDying(ped,true)then
  local p=GetEntityCoords(ped)
  if math.abs(p.z-target.z)<1.2 and (p.x-target.x)^2+(p.y-target.y)^2<.49 then
   -- Assign an animated ped only to its closest position on this prop/area.
   local nearest,best=slot,sq(p,target)
   for index=1,row.multiSeat and #row.multiSeat or 1 do
    local d=sq(p,SynSit.seatTransform(row,index,entity));if d<best then nearest,best=index,d end
   end
   if nearest==slot and seated(ped,row,slot)then return true end
  end
 end end
 return false
end
function SynSit.releaseSeat()
 attemptId=attemptId+1
 local old=claim;claim=nil;entering=false;SynSit.entering=false
 restorePosePhysics()
 if EndChairCam then EndChairCam()end
 if old then TriggerServerEvent('synsit:releaseSeat',old.token)end
end
RegisterNetEvent('synsit:occupancy',function(entries)reservations=type(entries)=='table'and entries or {}end)
function SynSit.sit(row,index,slot,entity,a)
 if entering or SynSit.editing then return false end
 if InUse and not(claim and claim.id==row.id and claim.slot==slot and claim.entity==entity)then return false end
 if SynSit.seatOccupied(row,slot,entity,true)then SynSit.notify(SynSitText('occupied'),'error');return false end
 entering=true;SynSit.entering=true
 attemptId=attemptId+1;local attempt=attemptId
 local previous=InUse
 local ok,played,why=pcall(function()
  if not claim then
   local result=pr_lib.callback.await('synsit:reserve',15000,{id=row.id,slot=slot,origin=entity and point(GetEntityCoords(entity))or nil,heading=entity and GetEntityHeading(entity)or nil})
   if not result or not result.ok then return false,result and result.code or 'rpc_failed'end
   if attempt~=attemptId then TriggerServerEvent('synsit:releaseSeat',result.token);return false,'cancelled'end
   claim={id=row.id,slot=slot,entity=entity,token=result.token}
  end
  local current=claim;local revision=SynSit.revision
  if SynSit.captureExitPosition then SynSit.captureExitPosition()end
  local ped=PlayerPedId();local p,h=SynSit.seatTransform(row,slot,entity,a)
  if not a.exactPlacement and IsPedHeeled(ped)then p=p-vector3(0,0,.12)end
  -- The original PR API uses the same position for movement and scenario.
  -- Supply the calibrated ped root (not a ground/feet destination), and use
  -- its arrival/max-distance controls before the final alignment.
  FreezeEntityPosition(ped,false)
  local started,reason=SynSit.playPose(ped,a,p,h,{enter=true,active=function()return claim==current and attempt==attemptId end,
   position={coords=p,heading=h,moveTo=not previous,arriveDistance=1.2,maxDistance=1.5,timeout=8000,speed=1.0},
   onBeforeStart=function()
    if claim~=current or revision~=SynSit.revision or IsPedDeadOrDying(ped,true)or IsPedInAnyVehicle(ped,false)or SynSit.seatOccupied(row,slot,entity,true)then return false end
    if math.abs(GetEntityCoords(ped).z-p.z)>1.5 then return false end
    protectPose(ped)
    stream.setEntityTransform(ped,p,h);return true
   end})
  return started,reason
 end)
 if attempt~=attemptId then return false end
 entering=false;SynSit.entering=false
 if not ok or not played then
  print(('[Syn_Sit] entry_failed id=%s slot=%s reason=%s'):format(tostring(row.id),tostring(slot),tostring(ok and why or played)))
  SynSit.releaseSeat();ClearPedTasks(PlayerPedId());FreezeEntityPosition(PlayerPedId(),false);InUse=false
  if previous then EndChairCam()end
  SynSit.notify(SynSitText(ok and why=='occupied'and 'occupied'or 'seat_failed'),'error');return false
 end
 local selected=SynSitSchema.copy(a);selected.object=entity
 InUse=SynSitSchema.copy(row);InUse.details=selected
 inScenario=not a.dict
 if not previous then SeatActivation()end
 return true
end
CreateThread(function()
 TriggerServerEvent('synsit:requestOccupancy')
 while true do
  Wait(3000)
  if claim then
   if (not InUse and not entering)or IsPedDeadOrDying(PlayerPedId(),true)then
    if IsPedDeadOrDying(PlayerPedId(),true)then InUse=false;FreezeEntityPosition(PlayerPedId(),false)end
    SynSit.releaseSeat()
   else TriggerServerEvent('synsit:seatHeartbeat',claim.token)end
  else TriggerServerEvent('synsit:requestOccupancy')end
 end
end)
for _,event in ipairs({'QBCore:Client:OnPlayerUnload','esx:onPlayerLogout'})do RegisterNetEvent(event,SynSit.releaseSeat)end
AddEventHandler('onResourceStop',function(name)if name==GetCurrentResourceName()then SynSit.releaseSeat()end end)
-- Preserve old event contracts while using the same PR entry path.
for _,name in ipairs({'ChairBedSystem:Client:Animation','ChairBedSystem:Client:AnimationCooordsBased'})do
 RegisterNetEvent(name,function(a,_,index,_,slot)
  local row=Config.objects[index];if row then SynSit.sit(row,index,slot or 1,a.object,a)end
 end)
end
