-- Installed by tools/shots.sh for the shot run only. Addons (ZBASE, 308 Base, ...) open windows on
-- join; the run uses no UI, so close every frame (from penn-gmod's a_penn_nofnaf.lua; a ZBASE window
-- covered the 2026-12-13 train shots).
VJ_FNAFSB_CACHED = true   -- a local FNaF addon prints a centre message while it precaches
if CLIENT then
  hook.Add("Think", "gcs_close_popups", function()
    for _, p in ipairs(vgui.GetWorldPanel():GetChildren()) do
      if IsValid(p) and p.GetTitle and p:IsVisible() and p:GetClassName() ~= "CGModBase" then p:Remove() end
    end
  end)
end
