# rf-most-wanted-board

Rank & File (Qbox, "The Nest"): Mission Row Most Wanted board plus the evidence-room move. No Rockstar files, no secrets.

* `fp_wanted/` - the resource (drop into `resources/[police]/`, add `ensure fp_wanted` after ps-dispatch, ox_target and oxmysql). See `fp_wanted/README.md`.
* `integration/ox_inventory_data_evidence.lua` - replacement for `resources/[ox]/ox_inventory/data/evidence.lua`: police evidence now opens at the evidence-room doors `vec4(465.31, -990.07, 24.91, 273.9)` instead of the old bulletin-board spot (459.07, -984.07). Restart ox_inventory (or the server) to apply.
* Board location: `vec4(442.53, -995.29, 30.69, 261.5)`.
* Optional: add `wantedboard` and `evidenceroom` places to fp_gps, and `/wantedgps`, `/evidencegps` (built into fp_wanted).
