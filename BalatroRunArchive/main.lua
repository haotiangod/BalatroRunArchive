-- Standalone entry for the Run Archive port.
-- The module keeps its own globals (BalatroRunArchive), so Comfort Pack's copy steps aside
-- once SMODS sees this mod id.
print("[BalatroRunArchive] main.lua executing")

local loader, err = SMODS.load_file("run_archive.lua", "BalatroRunArchive")
print("[BalatroRunArchive] load_file -> " .. tostring(type(loader)) .. " err=" .. tostring(err))
if type(loader) ~= "function" then
    sendErrorMessage("Run Archive: cannot load run_archive.lua: " .. tostring(err))
    return
end

local ok, load_err = pcall(loader)
print("[BalatroRunArchive] module ok=" .. tostring(ok) .. " err=" .. tostring(load_err))
if not ok then
    sendErrorMessage("Run Archive: run_archive.lua failed: " .. tostring(load_err))
end
