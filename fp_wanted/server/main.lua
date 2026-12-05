-- FiveM Project: Most Wanted board (server)
-- * Active postings live in the fp_wanted table (created on first start). Closed ones stay as history.
-- * Players are posted by on-duty police at the board. NPC fugitives are posted by the "tip line" at random.
-- * A tip is a ps-dispatch alert to on-duty police with a search circle. NPC tips also spawn the suspect.
-- * Jailing a wanted player with the normal police jail pays the bounty to the officer.

math.randomseed(os.time())

local entries = {}      -- [id] = active entry
local hunts = {}        -- [entryId] = { ped = entity, expires = unix, street = '...' }
local copFlag = {}      -- [src] = last on-duty-police flag written to the player's state bag
local nextGen = 0
local nextHunt = 0
local lastHideout = 0
local ready = false

local function now() return os.time() end
local function rand(a, b) return math.random(a, b) end
local function randRange(r) return rand(r[1], r[2]) end
local function pick(t) return t[rand(1, #t)] end

local function dbg(...)
    if Config.Debug then print('[fp_wanted]', ...) end
end

local function notify(src, msg, ntype)
    exports.qbx_core:Notify(src, msg, ntype or 'inform')
end

local function getPlayer(src)
    return exports.qbx_core:GetPlayer(src)
end

local function charName(player)
    local ci = player and player.PlayerData and player.PlayerData.charinfo or {}
    local name = ((ci.firstname or '') .. ' ' .. (ci.lastname or '')):gsub('^%s+', ''):gsub('%s+$', '')
    if name ~= '' then return name end
    return 'Unknown'
end

local function isCop(player, minGrade)
    local job = player and player.PlayerData and player.PlayerData.job
    if not job or job.type ~= Config.PoliceJobType then return false end
    if Config.RequireOnDuty and not job.onduty then return false end
    if minGrade and minGrade > 0 then
        local level = job.grade and job.grade.level or 0
        if level < minGrade then return false end
    end
    return true
end

local function dutyCops()
    local ok, _, sources = pcall(function()
        return exports.qbx_core:GetDutyCountType(Config.PoliceJobType)
    end)
    if ok and type(sources) == 'table' then return sources end
    return {}
end

local function cleanText(s, max)
    if type(s) ~= 'string' then return '' end
    s = s:gsub('[%c]', ' '):gsub('%s+', ' '):gsub('^%s+', ''):gsub('%s+$', '')
    if #s > max then s = s:sub(1, max) end
    return s
end

local function money(n)
    local s = tostring(math.floor(n))
    local r = s:reverse():gsub('(%d%d%d)', '%1,')
    r = r:reverse():gsub('^,', '')
    return '$' .. r
end

local function boardCoords()
    local c = Config.Board.coords
    return vec3(c.x, c.y, c.z)
end

local function nearBoard(src)
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return false end
    return #(GetEntityCoords(ped) - boardCoords()) <= Config.BoardReach
end

local function tierOf(n)
    return Config.Tiers[tonumber(n) or 0]
end

local function copsNotify(msg, ntype)
    for _, s in ipairs(dutyCops()) do notify(s, msg, ntype) end
end

---------------------------------------------------------------------------
-- Database
---------------------------------------------------------------------------

local function loadActive()
    entries = {}
    local rows = MySQL.query.await([[
        SELECT id, kind, citizenid, name, tier, bounty, reason, added_by, added_by_cid,
               UNIX_TIMESTAMP(created_at) AS created, last_label, last_x, last_y, last_z, last_at
        FROM fp_wanted WHERE status = 'active']]) or {}
    for _, r in ipairs(rows) do
        r.nextTip = now() + rand(60, 240)
        entries[r.id] = r
    end
    dbg(('loaded %d active postings'):format(#rows))
end

MySQL.ready(function()
    MySQL.query.await([[
        CREATE TABLE IF NOT EXISTS fp_wanted (
            id INT AUTO_INCREMENT PRIMARY KEY,
            kind VARCHAR(8) NOT NULL DEFAULT 'player',
            citizenid VARCHAR(50) NULL,
            name VARCHAR(100) NOT NULL,
            tier TINYINT NOT NULL DEFAULT 1,
            bounty INT NOT NULL DEFAULT 0,
            reason VARCHAR(200) NOT NULL,
            added_by VARCHAR(100) NOT NULL,
            added_by_cid VARCHAR(50) NULL,
            created_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
            status VARCHAR(12) NOT NULL DEFAULT 'active',
            closed_at TIMESTAMP NULL,
            closed_by VARCHAR(100) NULL,
            closed_reason VARCHAR(200) NULL,
            last_label VARCHAR(100) NULL,
            last_x DOUBLE NULL,
            last_y DOUBLE NULL,
            last_z DOUBLE NULL,
            last_at BIGINT NULL,
            INDEX idx_fp_wanted_status (status),
            INDEX idx_fp_wanted_cid (citizenid)
        )]])
    loadActive()
    ready = true
    nextGen = now() + 45
    nextHunt = now() + 120
end)

local function insertEntry(e)
    local id = MySQL.insert.await(
        'INSERT INTO fp_wanted (kind, citizenid, name, tier, bounty, reason, added_by, added_by_cid) VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
        { e.kind, e.citizenid, e.name, e.tier, e.bounty, e.reason, e.added_by, e.added_by_cid })
    if not id then return nil end
    e.id = id
    e.created = now()
    e.nextTip = now() + rand(60, 240)
    entries[id] = e
    return e
end

local function despawnHunt(id)
    local h = hunts[id]
    if not h then return end
    if h.ped and DoesEntityExist(h.ped) then DeleteEntity(h.ped) end
    hunts[id] = nil
end

local function closeEntry(id, status, by, why)
    local e = entries[id]
    if not e then return false end
    entries[id] = nil
    MySQL.update.await(
        "UPDATE fp_wanted SET status = ?, closed_at = NOW(), closed_by = ?, closed_reason = ? WHERE id = ?",
        { status, by, why, id })
    despawnHunt(id)
    return true
end

local function saveLastSeen(e, coords, label)
    e.last_x, e.last_y, e.last_z = coords.x, coords.y, coords.z
    e.last_label = label
    e.last_at = now()
    MySQL.update('UPDATE fp_wanted SET last_x = ?, last_y = ?, last_z = ?, last_label = ?, last_at = ? WHERE id = ?',
        { e.last_x, e.last_y, e.last_z, e.last_label, e.last_at, e.id })
end

---------------------------------------------------------------------------
-- Dispatch (tip line)
---------------------------------------------------------------------------

local function sendTip(e, coords, label)
    local cops = dutyCops()
    if #cops == 0 then return false end
    local t = tierOf(e.tier)
    local alert = {
        message = e.kind == 'npc' and 'Tip line: wanted suspect spotted' or 'Tip line: wanted fugitive spotted',
        code = '10-99', codeName = 'fpwanted', icon = 'fas fa-user-secret', priority = 2,
        coords = vec3(coords.x, coords.y, coords.z), street = label,
        information = ('%s (%s, %s bounty). %s'):format(e.name, t.label, money(e.bounty), e.reason),
        jobs = { Config.PoliceJobType }, addToList = true,
        alert = {
            sprite = 161, color = 1, scale = 1.0, length = 4, radius = Config.Hunt.TipRadius,
            sound = 'Lose_1st', sound2 = 'GTAO_FM_Events_Soundset', offset = false, flash = false,
        },
    }
    local ok, sent = pcall(function()
        return exports['ps-dispatch']:SendTargetedAlert(cops, alert)
    end)
    if not (ok and sent) then
        for _, s in ipairs(cops) do
            notify(s, ('Tip line: %s (%s) was seen around %s. Check the Most Wanted board.'):format(e.name, money(e.bounty), label or 'the city'), 'inform')
        end
    end
    return true
end

local function jitter(coords, radius)
    local ang = math.rad(rand(0, 359))
    local dist = rand(0, math.floor(radius))
    return vec3(coords.x + math.cos(ang) * dist, coords.y + math.sin(ang) * dist, coords.z)
end

---------------------------------------------------------------------------
-- NPC fugitives
---------------------------------------------------------------------------

local function weightedTier()
    local total = 0
    for tier, w in pairs(Config.Npc.TierWeights) do
        if Config.Tiers[tier] then total = total + w end
    end
    local roll = rand(1, math.max(total, 1))
    for tier, w in pairs(Config.Npc.TierWeights) do
        if Config.Tiers[tier] then
            roll = roll - w
            if roll <= 0 then return tier end
        end
    end
    return 1
end

local function npcCount()
    local n = 0
    for _, e in pairs(entries) do if e.kind == 'npc' then n = n + 1 end end
    return n
end

local function nameTaken(name)
    for _, e in pairs(entries) do if e.name == name then return true end end
    return false
end

local function generateNpc()
    local tier = weightedTier()
    local t = Config.Tiers[tier]
    local name
    for _ = 1, 10 do
        name = pick(Config.FirstNames) .. ' ' .. pick(Config.LastNames)
        if not nameTaken(name) then break end
    end
    local bounty = math.floor(rand(t.min, t.max) / 50) * 50
    return insertEntry({
        kind = 'npc', citizenid = nil, name = name, tier = tier, bounty = bounty,
        reason = pick(t.crimes), added_by = 'Tip line', added_by_cid = nil,
    })
end

local function spawnNpcPed(e, hideout)
    local t = Config.Tiers[e.tier]
    local c = hideout.coords
    local ped = CreatePed(4, joaat(pick(t.models)), c.x, c.y, c.z, c.w, true, true)
    local tries = 0
    while (not ped or ped == 0 or not DoesEntityExist(ped)) and tries < 60 do
        Wait(50)
        tries = tries + 1
    end
    if not ped or ped == 0 or not DoesEntityExist(ped) then return nil end
    SetEntityOrphanMode(ped, 2) -- keep it when the player who streams it leaves; we delete it ourselves
    local weapon
    if t.weapons and #t.weapons > 0 and (e.tier >= 3 or rand(1, 100) <= 50) then weapon = pick(t.weapons) end
    Entity(ped).state:set('fpWanted', { id = e.id, tier = e.tier, weapon = weapon, name = e.name }, true)
    return ped
end

local function startHunt(e)
    if hunts[e.id] then return false end
    local hideout
    for _ = 1, 5 do
        local idx = rand(1, #Config.Hideouts)
        if idx ~= lastHideout or #Config.Hideouts == 1 then lastHideout = idx hideout = Config.Hideouts[idx] break end
    end
    if not hideout then return false end
    local ped = spawnNpcPed(e, hideout)
    if not ped then return false end
    hunts[e.id] = { ped = ped, expires = now() + Config.Hunt.LifeMinutes * 60, street = hideout.street }
    local spot = jitter(hideout.coords, Config.Hunt.TipJitter)
    saveLastSeen(e, spot, hideout.street)
    sendTip(e, spot, hideout.street)
    e.nextTip = now() + Config.Hunt.CooldownMinutes * 60
    dbg(('hunt started for #%d %s at %s'):format(e.id, e.name, hideout.street))
    return true
end

local function huntCount()
    local n = 0
    for _ in pairs(hunts) do n = n + 1 end
    return n
end

local function pickHuntTarget()
    local pool = {}
    for _, e in pairs(entries) do
        if e.kind == 'npc' and not hunts[e.id] and (e.nextTip or 0) <= now() then pool[#pool + 1] = e end
    end
    if #pool == 0 then return nil end
    return pool[rand(1, #pool)]
end

---------------------------------------------------------------------------
-- Board callbacks
---------------------------------------------------------------------------

local function publicEntry(e, cop)
    return {
        id = e.id, kind = e.kind, name = e.name, tier = e.tier, bounty = e.bounty, reason = e.reason,
        addedBy = e.added_by, created = e.created,
        hasLast = e.last_x ~= nil, lastLabel = cop and e.last_label or nil, lastAt = cop and e.last_at or nil,
        hunted = hunts[e.id] ~= nil,
    }
end

lib.callback.register('fp_wanted:getBoard', function(src)
    if not nearBoard(src) then return nil end
    local cop = isCop(getPlayer(src))
    local list = {}
    for _, e in pairs(entries) do list[#list + 1] = publicEntry(e, cop) end
    table.sort(list, function(a, b)
        if a.bounty ~= b.bounty then return a.bounty > b.bounty end
        return a.id < b.id
    end)
    return { entries = list, cop = cop, serverTime = now() }
end)

lib.callback.register('fp_wanted:findPeople', function(src, query)
    if not nearBoard(src) or not isCop(getPlayer(src), Config.AddMinGrade) then return {} end
    query = cleanText(query, 40)
    local out = {}
    if query == '' then
        for _, id in ipairs(GetPlayers()) do
            local p = getPlayer(tonumber(id))
            if p and p.PlayerData.citizenid then
                out[#out + 1] = { citizenid = p.PlayerData.citizenid, name = charName(p), online = true, id = tonumber(id) }
            end
        end
    else
        local q = query:gsub('[%%_\\]', '')
        local rows = MySQL.query.await([[
            SELECT citizenid, charinfo FROM players
            WHERE citizenid = ?
               OR CONCAT(JSON_UNQUOTE(JSON_EXTRACT(charinfo, '$.firstname')), ' ', JSON_UNQUOTE(JSON_EXTRACT(charinfo, '$.lastname'))) LIKE ?
            LIMIT 10]], { query, '%' .. q .. '%' }) or {}
        for _, r in ipairs(rows) do
            local ci = type(r.charinfo) == 'string' and json.decode(r.charinfo) or r.charinfo or {}
            local name = ((ci.firstname or '') .. ' ' .. (ci.lastname or '')):gsub('^%s+', ''):gsub('%s+$', '')
            local online = exports.qbx_core:GetPlayerByCitizenId(r.citizenid)
            out[#out + 1] = { citizenid = r.citizenid, name = name ~= '' and name or 'Unknown', online = online ~= nil }
        end
    end
    return out
end)

lib.callback.register('fp_wanted:add', function(src, data)
    local player = getPlayer(src)
    if not nearBoard(src) or not isCop(player, Config.AddMinGrade) then
        return { ok = false, msg = 'Only on-duty police can post at the board.' }
    end
    if type(data) ~= 'table' then return { ok = false, msg = 'Bad request.' } end
    local cid = cleanText(tostring(data.citizenid or ''), 50)
    local t = tierOf(data.tier)
    if cid == '' or not t then return { ok = false, msg = 'Pick a person and a tier.' } end
    local reason = cleanText(data.reason, Config.ReasonMax)
    if #reason < Config.ReasonMin then return { ok = false, msg = 'Give a reason (at least ' .. Config.ReasonMin .. ' characters).' } end
    if cid == player.PlayerData.citizenid then return { ok = false, msg = 'You cannot post yourself.' } end

    local count = 0
    for _, e in pairs(entries) do
        if e.kind == 'player' then
            count = count + 1
            if e.citizenid == cid then return { ok = false, msg = 'That person is already on the board.' } end
        end
    end
    if count >= Config.MaxPlayerEntries then return { ok = false, msg = 'The board is full. Remove someone first.' } end

    local recent = MySQL.scalar.await(
        "SELECT COUNT(*) FROM fp_wanted WHERE citizenid = ? AND status = 'captured' AND closed_at > (NOW() - INTERVAL ? MINUTE)",
        { cid, Config.ReaddCooldownMin }) or 0
    if recent > 0 then return { ok = false, msg = 'That person was just captured. Wait before posting them again.' } end

    local row = MySQL.single.await('SELECT charinfo FROM players WHERE citizenid = ?', { cid })
    if not row then return { ok = false, msg = 'No such person.' } end
    local ci = type(row.charinfo) == 'string' and json.decode(row.charinfo) or row.charinfo or {}
    local name = ((ci.firstname or '') .. ' ' .. (ci.lastname or '')):gsub('^%s+', ''):gsub('%s+$', '')
    if name == '' then name = 'Unknown' end

    local bounty = math.floor(tonumber(data.bounty) or 0)
    if bounty <= 0 then bounty = math.floor((t.min + t.max) / 2 / 50) * 50 end
    bounty = math.max(t.min, math.min(t.max, bounty))

    local e = insertEntry({
        kind = 'player', citizenid = cid, name = name, tier = tonumber(data.tier), bounty = bounty,
        reason = reason, added_by = charName(player), added_by_cid = player.PlayerData.citizenid,
    })
    if not e then return { ok = false, msg = 'Could not save the posting.' } end
    copsNotify(('MOST WANTED: %s posted (%s, %s). %s'):format(name, t.label, money(bounty), reason), 'error')
    return { ok = true, msg = ('%s is now on the Most Wanted board (%s).'):format(name, money(bounty)) }
end)

lib.callback.register('fp_wanted:remove', function(src, id, reason)
    local player = getPlayer(src)
    if not nearBoard(src) or not isCop(player, Config.RemoveMinGrade) then
        return { ok = false, msg = 'Only on-duty police can take someone off the board.' }
    end
    id = tonumber(id)
    local e = id and entries[id]
    if not e then return { ok = false, msg = 'That posting is already gone.' } end
    reason = cleanText(reason, Config.ReasonMax)
    if #reason < Config.ReasonMin then return { ok = false, msg = 'Give a reason (at least ' .. Config.ReasonMin .. ' characters).' } end
    local by = charName(player)
    closeEntry(id, 'removed', by, reason)
    copsNotify(('Most Wanted: %s was taken off the board by %s (%s).'):format(e.name, by, reason))
    return { ok = true, msg = e.name .. ' removed from the board.' }
end)

lib.callback.register('fp_wanted:history', function(src)
    if not nearBoard(src) or not isCop(getPlayer(src)) then return {} end
    return MySQL.query.await([[
        SELECT id, kind, name, tier, bounty, reason, status, closed_by, closed_reason,
               UNIX_TIMESTAMP(closed_at) AS closed
        FROM fp_wanted WHERE status <> 'active' ORDER BY id DESC LIMIT 15]]) or {}
end)

lib.callback.register('fp_wanted:lastSeen', function(src, id)
    if not nearBoard(src) or not isCop(getPlayer(src)) then return nil end
    local e = entries[tonumber(id) or 0]
    if not e or not e.last_x then return nil end
    return { x = e.last_x, y = e.last_y, z = e.last_z, label = e.last_label }
end)

---------------------------------------------------------------------------
-- Automatic postings from other resources
---------------------------------------------------------------------------
-- FiveM Project: exports.fp_wanted:PostPlayerWanted(citizenid, reason, tier, bounty) -> ok, message
-- Used by fp_dirtycop when a player kills a player cop. Tier and bounty default to Config.AutoPost.
-- Skips the "recently captured" cooldown (it is a new crime). Does nothing if already on the board.
local function postPlayerWanted(citizenid, reason, tier, bounty)
    if not ready then return false, 'The board is not ready.' end
    local cfg = Config.AutoPost or {}
    local cid = cleanText(tostring(citizenid or ''), 50)
    if cid == '' then return false, 'No citizen ID.' end
    tier = tonumber(tier) or tonumber(cfg.Tier) or 4
    local t = tierOf(tier)
    if not t then return false, 'Bad tier.' end
    reason = cleanText(reason, Config.ReasonMax)
    if #reason < Config.ReasonMin then reason = 'Wanted by police' end

    local count = 0
    for _, e in pairs(entries) do
        if e.kind == 'player' then
            if e.citizenid == cid then return false, 'Already on the board.' end
            count = count + 1
        end
    end
    if count >= Config.MaxPlayerEntries then return false, 'The board is full.' end

    local name
    local online = exports.qbx_core:GetPlayerByCitizenId(cid)
    if online then
        name = charName(online)
    else
        local row = MySQL.single.await('SELECT charinfo FROM players WHERE citizenid = ?', { cid })
        if not row then return false, 'No such person.' end
        local ci = type(row.charinfo) == 'string' and json.decode(row.charinfo) or row.charinfo or {}
        name = ((ci.firstname or '') .. ' ' .. (ci.lastname or '')):gsub('^%s+', ''):gsub('%s+$', '')
        if name == '' then name = 'Unknown' end
    end

    bounty = math.floor(tonumber(bounty) or tonumber(cfg.Bounty) or 0)
    if bounty <= 0 then bounty = math.floor((t.min + t.max) / 2 / 50) * 50 end
    bounty = math.max(t.min, math.min(t.max, bounty))

    local e = insertEntry({
        kind = 'player', citizenid = cid, name = name, tier = tier, bounty = bounty,
        reason = reason, added_by = cfg.AddedBy or 'Dispatch', added_by_cid = nil,
    })
    if not e then return false, 'Could not save the posting.' end
    copsNotify(('MOST WANTED: %s posted (%s, %s). %s'):format(name, t.label, money(bounty), reason), 'error')
    if online and online.PlayerData and online.PlayerData.source then
        notify(online.PlayerData.source, 'You are now on the Most Wanted board: ' .. reason, 'error')
    end
    return true, ('%s posted (%s)'):format(name, money(bounty))
end

exports('PostPlayerWanted', postPlayerWanted)

---------------------------------------------------------------------------
-- Collecting bounties
---------------------------------------------------------------------------

local function payOfficer(copSrc, cop, amount, why)
    if amount <= 0 then return end
    cop.Functions.AddMoney(Config.Payout.Account, amount, why)
end

-- Players: the normal police jail event (qbx_police) pays the bounty.
AddEventHandler('police:server:JailPlayer', function(targetSrc, _)
    local copSrc = tonumber(source)
    targetSrc = tonumber(targetSrc)
    if not copSrc or copSrc <= 0 or not targetSrc or targetSrc <= 0 or copSrc == targetSrc then return end
    local cop = getPlayer(copSrc)
    local target = getPlayer(targetSrc)
    if not cop or not target or not isCop(cop) then return end
    local cid = target.PlayerData.citizenid
    local entry
    for _, e in pairs(entries) do
        if e.kind == 'player' and e.citizenid == cid then entry = e break end
    end
    if not entry then return end
    local copPed, tgtPed = GetPlayerPed(copSrc), GetPlayerPed(targetSrc)
    if not copPed or copPed == 0 or not tgtPed or tgtPed == 0 then return end
    if #(GetEntityCoords(copPed) - GetEntityCoords(tgtPed)) > Config.Payout.MaxArrestDistance then return end

    local by = charName(cop)
    local pay = entry.bounty
    local note = ''
    if not Config.Payout.PosterCanCollect and entry.added_by_cid == cop.PlayerData.citizenid then
        pay, note = 0, ' No bounty: you posted this one yourself.'
    elseif now() - (entry.created or 0) < Config.Payout.MinAgeSeconds then
        pay, note = 0, ' No bounty: the posting is too new.'
    end
    closeEntry(entry.id, 'captured', by, pay > 0 and ('Jailed, bounty ' .. money(pay)) or 'Jailed, no bounty')
    payOfficer(copSrc, cop, pay, 'fp-wanted-bounty')
    if pay > 0 then
        notify(copSrc, ('Bounty collected: %s paid to your bank for %s.'):format(money(pay), entry.name), 'success')
    else
        notify(copSrc, entry.name .. ' is off the Most Wanted board.' .. note, 'inform')
    end
    copsNotify(('Most Wanted: %s was captured by %s.'):format(entry.name, by), 'success')
end)

-- NPC fugitives: third eye on the suspect.
lib.callback.register('fp_wanted:arrestNpc', function(src, id)
    local cop = getPlayer(src)
    if not cop or not isCop(cop) then return { ok = false, msg = 'Only on-duty police can arrest a wanted suspect.' } end
    id = tonumber(id)
    local e = id and entries[id]
    local h = id and hunts[id]
    if not e or e.kind ~= 'npc' or not h or not h.ped or not DoesEntityExist(h.ped) then
        return { ok = false, msg = 'That suspect is gone.' }
    end
    local pped = GetPlayerPed(src)
    if not pped or pped == 0 or #(GetEntityCoords(pped) - GetEntityCoords(h.ped)) > Config.Npc.ArrestReach then
        return { ok = false, msg = 'You are too far from the suspect.' }
    end
    local dead = GetEntityHealth(h.ped) <= 0
    if e.tier >= 3 and not dead and not Entity(h.ped).state.fpSurrender then
        return { ok = false, msg = 'The suspect is still resisting. Put them down first.' }
    end
    local pay = dead and math.floor(e.bounty * Config.Npc.DeadPayout) or e.bounty
    local by = charName(cop)
    closeEntry(id, 'captured', by, dead and ('Brought in dead, bounty ' .. money(pay)) or ('Arrested, bounty ' .. money(pay)))
    payOfficer(src, cop, pay, 'fp-wanted-bounty')
    copsNotify(('Most Wanted: %s was %s by %s.'):format(e.name, dead and 'brought in' or 'arrested', by), 'success')
    return { ok = true, msg = ('%s secured. Bounty %s paid to your bank.'):format(e.name, money(pay)) }
end)

---------------------------------------------------------------------------
-- Scheduler
---------------------------------------------------------------------------

local function expireOld()
    local limit = Config.Npc.ExpireHours * 3600
    for id, e in pairs(entries) do
        if e.kind == 'npc' and now() - (e.created or now()) > limit then
            closeEntry(id, 'expired', 'Tip line', 'Went cold, nobody caught them')
        end
    end
end

local function playerTips()
    local cops = dutyCops()
    if #cops == 0 then return end
    for _, e in pairs(entries) do
        if e.kind == 'player' and (e.nextTip or 0) <= now() then
            local target = exports.qbx_core:GetPlayerByCitizenId(e.citizenid)
            e.nextTip = now() + randRange(Config.Hunt.PlayerTipMinutes) * 60
            local src = target and target.PlayerData.source
            local injail = target and target.PlayerData.metadata and (tonumber(target.PlayerData.metadata.injail) or 0) > 0
            if src and not injail then
                local ped = GetPlayerPed(src)
                if ped and ped ~= 0 then
                    local spot = jitter(GetEntityCoords(ped), Config.Hunt.TipJitter)
                    saveLastSeen(e, spot, 'Tip area')
                    sendTip(e, spot, nil)
                end
            end
        end
    end
end

local function syncCopFlags()
    for _, id in ipairs(GetPlayers()) do
        local src = tonumber(id)
        local flag = isCop(getPlayer(src)) and true or false
        if copFlag[src] ~= flag then
            copFlag[src] = flag
            Player(src).state:set('fpCop', flag, true)
        end
    end
end

AddEventHandler('playerDropped', function()
    copFlag[source] = nil
end)

CreateThread(function()
    while not ready do Wait(500) end
    local tick = 0
    while true do
        Wait(5000)
        tick = tick + 5
        syncCopFlags()
        if tick >= Config.Hunt.TickSeconds then
            tick = 0
            local t = now()
            for id, h in pairs(hunts) do
                local gone = not h.ped or not DoesEntityExist(h.ped)
                if gone or t >= h.expires then despawnHunt(id) end
            end
            expireOld()
            if GetNumPlayerIndices() > 0 then
                if Config.Npc.Enabled and t >= nextGen then
                    nextGen = t + randRange(Config.Npc.GenerateMinutes) * 60
                    if npcCount() < Config.Npc.MaxActive then generateNpc() end
                end
                playerTips()
                local cap = Config.Hunt.MaxPlayers or 0
                local full = cap > 0 and GetNumPlayerIndices() >= cap
                if Config.Npc.Enabled and t >= nextHunt and not full and huntCount() < Config.Hunt.MaxActive
                    and #dutyCops() >= Config.Hunt.MinCops then
                    local e = pickHuntTarget()
                    if e and startHunt(e) then
                        nextHunt = t + randRange(Config.Hunt.GapMinutes) * 60
                    end
                end
            end
        end
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    for id in pairs(hunts) do despawnHunt(id) end
end)

---------------------------------------------------------------------------
-- Admin test commands (group.admin)
---------------------------------------------------------------------------

lib.addCommand('wantedgen', {
    help = 'Most Wanted: post a random NPC fugitive right now',
    restricted = 'group.admin',
}, function(source)
    if not ready then return end
    local e = generateNpc()
    if source and source > 0 and e then
        notify(source, ('Posted %s (%s, %s): %s'):format(e.name, Config.Tiers[e.tier].label, money(e.bounty), e.reason), 'success')
    end
end)

lib.addCommand('wantedhunt', {
    help = 'Most Wanted: start a hunt for an NPC fugitive now (optional posting id). Spawns the suspect even with nobody on duty.',
    restricted = 'group.admin',
    params = { { name = 'id', type = 'number', help = 'posting id from the board (optional)', optional = true } },
}, function(source, args)
    if not ready then return end
    local e
    if args.id then
        e = entries[args.id]
        if e and e.kind ~= 'npc' then e = nil end
    else
        if npcCount() == 0 then e = generateNpc() end
        local pool = {}
        for _, x in pairs(entries) do if x.kind == 'npc' and not hunts[x.id] then pool[#pool + 1] = x end end
        e = e or pool[1] and pool[rand(1, #pool)]
    end
    if not e then
        if source and source > 0 then notify(source, 'No NPC fugitive available for a hunt.', 'error') end
        return
    end
    local ok = startHunt(e)
    if source and source > 0 then
        local h = hunts[e.id]
        notify(source, ok and ('Hunt started for %s near %s.'):format(e.name, h and h.street or '?') or 'Could not start that hunt (already hunted?).', ok and 'success' or 'error')
    end
end)

lib.addCommand('wantedclear', {
    help = 'Most Wanted: take every NPC fugitive off the board and remove their peds',
    restricted = 'group.admin',
}, function(source)
    local n = 0
    for id, e in pairs(entries) do
        if e.kind == 'npc' then closeEntry(id, 'removed', 'Admin', 'Admin clear') n = n + 1 end
    end
    if source and source > 0 then notify(source, ('Cleared %d NPC fugitives.'):format(n), 'success') end
end)
