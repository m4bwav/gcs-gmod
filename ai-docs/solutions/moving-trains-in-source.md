# Moving trains in Source / GMod (terminal station)

General how-to: modwright skills/modwright/references/source-trains.md and m4bwav/penn-modern-gmod ai-docs/solutions/moving-trains-in-source.md. Notes for this map:

- A terminal needs no reversing input: a two-node path S <-> P with `orientationtype 0` makes a func_tracktrain leave P toward S with its nose unchanged, which reads as backing out. Positive `SetSpeedReal` only.
- Build the train at its platform stop, not in the tunnel: brush entities keep the lightmaps of their compile position, so a train compiled in a black tunnel stays dark everywhere.
- autorun/server files load in name order: `gcs_train_test_sv.lua` loads before `gcs_trains_sv.lua` ('_' < 's'), so the test reads the GCS_TRAINS global lazily and ignores events until player 1 exists.
- A single hand-over check at the moment the train hides often finds no hidden train on another track; retry every tick while hidden, and block hand-back for a while or two waiting trains swap riders forever.
- tools/train.sh waits up to 800 s (load ~60 s plus the test's 480 s timeout); the test writes result.txt after every line so a cut-off run still shows how far it got.
