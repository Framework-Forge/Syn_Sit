local registered = {}
local buffered = {}
local syncNeeded = false
local pendingModels, warnedModels = {}, {}
local t = SynSitText
local function notify(message, kind) pr_lib.Notify({ title = t('title'), description = message, type = kind or 'inform' }) end
SynSit.notify = notify
local function vec(p) return vector3(p.x, p.y, p.z) end
local function origin(row, slot)
  if row.Seats then return vec(row.Seats[slot]) end
  if row.coords then return vec(row.coords) end
  local p = { x = 0, y = 0, z = 0 }; for _, v in ipairs(row.points or {}) do
    p.x = p.x + v.x; p.y = p.y + v.y; p.z = p.z + v.z
  end
  local n = #(row.points or {}); return n > 0 and vector3(p.x / n, p.y / n, p.z / n) or nil
end
SynSit.origin = origin
local function distance(a, b) return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 + (a.z - b.z) ^ 2) end
local function allowed(row, slot, entity, maximum)
  if not row.objName then entity = nil end
  if SynSit.editing or SynSit.entering or not row or (entity and entity ~= 0 and not DoesEntityExist(entity)) then return false end
  if not SynSitSchema.hasPlayableAnimations(row, slot) then return false end
  local coords = SynSit.seatTransform(row, slot, entity)
  if not coords or distance(GetEntityCoords(PlayerPedId()), coords) > maximum or SynSit.seatOccupied(row, slot, entity) then return false end
  if Config.WallDetection then
    local marker = SynSit.interactionPoint(row, slot, entity)
    local hit, hitEntity, hitCoords = pr_lib.fivem.raycast.fromCoords(GetPedBoneCoords(PlayerPedId(), 31086, 0.0, 0.0,
      0.0), marker, 17, 4, entity or PlayerPedId())
    if hit and hitEntity ~= (entity or -1) and (not hitCoords or distance(hitCoords, marker) > .02) then return false end
  end
  return true
end
local function menu(row, index, slot, entity)
  if not allowed(row, slot, entity, Config.InteractDistance) then return notify(t('approach'), 'error') end
  local version = SynSit.revision
  local animations = SynSitSchema.playableAnimations(row, slot)
  local options = {}
  for ai, a in ipairs(animations) do
    local title, description = SynSit.animationTitle(a)
    options[#options + 1] = {
      title = title,
      description = description .. '\n' .. a.dict .. ' / ' .. a.anim,
      onSelect = function()
        if version ~= SynSit.revision or not allowed(row, slot, entity, Config.InteractDistance) then return notify(
          t('changed'), 'error') end
        SynSit.sit(row, index, slot, entity, a)
      end
    }
  end
  local id = 'synsit:seat:' .. row.id .. ':' .. slot
  pr_lib.registerContext({ id = id, title = Config.OxContextMenuTitle ..
  (row.label or row.id) .. ' · ' .. SynSit.slotTitle(row, slot), options = options })
  currentmenu = id; pr_lib.showContext(id)
end
function SynSit.clearBindings()
  for _, handle in ipairs(registered) do
    pcall(function()
      if handle.kind == 'model' then
        pr_lib.target.removeModel(handle.model, handle.names)
      elseif handle.kind == 'zone' then
        pr_lib.target.removeZone(handle.id)
      else
        pr_lib.interact.RemoveInteraction(handle.id)
      end
    end)
  end
  registered = {}
end

function SynSit.rebuild()
  SynSit.clearBindings()
  pendingModels = {}
  for index, row in ipairs(Config.objects) do
    local options = {}
    for slot = 1, row.multiSeat and #row.multiSeat or 1 do
      local name = 'synsit:' .. row.id .. ':' .. slot
      options[#options + 1] = {
        name = name,
        label = Config.OxTargetLabel .. (row.multiSeat and SynSit.slotTitle(row, slot) or ''),
        icon = 'fa-solid fa-chair',
        distance = Config.DrawDistance,
        wallDetection = Config.WallDetection,
        ignoreLos = not Config.WallDetection,
        canInteract = function(entity) return not InUse and allowed(row, slot, entity, Config.DrawDistance) end,
        onSelect = function(data) menu(row, index, slot,
            row.objName and (type(data) == 'table' and data.entity or data) or nil) end,
        action = function(entity) menu(row, index, slot, row.objName and entity or nil) end
      }
    end
    local ok, reason = pcall(function()
      if Config.InteractionMode == 'interact' then
        if row.objName then
          local model = SynSitSchema.modelHash(row.objName)
          if not model or not IsModelValid(model) then
            if model then pendingModels[model] = true end
            local key = row.id .. ':' .. tostring(row.objName)
            if not warnedModels[key] then
              warnedModels[key] = true; print('[Syn_Sit] ' ..
              t('model_unavailable', { id = row.id, model = tostring(row.objName) }))
            end
            return -- Do not call a model export with invalid/native-incompatible input.
          end
          -- Anchor each marker at its seat, not at a model origin buried in the floor.
          for slot = 1, row.multiSeat and #row.multiSeat or 1 do
            local id = pr_lib.interact.AddModelInteraction({ id = 'synsit:' .. row.id .. ':' .. slot, models = { model }, offset =
            SynSit.interactionOffset(row, slot), distance = Config.DrawDistance, interactDst = Config.InteractDistance, wallDetection =
            Config.WallDetection, ignoreLos = not Config.WallDetection, options = { options[slot] } })
            registered[#registered + 1] = { kind = 'interact', id = id }
          end
        else
          for slot = 1, row.multiSeat and #row.multiSeat or 1 do
            local id = pr_lib.interact.AddInteraction({ id = 'synsit:' .. row.id .. ':' .. slot, coords = SynSit
            .interactionPoint(row, slot), distance = Config.DrawDistance, interactDst = Config.InteractDistance, wallDetection =
            Config.WallDetection, ignoreLos = not Config.WallDetection, options = { options[slot] } })
            registered[#registered + 1] = { kind = 'interact', id = id }
          end
        end
      elseif row.objName then
        local model = type(row.objName) == 'number' and SynSitSchema.modelHash(row.objName) or row.objName
        pr_lib.target.addModel(model, options)
        local names = {}; for _, option in ipairs(options) do names[#names + 1] = option.name end
        registered[#registered + 1] = { kind = 'model', model = model, names = names }
      elseif row.points then
        local id = pr_lib.target.addPolyZone({ name = 'synsit:' .. row.id, points = row.points, thickness = row
        .thickness, debug = Config.Debug and row.debug == true, wallDetection = Config.WallDetection, ignoreLos = not
        Config.WallDetection, options = options })
        registered[#registered + 1] = { kind = 'zone', id = id }
      else
        for slot = 1, row.multiSeat and #row.multiSeat or 1 do
          local coords = row.interactionOffsets and row.interactionOffsets[tostring(slot)] and
          SynSit.interactionPoint(row, slot) or SynSit.seatTransform(row, slot)
          local id = pr_lib.target.addSphereZone({ name = 'synsit:' .. row.id .. ':' .. slot, coords = coords, radius =
          row.radius, wallDetection = Config.WallDetection, ignoreLos = not Config.WallDetection, options = { options[slot] } })
          registered[#registered + 1] = { kind = 'zone', id = id }
        end
      end
    end)
    if not ok then print('[Syn_Sit] ' .. t('register_failed', { id = row.id, error = tostring(reason) })) end
  end
end

function SynSit.receive(packet, full)
  if packet.revision <= SynSit.revision and not full then return end
  if packet.revision < SynSit.revision then return end
  if not full and packet.revision > SynSit.revision + 1 then
    buffered[packet.revision] = packet; syncNeeded = true; TriggerServerEvent('synsit:requestState'); return
  end
  local catalog, settings = SynSitSchema.copy(SynSit.catalog), SynSitSchema.copy(SynSit.settings)
  if full then
    catalog, settings = packet.catalog, packet.settings
  elseif packet.kind == 'settings' then
    settings = packet.settings
  else
    local entries = catalog[packet.kind]; local found
    for i, row in ipairs(entries) do if row.id == packet.id then
        found = i; break
      end end
    if packet.action == 'delete' then
      if found then table.remove(entries, found) end
    elseif found then
      entries[found] = packet.record
    else
      entries[#entries + 1] = packet.record
    end
  end
  SynSit.apply(catalog, settings, packet.revision); SynSit.rebuild()
  if InUse and not Config.AddHelpText then pr_lib.hideTextUI() end
  for rev in pairs(buffered) do if rev <= SynSit.revision then buffered[rev] = nil end end
  local nextPacket = buffered[SynSit.revision + 1]
  if nextPacket then
    buffered[nextPacket.revision] = nil; SynSit.receive(nextPacket, false)
  end
  syncNeeded = next(buffered) ~= nil
end

function SynSit.flush() if syncNeeded then TriggerServerEvent('synsit:requestState') end end

for event, full in pairs({ ['synsit:state'] = true, ['synsit:update'] = false }) do
  RegisterNetEvent(event,
    function(raw)
      local ok, p = pcall(json.decode, raw); if ok and type(p) == 'table' and type(p.revision) == 'number' then SynSit
            .receive(p, full) end
    end)
end
CreateThread(function()
  SynSit.rebuild(); TriggerServerEvent('synsit:requestState')
end)
CreateThread(function() while true do
    Wait(2500); if syncNeeded then TriggerServerEvent('synsit:requestState') end
  end end)
CreateThread(function()
  while true do
    Wait(2500)
    for model in pairs(pendingModels) do if IsModelValid(model) then
        SynSit.rebuild(); break
      end end
  end
end)
CreateThread(function()
  while true do
    local drawn = false
    if Config.Debug then
      local p = GetEntityCoords(PlayerPedId()); local c = Config.DebugMarkerColor
      for _, row in ipairs(Config.objects) do
        if row.IsPolySeat and row.debug then
          local position = origin(row, 1)
          if position and distance(p, position) <= Config.DrawDistance then
            drawn = true; DrawMarker(1, position.x, position.y, position.z - .1, 0, 0, 0, 0, 0, 0, (row.radius or .5) * 2,
              (row.radius or .5) * 2, .1, c.x, c.y, c.z, c.w, false, false, 2, false, nil, nil, false)
          end
        end
      end
    end
    Wait(drawn and 0 or 500)
  end
end)
AddEventHandler('onResourceStop', function(name)
  if name ~= GetCurrentResourceName() then return end
  SynSit.clearBindings()
  SynSit.releaseSeat()
  if InUse then
    ClearPedTasksImmediately(PlayerPedId()); FreezeEntityPosition(PlayerPedId(), false); InUse = false; EndChairCam(); pr_lib
        .hideTextUI()
  end
end)
