if Bridge.context ~= 'server' then return end

local Entity = {}
Bridge.Entity = Entity

local NS = GetCurrentResourceName()
local STATE_KEY = 'cuxialEntityLockdown'
local MAX_DISTANCE = 30.0
local RATE_WINDOW = 1000
local RATE_BURST = 5
local SPAWN_TIMEOUT = 3000
local CONTROL_WINDOW = 5000

local KINDS = { object = true, ped = true, vehicle = true }
local VEHICLE_TYPES = {
    automobile = true, bike = true, boat = true, heli = true,
    plane = true, submarine = true, trailer = true, train = true,
}

---@type table<string, table<integer, boolean>>
local allowed = { object = {}, ped = {}, vehicle = {} }

---@type table<string, fun(src: number, hash: integer): boolean>
local checks = {}

---@type table<string, integer>
local limits = { object = 6, ped = 4, vehicle = 2 }

---@type table<number, table<integer, { entity: integer, kind: string }>>
local owned = {}

---@type table<number, { start: integer, count: integer }>
local lastCall = {}

---@class BridgeEntityGrant
---@field kind string
---@field hash integer
---@field coords? vector3
---@field radius number
---@field expires integer
---@field count integer
---@field keep boolean

---@type table<number, BridgeEntityGrant[]>
local grants = {}

---@type table<integer, { entity: integer, src: number }>
local kept = {}

---@param model string|integer
---@return integer?
local function hash32(model)
    local hash = type(model) == 'string' and joaat(model) or math.tointeger(model)
    return hash and hash & 0xFFFFFFFF
end

---@return boolean
function Entity.IsLockdown()
    local mode = GetConvar('cuxial:entityMode', 'auto')
    if mode == 'server' then return true end
    if mode == 'client' then return false end
    return GetConvar('sv_entityLockdown', 'inactive') ~= 'inactive'
        or GetConvar('qbx:bucketLockdownMode', 'inactive') ~= 'inactive'
end

---@param kind 'object'|'ped'|'vehicle'
---@param models (string|integer)[]
---@param max? integer entidades vivas por jugador de este tipo en este recurso
function Entity.Allow(kind, models, max)
    if not KINDS[kind] then error(('[cuxial_bridge] Entity.Allow: tipo inválido %s'):format(tostring(kind)), 2) end
    for _, model in ipairs(models) do
        local hash = hash32(model)
        if hash then allowed[kind][hash] = true end
    end
    if max then limits[kind] = max end
end

---@param kind 'object'|'ped'|'vehicle'
---@param check fun(src: number, hash: integer): boolean decide para modelos fuera de la lista de Allow
---@param max? integer
function Entity.AllowIf(kind, check, max)
    if not KINDS[kind] then error(('[cuxial_bridge] Entity.AllowIf: tipo inválido %s'):format(tostring(kind)), 2) end
    checks[kind] = check
    if max then limits[kind] = max end
end

---@param src number
---@param kind string
---@param hash integer
---@return boolean
local function isAllowed(src, kind, hash)
    if allowed[kind][hash] then return true end
    local check = checks[kind]
    if not check then return false end
    local ok, result = pcall(check, src, hash)
    return ok and result == true
end

---@param list table<integer, { entity: integer, kind: string }>
---@param kind string
---@return integer
local function countAlive(list, kind)
    local n = 0
    for netId, entry in pairs(list) do
        if not DoesEntityExist(entry.entity) then
            list[netId] = nil
        elseif entry.kind == kind then
            n = n + 1
        end
    end
    return n
end

---@param kind string
---@param hash integer
---@param coords vector3
---@param heading number
---@param vehType? string
---@return integer
local function spawn(kind, hash, coords, heading, vehType)
    if kind == 'object' then
        return CreateObjectNoOffset(hash, coords.x, coords.y, coords.z, true, true, false)
    elseif kind == 'ped' then
        return CreatePed(4, hash, coords.x, coords.y, coords.z, heading, true, true)
    end
    return CreateVehicleServerSetter(hash, vehType, coords.x, coords.y, coords.z, heading)
end

---@param entity integer
---@return boolean
local function waitFor(entity)
    local deadline = GetGameTimer() + SPAWN_TIMEOUT
    while not DoesEntityExist(entity) do
        if GetGameTimer() > deadline then return false end
        Wait(0)
    end
    return true
end

---@param src number
local function clear(src)
    local list = owned[src]
    if list then
        for _, entry in pairs(list) do
            if DoesEntityExist(entry.entity) then DeleteEntity(entry.entity) end
        end
    end
    owned[src] = nil
    lastCall[src] = nil
    grants[src] = nil
end

---@class BridgeEntityGrantOptions
---@field coords? vector3 centro donde se permite crear; sin él rige la distancia al jugador
---@field radius? number por defecto 10.0
---@field ttl? integer ms de validez, por defecto 30000
---@field count? integer usos, por defecto 1
---@field keep? boolean la entidad sobrevive a la salida del jugador y no cuenta para el límite

---@param src number
---@param kind 'object'|'ped'|'vehicle'
---@param model string|integer
---@param opts? BridgeEntityGrantOptions
---@return boolean
function Entity.Grant(src, kind, model, opts)
    local hash = hash32(model)
    if not KINDS[kind] or not hash then return false end
    opts = opts or {}

    local list = grants[src]
    if not list then
        list = {}
        grants[src] = list
    end

    local c = opts.coords
    list[#list + 1] = {
        kind = kind,
        hash = hash,
        coords = c and vec3(c.x, c.y, c.z) or nil,
        radius = opts.radius or 10.0,
        expires = GetGameTimer() + (opts.ttl or 30000),
        count = math.max(1, math.tointeger(opts.count) or 1),
        keep = opts.keep == true,
    }
    return true
end

---@param src number
---@param kind string
---@param hash integer
---@param pos vector3
---@return BridgeEntityGrant?
local function takeGrant(src, kind, hash, pos)
    local list = grants[src]
    if not list then return nil end

    local now = GetGameTimer()
    for i = #list, 1, -1 do
        local g = list[i]
        if g.expires < now then
            table.remove(list, i)
        elseif g.kind == kind and g.hash == hash and (not g.coords or #(g.coords - pos) <= g.radius) then
            g.count = g.count - 1
            if g.count <= 0 then table.remove(list, i) end
            return g
        end
    end
    return nil
end

---@param src number
---@param pos vector3
---@return boolean
local function nearPlayer(src, pos)
    local ped = GetPlayerPed(src)
    return ped ~= 0 and #(GetEntityCoords(ped) - pos) <= MAX_DISTANCE
end

lib.callback.register(NS .. ':bridgeEntity:create', function(source, kind, model, coords, heading, vehType)
    local src = source
    if not KINDS[kind] then return nil end
    if kind == 'vehicle' and not VEHICLE_TYPES[vehType] then return nil end
    if type(coords) ~= 'vector3' and type(coords) ~= 'table' then return nil end

    local x, y, z = tonumber(coords.x), tonumber(coords.y), tonumber(coords.z)
    local hash = hash32(model)
    if not (x and y and z and hash) then return nil end
    local pos = vec3(x, y, z)

    local grant = takeGrant(src, kind, hash, pos)
    if grant and not grant.coords and not nearPlayer(src, pos) then return nil end

    local list = owned[src]
    if not list then
        list = {}
        owned[src] = list
    end

    if not grant then
        local now = GetGameTimer()
        local rate = lastCall[src]
        if not rate or now - rate.start >= RATE_WINDOW then
            rate = { start = now, count = 0 }
            lastCall[src] = rate
        end
        rate.count = rate.count + 1
        if rate.count > RATE_BURST then return nil end

        if not isAllowed(src, kind, hash) then
            print(('[cuxial_bridge] ^3aviso:^7 %s pidió %s no permitido (%s) en %s'):format(src, kind, tostring(model), NS))
            return nil
        end
        if not nearPlayer(src, pos) then return nil end
        if countAlive(list, kind) >= limits[kind] then return nil end
    end

    local entity = spawn(kind, hash, pos, tonumber(heading) or 0.0, vehType)
    if not entity or entity == 0 or not waitFor(entity) then return nil end

    SetEntityRoutingBucket(entity, GetPlayerRoutingBucket(tostring(src)))
    SetEntityIgnoreRequestControlFilter(entity, true)
    SetTimeout(CONTROL_WINDOW, function()
        if DoesEntityExist(entity) then SetEntityIgnoreRequestControlFilter(entity, false) end
    end)
    local netId = NetworkGetNetworkIdFromEntity(entity)
    if grant and grant.keep then
        kept[netId] = { entity = entity, src = src }
    else
        list[netId] = { entity = entity, kind = kind }
    end
    return netId
end)

lib.callback.register(NS .. ':bridgeEntity:delete', function(source, netId)
    local src = source
    local list = owned[src]
    local entry = list and list[netId]
    if entry then
        if DoesEntityExist(entry.entity) then DeleteEntity(entry.entity) end
        list[netId] = nil
        return true
    end

    local keep = kept[netId]
    if not keep then return false end
    if keep.src ~= src and not (DoesEntityExist(keep.entity) and nearPlayer(src, GetEntityCoords(keep.entity))) then
        return false
    end
    if DoesEntityExist(keep.entity) then DeleteEntity(keep.entity) end
    kept[netId] = nil
    return true
end)

AddEventHandler('playerDropped', function()
    clear(source)
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= NS then return end
    for src in pairs(owned) do clear(src) end
    for _, keep in pairs(kept) do
        if DoesEntityExist(keep.entity) then DeleteEntity(keep.entity) end
    end
    kept = {}
end)

if NS == Bridge._resource then
    GlobalState:set(STATE_KEY, Entity.IsLockdown(), true)
end
