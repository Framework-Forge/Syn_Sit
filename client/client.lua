---$$$$$$\ $$\     $$\ $$\   $$\  $$$$$$\   $$$$$$\  $$$$$$$\  $$$$$$\ $$$$$$$\ $$$$$$$$\  $$$$$$\  
--$$  __$$\\$$\   $$  |$$$\  $$ |$$  __$$\ $$  __$$\ $$  __$$\ \_$$  _|$$  __$$\\__$$  __|$$  __$$\ 
--$$ /  \__|\$$\ $$  / $$$$\ $$ |$$ /  \__|$$ /  \__|$$ |  $$ |  $$ |  $$ |  $$ |  $$ |   $$ /  \__|
--\$$$$$$\   \$$$$  /  $$ $$\$$ |\$$$$$$\  $$ |      $$$$$$$  |  $$ |  $$$$$$$  |  $$ |   \$$$$$$\  
---\____$$\   \$$  /   $$ \$$$$ | \____$$\ $$ |      $$  __$$<   $$ |  $$  ____/   $$ |    \____$$\ 
--$$\   $$ |   $$ |    $$ |\$$$ |$$\   $$ |$$ |  $$\ $$ |  $$ |  $$ |  $$ |        $$ |   $$\   $$ |
--\$$$$$$  |   $$ |    $$ | \$$ |\$$$$$$  |\$$$$$$  |$$ |  $$ |$$$$$$\ $$ |        $$ |   \$$$$$$  |
---\______/    \__|    \__|  \__| \______/  \______/ \__|  \__|\______|\__|        \__|    \______/ 
local PlayerPed = false
local PlayerPos = false
local PlayerLastPos = 0
local current = nil 
InUse = false
currentmenu = nil 
inScenario = false 
debug = false  
local MultiKey = false

local chairCamera = nil
local function headCameraHeight()return Config.HeadCameraHeight or 0.65 end
local headCameraPitch = -10.0
-- PR freecam disables gameplay controls; seat actions must read both paths.
local function seatKeyPressed(control)
    return type(control) == 'number' and (IsControlJustPressed(0, control) or IsDisabledControlJustPressed(0, control))
end
-- Model/zone registration and live updates are owned by client/runtime.lua.
function SynSit.captureExitPosition()
    if not InUse then PlayerLastPos = GetEntityCoords(PlayerPedId()) end
end


function SeatActivation()
    StartChairCam()
    Citizen.CreateThread(function()
        local WhileSittingHelpText = true  
        while InUse do
            PlayerPed = PlayerPedId()
            PlayerPos = GetEntityCoords(PlayerPed)
            if InUse then 
                if Config.AddHelpText then 
                    if WhileSittingHelpText then 
                        WhileSittingHelpText = false 
                        Config.WhileSittinginfoFunction()
                    end 
                    if seatKeyPressed(202) then
                        if Config.WhileSittinginfoFunction_IsOpenCheck() then 
                            Config.WhileSittinginfoFunctionCancel()
                        else 
                            Config.WhileSittinginfoFunction()
                        end 
                    end
                end 
                if seatKeyPressed(Config.SmoothCancelSit) then --Press W
                    -- Restore seated physics before unfreezing/moving or waiting.
                    if SynSit.releaseSeat then SynSit.releaseSeat() end
                    if inScenario and not InUse.details.skipExitScene then 
                        if InUse.details.noExitCollision then 
                            local pos = PlayerPos
                            local rayHandle = StartShapeTestRay(pos.x, pos.y, pos.z + 0.1, pos.x, pos.y, pos.z - 0.1, 16, PlayerPed, 0)
                            local _, hit, endCoords, surfaceNormal, entityHit  = GetShapeTestResult(rayHandle) 
                            if entityHit and DoesEntityExist(entityHit) then
                                ClearPedTasksImmediately(PlayerPed)
                                FreezeEntityPosition(PlayerPed, false)
                                
                                local x, y, z = table.unpack(PlayerLastPos)
                                local dist = #(PlayerPos - vector3(x, y, z))
                                if dist <= 10 then
                                    SetEntityCoords(PlayerPed, PlayerLastPos)
                                end
                            else 
                                FreezeEntityPosition(PlayerPed, false)
                                ClearPedTasks(PlayerPed)
                            end
                            InUse = false
                            Wait(500)
                        else 
                            FreezeEntityPosition(PlayerPed, false)
                            InUse = false
                            ClearPedTasks(PlayerPed)
                        end
                    else 
                        if not InUse.exitPosition then 
                            if InUse.details.animation then 
                                FreezeEntityPosition(PlayerPed, false)
                                StopAnimTask(PlayerPed, InUse.details.animation.Dict, InUse.details.animation.Anim, 0.7)
                                SetPedToRagdoll(PlayerPed, 1, 1, 2, 0, 0, 0)
                                Wait(100)
                                FreezeEntityPosition(PlayerPed, true)
                                Wait(1000)
                                FreezeEntityPosition(PlayerPed, false)
                                Wait(500)
                                ClearPedTasks(PlayerPed)
                            else 
                                ClearPedTasksImmediately(PlayerPed)
                                FreezeEntityPosition(PlayerPed, false)
                                
                                local x, y, z = table.unpack(PlayerLastPos)
                                local dist = #(PlayerPos - vector3(x, y, z))
                                if dist <= 10 then
                                    SetEntityCoords(PlayerPed, PlayerLastPos)
                                end
                            end

                            InUse = false
                            Wait(500)
                        else 
                            ClearPedTasksImmediately(PlayerPed)
                            FreezeEntityPosition(PlayerPed, false)
                            SetEntityCoords(PlayerPed, InUse.exitPosition)
                            
                            InUse = false
                            Wait(500)
                        end
                    end 
                    current = false 
                    EndChairCam() 
                elseif seatKeyPressed(Config.QuickCancelSit) then
                    if SynSit.releaseSeat then SynSit.releaseSeat() end
                    if not InUse.exitPosition then 
                        
                        ClearPedTasksImmediately(PlayerPed)
                        FreezeEntityPosition(PlayerPed, false)
                        
                        local x, y, z = table.unpack(PlayerLastPos)
                        local dist = #(PlayerPos - vector3(x, y, z))
                        if dist <= 10 then
                            SetEntityCoords(PlayerPed, PlayerLastPos)
                        end
                        InUse = false
                        Wait(500)
                    else 
                        ClearPedTasksImmediately(PlayerPed)
                        FreezeEntityPosition(PlayerPed, false)
                        SetEntityCoords(PlayerPed, InUse.exitPosition)
                        InUse = false
                        Wait(500)
                    end
                    current = false 
                    EndChairCam() 
                end

                if seatKeyPressed(Config.OpenmenuWhileSitting) then -- press Space
                    pr_lib.showContext(currentmenu)
                    Wait(1000)
                end 
                if Config.AllowHeadingChange then 
                    if seatKeyPressed(34) then -- Press A
                        SetEntityHeading(PlayerPed, GetEntityHeading(PlayerPed)-1)
                        Wait(100)
                    end 
                    if seatKeyPressed(35) then -- Press D
                        SetEntityHeading(PlayerPed, GetEntityHeading(PlayerPed)+1)
                        Wait(100)
                    end
                end 
                if InUse and Config.AllowChairCamera and seatKeyPressed(Config.StartChairCamera) and chairCamera then
                    local state = chairCamera.state
                    if chairCamera.api.freecam == state and state.active then
                        state.rotX, state.rotZ = headCameraPitch, GetEntityHeading(PlayerPedId())
                        SetCamRot(state.camera, state.rotX, 0.0, state.rotZ, 2)
                    end
                end
            end
    
            if not InUse then
                if SynSit.releaseSeat then SynSit.releaseSeat() end
                if Config.AddHelpText then 
                    Config.WhileSittinginfoFunctionCancel()
                end 
                inScenario = false 
                currentmenu = false
                Citizen.Wait(2000)
            end
            Citizen.Wait(3)
        end
        currentmenu = false 
    end)
end

-----------------------------------------------------------------------

--------------------------------------------------
------------------- CAMERA FUNCTIONS --------------------
--------------------------------------------------

-- Use the existing PR camera, not a parallel camera/rotation implementation.
-- Keep its position above the animated head; PR owns creation, look and cleanup.
function StartChairCam()
    if not InUse then return false end
    if chairCamera then return true end
    local api = pr_lib.fivem.editorCamera
    if not api or type(api.startFreecam) ~= 'function' or type(api.updateFreecam) ~= 'function' or type(api.stopFreecam) ~= 'function' then
        if SynSit.notify then SynSit.notify(SynSitText('head_camera_unavailable'), 'error') end
        return false
    end
    -- A gizmo/devtool in this resource may already own the PR camera.
    if api.active or (api.freecam and api.freecam.active) then return false end
    local ped = PlayerPedId()
    local state = api.startFreecam({
        playerPed = ped, coords = GetPedBoneCoords(ped, 31086, 0.0, 0.0, 0.0),
        cameraHeight = headCameraHeight(), cameraPitch = headCameraPitch,
        heading = GetEntityHeading(ped), fov = 65.0, moveSpeed = 0.0,
    })
    if not state or not state.camera then return false end
    local session = {api = api, state = state, ped = ped}
    chairCamera = session
    Citizen.CreateThread(function()
        while chairCamera == session and InUse and DoesEntityExist(ped) and not IsPedDeadOrDying(ped, true) do
            if api.freecam ~= state or not state.active then break end
            -- Do not consume the mouse/keys while a context, NUI or pause menu is open.
            if not IsNuiFocused() and not IsPauseMenuActive() then api.updateFreecam(state, 0.0) end
            local head = GetPedBoneCoords(ped, 31086, 0.0, 0.0, 0.0)
            SetCamCoord(state.camera, head.x, head.y, head.z + headCameraHeight())
            Citizen.Wait(0)
        end
        if chairCamera == session then EndChairCam() end
    end)
    return true
end

-- Only release this session, never a replacement camera owned by a PR tool.
-- No follow-ped view mode is changed, so the player's previous view is preserved.
function EndChairCam()
    local session = chairCamera
    if not session then return end
    chairCamera = nil
    if session.api.freecam == session.state and session.state.active then session.api.stopFreecam(session.state) end
end
-------------------------------------------------------------------------------------------

-- Seat entry and compatibility events are coordinated in client/seating.lua;
-- PR Bridge owns walking, animation loading and scenario playback.



