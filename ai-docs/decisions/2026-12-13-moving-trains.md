# Moving trains on the upper-level tracks (0.21.0)

Date: 2026-12-13. Status: built; results in ai-docs/log/2026-12-13-150000-change-trains.md.

Choice: the gm_penn_modern / gm_penn_station design (brush `func_tracktrain` + a server Lua controller shipped in the addon), adapted to a terminal. See m4bwav/penn-modern-gmod ai-docs/decisions/2026-12-13-moving-trains.md and m4bwav/penn-gmod's penn_trains_sv.lua for the base.

- The four middle tracks of the upper shed (x -474, -186, 186, 474) carry one three-car train each (`gtr_1`..`gtr_4`). The outer tracks (x +-900) stay empty. The static cars on tracks -186 and 474 are gone.
- Grand Central is stub-ended, so the shed's north wall gets a portal per moving track into a 4400 u black tunnel. A train runs in nose first, stops at the platform and backs out to the tunnel. Path per track is just two nodes, `gtr_<i>_nS` (tunnel) <-> `gtr_<i>_nP` (platform); with `orientationtype 0` the train keeps its heading, so following P -> S backs it out. No Reverse input, no negative speeds.
- The cars are brushes inside the func_tracktrain (gcs/train_a/b/c sides from make_board.py train_side, car_floor, fluorescent strips). No model work: the older static cars were brushes too.
- Every train is built standing at its platform, so vrad bakes the shed's light onto it (a brush entity keeps the lightmaps from its compile position). The Lua starts each one in a dwell, first departures 30 s apart.
- Doors: two `func_door` leaves per doorway on the platform side only, parented to the train, sliding apart along the car. Platform edges sit 66 u from the track centre and the leaves reach 64 u, so no gap plates are needed.
- Hand-over: while a departing train is hidden (nose 250 u+ inside the tunnel) and while it waits there, riders are moved each tick to a hidden train on another track (rolling in with its nose still hidden, else waiting in the tunnel, which is then started early). A train that just received riders does not pass them on for 60 s (otherwise two waiting trains swap them back and forth).

Limits: without the addon's Lua the trains just stand at their platforms with doors closed.
