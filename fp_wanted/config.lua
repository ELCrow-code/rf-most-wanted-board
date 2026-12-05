-- FiveM Project: Most Wanted board settings (resources\[police]\fp_wanted)
-- After you edit this file an admin can run:  refresh   then   ensure fp_wanted
-- A full server restart also applies the change.

Config = {}

---------------------------------------------------------------------------
-- WHERE THINGS ARE
---------------------------------------------------------------------------
-- Most Wanted board, Mission Row PD lobby (x, y, z, heading).
Config.Board = {
    coords = vec4(442.53, -995.29, 30.69, 261.5),
    size = vec3(2.2, 2.2, 2.4),   -- third-eye box around the spot (width, length, height)
    marker = true,                -- small red floating marker so people can find the board
}

-- Evidence room doors (basement). The evidence locker itself is run by ox_inventory
-- (resources\[ox]\ox_inventory\data\evidence.lua). The coords here are only used by /evidencegps.
Config.EvidenceDoors = vec4(465.31, -990.07, 24.91, 273.9)

---------------------------------------------------------------------------
-- WHO CAN DO WHAT
---------------------------------------------------------------------------
Config.PoliceJobType = 'leo'     -- job.type that counts as police (LSPD, BCSO, SASP)
Config.RequireOnDuty = true      -- posting, removing and collecting need the officer on duty
Config.AddMinGrade = 0           -- lowest police grade that can post someone
Config.RemoveMinGrade = 0        -- lowest police grade that can take someone off
Config.BoardReach = 7.0          -- metres from the board a request is still accepted (server check)

Config.ReasonMin = 4             -- shortest reason an officer may type
Config.ReasonMax = 120
Config.MaxPlayerEntries = 25     -- most real players that can be wanted at once
Config.ReaddCooldownMin = 60     -- minutes before a captured player can be posted again

---------------------------------------------------------------------------
-- TIERS AND BOUNTIES
---------------------------------------------------------------------------
-- Smaller bounty for lesser crimes, larger for serious or violent offenders.
-- The officer picks a tier when posting a player. Leaving the bounty empty uses the middle of the range.
-- NPC fugitives pick a crime from their tier's list and a bounty inside the range.
Config.Tiers = {
    [1] = {
        label = 'Minor', color = '#eab308', icon = 'fa-solid fa-hand-holding',
        min = 500, max = 1500,
        crimes = { 'Shoplifting spree', 'Vandalism', 'Petty theft', 'Public intoxication and resisting', 'Trespassing', 'Selling counterfeit goods' },
        models = { 'a_m_y_stbla_01', 'a_m_y_skater_01', 'a_m_y_hipster_01', 'a_f_y_hipster_02', 'a_m_m_tramp_01', 'a_m_y_downtown_01' },
        weapons = {},                -- unarmed
        detect = 14.0,               -- metres: runs when an on-duty officer gets this close
        fleeSeconds = 30,            -- runs this long, then gives up
    },
    [2] = {
        label = 'Moderate', color = '#f97316', icon = 'fa-solid fa-car-burst',
        min = 2000, max = 4500,
        crimes = { 'Grand theft auto', 'Burglary', 'Evading police', 'Hit and run', 'Fraud and identity theft', 'Drug possession with intent' },
        models = { 'a_m_y_busicas_01', 'a_m_y_vinewood_01', 'a_m_m_hillbilly_01', 'g_m_y_mexgoon_01', 'g_m_y_lost_01' },
        weapons = { 'WEAPON_KNIFE', 'WEAPON_BAT', 'WEAPON_CROWBAR' },
        detect = 22.0,
        fleeSeconds = 45,
    },
    [3] = {
        label = 'Serious', color = '#ef4444', icon = 'fa-solid fa-gun',
        min = 5000, max = 10000,
        crimes = { 'Armed robbery', 'Assault with a deadly weapon', 'Drug trafficking', 'Illegal weapons dealing', 'Arson', 'Extortion' },
        models = { 'g_m_y_mexgoon_02', 'g_m_y_lost_02', 'g_m_y_famca_01', 'g_m_y_ballaeast_01', 'g_m_y_salvagoon_01' },
        weapons = { 'WEAPON_PISTOL', 'WEAPON_MICROSMG', 'WEAPON_SAWNOFFSHOTGUN' },
        detect = 32.0,
        armour = 40, health = 230, accuracy = 22,
    },
    [4] = {
        label = 'Violent', color = '#a855f7', icon = 'fa-solid fa-skull',
        min = 12000, max = 25000,
        crimes = { 'Murder', 'Kidnapping', 'Shooting at police officers', 'Armed bank robbery with injuries', 'Contract killing', 'Cartel enforcer' },
        models = { 'g_m_m_chigoon_02', 'g_m_y_salvagoon_02', 'g_m_m_armboss_01', 'g_m_y_korlieut_01', 'g_m_y_mexgoon_03' },
        weapons = { 'WEAPON_COMPACTRIFLE', 'WEAPON_MACHINEPISTOL', 'WEAPON_ASSAULTSMG' },
        detect = 42.0,
        armour = 80, health = 260, accuracy = 30,
    },
}

---------------------------------------------------------------------------
-- RANDOM NPC FUGITIVES
---------------------------------------------------------------------------
Config.Npc = {
    Enabled = true,
    MaxActive = 6,                   -- NPC fugitives on the board at once
    GenerateMinutes = { 20, 35 },    -- a new one is posted every so often (random inside this range)
    ExpireHours = 6,                 -- an NPC that nobody caught drops off the board after this long
    TierWeights = { [1] = 45, [2] = 30, [3] = 18, [4] = 7 },
    DeadPayout = 0.5,                -- share of the bounty paid when the suspect is brought in dead
    ArrestSeconds = 4,               -- how long the cuffing takes
    ArrestReach = 7.0,               -- metres (server check, after the progress bar)
}
Config.FirstNames = { 'Marcus', 'Dante', 'Rico', 'Tyrell', 'Vince', 'Luis', 'Eddie', 'Cole', 'Nico', 'Raul', 'Jax', 'Drew', 'Kenji', 'Mara', 'Tasha', 'Lena', 'Dina', 'Sofia', 'Carmen', 'Jade' }
Config.LastNames = { 'Rourke', 'Vega', 'Maddox', 'Santoro', 'Pruitt', 'Calloway', 'Reyes', 'Tran', 'Okafor', 'Kessler', 'Delgado', 'Brandt', 'Voss', 'Mercer', 'Quinn', 'Salazar', 'Hale', 'Ibarra', 'Novak', 'Duarte' }

---------------------------------------------------------------------------
-- TIP LINE AND HUNT EVENTS
---------------------------------------------------------------------------
-- Civilians call in wanted people like stolen-car calls: on-duty police get a dispatch alert with a search area.
Config.Hunt = {
    MinCops = 1,                     -- NPC hunts only start with this many officers on duty
    MaxPlayers = 30,                 -- NPC hunts pause while this many players are online (0 = never pause)
    MaxActive = 1,                   -- NPC hunts running at once
    GapMinutes = { 12, 20 },         -- wait between NPC hunts
    LifeMinutes = 20,                -- the suspect slips away after this long
    CooldownMinutes = 15,            -- same fugitive can be hunted again after this long
    TipRadius = 140.0,               -- search circle on the map (metres)
    TipJitter = 60.0,                -- the real spot can be this far from the circle centre
    PlayerTipMinutes = { 8, 14 },    -- wanted players get an NPC tip about their whereabouts this often (while police are on duty)
    TickSeconds = 30,
}

-- Where hunted NPC fugitives hide. vec4 = x, y, z, heading. They are nudged onto the ground when a player is near.
Config.Hideouts = {
    { street = 'Legion Square sidewalk',     coords = vec4(195.5, -934.2, 30.69, 140.0) },
    { street = 'Mission Row, south of PD',   coords = vec4(415.2, -978.5, 29.45, 270.0) },
    { street = 'Strawberry Ave',             coords = vec4(250.4, -1400.6, 30.59, 50.0) },
    { street = 'Davis Ave',                  coords = vec4(85.3, -1727.8, 29.29, 320.0) },
    { street = 'Vespucci Blvd',              coords = vec4(-580.6, -991.4, 22.18, 90.0) },
    { street = 'Del Perro Pier boardwalk',   coords = vec4(-1844.8, -1194.5, 13.02, 240.0) },
    { street = 'Downtown Vinewood',          coords = vec4(300.8, 180.5, 104.16, 160.0) },
    { street = 'Mirror Park',                coords = vec4(1142.6, -454.7, 66.98, 260.0) },
    { street = 'Little Seoul',               coords = vec4(-676.4, -893.2, 24.50, 0.0) },
    { street = 'Sandy Shores, Alhambra Dr',  coords = vec4(1961.2, 3741.4, 32.34, 120.0) },
    { street = 'Paleto Blvd',                coords = vec4(-141.8, 6350.4, 31.49, 220.0) },
    { street = 'Elysian Island docks',       coords = vec4(156.0, -3080.0, 5.9, 270.0) },
    { street = 'La Mesa, under the freeway', coords = vec4(741.5, -1052.5, 22.0, 90.0) },
    { street = 'Vespucci Canals',            coords = vec4(-1010.0, -1060.0, 2.15, 30.0) },
}

---------------------------------------------------------------------------
-- BOUNTY PAYOUT (players)
---------------------------------------------------------------------------
-- When an officer jails a wanted player (qbx_police jail event), the officer's bank gets the bounty.
Config.Payout = {
    Account = 'bank',
    MaxArrestDistance = 15.0,        -- officer and suspect must be this close (server check)
    MinAgeSeconds = 300,             -- a posting must be this old before it pays (stops post-and-jail farming)
    PosterCanCollect = false,        -- false: the officer who posted someone gets nothing for jailing them
}

-- FiveM Project: automatic postings from other resources (exports.fp_wanted:PostPlayerWanted).
-- fp_dirtycop uses this when a player kills a player cop. Bounty 0 = middle of the tier range.
Config.AutoPost = {
    Tier = 4,            -- 4 = Violent
    Bounty = 15000,      -- clamped to the tier range
    AddedBy = 'Dispatch',
}

Config.Debug = false
