-- Data only in JSON; executable integrations stay in Lua.
SynSit = {revision=0,editing=false}
local function read(name)
 local raw=assert(LoadResourceFile(GetCurrentResourceName(),'data/'..name),'Missing Syn_Sit data/'..name)
 local ok,value=pcall(json.decode,raw)
 assert(ok and type(value)=='table' and value.schema==1,'Invalid Syn_Sit data/'..name)
 return value
end
local function vector(p)return vector3(p.x,p.y,p.z)end
local defaultTexts={OxContextMenuTitle='Seat Animations ',OxContextName='Sit Position ',OxContextLabel='Seating Options ',OxTargetLabel='Seating Options ',WhileSittingHelpText='[W] - Stand Up    \n     [F] - Change camera   \n     [SPACEBAR] - Menu'}
local legacySeatingHelp={
 ['[W] - Levantar-se    \n     [F] - Modo camera   \n     [SPACEBAR] - Menu']=true,
 ['[W] Levantar\n[F] Câmera\n[ESPAÇO] Menu']=true,
 ['[W] Stand up\n[F] Camera\n[SPACE] Menu']=true,
 ['[W] Levantarse\n[F] Cámara\n[ESPACIO] Menú']=true,
}
function SynSit.configText(key,value)
 if key=='WhileSittingHelpText'and legacySeatingHelp[value]then return SynSitText('defaults.'..key)end
 if value==defaultTexts[key]then return SynSitText('defaults.'..key)end
 return value
end
function SynSit.slotTitle(row,slot)
 local name=row.multiSeat and row.multiSeat[slot]
 local keys={Right='right',Left='left',Center='center'}
 if name and keys[name]then name=SynSitText(keys[name])end
 -- Default numbered names are language-neutral in persistence.
 if not name or name:match('^#%d+$')then return SynSitText('position',{index=slot})end
 return SynSitText('position_named',{index=slot,name=name})
end
function SynSit.recordTitle(row)
 local number=row.label:match('^Local (%d+)$')
 return number and SynSitText('local_label',{index=number})or row.label
end
function SynSit.apply(catalog,settings,revision)
 settings=SynSitSchema.withSettingDefaults(settings)
 SynSit.catalog,SynSit.settings,SynSit.revision=catalog,settings,revision
 Config=SynSitSchema.copy(settings)
 for key in pairs(defaultTexts)do Config[key]=SynSit.configText(key,Config[key])end
 local c=Config.DebugMarkerColor;Config.DebugMarkerColor=vector4(c.x,c.y,c.z,c.w)
 Config.AnimDescriptions=catalog.descriptions
 Config.SitAnyWhereAnims={}
 for _,a in ipairs(catalog.anywhere)do if SynSitSchema.playableAnimation(a)then Config.SitAnyWhereAnims[#Config.SitAnyWhereAnims+1]=SynSitSchema.copy(a)end end
 Config.objects={};Config.custom_seats={};Config.PolySeats={}
 for _,entry in ipairs(catalog.models)do Config.objects[#Config.objects+1]=SynSitSchema.copy(entry)end
 for _,entry in ipairs(catalog.areas)do
  local record=SynSitSchema.copy(entry)
  if record.points then for i,p in ipairs(record.points)do record.points[i]=vector(p)end end
  if record.Seats then for i,p in ipairs(record.Seats)do record.Seats[i]=vector(p)end end
  if record.coords then record.coords=vector(record.coords)end
  record.IsPolySeat=true;Config.objects[#Config.objects+1]=record
 end
 Config.WhileSittinginfoFunction=function()
  pr_lib.showTextUI(Config.WhileSittingHelpText,{icon='fa-solid fa-chair'})
  SetTimeout(5000,function()if Config.WhileSittinginfoFunction_IsOpenCheck()then Config.WhileSittinginfoFunctionCancel()end end)
 end
 Config.WhileSittinginfoFunctionCancel=function()pr_lib.hideTextUI()end
 Config.WhileSittinginfoFunction_IsOpenCheck=function()return pr_lib.isTextUIOpen()end
end
local seats,settings=read('seats.json'),read('settings.json')
SynSit.apply(seats,settings.values,math.max(seats.revision,settings.revision))
function SynSit.animationTitle(a)
 local description=a.dict and SynSit.catalog.descriptions[a.dict] and SynSit.catalog.descriptions[a.dict][a.anim] or SynSit.catalog.descriptions[a.anim]
 local title=a.title or description and (description.title or description.Title)
 local key=title and 'animation_titles.'..title
 if key and SynSitLang:has(key)then title=SynSitText(key)end
 title=title or SynSitText('animation_fallback',{name=a.anim})
 return title,SynSitText('animation_description',{title=title})
end
function SynSit.animationCatalog(includeScenarios)
 local result,seen={},{}
 local function add(a)
  if not includeScenarios and not SynSitSchema.playableAnimation(a)then return end
  local key=(a.dict or '')..'|'..a.anim
  if seen[key]then return end;seen[key]=true
  local title=SynSit.animationTitle(a)
  result[#result+1]={key=key,anim=a.anim,dict=a.dict,title=title,IsSittingAnim=a.IsSittingAnim~=false,skipExitScene=a.skipExitScene~=false,noExitCollision=a.noExitCollision}
 end
 for key,value in pairs(SynSit.catalog.descriptions)do
  if value.title or value.Title then add({anim=key})
  else for anim in pairs(value)do add({dict=key,anim=anim})end end
 end
 for _,record in ipairs(Config.objects)do for _,group in ipairs(record.multiSeat and record.Animations or {record.Animations})do for _,a in ipairs(group)do add(a)end end end
 for _,a in ipairs(SynSit.catalog.anywhere)do
  if a.anim then add(a)elseif a.dict then add({anim=a.dict,noExitCollision=a.noExitCollision})end
 end
 table.sort(result,function(a,b)return a.title==b.title and a.key<b.key or a.title<b.title end)
 return result
end
