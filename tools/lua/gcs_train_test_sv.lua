-- gm_grand_central train test, installed by tools/train.sh only (runs when data/gcs_train_go.txt exists).
-- Logs to data/gcs_train/result.txt: every stop (error from the mark), doors, dwell, departure; then
-- with player 1: (1) standing on the platform beside a door while it closes is never pushed,
-- (2) standing in a doorway blocks the door, which reopens and closes once they step in,
-- (3) walking and jumping in a moving car keeps them inside it, (4) when the train is out of sight
-- they are handed to a train on another track at the same place in the car, (5) they arrive in it.
if game.GetMap() ~= "gm_grand_central" then return end
if not file.Exists("gcs_train_go.txt", "DATA") then return end
file.Delete("gcs_train_go.txt")
file.CreateDir("gcs_train")
local out, t0 = {}, 0
local function log(fmt, ...)
  out[#out + 1] = string.format("%6.1f  " .. fmt, CurTime() - t0, ...)
  file.Write("gcs_train/result.txt", table.concat(out, "\n") .. "\n")   -- partial result if the run is cut off
end
local function finish()
  file.Write("gcs_train/result.txt", table.concat(out, "\n") .. "\n"); file.Write("gcs_train/done.txt", "done")
end
local G   -- GCS_TRAINS; this file loads before gcs_trains_sv.lua
local ply, step, walk, watch = nil, 0, nil, nil
local function T(name) for _, t in ipairs(G.list) do if t.name == name then return t end end end
-- Platform side of a train in its car frame (+1 left, -1 right), from its door leaves.
local function side(t) return G.toCar(t, t.doors[1]:WorldSpaceCenter()).y > 0 and 1 or -1 end
local function place(t, l, yaw)
  ply:SetPos(G.fromCar(t, l)); ply:SetEyeAngles(Angle(0, G.TRACKS[t.track].yaw + (yaw or 0), 0))
  ply:SetLocalVelocity(vector_origin)
end
local DX = -510 + 255   -- the front car's front door (GCS_TRAINS.CARS[1] + DOORX[2])
hook.Add("StartCommand", "gcs_train_test", function(p, cmd)
  if p ~= ply then return end
  cmd:ClearButtons(); cmd:ClearMovement()
  if walk and CurTime() < walk then cmd:SetButtons(IN_FORWARD); cmd:SetForwardMove(200) end
  if walk and CurTime() >= walk and CurTime() < walk + 0.2 then cmd:SetButtons(IN_JUMP) end
end)
hook.Add("GcsTrainEvent", "gcs_train_test", function(name, ev, d)
  G = GCS_TRAINS; if not G or not IsValid(ply) then return end
  local t = T(name); if not t then return end
  if ev == "wait" or ev == "arrive" then local p = t.ent:GetPos(); log("%-6s %s at (%.0f, %.0f)", name, ev, p.x, p.y) end
  if ev == "stopped" then
    timer.Simple(1, function()
      local tr = G.TRACKS[t.track]; local e = math.abs((t.ent:GetPos() - tr.S):Dot(tr.dir) - tr.sP)
      log("%-6s stopped %.1f u from the mark %s", name, e, e < 8 and "PASS" or "FAIL")
    end)
  elseif ev == "doors_open" then
    log("%-6s doors open, dwell %.0f s (platform side %d)", name, d.dwell, side(t))
    if step == 0 then   -- (1) on the platform 40 u from the car side, beside a door, facing it
      step = 1; watch = t; place(t, Vector(DX, side(t) * 104, 2), side(t) * -90 + 180); watch.p0 = ply:GetPos()
    elseif step == 2 then   -- (2) in the doorway, half in the car
      step = 3; watch = t; place(t, Vector(DX, side(t) * 58, 2), 0)
    end
  elseif ev == "door_blocked" then
    log("%-6s door blocked, closing again (%d)", name, d.n)
    if step == 3 and t == watch then
      step = 4; timer.Simple(1, function() place(t, Vector(DX, side(t) * 10, 2), 0) end)
    end
  elseif ev == "doors_closed" then
    log("%-6s doors closed after %d reopenings", name, d.blocked)
    if step == 3 and t == watch then
      local l = G.toCar(t, ply:GetPos())
      log("door_block FAIL  doors closed on the player; player now car-frame (%.0f, %.0f, %.0f)", l.x, l.y, l.z)
      step = 4; place(t, Vector(DX, 0, 2), 0)
    end
    if step == 4 and t == watch then log("door_block %s", d.blocked > 0 and "PASS" or "FAIL") end
  elseif ev == "depart" then
    log("%-6s departs", name)
    if step == 1 and t == watch then
      timer.Simple(4, function()
        local p = ply:GetPos(); local moved = (p - watch.p0):Length()
        log("platform_safe %s  moved %.1f u, z %.0f", (moved < 8 and math.abs(p.z) < 4) and "PASS" or "FAIL", moved, p.z)
        step = 2
      end)
    elseif step == 4 and t == watch then
      step = 5; local x0 = ply:GetPos()
      timer.Simple(5, function()   -- face the closed doors and walk and jump into them
        ply:SetEyeAngles(Angle(0, G.TRACKS[t.track].yaw + 90 * side(t), 0)); walk = CurTime() + 1.5
      end)
      timer.Simple(9, function()
        local l = G.toCar(t, ply:GetPos())
        log("ride_walk %s  in car %s, rode %.0f u, car-frame (%.0f, %.0f, %.0f)",
          G.inCar(l) and ply:GetPos():Distance(x0) > 300 and "PASS" or "FAIL",
          tostring(G.inCar(l)), ply:GetPos():Distance(x0), l.x, l.y, l.z)
      end)
    end
  elseif ev == "board" and d.ply == ply then
    timer.Simple(0.5, function()
      local l = G.toCar(t, ply:GetPos())
      local ok = G.inCar(l) and t.track ~= T(d.from).track
      log("handover %s  %s -> %s, car-frame (%.0f, %.0f, %.0f), was (%.0f, %.0f, %.0f)", ok and "PASS" or "FAIL",
        d.from, name, l.x, l.y, l.z, d.offset.x, d.offset.y, d.offset.z)
      step = 6; watch = t
    end)
  elseif ev == "no_handover" then
    log("%-6s no hidden train on another track for %d riders", name, d.n)
  end
  if ev == "stopped" and step == 6 and t == watch then
    timer.Simple(1.5, function()
      local l = G.toCar(t, ply:GetPos())
      log("arrive_with_player %s  car-frame (%.0f, %.0f, %.0f)", G.inCar(l) and "PASS" or "FAIL", l.x, l.y, l.z)
      log("sounds: rumble %s, chime %s", tostring(G.sounds.rumble), tostring(G.sounds.chime))
      -- (6) walk down the aisle from the front car through the gangway into the second car
      place(t, Vector(-900, 0, 2), 180); walk = CurTime() + 3
      timer.Simple(4, function()
        local g = G.toCar(t, ply:GetPos())
        log("gangway %s  car-frame (%.0f, %.0f, %.0f)", (G.inCar(g) and g.x < -1070) and "PASS" or "FAIL", g.x, g.y, g.z)
        finish()
      end)
    end)
  end
end)
timer.Simple(3, function()
  ply = Entity(1); t0 = CurTime(); G = GCS_TRAINS
  RunConsoleCommand("gcs_train_dwell_min", "10"); RunConsoleCommand("gcs_train_dwell_max", "12")
  RunConsoleCommand("gcs_train_gap_min", "4"); RunConsoleCommand("gcs_train_gap_max", "8")
  log("trains %d", G and #G.list or -1)
end)
timer.Simple(480, function() log("TIMEOUT FAIL at step %d", step); finish() end)
