-- FiveM Project: Most Wanted board (client)
-- * ox_target on the board at Mission Row. Anyone can read it; on-duty police can post and remove.
-- * Wanted NPC fugitives (peds the server creates) are driven by whoever owns them, and can be arrested with the third eye.

local board = Config.Board.coords
local boardPos = vec3(board.x, board.y, board.z)
local tracked = {}  -- [ped] = { owned, inited, mode }

local function notify(msg, ntype)
    exports.qbx_core:Notify(msg, ntype or 'inform')
end

local function myData()
    if GetResourceState('qbx_core') ~= 'started' then return nil end
    return exports.qbx_core:GetPlayerData()
end

local function isOnDutyCop()
    local d = myData()
    local job = d and d.job
    if not job or job.type ~= Config.PoliceJobType then return false end
    if Config.RequireOnDuty and not job.onduty then return false end
    return true
end

local function money(n)
    local s = tostring(math.floor(n or 0))
    local r = s:reverse():gsub('(%d%d%d)', '%1,')
    r = r:reverse():gsub('^,', '')
    return '$' .. r
end

local function ago(ts, serverNow)
    if not ts or not serverNow then return 'unknown' end
    local s = math.max(0, serverNow - ts)
    if s < 90 then return 'just now' end
    if s < 3600 then return ('%d min ago'):format(math.floor(s / 60)) end
    if s < 86400 then return ('%d h ago'):format(math.floor(s / 3600)) end
    return ('%d d ago'):format(math.floor(s / 86400))
end

local function tierInfo(n)
    return Config.Tiers[n] or { label = '?', color = '#9ca3af', icon = 'fa-solid fa-user' }
end

---------------------------------------------------------------------------
-- Board menus
---------------------------------------------------------------------------

local openBoard

local function result(res)
    if not res then return end
    notify(res.msg or (res.ok and 'Done.' or 'Failed.'), res.ok and 'success' or 'error')
end

local function addForm(person)
    local opts = {}
    for tier, t in ipairs(Config.Tiers) do
        opts[#opts + 1] = { value = tostring(tier), label = ('%s (%s - %s)'):format(t.label, money(t.min), money(t.max)) }
    end
    local input = lib.inputDialog('Most Wanted: ' .. person.name, {
        { type = 'select', label = 'Tier', options = opts, default = '2', required = true },
        { type = 'input', label = 'Reason', description = 'Saved with the posting', required = true, min = Config.ReasonMin, max = Config.ReasonMax },
        { type = 'number', label = 'Bounty (leave empty for the tier default)', min = 0 },
    })
    if not input then return openBoard() end
    result(lib.callback.await('fp_wanted:add', false, {
        citizenid = person.citizenid, tier = tonumber(input[1]), reason = input[2], bounty = input[3],
    }))
    openBoard()
end

local function pickPerson(list, back)
    if not list or #list == 0 then
        notify('Nobody found.', 'error')
        return back()
    end
    local options = {}
    for _, p in ipairs(list) do
        options[#options + 1] = {
            title = p.name,
            description = (p.online and ('Online (ID %s)'):format(p.id or '?') or 'Offline') .. ' | ' .. p.citizenid,
            icon = p.online and 'fa-solid fa-user' or 'fa-regular fa-user',
            onSelect = function() addForm(p) end,
        }
    end
    lib.registerContext({ id = 'fp_wanted_pick', title = 'Who are you posting?', menu = 'fp_wanted_add', options = options })
    lib.showContext('fp_wanted_pick')
end

local function startAdd()
    lib.registerContext({
        id = 'fp_wanted_add', title = 'Add to Most Wanted', menu = 'fp_wanted_board',
        options = {
            {
                title = 'Pick an online player', icon = 'fa-solid fa-users',
                onSelect = function()
                    pickPerson(lib.callback.await('fp_wanted:findPeople', false, ''), startAdd)
                end,
            },
            {
                title = 'Search by name or citizen ID', icon = 'fa-solid fa-magnifying-glass',
                onSelect = function()
                    local input = lib.inputDialog('Search', { { type = 'input', label = 'Name or citizen ID', required = true, min = 2, max = 40 } })
                    if not input then return startAdd() end
                    pickPerson(lib.callback.await('fp_wanted:findPeople', false, input[1]), startAdd)
                end,
            },
        },
    })
    lib.showContext('fp_wanted_add')
end

local function openHistory()
    local rows = lib.callback.await('fp_wanted:history', false) or {}
    local options = {}
    if #rows == 0 then options[1] = { title = 'Nothing yet', disabled = true } end
    for _, r in ipairs(rows) do
        local label = r.status == 'captured' and 'Captured' or (r.status == 'expired' and 'Went cold' or 'Removed')
        options[#options + 1] = {
            title = ('%s - %s'):format(r.name, label),
            description = ('%s | %s | %s'):format(tierInfo(r.tier).label, money(r.bounty), r.reason),
            icon = r.status == 'captured' and 'fa-solid fa-handcuffs' or 'fa-solid fa-ban',
            metadata = {
                { label = 'By', value = r.closed_by or '-' },
                { label = 'Note', value = r.closed_reason or '-' },
            },
        }
    end
    lib.registerContext({ id = 'fp_wanted_history', title = 'Recent captures and removals', menu = 'fp_wanted_board', options = options })
    lib.showContext('fp_wanted_history')
end

local function openDetail(e, data)
    local t = tierInfo(e.tier)
    local options = {
        { title = e.name, description = ('%s - bounty %s'):format(t.label, money(e.bounty)), icon = t.icon, iconColor = t.color, readOnly = true },
        { title = 'Wanted for', description = e.reason, icon = 'fa-solid fa-scale-balanced', readOnly = true },
        { title = 'Posted', description = ('%s by %s'):format(ago(e.created, data.serverTime), e.addedBy or '?'), icon = 'fa-regular fa-clock', readOnly = true },
    }
    if data.cop then
        if e.hasLast then
            options[#options + 1] = {
                title = 'Last tip', description = ('%s (%s)'):format(e.lastLabel or 'Search area', ago(e.lastAt, data.serverTime)),
                icon = 'fa-solid fa-location-dot', readOnly = true,
            }
            options[#options + 1] = {
                title = 'Set GPS to the last tip', icon = 'fa-solid fa-map-pin',
                onSelect = function()
                    local c = lib.callback.await('fp_wanted:lastSeen', false, e.id)
                    if c then
                        SetNewWaypoint(c.x + 0.0, c.y + 0.0)
                        notify('GPS set to the last tip. The real spot is somewhere in the search area.', 'success')
                    else
                        notify('No tip on file.', 'error')
                    end
                end,
            }
        end
        options[#options + 1] = {
            title = 'Take off the board', description = 'Needs a reason, saved with the posting', icon = 'fa-solid fa-trash', iconColor = '#ef4444',
            onSelect = function()
                local input = lib.inputDialog('Remove ' .. e.name, {
                    { type = 'input', label = 'Reason', required = true, min = Config.ReasonMin, max = Config.ReasonMax },
                })
                if not input then return openBoard() end
                result(lib.callback.await('fp_wanted:remove', false, e.id, input[1]))
                openBoard()
            end,
        }
    end
    lib.registerContext({ id = 'fp_wanted_detail', title = 'Wanted: ' .. e.name, menu = 'fp_wanted_board', options = options })
    lib.showContext('fp_wanted_detail')
end

openBoard = function()
    local data = lib.callback.await('fp_wanted:getBoard', false)
    if not data then
        notify('Step closer to the board.', 'error')
        return
    end
    local options = {}
    if data.cop then
        options[#options + 1] = {
            title = 'Add to Most Wanted', description = 'Post a player with a tier, reason and bounty',
            icon = 'fa-solid fa-user-plus', iconColor = '#ef4444', onSelect = startAdd,
        }
        options[#options + 1] = {
            title = 'Recent captures and removals', icon = 'fa-solid fa-clock-rotate-left', onSelect = openHistory,
        }
    end
    if #data.entries == 0 then
        options[#options + 1] = { title = 'Nobody is wanted right now', icon = 'fa-solid fa-check', readOnly = true }
    end
    for _, e in ipairs(data.entries) do
        local t = tierInfo(e.tier)
        options[#options + 1] = {
            title = ('%s  -  %s'):format(e.name, money(e.bounty)),
            description = ('[%s] %s%s'):format(t.label, e.reason, e.hunted and '  |  being hunted now' or ''),
            icon = t.icon, iconColor = t.color,
            metadata = { { label = 'Posted', value = ago(e.created, data.serverTime) } },
            onSelect = function() openDetail(e, data) end,
        }
    end
    lib.registerContext({ id = 'fp_wanted_board', title = 'MOST WANTED - Mission Row PD', options = options })
    lib.showContext('fp_wanted_board')
end

CreateThread(function()
    exports.ox_target:addBoxZone({
        coords = vec3(board.x, board.y, board.z + 0.5),
        size = Config.Board.size,
        rotation = board.w,
        debug = Config.Debug,
        options = {
            {
                name = 'fp_wanted_board',
                icon = 'fa-solid fa-user-secret',
                label = 'Read the Most Wanted board',
                distance = 2.5,
                onSelect = openBoard,
            },
        },
    })
end)

if Config.Board.marker then
    lib.points.new({
        coords = boardPos,
        distance = 12.0,
        nearby = function()
            DrawMarker(2, boardPos.x, boardPos.y, boardPos.z + 0.55, 0.0, 0.0, 0.0, 0.0, 180.0, 0.0,
                0.22, 0.22, 0.22, 230, 40, 40, 170, true, false, 2, false, nil, nil, false)
        end,
    })
end

---------------------------------------------------------------------------
-- GPS test commands
---------------------------------------------------------------------------

RegisterCommand('wantedgps', function()
    SetNewWaypoint(board.x + 0.0, board.y + 0.0)
    notify('GPS set to the Most Wanted board (Mission Row lobby).', 'success')
end, false)

RegisterCommand('evidencegps', function()
    local c = Config.EvidenceDoors
    SetNewWaypoint(c.x + 0.0, c.y + 0.0)
    notify('GPS set to the evidence room doors (Mission Row basement).', 'success')
end, false)

---------------------------------------------------------------------------
-- Wanted NPC fugitives
---------------------------------------------------------------------------

local function arrestNpc(ped)
    local st = Entity(ped).state.fpWanted
    if not st then return end
    local ok = lib.progressBar({
        duration = (Config.Npc.ArrestSeconds or 4) * 1000,
        label = 'Securing wanted suspect...',
        canCancel = true,
        disable = { move = true, car = true, combat = true },
        anim = { dict = 'mp_arresting', clip = 'a_uncuff', flag = 49 },
    })
    if not ok then return end
    result(lib.callback.await('fp_wanted:arrestNpc', false, st.id))
end

local function addPedTarget(ped)
    exports.ox_target:addLocalEntity(ped, {
        {
            name = 'fp_wanted_arrest',
            icon = 'fa-solid fa-handcuffs',
            label = 'Arrest wanted suspect',
            distance = 2.5,
            canInteract = function() return isOnDutyCop() end,
            onSelect = function(data) arrestNpc(data.entity) end,
        },
    })
end

local function nudgeToGround(ped)
    local c = GetEntityCoords(ped)
    RequestCollisionAtCoord(c.x, c.y, c.z)
    local waited = 0
    while not HasCollisionLoadedAroundEntity(ped) and waited < 1500 do
        Wait(100)
        waited = waited + 100
    end
    local found, gz = GetGroundZFor_3dCoord(c.x, c.y, c.z + 30.0, false)
    if found and math.abs(gz - c.z) > 0.6 then
        SetEntityCoordsNoOffset(ped, c.x, c.y, gz, false, false, false)
    end
end

local function idleScenario(ped, tier)
    ClearPedTasks(ped)
    TaskStartScenarioInPlace(ped, tier >= 3 and 'WORLD_HUMAN_SMOKING' or 'WORLD_HUMAN_STAND_IMPATIENT', 0, true)
end

local function initPed(ped, st)
    local t = Config.Tiers[st.tier] or Config.Tiers[1]
    SetEntityAsMissionEntity(ped, true, true)
    nudgeToGround(ped)
    local hp = t.health or 200
    SetPedMaxHealth(ped, hp)
    SetEntityHealth(ped, hp)
    if t.armour then SetPedArmour(ped, t.armour) end
    SetPedAccuracy(ped, t.accuracy or 15)
    SetPedCombatAttributes(ped, 46, true)
    SetPedCombatAttributes(ped, 5, true)
    SetPedFleeAttributes(ped, 0, false)
    SetBlockingOfNonTemporaryEvents(ped, true)
    SetPedCanRagdoll(ped, true)
    if st.weapon then
        local hash = joaat(st.weapon)
        if not HasPedGotWeapon(ped, hash, false) then GiveWeaponToPed(ped, hash, 250, false, true) end
        SetCurrentPedWeapon(ped, hash, true)
    end
    idleScenario(ped, st.tier)
end

local function nearestCop(from, range)
    local best, bestDist
    for _, pid in ipairs(GetActivePlayers()) do
        local sid = GetPlayerServerId(pid)
        if Player(sid).state.fpCop then
            local cp = GetPlayerPed(pid)
            if cp ~= 0 and not IsEntityDead(cp) then
                local d = #(GetEntityCoords(cp) - from)
                if d <= range and (not bestDist or d < bestDist) then best, bestDist = cp, d end
            end
        end
    end
    return best, bestDist
end

local function surrender(ped, t)
    t.mode = 'surrender'
    ClearPedTasksImmediately(ped)
    RemoveAllPedWeapons(ped, true)
    TaskHandsUp(ped, -1, 0, 0, true)
    Entity(ped).state:set('fpSurrender', true, true)
end

local function manage(ped, t)
    if NetworkGetEntityOwner(ped) ~= PlayerId() then
        t.owned = false
        return
    end
    if IsEntityDead(ped) then return end
    local st = Entity(ped).state.fpWanted
    if not st then return end
    local cfg = Config.Tiers[st.tier] or Config.Tiers[1]
    if not t.owned then
        t.owned = true
        t.mode = Entity(ped).state.fpSurrender and 'surrender' or 'idle'
        if not t.inited then t.inited = true initPed(ped, st) end
    end
    if t.mode == 'surrender' then return end

    local hpFrac = (GetEntityHealth(ped) - 100) / math.max(1, (GetPedMaxHealth(ped) - 100))
    local cop, dist = nearestCop(GetEntityCoords(ped), cfg.detect or 20.0)

    if st.tier <= 2 then
        if t.mode == 'idle' and cop then
            t.mode = 'flee'
            t.fleeAt = GetGameTimer()
            ClearPedTasks(ped)
            SetBlockingOfNonTemporaryEvents(ped, false)
            TaskReactAndFleePed(ped, cop)
        elseif t.mode == 'flee' then
            local ranFor = (GetGameTimer() - t.fleeAt) / 1000
            if ranFor >= (cfg.fleeSeconds or 30) or hpFrac < 0.6 then surrender(ped, t) end
        end
    else
        if t.mode == 'idle' and cop then
            t.mode = 'fight'
            t.lastSeen = GetGameTimer()
            ClearPedTasks(ped)
            TaskCombatPed(ped, cop, 0, 16)
        elseif t.mode == 'fight' then
            if cop then t.lastSeen = GetGameTimer() end
            if hpFrac < 0.3 and not t.decided then
                t.decided = true
                if math.random(1, 100) <= 55 then return surrender(ped, t) end
            end
            if GetGameTimer() - (t.lastSeen or 0) > 15000 then
                t.mode = 'idle'
                idleScenario(ped, st.tier)
            end
        end
    end
end

local function scan()
    for _, ped in ipairs(GetGamePool('CPed')) do
        if not tracked[ped] and NetworkGetEntityIsNetworked(ped) and not IsPedAPlayer(ped) then
            local st = Entity(ped).state.fpWanted
            if st then
                tracked[ped] = { owned = false, inited = false, mode = 'idle' }
                addPedTarget(ped)
            end
        end
    end
end

CreateThread(function()
    local tick = 0
    while true do
        Wait(1000)
        tick = tick + 1
        if tick % 2 == 0 then scan() end
        for ped, t in pairs(tracked) do
            if not DoesEntityExist(ped) then
                pcall(function() exports.ox_target:removeLocalEntity(ped) end)
                tracked[ped] = nil
            else
                manage(ped, t)
            end
        end
    end
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    for ped in pairs(tracked) do
        pcall(function() exports.ox_target:removeLocalEntity(ped) end)
    end
end)
