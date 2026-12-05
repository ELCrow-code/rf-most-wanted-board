# rf-most-wanted-board

Rank & File (Qbox, "The Nest"): Mission Row Most Wanted board plus the evidence-room move. No Rockstar files, no secrets.

* `fp_wanted/` - the resource (drop into `resources/[police]/`, add `ensure fp_wanted` after ps-dispatch, ox_target and oxmysql). See `fp_wanted/README.md`.
* Board location: set in `fp_wanted/config.lua` (default is the Mission Row PD lobby).
* Evidence room: this resource does not include ox_inventory files. To move police evidence off the old bulletin-board spot, edit your own `ox_inventory/data/evidence.lua` and point the evidence locker coords at the evidence-room doors you use. Restart ox_inventory (or the server) after you change it.
* Optional: add `wantedboard` and `evidenceroom` places to fp_gps, and `/wantedgps`, `/evidencegps` (built into fp_wanted).
