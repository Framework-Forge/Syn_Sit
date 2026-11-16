SynSitSchema = {}
local S=SynSitSchema
function S.copy(v)return json.decode(json.encode(v))end
function S.number(v,low,high)
 return type(v)=='number' and v==v and v>=low and v<=high and v~=math.huge and v~=-math.huge
end
-- JSON numbers can be Lua floats. OAL Hash arguments accept integers, not
-- integral-looking floats; normalize only at this consumer's API boundaries.
function S.modelHash(value)
 local hash=tonumber(value)
 if hash then hash=math.tointeger(hash)
 elseif type(value)=='string'and value:match('^[%w_]+$')then hash=joaat(value)end
 if not hash or hash==0 or hash< -2147483648 or hash>4294967295 then return end
 return hash & 0xFFFFFFFF
end
local function text(v,max)return type(v)=='string' and #v>0 and #v<=(max or 160) and not v:find('%z')end
local function list(v,max)
 if type(v)~='table' or #v>max then return false end
 local n=0;for k in pairs(v)do if type(k)~='number' or k%1~=0 or k<1 or k>#v then return false end;n=n+1 end
 return n==#v
end
function S.coords(v)
 return type(v)=='table' and S.number(v.x,-20000,20000) and S.number(v.y,-20000,20000) and S.number(v.z,-5000,5000)
end
-- Keep legacy scenario records readable, but do not offer them as seat choices.
function S.playableAnimation(a)return type(a)=='table'and type(a.dict)=='string'and a.dict~=''and type(a.anim)=='string'and a.anim~=''end
function S.playableAnimations(row,slot)
 local result={}
 for _,a in ipairs(row.multiSeat and row.Animations[slot]or row.Animations)do if S.playableAnimation(a)then result[#result+1]=a end end
 return result
end
function S.hasPlayableAnimations(row,slot)
 for _,a in ipairs(row.multiSeat and row.Animations[slot]or row.Animations)do if S.playableAnimation(a)then return true end end
 return false
end
S.settings={
 SmoothCancelSit={kind='number',min=0,max=360,label='Tecla: levantar suavemente'},
 QuickCancelSit={kind='number',min=0,max=360,label='Tecla: levantar imediatamente'},
 OpenmenuWhileSitting={kind='number',min=0,max=360,label='Tecla: abrir menu sentado'},
 StartChairCamera={kind='number',min=0,max=360,label='Tecla: recentralizar câmera'},
 AllowChairCamera={kind='checkbox',label='Permitir recentralizar câmera'},
 HeadCameraHeight={kind='number',default=.65,min=.2,max=2.0,label='Altura da câmera acima da cabeça (m)'},
 AllowHeadingChange={kind='checkbox',label='Permitir ajustar direção sentado'},
 AddHelpText={kind='checkbox',label='Mostrar ajuda ao sentar'},
 Debug={kind='checkbox',label='Depuração visual das áreas'},
 WhileSittingHelpText={kind='textarea',label='Texto de ajuda',max=1000},
 OxContextMenuTitle={kind='input',label='Título do menu',max=100},
 OxContextName={kind='input',label='Nome da posição',max=100},
 OxContextLabel={kind='input',label='Rótulo das áreas',max=100},
 OxTargetLabel={kind='input',label='Rótulo dos objetos',max=100},
 InteractionMode={kind='select',label='Sistema de interação'},
 DrawDistance={kind='number',label='Distância para mostrar o ponto (m)',min=.5,max=50},
 InteractDistance={kind='number',label='Distância para interagir (m)',min=.25,max=10},
 AreaRadius={kind='number',label='Raio das novas áreas automáticas (m)',min=.25,max=10},
 WallDetection={kind='checkbox',label='Ocultar/bloquear atrás de paredes'},
 BlockOccupiedSeats={kind='checkbox',default=true,label='Bloquear assentos ocupados'},
}
for key,def in pairs(S.settings)do def.label=SynSitText('settings.'..key)end
-- Keep existing settings files valid; defaults are applied in memory only.
function S.withSettingDefaults(values)
 local result=S.copy(values)
 for key,def in pairs(S.settings)do if result[key]==nil and def.default~=nil then result[key]=def.default end end
 return result
end
function S.validateSettings(v)
 if type(v)~='table' then return false,'invalid_settings'end
 for key,def in pairs(S.settings)do
  local x=v[key]
  if x==nil and def.default~=nil then x=def.default end
  if def.kind=='number' then
   if not S.number(x,def.min,def.max) or (key:find('Sit') or key=='StartChairCamera') and x%1~=0 then return false,key end
  elseif def.kind=='checkbox' then if type(x)~='boolean'then return false,key end
  elseif def.kind=='select' then if x~='target' and x~='interact'then return false,key end
  elseif not text(x,def.max)then return false,key end
 end
 if v.DrawDistance<v.InteractDistance then return false,'distance_order'end
 if v.TargetSytem~='PR' then return false,'bridge_required'end
 local color=v.DebugMarkerColor
 if type(color)~='table'then return false,'color'end
 for _,k in ipairs({'x','y','z','w'})do if not S.number(color[k],0,255)then return false,'color'end end
 for k in pairs(v)do if not S.settings[k] and k~='TargetSytem' and k~='DebugMarkerColor'then return false,'unknown_setting'end end
 return true
end
local flags={'IsSittingAnim','skipExitScene','DynamicHeading','WalkIntoScene','noExitCollision','exactPlacement'}
function S.animation(v)
 if type(v)~='table' or not text(v.anim,180)then return false end
 if v.dict~=nil and not text(v.dict,180)then return false end
 for _,k in ipairs({'right_left_X','forward_backwards_Y','up_down_z'})do if not S.number(v[k],-100,100)then return false end end
 if not S.number(v.Heading,-3600,3600)then return false end
 for _,k in ipairs(flags)do if v[k]~=nil and type(v[k])~='boolean'then return false end end
 if v.title~=nil and not text(v.title,180)then return false end
 return true
end
function S.record(v,kind)
 if type(v)~='table' or not text(v.id,80) or not v.id:match('^[%w_-]+$') or not text(v.label,160)then return false,'invalid_record'end
 if kind=='models' then
  local m=v.objName
  if not (type(m)=='string' and #m<=100 and m:match('^[%w_]+$')) and not(S.number(m,-2147483648,4294967295)and m%1==0)then return false,'invalid_model'end
 elseif kind=='areas' then
  if v.coords~=nil and not S.coords(v.coords)then return false,'invalid_area'end
  if v.points then
   if not list(v.points,64)or #v.points<3 or not S.number(v.thickness,.1,50)then return false,'invalid_polygon'end
   for _,p in ipairs(v.points)do if not S.coords(p)then return false,'invalid_polygon'end end
  elseif not S.coords(v.coords) or not S.number(v.radius,.25,10)then return false,'invalid_area'end
 else return false,'invalid_kind'end
 if v.debug~=nil and type(v.debug)~='boolean'then return false,'invalid_record'end
 local multi=v.multiSeat
 if multi and (not list(multi,32)or #multi==0)then return false,'invalid_slots'end
 local groups=multi and v.Animations or {v.Animations}
 if not list(groups,32)or #groups==0 or (multi and #groups~=#multi)then return false,'invalid_animations'end
 for i,group in ipairs(groups)do
  if multi and not text(multi[i],80)then return false,'invalid_slots'end
  if not list(group,200)or #group==0 then return false,'empty_animations'end
  for _,anim in ipairs(group)do if not S.animation(anim)then return false,'invalid_animation'end end
 end
 if kind=='areas' and multi then
  if not list(v.Seats,32)or #v.Seats~=#multi then return false,'invalid_slots'end
  for _,p in ipairs(v.Seats)do if not S.coords(p)then return false,'invalid_slots'end end
 end
 if v.interactionOffsets~=nil then
  if type(v.interactionOffsets)~='table'then return false,'invalid_interaction_offset'end
  for key,p in pairs(v.interactionOffsets)do
   local slot=type(key)=='string'and tonumber(key)
   if not slot or slot%1~=0 or tostring(slot)~=key or slot<1 or slot>#groups or type(p)~='table'then return false,'invalid_interaction_offset'end
   for _,axis in ipairs({'x','y','z'})do if not S.number(p[axis],-100,100)then return false,'invalid_interaction_offset'end end
   for axis in pairs(p)do if axis~='x'and axis~='y'and axis~='z'then return false,'invalid_interaction_offset'end end
  end
 end
 return true
end
function S.cleanRecord(v,kind)
 local out={}
 for _,key in ipairs({'id','label','objName','modelName','Animations','multiSeat','Seats','points','thickness','distance','coords','radius','debug'})do out[key]=v[key]end
 if v.interactionOffsets then
  out.interactionOffsets={}
  for slot,p in pairs(v.interactionOffsets)do out.interactionOffsets[slot]={x=p.x,y=p.y,z=p.z}end
 end
 -- Reject transient runtime entity/zone handles and any executable client fields.
 for _,group in ipairs(out.multiSeat and out.Animations or {out.Animations})do
  for i,a in ipairs(group)do
   local clean={anim=a.anim,dict=a.dict,Heading=a.Heading,right_left_X=a.right_left_X,forward_backwards_Y=a.forward_backwards_Y,up_down_z=a.up_down_z,title=a.title}
   for _,k in ipairs(flags)do clean[k]=a[k]end
   group[i]=clean
  end
 end
 return out
end
