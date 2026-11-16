-- A versão instalada é lida do fxmanifest.lua pelo PR Bridge.
local REPOSITORY = 'Framework-Forge/Syn_Sit'

CreateThread(function()
    Wait(5000)

    if pr_lib and type(pr_lib.versionCheck) == 'function' then
        pr_lib.versionCheck(REPOSITORY)
    end
end)
