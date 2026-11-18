-- Template module. Copy this file, rename, and add it to Multitool.toc.
local _, ns = ...
local Multitool = ns.Multitool

local Example = Multitool:RegisterModule("Example", {
    desc = "Template module; prints a message on login. Safe to delete.",
    defaults = { greet = true },
})

function Example:OnInit()
    -- One-time setup (create frames here). self.settings is ready.
end

function Example:OnEnable()
    if self.settings.greet then
        Multitool.Print("Example module enabled")
    end
end

function Example:OnDisable()
    -- Unregister events / hide frames created by this module.
end
