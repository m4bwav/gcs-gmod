-- gm_grand_central moving trains (2026-12-13). Ships in the Workshop addon as lua/autorun/server.
-- Drives the func_tracktrain trains built by tools/build_vmf.py trains(): one per moving track
-- (gtr_<i>, path gtr_<i>_nS in the north tunnel <-> gtr_<i>_nP at the platform). Grand Central is
-- a terminal, so a train runs in nose first, stops, and backs out to S; the train keeps its heading
-- (orientationtype 0), so the path's P -> S link does the reversing. Ported from penn-gmod's
-- penn_trains_sv.lua (which came from gm_penn_modern's pm_trains_sv.lua).
-- States:
--   wait   stopped at S (hidden in the tunnel), starts when its gap has run out
--   arrive rolling in, braking to a stop at P
--   dwell  doors open for 60-120 s, then close (a blocked door reopens; we close again)
--   depart backing out; riders are handed to a hidden train on another track once out of sight
-- Events go to hook "GcsTrainEvent" (name, event, data) for tools/lua/gcs_train_test_sv.lua.
if game.GetMap() ~= "gm_grand_central" then return end

local DWELL_MIN = CreateConVar("gcs_train_dwell_min", "60", FCVAR_ARCHIVE, "gm_grand_central: shortest dwell (s)")
local DWELL_MAX = CreateConVar("gcs_train_dwell_max", "120", FCVAR_ARCHIVE, "gm_grand_central: longest dwell (s)")
local GAP_MIN = CreateConVar("gcs_train_gap_min", "20", FCVAR_ARCHIVE, "gm_grand_central: shortest wait in the tunnel (s)")
local GAP_MAX = CreateConVar("gcs_train_gap_max", "60", FCVAR_ARCHIVE, "gm_grand_central: longest wait in the tunnel (s)")

-- tools/build_vmf.py: CAR_L 1020, CAR_GAP 24, CW 60, CROOF 150, doors at car centre +-255.
-- Train frame: origin at the nose on the floor (z 0), x forward (into the station), y left.
local PORTAL = 600                      -- S lies this far inside the tunnel (S_NOSE - north wall face)
local HIDDEN = 250                      -- a nose this far inside the tunnel is out of sight
local VMAX, ACC, DEC, VMIN = 420, 55, 60, 12
local CARS = { -510, -1554, -2598 }     -- car centres
local DOORX = { -255, 255 }
local TRACKS = {}                       -- [i] = { S, P, dir, yaw, sP }
local SND_RUMBLE = { "ambient/machines/train_wheels_loop1.wav", "ambient/machines/train_freight_loop1.wav",
                     "ambient/machines/train_idle.wav" }
local SND_CHIME = { "buttons/bell1.wav", "buttons/blip1.wav" }
local function pick(list) for _, s in ipairs(list) do if file.Exists("sound/" .. s, "GAME") then return s end end end
local rumble, chime

local trains = {}
local function event(t, ev, data) hook.Run("GcsTrainEvent", t.name, ev, data or {}) end

-- s: distance of the nose from S toward P.
local function s_of(t) local tr = TRACKS[t.track]; return (t.ent:GetPos() - tr.S):Dot(tr.dir) end
local function speed(t, v)
  v = math.max(0, v)
  if math.abs(v - (t.v or -1)) > 0.5 then t.ent:Fire("SetSpeedReal", tostring(v)) end
  t.v = v
end
local function stop(t) t.ent:Fire("Stop"); t.v = 0 end
local function ramp(t, d, dt) speed(t, math.Clamp(math.min((t.v or 0) + ACC * dt, math.sqrt(2 * DEC * d)), VMIN, VMAX)) end

local function toCar(t, p) local l = p - t.ent:GetPos(); l:Rotate(Angle(0, -TRACKS[t.track].yaw, 0)); return l end
local function fromCar(t, l) local w = Vector(l); w:Rotate(Angle(0, TRACKS[t.track].yaw, 0)); return t.ent:GetPos() + w end
local function inCar(l)
  if math.abs(l.y) > 56 or l.z < -4 or l.z > 140 then return false end
  for _, c in ipairs(CARS) do if math.abs(l.x - c) < 522 then return true end end   -- 522: half the car pitch, so the gangways count
  return false
end
GCS_TRAINS = { list = trains, toCar = toCar, fromCar = fromCar, inCar = inCar, TRACKS = TRACKS, DOORX = DOORX, CARS = CARS }

local function doors(t, input) for _, d in ipairs(t.doors) do d:Fire(input) end end
local function doorsClosed(t)
  for _, d in ipairs(t.doors) do if d:GetInternalVariable("m_toggle_state") ~= 1 then return false end end
  return true
end

-- Parented func_door leaves pass through players, so nobody may stand in a doorway (the leaf
-- plane |y| 60..64 widened by the 16 u player hull) while they close.
local function doorwayBusy(t)
  for _, p in ipairs(player.GetAll()) do
    local l = toCar(t, p:GetPos())
    local ay = math.abs(l.y)
    if ay > 40 and ay < 84 and l.z > -20 and l.z < 100 then
      for _, c in ipairs(CARS) do for _, o in ipairs(DOORX) do
        if math.abs(l.x - c - o) < 54 then return true end
      end end
    end
  end
  return false
end

local function riders(t)
  local out = {}
  for _, p in ipairs(player.GetAll()) do
    if p:Alive() and inCar(toCar(t, p:GetPos())) then out[#out + 1] = p end
  end
  return out
end

-- Move players from train a to the same place in train b (train frame), keeping their velocity
-- relative to the car and their view relative to its heading.
local function handOver(a, b, list)
  local dy = TRACKS[b.track].yaw - TRACKS[a.track].yaw
  for _, p in ipairs(list) do
    local l = toCar(a, p:GetPos())
    local vrel = p:GetVelocity() - (a.ent:GetVelocity() or vector_origin)
    vrel:Rotate(Angle(0, dy, 0))
    local ang = p:EyeAngles(); ang.y = ang.y + dy
    p:SetPos(fromCar(b, l) + Vector(0, 0, 1)); p:SetEyeAngles(ang)
    p:SetLocalVelocity((b.ent:GetVelocity() or vector_origin) + vrel)
    event(b, "board", { ply = p, from = a.name, offset = l })
  end
end

local function setState(t, st)
  t.state, t.since = st, CurTime()
  event(t, st, { pos = t.ent:GetPos() })
end
local function hidden(t) return s_of(t) < PORTAL - HIDDEN end

-- Hand riders of hidden train t to a hidden train on another track. Retried every tick while t is
-- hidden (backing out, then waiting in the tunnel); last = true on the final try before it leaves.
local function tryHand(t, last)
  if t.got and CurTime() - t.got < 60 then return end   -- just received riders: they ride in with it
    local list = riders(t)
    if #list > 0 then
      -- A train on another track still out of sight: one rolling in with its nose hidden, else
      -- one waiting in the tunnel (started early).
      local best, rank = nil, 0
      for _, o in ipairs(trains) do
        if o.track ~= t.track then
          local r = 0
          if o.state == "arrive" and s_of(o) < PORTAL - HIDDEN - 100 then r = 4
          elseif o.state == "wait" then r = 3 end
          if r > rank then best, rank = o, r end
        end
      end
      if best then
        best.got = CurTime(); handOver(t, best, list); if best.state == "wait" then best.ready = math.min(best.ready, CurTime() + 3) end
      elseif last then
        event(t, "no_handover", { n = #list })   -- they ride back in with this train
      end
    end
end

local function think(t, dt)
  local tr, s = TRACKS[t.track], s_of(t)
  if t.state == "wait" then
    tryHand(t, CurTime() >= t.ready)
    if CurTime() >= t.ready then
      setState(t, "arrive")
      if t.snd then t.snd:PlayEx(0.8, 100) end
    end
  elseif t.state == "arrive" then
    local d = tr.sP - s
    if d < 3 then
      stop(t); setState(t, "dwell"); t.err = d
      event(t, "stopped", { err = d })
      if t.snd then t.snd:FadeOut(2) end
      t.phase, t.at = "opening", CurTime() + 1.5
    else ramp(t, d, dt) end
  elseif t.state == "dwell" then
    if t.phase == "opening" and CurTime() >= t.at then
      doors(t, "Open"); t.phase = "open"; t.reclose = 0
      t.dwell = t.first or math.Rand(DWELL_MIN:GetFloat(), DWELL_MAX:GetFloat()); t.first = nil
      t.at = CurTime() + t.dwell
      event(t, "doors_open", { dwell = t.dwell })
    elseif t.phase == "open" and CurTime() >= t.at then
      if chime then t.ent:EmitSound(chime, 80, 100) end
      doors(t, "Close"); t.phase, t.at = "closing", CurTime() + 4
    elseif t.phase == "closing" then
      if doorwayBusy(t) then   -- someone in a doorway: open again and retry in 4 s
        t.reclose = t.reclose + 1; event(t, "door_blocked", { n = t.reclose })
        doors(t, "Open"); t.phase, t.at = "open", CurTime() + 4
      elseif doorsClosed(t) then
        event(t, "doors_closed", { blocked = t.reclose }); t.phase, t.at = "ready", CurTime() + 2
      elseif CurTime() >= t.at then
        doors(t, "Close"); t.at = CurTime() + 4
      end
    elseif t.phase == "ready" and CurTime() >= t.at then
      setState(t, "depart"); t.handed = false
      if t.snd then t.snd:PlayEx(0.8, 100) end
    end
  elseif t.state == "depart" then
    if hidden(t) then tryHand(t, false) end
    if s < 3 then
      stop(t); if t.snd then t.snd:Stop() end
      setState(t, "wait"); t.ready = CurTime() + math.Rand(GAP_MIN:GetFloat(), GAP_MAX:GetFloat())
    else ramp(t, s, dt) end
  end
end

local last = 0
local function setup()
  trains = {}
  for k in pairs(TRACKS) do TRACKS[k] = nil end
  rumble, chime = pick(SND_RUMBLE), pick(SND_CHIME)
  local first = 4
  for i = 0, 9 do
    local S, P = ents.FindByName("gtr_" .. i .. "_nS")[1], ents.FindByName("gtr_" .. i .. "_nP")[1]
    local e = ents.FindByName("gtr_" .. i)[1]
    if IsValid(S) and IsValid(P) and IsValid(e) then
      local dir = (P:GetPos() - S:GetPos()):GetNormalized()
      local tr = { S = S:GetPos(), P = P:GetPos(), dir = dir, yaw = dir:Angle().y }
      tr.sP = (tr.P - tr.S):Dot(dir)
      TRACKS[i] = tr
      local t = { name = "gtr_" .. i, ent = e, track = i, doors = ents.FindByName("gtr_" .. i .. "_door"), v = 0 }
      if rumble then t.snd = CreateSound(e, rumble) end
      trains[#trains + 1] = t
      -- Every train is built standing at its platform; staggered first departures 30 s apart.
      setState(t, "dwell"); t.phase, t.at, t.first = "opening", CurTime() + 1, first; first = first + 30
    end
  end
  GCS_TRAINS.list = trains
  GCS_TRAINS.sounds = { rumble = rumble, chime = chime }
  print(string.format("[gcs_trains] %d trains, rumble %s, chime %s", #trains, tostring(rumble), tostring(chime)))
end
hook.Add("InitPostEntity", "gcs_trains", function() timer.Simple(1, setup) end)
hook.Add("PostCleanupMap", "gcs_trains", function() timer.Simple(1, setup) end)
hook.Add("Tick", "gcs_trains", function()
  local now = CurTime(); local dt = now - last
  if dt < 0.05 then return end
  last = now
  for _, t in ipairs(trains) do if IsValid(t.ent) then think(t, dt) end end
end)
