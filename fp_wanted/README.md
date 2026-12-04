# fp_wanted - Most Wanted board (Rank & File)

A Most Wanted board in the Mission Row PD lobby, plus NPC fugitives and a tip line.
Built for the Qbox server "The Nest". Requires `ox_lib`, `ox_target`, `oxmysql`, `qbx_core`, `ps-dispatch` and OneSync.

## Where
* Board: `vec4(442.53, -995.29, 30.69, 261.5)` (third eye, red marker).
* Evidence room doors (not part of this resource, set in ox_inventory `data/evidence.lua`): `vec4(465.31, -990.07, 24.91, 273.9)`.

## How a cop uses the board
1. Go on duty and walk up to the board. Third eye: **Read the Most Wanted board**. Anyone can read it. Only on-duty police see the add/remove buttons.
2. **Add to Most Wanted**: pick an online player, or search a name / citizen ID (works for offline players). Choose a tier, type a reason (saved) and optionally a bounty. Empty bounty = middle of the tier range.
3. Click a posting to see details. Police also get **Set GPS to the last tip** and **Take off the board** (reason required, saved).
4. **Recent captures and removals** shows the last 15 closed postings with who closed them and why.

## Tiers (bounty ranges in `config.lua`)
| Tier | Range | Examples |
| --- | --- | --- |
| Minor | $500 - $1,500 | vandalism, petty theft |
| Moderate | $2,000 - $4,500 | grand theft auto, burglary, evading |
| Serious | $5,000 - $10,000 | armed robbery, trafficking, arson |
| Violent | $12,000 - $25,000 | murder, kidnapping, shooting at police |

## Collecting bounties
* **Players:** jail them with the normal police jail. The officer's bank gets the bounty and the posting closes as captured. The officer who posted someone does not get paid for jailing them, and a posting must be 5 minutes old to pay (both in `Config.Payout`). A captured player cannot be posted again for 60 minutes.
* **NPC fugitives:** random NPCs are posted by the tip line (every 20-35 min, up to 6 on the board). When police are on duty, a hunt starts: a ps-dispatch tip with a search circle goes out, and the suspect appears somewhere in it for 20 minutes. Third eye the suspect: **Arrest wanted suspect**. Minor and Moderate suspects run and give up after a while. Serious and Violent suspects are armed and fight; they can surrender when badly hurt, and cannot be arrested while resisting. Dead suspects pay half.
* Wanted players also get tips: every 8-14 minutes (while police are on duty) on-duty officers get an alert with a search circle around where the player roughly is.

## Commands
* `/wantedgps` - waypoint to the board (everyone).
* `/evidencegps` - waypoint to the evidence room doors (everyone).
* `/wantedgen` - admin: post a random NPC fugitive now.
* `/wantedhunt [id]` - admin: start an NPC hunt now (spawns the suspect even with nobody on duty).
* `/wantedclear` - admin: remove every NPC fugitive from the board.

## Data
Table `fp_wanted` is created on first start. Closed postings stay in the table as history (`status` = captured / removed / expired).
