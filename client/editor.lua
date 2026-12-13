-- PR Bridge owns developer tools; this file only coordinates the seating workflow.
SynSitEditor = {}
local E, t, stream = SynSitEditor, SynSitText, pr_lib.fivem.streaming
local session, parentMenu, parentResource

local classic = setmetatable({ world = function(fn, ...) return fn(...) end }, { __index = pr_lib })
local bossContext
local ui = setmetatable({}, { __index = function(_, key)
    return bossContext and bossContext.active() and bossContext[key] or classic[key]
end })

exports('ForgeBossAdminContext', function(packet, publish)
    if GetInvokingResource() ~= 'forge-boss' then return { error = 'no_permission' } end
    if not bossContext then
        local create = pr_lib.load('@forge-boss/context_adapter', nil, true)
        bossContext = create('synsit', function() E.open() end)
    end
    return bossContext.handle(packet, publish)
end)

local function runMenu(fn)
    if bossContext and bossContext.active() then return fn() end
    CreateThread(fn)
end
local function hideClassicContext()
    if not bossContext or not bossContext.active() then pr_lib.hideContext(false) end
end

local finishBind = pr_lib.addKeybind({
    name = 'synsit_finish_calibration',
    description = t('finish_bind'),
    defaultKey = 'F6',
    onPressed = function()
        if session and session.active and session.ped and session.gizmo then pr_lib.gizmo.cancel('finish_early') end
    end
})
local cache = {}
local root, listing, detail, positions, positionMenu, start, calibrate
local function vec(p) return vector3(p.x, p.y, p.z) end
local function point(p) return { x = p.x, y = p.y, z = p.z } end
local function copy(v) return SynSitSchema.copy(v) end
local function notify(key, kind, values)
    local message = t(key, values)
    if bossContext and bossContext.active() and bossContext.notify(message, kind) then return end
    SynSit.notify(message, kind)
end
local function context(id, title, options, parent, onExit, resource)
    ui.registerContext({ id = id, title = title, menu = parent, menuResource = resource, searchPlaceholder = t(
    'search_placeholder'), options = options, onExit = onExit, onBack = onExit })
    ui.showContext(id)
end
local function rpc(name, ...)
    local ok, result = pcall(pr_lib.callback.await, name, 15000, ...)
    if not ok or type(result) ~= 'table' then
        notify('rpc_failed', 'error'); return
    end
    return result
end
local function save(kind, value, id, revision, action)
    local result = rpc('synsit:save', { kind = kind, value = value, id = id, revision = revision, action = action or
    'upsert' })
    if not result or not result.ok then
        if result and result.code == 'stale' then TriggerServerEvent('synsit:requestState') end
        if result then
            local field = SynSitSchema.settings[result.code]
            if field then
                notify('invalid_field', 'error', { field = field.label })
            else
                notify(SynSitLang:has(result.code or '') and result.code or 'rejected', 'error',
                    { reason = tostring(result.code) })
            end
        end
        return
    end
    local update = { kind = kind, action = action or 'upsert', id = result.id, revision = result.revision }
    if kind == 'settings' then
        update.settings = value
    elseif action ~= 'delete' then
        value = copy(value); value.id = result.id; update.record = SynSitSchema.cleanRecord(value, kind)
    end
    SynSit.receive(update, false); notify('saved', 'success'); return result
end
local function clearPreview(s)
    local ped, anchor = s.ped, s.anchor
    s.ped, s.anchor = nil, nil
    if ped and DoesEntityExist(ped) then
        -- Only props attached to our local preview ped, collected before tasks can
        -- detach them. Never sweep loose cups or other map/player objects nearby.
        local props = {}
        for _, object in ipairs(pr_lib.fivem.objects.getPool('CObject')) do
            if DoesEntityExist(object) and IsEntityAttachedToEntity(object, ped) and not NetworkGetEntityIsNetworked(object) then props[#props + 1] =
                object end
        end
        ClearPedTasksImmediately(ped)
        for _, object in ipairs(props) do if DoesEntityExist(object) then stream.deleteEntity(object) end end
        stream.deleteEntity(ped)
    end
    if anchor then stream.deleteEntity(anchor) end
end
local function cleanup()
    local s = session; session = nil; SynSit.editing = false
    if s then
        s.active = false
        if s.textUI then pr_lib.hideTextUI() end
        if s.laser then pr_lib.fivem.devLaser.stop(true) end
        if s.gizmo and pr_lib.gizmo.isActive() then pr_lib.gizmo.cancel('editor_closed') end
        if s.poly then pr_lib.devtools.stop() end
        clearPreview(s)
        if s.ghost then stream.deleteEntity(s.ghost) end
    end
    local menu = pr_lib.getOpenContextMenu and pr_lib.getOpenContextMenu()
    if type(menu) == 'string' and menu:sub(1, 7) == 'synsit:' then hideClassicContext() end
    SynSit.flush()
end
E.cleanup = cleanup
local function finish(s) if session == s then cleanup() end end
local function begin()
    if session or InUse or SynSit.entering or pr_lib.gizmo.isActive() then
        notify('editor_busy', 'error'); return
    end
    session = { active = true }; SynSit.editing = true; return session
end
local function image(row)
    local name = row.modelName or (type(row.objName) == 'string' and row.objName) or cache[row.objName]
    return name and pr_lib.fivem.blips.getPropImageUrl(name) or nil
end
local function inspectName(entity, row)
    local name = GetEntityArchetypeName and GetEntityArchetypeName(entity)
    if name and name ~= '' then
        row.modelName = name; cache[row.objName] = name
    end
end
local function resolveImageName(row)
    if type(row.objName) ~= 'number' or row.modelName or cache[row.objName] ~= nil then return end
    local ghost = stream.createObject(SynSitSchema.modelHash(row.objName), GetEntityCoords(PlayerPedId()) -
    vector3(0, 0, 30), { networked = false, visible = false, collision = false, freeze = true, timeout = 1000 })
    if ghost then
        inspectName(ghost, row); stream.deleteEntity(ghost)
    end
    cache[row.objName] = row.modelName or false
end
local function exemplar(row, s)
    local model = SynSitSchema.modelHash(row.objName)
    local nearest = pr_lib.fivem.objects.getClosestByModel(model, GetEntityCoords(PlayerPedId()), 30)
    if nearest and nearest.entity and DoesEntityExist(nearest.entity) then
        inspectName(nearest.entity, row); return nearest.entity
    end
    local ghost = stream.createObject(model, GetOffsetFromEntityInWorldCoords(PlayerPedId(), 0, 2, 0),
        { networked = false, collision = false, freeze = true, alpha = 150, timeout = 5000 })
    if not s.active then
        if ghost then stream.deleteEntity(ghost) end; return
    end
    if not ghost then
        notify('unavailable_model', 'error'); return
    end
    s.ghost = ghost; inspectName(ghost, row); s.gizmo = true
    local result = ui.world(pr_lib.gizmo.await, ghost, { title = t('ghost_title'), restoreOnCancel = true }); s.gizmo = false
    if s.active and result then return ghost end
end
local function pickProp(s)
    local laser = pr_lib.fivem.devLaser
    if laser.isActive() then
        notify('laser_busy', 'error'); return
    end
    hideClassicContext()
    s.laser = laser.start({ distance = 30 }) == true
    local result
    while s.active and s.laser and laser.isActive() do
        -- The standard PR DevLaser is administrative. Block its destructive keys
        -- only while Syn_Sit owns this picker; do not change the library's tools.
        for _, control in ipairs({ 38, 47, 244, 74 }) do DisableControlAction(0, control, true) end
        Wait(0)
        local target = laser.getTarget()
        if IsControlJustReleased(0, 201) or IsDisabledControlJustReleased(0, 201) then
            if target and target.hit and target.entity ~= 0 and DoesEntityExist(target.entity) and GetEntityType(target.entity) == 3 then
                result = target.entity; break
            end
            notify('no_object', 'error')
        end
    end
    if s.laser then
        laser.stop(true); s.laser = false
    end
    return s.active and result or nil
end
E.pickProp = pickProp
local function group(row, slot) return row.multiSeat and row.Animations[slot] or row.Animations end
local function slotCount(row) return row.multiSeat and #row.multiSeat or 1 end
local function choices(row, slot, only)
    local result, seen = {}, {}
    for index, a in ipairs(group(row, slot)) do
        if SynSitSchema.playableAnimation(a) then
            seen[(a.dict or '') .. '|' .. a.anim] = true
            result[#result + 1] = { key = 'existing:' .. index, animation = copy(a), index = index, title = SynSit
            .animationTitle(a), selected = not only or only.index == index }
        end
    end
    if not only then
        for _, a in ipairs(SynSit.animationCatalog()) do
            if not seen[a.key] then
                result[#result + 1] = { key = 'catalog:' .. a.key, title = a.title, animation = { dict = a.dict, anim = a.anim, IsSittingAnim = a.IsSittingAnim, skipExitScene = a.skipExitScene, noExitCollision = a.noExitCollision }, selected = false }
            end
        end
    end
    return result
end
local function playPreview(ped, a, s, p, h)
    if not s.active then return false end
    ClearPedTasksImmediately(ped)
    return SynSit.playPose(ped, a, p, h, { active = function() return s.active end })
end
local function placePreview(p, h, a, s, title)
    -- An invisible local anchor prevents scenario/root-motion tasks fighting the gizmo.
    local anchor = stream.createObject('prop_mp_cone_01', p,
        { networked = false, visible = false, collision = false, freeze = true, timeout = 5000 })
    if not s.active then
        if anchor then stream.deleteEntity(anchor) end; return
    end
    if not anchor then error(t('ped_failed')) end
    s.anchor = anchor; stream.setEntityTransform(anchor, p, h)
    local ped = stream.createPed(GetEntityModel(PlayerPedId()), p, h,
        { networked = false, collision = false, freeze = true, invincible = true, timeout = 5000 })
    if not s.active then
        if ped then stream.deleteEntity(ped) end; return
    end
    if not ped then error(t('ped_failed')) end
    s.ped = ped; ClonePedToTarget(PlayerPedId(), ped); SetBlockingOfNonTemporaryEvents(ped, true)
    local played, why = playPreview(ped, a, s, p, h)
    if not played then
        print(('[Syn_Sit] preview_failed animation=%s reason=%s'):format(tostring(a.anim), tostring(why)))
        clearPreview(s)
        return nil, { reason = 'unavailable' }
    end
    if not s.active then return end
    local function follow(coords, _, rotation)
        if not s.active or not DoesEntityExist(ped) then return false end
        -- PR's existing transform helper clears tasks; preserve only this preview
        -- ped's task through the native flags, without extending the shared API.
        SetEntityCoordsNoOffset(ped, coords.x, coords.y, coords.z, true, true, false)
        SetEntityHeading(ped, rotation and rotation.z or GetEntityHeading(anchor))
        return true -- Gizmo.setCoords treats a false/nil callback return as a veto.
    end
    s.gizmo = true; local waiting = true
    s.textUI = true; pr_lib.showTextUI(title, { icon = 'fa-solid fa-list-check', position = 'left-center' })
    CreateThread(function()
        while waiting and s.active do
            Wait(0)
            if IsDisabledControlJustReleased(0, 200) then pr_lib.gizmo.cancel('escape') end
        end
    end)
    local result, cancelled = ui.world(pr_lib.gizmo.await, anchor, { title = title, restoreOnCancel = false, onUpdate = follow })
    waiting = false; s.gizmo = false
    pr_lib.hideTextUI(); s.textUI = false
    clearPreview(s)
    return result, cancelled
end
local function returnRecord(kind, id)
    for _, row in ipairs(SynSit.catalog[kind]) do if row.id == id then return detail(kind, row) end end
    root()
end
local function wizard(kind, row, batches, entity, revision, s)
    hideClassicContext()
    local saved, confirmed, discarded, totalSelected = nil, 0, 0, 0
    for _, batch in ipairs(batches) do for _, choice in ipairs(batch.choices) do if batch.selected[choice.key] then totalSelected =
                totalSelected + 1 end end end
    local ok, reason = pcall(function()
        for _, batch in ipairs(batches) do
            local slot, list, selected = batch.slot, batch.choices, batch.selected
            local keep, represented, originalIndices = {}, {}, {}
            for _, choice in ipairs(list) do
                if choice.index then
                    represented[choice.index] = true; originalIndices[choice.animation] = choice.index; if not selected[choice.key] then keep[#keep + 1] =
                        choice.animation end
                end
            end
            -- Hidden old scenarios remain persisted; filtering UI must not delete data.
            for index, a in ipairs(group(row, slot)) do if not represented[index] then
                    local hidden = copy(a); originalIndices[hidden] = index; keep[#keep + 1] = hidden
                end end
            local total = 0; for _, choice in ipairs(list) do if selected[choice.key] then total = total + 1 end end
            local number, reviewed = 0, {}
            for _, choice in ipairs(list) do
                if selected[choice.key] then
                    if not s.active then return end
                    number = number + 1; local a = copy(choice.animation)
                    local origin = entity and GetEntityCoords(entity) or vec(SynSit.origin(row, slot))
                    local p = entity and
                    GetOffsetFromEntityInWorldCoords(entity, a.right_left_X or 0, a.forward_backwards_Y or 0,
                        a.up_down_z or .25) or
                    origin + vector3(a.right_left_X or 0, a.forward_backwards_Y or 0, a.up_down_z or 0)
                    local h = entity and GetEntityHeading(entity) - (a.Heading or 0) or a.Heading or
                    GetEntityHeading(PlayerPedId())
                    local title = t('wizard_title',
                        { position = SynSit.slotTitle(row, slot), number = number, total = total, title = choice.title }) ..
                    ' · ' ..
                    t('progress_count', { confirmed = confirmed, total = totalSelected, discarded = discarded }) ..
                    ' · ' .. t('finish_early', { key = finishBind and finishBind.currentKey or 'F6' })
                    local result, cancelled = placePreview(p, h, a, s, title)
                    if not s.active then return end
                    if result then
                        reviewed[choice.key] = true
                        local position = vec(result.coords)
                        if not entity and (not row.id and not row.multiSeat or batch.newSlot) and #keep == 0 then
                            if row.multiSeat then row.Seats[slot] = point(position) else row.coords = point(position) end
                            origin = position
                        end
                        local relative = entity and
                        GetOffsetFromEntityGivenWorldCoords(entity, position.x, position.y, position.z) or
                        position - origin
                        a.right_left_X, a.forward_backwards_Y, a.up_down_z = relative.x, relative.y, relative.z
                        a.Heading = entity and (GetEntityHeading(entity) - result.heading) % 360 or result.heading
                        a.exactPlacement = true; a.DynamicHeading = false; originalIndices[a] = choice.index; keep[#keep + 1] =
                        a; confirmed = confirmed + 1
                    elseif cancelled and cancelled.reason == 'finish_early' then
                        s.finishEarly = true; break
                    elseif cancelled and cancelled.reason == 'unavailable' then
                        reviewed[choice.key] = true; discarded = discarded + 1; notify('animation_skipped', 'error',
                            { title = choice.title })
                    elseif cancelled and cancelled.reason == 'backspace' then
                        reviewed[choice.key] = true; discarded = discarded + 1
                    else
                        return
                    end
                end
            end
            -- Ending early never discards old animations that were not reviewed.
            if s.finishEarly then for _, choice in ipairs(list) do if choice.index and selected[choice.key] and not reviewed[choice.key] then keep[#keep + 1] =
                        choice.animation end end end
            -- Keep the original ordering (especially its anchor) when hidden scenarios
            -- coexist with recalibrated dictionary variants. New animations append.
            local byIndex, added = {}, {}
            for _, a in ipairs(keep) do
                local index = originalIndices[a]; if index then byIndex[index] = a else added[#added + 1] = a end
            end
            keep = {}
            for index in ipairs(group(row, slot)) do if byIndex[index] then keep[#keep + 1] = byIndex[index] end end
            for _, a in ipairs(added) do keep[#keep + 1] = a end
            if #keep == 0 then
                notify('none_saved', 'error'); return
            end
            if row.multiSeat then row.Animations[slot] = keep else row.Animations = keep end
            if s.finishEarly then break end
        end
        saved = save(kind, row, row.id, revision)
        if saved then notify('progress_count', 'success', { confirmed = confirmed, total = totalSelected, discarded =
            discarded }) end
    end)
    finish(s)
    if not ok then notify('interrupted', 'error', { error = tostring(reason) }) end
    if saved then returnRecord(kind, saved.id) else root() end
end
calibrate = function(kind, row, slot, entity, revision, s, only, newSlot)
    local list, selected = choices(row, slot, only), {}
    for _, choice in ipairs(list) do if choice.selected then selected[choice.key] = true end end
    local show
    show = function(page)
        if not s.active then return end
        local count = 0; for _ in pairs(selected) do count = count + 1 end
        local options = {
            { title = t('start_positioning', { count = count }), icon = 'play-fill', disabled = count == 0,                                                     onSelect = function()
                runMenu(function() wizard(kind, row, { { slot = slot, choices = list, selected = selected, newSlot = newSlot } },
                        entity, revision, s) end) end },
            { title = t('select_all'),                    icon = 'check-all', onSelect = function()
                for _, a in ipairs(list) do selected[a.key] = true end; show(page)
            end },
            { title = t('clear_selection'),               icon = 'x-circle', onSelect = function()
                selected = {}; show(page)
            end },
        }
        for i = (page - 1) * 25 + 1, math.min(page * 25, #list) do
            local a = list[i]
            options[#options + 1] = { title = a.title, description = (a.animation.dict or t('scenario')) ..
            ' / ' .. a.animation.anim, checked = selected[a.key] == true, onSelect = function()
                selected[a.key] = not selected[a.key] or nil; show(page)
            end }
        end
        if page > 1 then options[#options + 1] = { title = t('previous'), icon = 'arrow-left', onSelect = function() show(
                page - 1) end } end
        if page * 25 < #list then options[#options + 1] = { title = t('next'), icon = 'arrow-right', onSelect = function()
                show(page + 1) end } end
        context('synsit:calibration', t('choose_animations', { page = page }), options, nil, function() finish(s) end)
    end
    show(1)
end
start = function(kind, existing, slot, method, only, mode)
    runMenu(function()
        local s = begin(); if not s then return end
        local revision = SynSit.revision
        local row = existing and copy(existing) or
        { label = t(kind == 'models' and 'new_model' or 'new_area'), Animations = {}, radius = Config.AreaRadius, coords =
        point(GetEntityCoords(PlayerPedId())) }
        slot = slot or 1
        local ok, reason = pcall(function()
            local entity
            if kind == 'models' then
                if method == 'laser' then
                    entity = ui.world(pickProp, s); if not entity then return end
                    local model = GetEntityModel(entity)
                    if existing and (model & 0xFFFFFFFF) ~= ((tonumber(row.objName) or joaat(row.objName)) & 0xFFFFFFFF) then
                        notify('wrong_model', 'error'); return
                    end
                    row.objName = model; inspectName(entity, row)
                else
                    if not existing then
                        local input = ui.inputDialog(t('prop_name'),
                            { { type = 'input', label = t('model_name'), required = true } }); if not input then return end; row.objName =
                        tonumber(input[1]) or input[1]
                    end
                    entity = exemplar(row, s); if not entity then return end
                end
                row.coords, row.radius = nil, nil
            elseif method == 'poly' then
                local zone = ui.world(function()
                    local p = promise.new(); s.poly = true
                    local started = pr_lib.devtools.createPolyzone(
                    { freezePlayer = true, wallHeight = 2, onCancel = function() p:resolve(false) end },
                        function(points, bounds) p:resolve(points and
                            { points = points, thickness = bounds and bounds.thickness or 2 } or false) end)
                    if started == false then
                        s.poly = false; return
                    end
                    local value = Citizen.Await(p); s.poly = false; return value
                end)
                if not s.active or not zone then return end
                row.points = {}; for i, v in ipairs(zone.points) do row.points[i] = point(v) end; row.thickness = zone
                .thickness; row.radius = nil
                local x, y, z = 0, 0, 0; for _, v in ipairs(row.points) do
                    x = x + v.x; y = y + v.y; z = z + v.z
                end
                row.coords = { x = x / #row.points, y = y / #row.points, z = z / #row.points }
            end
            if mode == 'add' then
                if slotCount(row) >= 32 then
                    notify('max_positions', 'error'); return
                end
                if not row.multiSeat then
                    local origin = kind == 'areas' and point(SynSit.origin(row, 1))
                    row.multiSeat = { '#1' }; row.Animations = { row.Animations }; if origin then row.Seats = { origin } end
                end
                slot = #row.multiSeat + 1; row.multiSeat[slot] = '#' .. slot; row.Animations[slot] = {}
                if kind == 'areas' then row.Seats[slot] = point(GetEntityCoords(PlayerPedId())) end
            end
            if not existing then
                local fields = { { type = 'input', label = t('config_name'), default = row.label, required = true } }
                if kind == 'areas' and not row.points then fields[#fields + 1] = { type = 'number', label = t('radius'), default =
                    row.radius, min = .25, max = 10, precision = 2, required = true } end
                local input = ui.inputDialog(t('seat'), fields)
                if not s.active or not input then return end; row.label = input[1]; if #fields > 1 then row.radius =
                    input[2] end
            end
            if mode == 'all' or mode == 'pack' then
                local batches = {}
                for index = mode == 'pack' and slot or 1, mode == 'pack' and slot or slotCount(row) do
                    local list = choices(row, index, {}); local selected = {}
                    for _, choice in ipairs(list) do selected[choice.key] = true end
                    if #list > 0 then batches[#batches + 1] = { slot = index, choices = list, selected = selected } end
                end
                if #batches == 0 then
                    notify('no_dictionary_animations', 'error'); return
                end
                runMenu(function() wizard(kind, row, batches, entity, revision, s) end)
            else
                calibrate(kind, row, slot, entity, revision, s, only, mode == 'add')
            end
            return true
        end)
        if not ok or reason ~= true then
            finish(s); if not ok then notify('start_failed', 'error', { error = tostring(reason) }) end; root()
        end
    end)
end
E.start = start
local function confirm(key, name, help)
    return ui.alertDialog({ header = t(key, { name = name }), content = t(help), cancel = true }) == 'confirm'
end
local function teleport(row, slot)
    if InUse or session or IsPedInAnyVehicle(PlayerPedId(), false) then
        notify('teleport_busy', 'error'); return
    end
    if not confirm('teleport_confirm', SynSit.recordTitle(row), 'teleport_help') then return end
    local access = rpc('synsit:admin'); if not access or not access.ok then
        notify('forbidden', 'error'); return
    end
    local p = SynSit.origin(row, slot or 1); if not p then return end
    RequestCollisionAtCoord(p.x, p.y, p.z)
    stream.setEntityTransform(PlayerPedId(), p, group(row, slot or 1)[1].Heading); notify('teleported', 'success')
end
local function editMarker(kind, record, slot, method, revision)
    runMenu(function()
        if revision ~= SynSit.revision then
            notify('changed', 'error'); return returnRecord(kind, record.id)
        end
        local s = begin(); if not s then return end
        local row = copy(record)
        local saved
        local ok, why = pcall(function()
            local offset
            if method == 'manual' then
                local current = SynSit.interactionOffset(row, slot); local fields = {}
                for i, axis in ipairs({ 'x', 'y', 'z' }) do fields[i] = { type = 'number', label = t(({ 'offset_x', 'offset_y', 'offset_z' })
                    [i]), default = current[axis], min = -100, max = 100, precision = 3, required = true } end
                local result = ui.inputDialog(t('marker_manual'), fields)
                if not result or not s.active then return end
                offset = { x = result[1], y = result[2], z = result[3] }
            elseif method == 'gizmo' then
                hideClassicContext()
                local entity = kind == 'models' and exemplar(row, s) or nil
                if not s.active or (kind == 'models' and not entity) then return end
                local p = SynSit.interactionPoint(row, slot, entity)
                local anchor = stream.createObject('prop_mp_cone_01', p,
                    { networked = false, visible = false, collision = false, freeze = true, timeout = 5000 })
                if not anchor then error(t('ped_failed')) end
                if not s.active then
                    stream.deleteEntity(anchor); return
                end
                s.anchor = anchor; s.gizmo = true
                local result = ui.world(pr_lib.gizmo.await, anchor, { title = t('marker_gizmo_help'), restoreOnCancel = false }); s.gizmo = false
                if not result or not s.active then return end
                local target = vec(result.coords)
                local relative = entity and GetOffsetFromEntityGivenWorldCoords(entity, target.x, target.y, target.z) or
                target - vec(SynSit.origin(row, slot))
                offset = point(relative)
            end
            row.interactionOffsets = row.interactionOffsets or {}
            row.interactionOffsets[tostring(slot)] = offset
            if not next(row.interactionOffsets) then row.interactionOffsets = nil end
            saved = save(kind, row, row.id, revision)
        end)
        finish(s)
        if not ok then notify('interrupted', 'error', { error = tostring(why) }) end
        if saved then returnRecord(kind, row.id) else positionMenu(kind, record, slot) end
    end)
end
local function markerMenu(kind, row, slot, revision)
    context('synsit:marker', t('marker_title'), {
        { title = t('marker_gizmo'), description = t('marker_help'), icon = 'arrows-move',                                          onSelect = function()
            editMarker(kind, row, slot, 'gizmo', revision) end },
        { title = t('marker_manual'), description = t('marker_help'), icon = 'sliders',                                             onSelect = function()
            editMarker(kind, row, slot, 'manual', revision) end },
        { title = t('marker_reset'), icon = 'arrow-counterclockwise', onSelect = function() editMarker(kind, row, slot,
                'reset', revision) end },
    }, 'synsit:position')
end
positionMenu = function(kind, record, slot)
    local row, revision = copy(record), SynSit.revision
    local animations = group(row, slot)
    local options = {
        {
            title = t('rename'),
            icon = 'pencil',
            onSelect = function()
                local input = ui.inputDialog(t('rename'),
                    { { type = 'input', label = t('name'), default = SynSit.slotTitle(row, slot), required = true } })
                if input then
                    if not row.multiSeat then
                        local origin = kind == 'areas' and point(SynSit.origin(row, 1)); row.multiSeat = { '#1' }; row.Animations = {
                            row.Animations }; if origin then row.Seats = { origin } end
                    end
                    row.multiSeat[slot] = input[1]; if save(kind, row, row.id, revision) then returnRecord(kind, row.id) end
                end
            end
        },
        { title = t('calibrate'),  icon = 'arrows-move',         onSelect = function() start(kind, row, slot,
                kind == 'models' and 'manual' or 'auto') end },
        { title = t('edit_pack'),  icon = 'collection-play',     onSelect = function() start(kind, row, slot,
                kind == 'models' and 'manual' or 'auto', nil, 'pack') end },
        { title = t('marker_title'), description = t('marker_help'), icon = 'geo',                                                                         arrow = true, onSelect = function()
            markerMenu(kind, row, slot, revision) end },
    }
    if kind == 'areas' then options[#options + 1] = { title = t('teleport_position'), icon = 'geo-alt', onSelect = function()
            teleport(row, slot); positionMenu(kind, row, slot)
        end } end
    for ai, a in ipairs(animations) do
        if SynSitSchema.playableAnimation(a) then
            local title, description = SynSit.animationTitle(a)
            options[#options + 1] = {
                title = title,
                description = description,
                icon = 'person',
                image = image(row),
                onSelect = function()
                    context('synsit:animation', title, {
                        { title = t('reposition'), icon = 'arrows-move', onSelect = function() start(kind, row, slot,
                                kind == 'models' and 'manual' or 'auto', { index = ai }) end },
                        {
                            title = t('parameters'),
                            icon = 'sliders',
                            onSelect = function()
                                local fields = { { type = 'input', label = t('animation_name'), default = title, required = true } }
                                local numbers = { 'right_left_X', 'forward_backwards_Y', 'up_down_z', 'Heading' }
                                for i, k in ipairs(numbers) do fields[#fields + 1] = { type = 'number', label = t(({ 'offset_x', 'offset_y', 'offset_z', 'heading' })
                                    [i]), default = a[k], min = k == 'Heading' and -3600 or -100, max = k == 'Heading' and
                                    3600 or 100, precision = 3, required = true } end
                                local flags = { 'IsSittingAnim', 'skipExitScene', 'DynamicHeading', 'WalkIntoScene',
                                    'noExitCollision', 'exactPlacement' }
                                for i, k in ipairs(flags) do fields[#fields + 1] = { type = 'checkbox', label = t(({ 'sitting', 'skip_exit', 'dynamic', 'walk', 'no_collision', 'exact' })
                                    [i]), checked = a[k] == true } end
                                local input = ui.inputDialog(t('parameter_title'), fields)
                                if input then
                                    local changed = copy(a); changed.title = input[1]
                                    for i, k in ipairs(numbers) do changed[k] = input[i + 1] end; for i, k in ipairs(flags) do changed[k] =
                                        input[i + 5] == true end
                                    animations[ai] = changed; if save(kind, row, row.id, revision) then returnRecord(
                                        kind, row.id) end
                                end
                            end
                        },
                        {
                            title = t('delete_animation'),
                            description = #animations <= 1 and t('last_animation') or nil,
                            icon = 'trash',
                            disabled = #animations <= 1,
                            onSelect = function()
                                if confirm('delete_confirm', title, 'delete_animation_help') then
                                    table.remove(animations, ai); if save(kind, row, row.id, revision) then returnRecord(
                                        kind, row.id) end
                                end
                            end
                        },
                    }, 'synsit:position')
                end
            }
        end
    end
    options[#options + 1] = {
        title = t('delete_position'),
        icon = 'trash',
        onSelect = function()
            if not confirm('delete_confirm', SynSit.slotTitle(row, slot), slotCount(row) == 1 and 'last_position_help' or 'delete_position_help') then return end
            if slotCount(row) == 1 then
                if save(kind, nil, row.id, revision, 'delete') then listing(kind) end
            else
                table.remove(row.multiSeat, slot); table.remove(row.Animations, slot); if row.Seats then table.remove(
                    row.Seats, slot) end
                if row.interactionOffsets then
                    local shifted = {}; for key, value in pairs(row.interactionOffsets) do
                        local index = tonumber(key); if index ~= slot then shifted[tostring(index > slot and index - 1 or index)] =
                            value end
                    end
                    row.interactionOffsets = next(shifted) and shifted or nil
                end
                if save(kind, row, row.id, revision) then returnRecord(kind, row.id) end
            end
        end
    }
    context('synsit:position', SynSit.slotTitle(row, slot), options, 'synsit:positions')
end
positions = function(kind, row)
    local options = {}
    for slot = 1, slotCount(row) do options[#options + 1] = { title = SynSit.slotTitle(row, slot), description = t(
        'animation_count', { count = #SynSitSchema.playableAnimations(row, slot) }), icon = 'person-workspace', arrow = true, onSelect = function()
            positionMenu(kind, row, slot) end } end
    options[#options + 1] = { title = t('add_position'), icon = 'plus-circle', onSelect = function() start(kind, row, nil,
            kind == 'models' and 'manual' or 'auto', nil, 'add') end }
    options[#options + 1] = { title = t('all_positions'), description = t('all_positions_help'), icon = 'collection-play', onSelect = function()
        start(kind, row, nil, kind == 'models' and 'manual' or 'auto', nil, 'all') end }
    context('synsit:positions', t('positions', { count = slotCount(row) }), options, 'synsit:detail')
end
detail = function(kind, record)
    local row, revision = copy(record), SynSit.revision
    local options = {
        {
            title = t('rename'),
            icon = 'pencil',
            onSelect = function()
                local input = ui.inputDialog(t('rename'),
                    { { type = 'input', label = t('name'), default = row.label, required = true } })
                if input then
                    row.label = input[1]; if save(kind, row, row.id, revision) then returnRecord(kind, row.id) end
                end
            end
        },
        { title = t('positions', { count = slotCount(row) }), icon = 'people', arrow = true, onSelect = function()
            positions(kind, row) end },
    }
    if kind == 'models' then
        options[#options + 1] = { title = t('pick_exemplar'), icon = 'crosshair', onSelect = function() start(kind, row,
                1, 'laser') end }
    else
        options[#options + 1] = { title = t('teleport'), icon = 'geo-alt', onSelect = function()
            teleport(row, 1); detail(kind, row)
        end }
        if not row.points then
            options[#options + 1] = {
                title = t('change_radius'),
                icon = 'circle',
                onSelect = function()
                    local input = ui.inputDialog(t('change_radius'),
                        { { type = 'number', label = t('radius'), default = row.radius, min = .25, max = 10, precision = 2, required = true } })
                    if input then
                        row.radius = input[1]; if save(kind, row, row.id, revision) then returnRecord(kind, row.id) end
                    end
                end
            }
        end
        options[#options + 1] = { title = t(row.debug and 'disable_debug' or 'enable_debug'), icon = 'bug', onSelect = function()
            row.debug = not row.debug; if save(kind, row, row.id, revision) then returnRecord(kind, row.id) end
        end }
    end
    options[#options + 1] = {
        title = t('delete_record'),
        icon = 'trash',
        onSelect = function()
            if confirm('delete_confirm', SynSit.recordTitle(row), 'delete_help') then if save(kind, nil, row.id, revision, 'delete') then
                    listing(kind) end end
        end
    }
    context('synsit:detail', SynSit.recordTitle(row), options, 'synsit:list')
end
listing = function(kind, page, query)
    page, query = page or 1, query or ''
    local entries = {}
    for _, row in ipairs(SynSit.catalog[kind]) do if (row.label .. ' ' .. tostring(row.objName or '') .. ' ' .. row.id):lower():find(query:lower(), 1, true) then entries[#entries + 1] =
            row end end
    local options = {}
    if kind == 'models' then
        options[#options + 1] = { title = t('add_laser'), icon = 'plus-circle', onSelect = function() start(kind, nil, 1,
                'laser') end }
        options[#options + 1] = { title = t('add_name'), icon = 'plus-circle', onSelect = function() start(kind, nil, 1,
                'manual') end }
    else
        options[#options + 1] = { title = t('add_auto'), description = t('area_help'), icon = 'plus-circle', onSelect = function()
            start(kind, nil, 1, 'auto') end }
        options[#options + 1] = { title = t('add_poly'), description = t('poly_help'), icon = 'plus-circle', onSelect = function()
            start(kind, nil, 1, 'poly') end }
    end
    options[#options + 1] = {
        title = t('search'),
        icon = 'search',
        onSelect = function()
            local input = ui.inputDialog(t('search'), { { type = 'input', label = t('search_field'), default = query } }); if input then
                listing(kind, 1, input[1] or '') end
        end
    }
    for i = (page - 1) * 30 + 1, math.min(page * 30, #entries) do
        local row = entries[i]; resolveImageName(row)
        local metadata = { { label = t('positions', { count = slotCount(row) }), value = slotCount(row) } }
        for slot = 1, slotCount(row) do for _, a in ipairs(SynSitSchema.playableAnimations(row, slot)) do metadata[#metadata + 1] = { label =
                SynSit.slotTitle(row, slot), value = SynSit.animationTitle(a) } end end
        options[#options + 1] = { title = SynSit.recordTitle(row), description = tostring(row.objName or row.id), icon =
        kind == 'models' and 'box' or 'geo-alt', image = image(row), metadata = metadata, onSelect = function() detail(
            kind, row) end }
    end
    if page > 1 then options[#options + 1] = { title = t('previous'), icon = 'arrow-left', onSelect = function() listing(
            kind, page - 1, query) end } end
    if page * 30 < #entries then options[#options + 1] = { title = t('next'), icon = 'arrow-right', onSelect = function()
            listing(kind, page + 1, query) end } end
    context('synsit:list', t('list_title', { page = page, count = #entries }), options, 'synsit:root')
end
local settingCategories = {
    { id = 'interactions', icon = 'hand-index', keys = { 'InteractionMode', 'DrawDistance', 'InteractDistance', 'WallDetection', 'BlockOccupiedSeats' } },
    { id = 'camera',     icon = 'camera-video', keys = { 'HeadCameraHeight', 'AllowChairCamera', 'AllowHeadingChange' } },
    { id = 'keys',       icon = 'keyboard',     keys = { 'SmoothCancelSit', 'QuickCancelSit', 'OpenmenuWhileSitting', 'StartChairCamera' } },
    { id = 'texts',      icon = 'chat-left-text', keys = { 'AddHelpText', 'WhileSittingHelpText', 'OxContextMenuTitle', 'OxContextName', 'OxContextLabel', 'OxTargetLabel' } },
    { id = 'areas',      icon = 'bounding-box', keys = { 'AreaRadius', 'Debug' } },
}
local settingsCategory
settingsCategory = function(category)
    local revision, options = SynSit.revision, {}
    if category.id == 'camera' then options[#options + 1] = { title = t('head_camera'), description = t(
        'head_camera_help'), icon = 'camera-video', disabled = true } end
    for _, key in ipairs(category.keys) do
        local def, value = SynSitSchema.settings[key], SynSit.settings[key]
        local description = type(value) == 'boolean' and t(value and 'yes' or 'no') or
        SynSit.configText(key, tostring(value))
        if key == 'WallDetection' then description = description .. ' · ' .. t('walls_help') end
        if key == 'BlockOccupiedSeats' then description = description .. ' · ' .. t('occupied_seats_help') end
        options[#options + 1] = {
            title = def.label,
            description = description,
            icon = key == 'WallDetection' and 'bricks' or 'sliders',
            onSelect = function()
                local values = copy(SynSit.settings)
                local field = { type = def.kind, label = def.label, default = SynSit.configText(key, values[key]), checked =
                values[key], required = true, min = def.min, max = def.max, precision = (key:find('Distance') or key == 'AreaRadius' or key == 'HeadCameraHeight') and
                2 or 0 }
                if def.kind == 'checkbox' then field.required = nil end
                if def.kind == 'select' then field.options = { { value = 'target', label = 'Target' }, { value = 'interact', label = 'Interact' } } end
                local input = ui.inputDialog(t('settings_category.' .. category.id), { field })
                if input then
                    values[key] = input[1]; if save('settings', values, nil, revision) then settingsCategory(category) end
                end
            end
        }
    end
    if category.id == 'areas' then
        options[#options + 1] = {
            title = t('debug_color'),
            icon = 'palette',
            onSelect = function()
                local values, rows = copy(SynSit.settings), {}
                for i, k in ipairs({ 'x', 'y', 'z', 'w' }) do rows[i] = { type = 'number', label = t(({ 'red', 'green', 'blue', 'opacity' })
                    [i]), default = values.DebugMarkerColor[k], min = 0, max = 255, required = true } end
                local input = ui.inputDialog(t('color_title'), rows)
                if input then
                    for i, k in ipairs({ 'x', 'y', 'z', 'w' }) do values.DebugMarkerColor[k] = input[i] end; if save('settings', values, nil, revision) then
                        settingsCategory(category) end
                end
            end
        }
    end
    context('synsit:settings:' .. category.id, t('settings_category.' .. category.id), options, 'synsit:settings')
end
local function settingsMenu()
    local options = {}
    for _, category in ipairs(settingCategories) do
        options[#options + 1] = { title = t('settings_category.' .. category.id), description = t(
        'settings_category_help.' .. category.id), icon = category.icon, arrow = true, onSelect = function()
            settingsCategory(category) end }
    end
    context('synsit:settings', t('settings'), options, 'synsit:root')
end
root = function()
    runMenu(function()
        if session then return end
        local result = rpc('synsit:admin'); if not result or not result.ok then
            if result then notify('forbidden', 'error') end; return
        end
        if result.revision ~= SynSit.revision then
            TriggerServerEvent('synsit:requestState'); local deadline = GetGameTimer() + 10000
            while SynSit.revision ~= result.revision and GetGameTimer() < deadline do Wait(50) end
            if SynSit.revision ~= result.revision then return notify('sync', 'error') end
        end
        context('synsit:root', t('root'), {
            { title = t('settings'),                            icon = 'gear',  onSelect = settingsMenu },
            { title = t('models', { count = #SynSit.catalog.models }), icon = 'box', onSelect = function() listing(
                'models') end },
            { title = t('areas', { count = #SynSit.catalog.areas }), icon = 'geo-alt', onSelect = function() listing(
                'areas') end },
        }, parentMenu, nil, parentResource)
    end)
end
function E.open(menu, resource)
    if session then
        notify('editor_open', 'error'); return false
    end
    if menu ~= nil and (type(menu) ~= 'string' or menu == '') then return false end
    if resource ~= nil and (type(resource) ~= 'string' or resource == '') then return false end
    parentMenu = menu; parentResource = menu and (resource or GetInvokingResource()) or nil; root(); return true
end

exports('OpenAdminMenu', function(...)
    if bossContext and bossContext.active() then return false end
    return E.open(...)
end)
RegisterNetEvent('synsit:client:openAdmin', function()
    if source == 65535 and not (bossContext and bossContext.active()) then E.open() end
end)
AddEventHandler('onClientResourceStop', function(name)
    if name == 'forge-boss' and bossContext and bossContext.active() then cleanup() end
end)
AddEventHandler('onResourceStop', function(name) if name == GetCurrentResourceName() then cleanup() end end)
for _, event in ipairs({ 'QBCore:Client:OnPlayerUnload', 'esx:onPlayerLogout' }) do RegisterNetEvent(event, cleanup) end
