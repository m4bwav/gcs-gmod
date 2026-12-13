#!/bin/sh
# Train test: launch GMod on gm_grand_central with the train controller (gcs_trains_sv.lua) and
# tools/lua/gcs_train_test_sv.lua, which boards, rides and checks the trains and writes PASS/FAIL lines. Run after compile.sh.
G="${GMOD:-D:/SteamLibrary/steamapps/common/GarrysMod}"
cd "$(dirname "$0")/.."
. tools/gmod_lock.sh; gmod_lock_take   # shared GMod lock, released on exit
D="$G/garrysmod/data"
echo 4000 > "$G/steam_appid.txt"
mkdir -p "$G/garrysmod/lua/autorun/server" "$D"
cp tools/lua/gcs_train_test_sv.lua "$G/garrysmod/lua/autorun/server/gcs_train_test_sv.lua"
cp tools/lua/gcs_trains_sv.lua "$G/garrysmod/lua/autorun/server/gcs_trains_sv.lua"
rm -rf "$D/gcs_train"; echo go > "$D/gcs_train_go.txt"
gmod_snapshot
"$G/gmod.exe" -windowed -w 1280 -h 720 -novid -nojoy -condebug +sv_cheats 1 +map gm_grand_central &
for n in $(seq 1 ${WAIT:-160}); do [ -f "$D/gcs_train/done.txt" ] && break; sleep 5; done
sleep 2
gmod_kill_own
rm -f "$G/garrysmod/lua/autorun/server/gcs_trains_sv.lua" "$G/garrysmod/lua/autorun/server/gcs_train_test_sv.lua" "$D/gcs_train_go.txt"
cat "$D/gcs_train/result.txt" 2>/dev/null || { echo "no train result: see $G/garrysmod/console.log"; exit 1; }
! grep -q FAIL "$D/gcs_train/result.txt"
