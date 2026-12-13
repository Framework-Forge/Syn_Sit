local resource=GetCurrentResourceName()
local catalog,settings=SynSit.catalog,SynSit.settings
local revision=SynSit.revision
local serial,writing=0,false
local requests,saves={},{}
local function fail(code)return {ok=false,code=code}end
local function admin(src)
 local hasAce = pr_lib.ace.isPlayerAceAllowed
 return src > 0 and (hasAce(src, 'synsit.admin') or hasAce(src, 'command.synsitadmin') or hasAce(src, 'group.admin'))
end
local function validateCatalog(data)
 local ids={}
 for _,kind in ipairs({'models','areas'})do
  assert(type(data[kind])=='table','Invalid Syn_Sit '..kind)
  for _,row in ipairs(data[kind])do
   local ok,reason=SynSitSchema.record(row,kind)
   assert(ok,('Invalid Syn_Sit %s %s: %s'):format(kind,tostring(row.id),tostring(reason)))
   assert(not ids[row.id],'Duplicate Syn_Sit ID');ids[row.id]=true
  end
 end
end
validateCatalog(catalog)
assert(SynSitSchema.validateSettings(settings),'Invalid Syn_Sit settings')
local function persist(filename,document)
 local path='data/'..filename
 local previous=LoadResourceFile(resource,path)
 local raw=json.encode(document,{indent=true})
 if #raw>8*1024*1024 then return false end
 -- Fixed paths only; keep a recoverable copy before each successful replacement.
 if previous and not SaveResourceFile(resource,path..'.bak',previous,#previous)then return false end
 if not SaveResourceFile(resource,path,raw,#raw)then
  if previous then SaveResourceFile(resource,path,previous,#previous)end
  return false
 end
 if LoadResourceFile(resource,path)~=raw then
  if previous then SaveResourceFile(resource,path,previous,#previous)end
  return false
 end
 return true
end
pr_lib.callback.register('synsit:admin',function(src)
 return {ok=admin(src),revision=revision,code=admin(src)and nil or 'forbidden'}
end)
RegisterNetEvent('synsit:requestState',function()
 local src,now=source,GetGameTimer()
 if src<=0 or (requests[src]and now-requests[src]<2000)then return end
 requests[src]=now
 TriggerLatentClientEvent('synsit:state',src,256000,json.encode({catalog=catalog,settings=settings,revision=revision}))
end)
pr_lib.callback.register('synsit:save',function(src,payload)
 if not admin(src)then return fail('forbidden')end
 if type(payload)~='table'then return fail('invalid_request')end
 local serializable,raw=pcall(json.encode,payload)
 if not serializable or #raw>131072 then return fail('invalid_request')end
 if payload.revision~=revision then return fail('stale')end
 if writing then return fail('busy')end
 local now=GetGameTimer()
 if saves[src]and now-saves[src]<500 then return fail('busy')end
 saves[src]=now;writing=true
 local ok,result=pcall(function()
  local nextRevision=revision+1
  local update={revision=nextRevision,kind=payload.kind,action=payload.action}
  local nextCatalog,nextSettings=catalog,settings
  if payload.kind=='settings' then
   local valid,reason=SynSitSchema.validateSettings(payload.value)
   if not valid then return fail(reason or 'invalid_settings')end
   nextSettings=SynSitSchema.withSettingDefaults(payload.value)
   if not persist('settings.json',{schema=1,revision=nextRevision,values=nextSettings})then return fail('write_failed')end
   update.settings=nextSettings
  elseif payload.kind=='models' or payload.kind=='areas' then
   nextCatalog=SynSitSchema.copy(catalog)
   local entries=nextCatalog[payload.kind]
   local index
   for i,row in ipairs(entries)do if row.id==payload.id then index=i;break end end
   if payload.action=='delete'then
    if not index then return fail('not_found')end
    table.remove(entries,index);update.id=payload.id
   elseif payload.action=='upsert'then
    if type(payload.value)~='table'then return fail('invalid_record')end
    local row=SynSitSchema.copy(payload.value)
    if payload.id and not index then return fail('not_found')end
    if index then row.id=payload.id else
     if #entries>=2000 then return fail('limit')end
     local collision
     repeat
      serial=serial+1;row.id=(payload.kind=='models'and 'model-'or 'area-')..os.time()..'-'..serial
      collision=false;for _,existing in ipairs(entries)do if existing.id==row.id then collision=true;break end end
     until not collision
    end
    local valid,reason=SynSitSchema.record(row,payload.kind)
    if not valid then return fail(reason)end
    if row.modelName~=nil and (type(row.modelName)~='string' or #row.modelName>100 or not row.modelName:match('^[%w_]+$'))then return fail('invalid_model')end
    row=SynSitSchema.cleanRecord(row,payload.kind)
    if index then entries[index]=row else entries[#entries+1]=row end
    update.record=row;update.id=row.id
   else return fail('invalid_action')end
   nextCatalog.revision=nextRevision
   if not persist('seats.json',nextCatalog)then return fail('write_failed')end
  else return fail('invalid_kind')end
  catalog,settings,revision=nextCatalog,nextSettings,nextRevision
  SynSit.catalog,SynSit.settings=catalog,settings
  if update.id then TriggerEvent('synsit:catalogChanged',update.id)end
  -- The complete catalogue is public seat data; edits are always authorized above.
  TriggerLatentClientEvent('synsit:update',-1,256000,json.encode(update))
  return {ok=true,revision=revision,id=update.id}
 end)
 writing=false
 if not ok then print('[Syn_Sit] '..SynSitText('save_failed'));return fail('save_failed')end
 return result
end)
AddEventHandler('playerDropped',function()requests[source],saves[source]=nil,nil end)

exports('CanOpenForgeBossPanel', function(source)
    return GetInvokingResource() == 'forge-boss' and (admin(tonumber(source) or 0))
end)

pr_lib.addCommand('synsitadmin', {
    help = 'Abrir a administração do Syn Sit',
    access = 'admin', restricted = 'group.admin', ace = 'command.synsitadmin',
    canAccess = admin, suggestionAccess = admin,
}, function(source)
    if admin(source) then TriggerClientEvent('synsit:client:openAdmin', source) end
end)
