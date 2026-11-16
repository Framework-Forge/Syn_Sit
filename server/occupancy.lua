-- Ephemeral seat reservations only; no JSON/database writes.
local held,serial={},0
local function sq(a,b)return (a.x-b.x)^2+(a.y-b.y)^2+(a.z-b.z)^2 end
local function rowFor(id)
 for _,kind in ipairs({'models','areas'})do for _,row in ipairs(SynSit.catalog[kind])do if row.id==id then return row end end end
end
local function snapshot(src)
 local bucket=GetPlayerRoutingBucket(src);local entries={}
 for _,entry in pairs(held)do if entry.bucket==bucket then entries[#entries+1]={owner=entry.owner,id=entry.id,slot=entry.slot,coords=entry.coords}end end
 TriggerClientEvent('synsit:occupancy',src,entries)
end
local function publish()for _,src in ipairs(GetPlayers())do snapshot(tonumber(src))end end
local function release(src,token)
 if held[src]and(not token or held[src].token==token)then held[src]=nil;publish();return true end
end
local function alive(src,entry)
 local ped=GetPlayerPed(src)
 return ped and ped~=0 and DoesEntityExist(ped)and GetEntityHealth(ped)>0
  and GetPlayerRoutingBucket(src)==entry.bucket and sq(GetEntityCoords(ped),entry.coords)<=16
end
local function expire()
 local changed=false;local now=GetGameTimer()
 for src,entry in pairs(held)do if now>=entry.expires or not alive(src,entry)then held[src]=nil;changed=true end end
 if changed then publish()end
end
RegisterNetEvent('synsit:requestOccupancy',function()if source>0 then snapshot(source)end end)
pr_lib.callback.register('synsit:reserve',function(src,payload)
 if src<=0 or type(payload)~='table'then return {ok=false,code='invalid_request'}end
 local row=rowFor(payload.id)
 local slot=payload.slot
 if not row or type(slot)~='number'or slot%1~=0 or slot<1 or slot>(row.multiSeat and #row.multiSeat or 1)then return {ok=false,code='not_found'}end
 local a=(row.multiSeat and row.Animations[slot]or row.Animations)[1]
 local coords
 if row.objName then
  if not SynSitSchema.coords(payload.origin)or not SynSitSchema.number(payload.heading,-3600,3600)then return {ok=false,code='invalid_request'}end
  local r=math.rad(payload.heading);local p=payload.origin
  coords={x=p.x+math.cos(r)*a.right_left_X-math.sin(r)*a.forward_backwards_Y,y=p.y+math.sin(r)*a.right_left_X+math.cos(r)*a.forward_backwards_Y,z=p.z+a.up_down_z}
 else
  local p=row.Seats and row.Seats[slot]or row.coords
  if not p then return {ok=false,code='invalid_area'}end
  coords={x=p.x+a.right_left_X,y=p.y+a.forward_backwards_Y,z=p.z+a.up_down_z}
 end
 local entry={coords=coords,bucket=GetPlayerRoutingBucket(src)}
 if not alive(src,entry)or sq(GetEntityCoords(GetPlayerPed(src)),coords)>(SynSit.settings.InteractDistance+.5)^2 then return {ok=false,code='approach'}end
 expire() -- No yield between check and assignment: simultaneous requests serialize.
 if held[src]then
  local current=held[src]
  if current.id==row.id and current.slot==slot and sq(current.coords,coords)<.04 then return {ok=true,token=current.token}end
  return {ok=false,code='occupied'}
 end
 if SynSit.settings.BlockOccupiedSeats~=false then
  for _,other in pairs(held)do
   if other.bucket==entry.bucket and sq(other.coords,coords)<.16 then return {ok=false,code='occupied'}end
  end
 end
 serial=serial+1
 entry.owner,entry.id,entry.slot,entry.token,entry.expires=src,row.id,slot,serial,GetGameTimer()+15000
 held[src]=entry;publish()
 return {ok=true,token=entry.token}
end)
RegisterNetEvent('synsit:seatHeartbeat',function(token)
 local entry=held[source]
 if entry and entry.token==token then
  if alive(source,entry)then entry.expires=GetGameTimer()+15000 else release(source,token)end
 end
end)
RegisterNetEvent('synsit:releaseSeat',function(token)if type(token)=='number'then release(source,token)end end)
AddEventHandler('playerDropped',function()release(source)end)
-- An edited/deleted record no longer identifies the same calibration.
AddEventHandler('synsit:catalogChanged',function(id)
 local changed=false
 for src,entry in pairs(held)do if entry.id==id then held[src]=nil;changed=true end end
 if changed then publish()end
end)
CreateThread(function()while true do Wait(2000);expire()end end)
