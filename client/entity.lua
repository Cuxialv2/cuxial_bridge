if Bridge.context ~= 'client' then return end

local Entity = {}
Bridge.Entity = Entity

local NS = GetCurrentResourceName()
local STATE_KEY = 'cuxialEntityLockdown'
local NET_TIMEOUT = 3000
local CONTROL_TIMEOUT = 2000

local TRAILERS = {}
for _, name in ipairs({
    'armytanker', 'armytrailer', 'armytrailer2', 'baletrailer', 'boattrailer', 'boattrailer2', 'boattrailer3',
    'docktrailer', 'freighttrailer', 'graintrailer', 'proptrailer', 'raketrailer', 'tanker', 'tanker2',
    'tr2', 'tr3', 'tr4', 'trailerlarge', 'trailerlogs', 'trailers', 'trailers2', 'trailers3', 'trailers4',
    'trailers5', 'trailersmall', 'trailersmall2', 'trflat', 'tvtrailer', 'tvtrailer2',
}) do
    TRAILERS[joaat(name) & 0xFFFFFFFF] = true
end

---@class BridgeEntityOptions
---@field networked? boolean false = entidad local solo para este cliente (por defecto true)
---@field heading? number
---@field freeze? boolean
---@field noOffset? boolean objetos: CreateObjectNoOffset
---@field vehicleType? string fuerza el tipo para CreateVehicleServerSetter

---@return boolean
function Entity.IsLockdown()
    return GlobalState[STATE_KEY] == true
end

---@param model string|integer
---@return integer
local function toHash(model)
    return type(model) == 'string' and joaat(model) or model
end

---@param hash integer
---@return string
local function vehicleType(hash)
    if TRAILERS[hash & 0xFFFFFFFF] then return 'trailer' end
    if IsThisModelATrain(hash) then return 'train' end
    if IsThisModelAHeli(hash) then return 'heli' end
    if IsThisModelAPlane(hash) then return 'plane' end
    if IsThisModelABoat(hash) or IsThisModelAJetski(hash) then return 'boat' end
    if IsThisModelABike(hash) or IsThisModelABicycle(hash) then return 'bike' end
    if GetVehicleClassFromName(hash) == 14 then return 'submarine' end
    return 'automobile'
end

---@param entity integer
---@return boolean
local function requestControl(entity)
    if NetworkHasControlOfEntity(entity) then return true end
    local deadline = GetGameTimer() + CONTROL_TIMEOUT
    repeat
        NetworkRequestControlOfEntity(entity)
        Wait(0)
        if NetworkHasControlOfEntity(entity) then return true end
    until GetGameTimer() > deadline
    return false
end

---@param kind string
---@param hash integer
---@param coords vector3|vector4
---@param opts BridgeEntityOptions
---@param networked boolean
---@return integer
local function localCreate(kind, hash, coords, opts, networked)
    lib.requestModel(hash, 10000)
    local heading = opts.heading or 0.0
    local entity

    if kind == 'object' then
        local create = opts.noOffset and CreateObjectNoOffset or CreateObject
        entity = create(hash, coords.x, coords.y, coords.z, networked, networked, false)
        if opts.heading then SetEntityHeading(entity, heading) end
    elseif kind == 'ped' then
        entity = CreatePed(4, hash, coords.x, coords.y, coords.z, heading, networked, true)
    else
        entity = CreateVehicle(hash, coords.x, coords.y, coords.z, heading, networked, true)
    end

    SetModelAsNoLongerNeeded(hash)
    return entity or 0
end

---@param kind string
---@param hash integer
---@param coords vector3|vector4
---@param opts BridgeEntityOptions
---@return integer
local function serverCreate(kind, hash, coords, opts)
    local vehType = kind == 'vehicle' and (opts.vehicleType or vehicleType(hash)) or nil
    local netId = lib.callback.await(NS .. ':bridgeEntity:create', false, kind, hash,
        vec3(coords.x, coords.y, coords.z), opts.heading or 0.0, vehType)
    if not netId then return 0 end

    local deadline = GetGameTimer() + NET_TIMEOUT
    while not NetworkDoesEntityExistWithNetworkId(netId) do
        if GetGameTimer() > deadline then return 0 end
        Wait(0)
    end

    local entity = NetworkGetEntityFromNetworkId(netId)
    requestControl(entity)
    if kind == 'object' and opts.heading then SetEntityHeading(entity, opts.heading) end
    return entity
end

---@param kind 'object'|'ped'|'vehicle'
---@param model string|integer
---@param coords vector3|vector4
---@param opts? BridgeEntityOptions
---@return integer entity 0 si falla
local function create(kind, model, coords, opts)
    opts = opts or {}
    if opts.heading == nil and coords.w then opts.heading = coords.w end

    local hash = toHash(model)
    if not IsModelInCdimage(hash) then return 0 end

    local networked = opts.networked ~= false
    local entity
    if networked and Entity.IsLockdown() then
        entity = serverCreate(kind, hash, coords, opts)
    else
        entity = localCreate(kind, hash, coords, opts, networked)
    end

    if entity ~= 0 and opts.freeze then FreezeEntityPosition(entity, true) end
    return entity
end

---@param model string|integer
---@param coords vector3|vector4
---@param opts? BridgeEntityOptions
---@return integer
function Entity.CreateObject(model, coords, opts)
    return create('object', model, coords, opts)
end

---@param model string|integer
---@param coords vector3|vector4
---@param opts? BridgeEntityOptions
---@return integer
function Entity.CreatePed(model, coords, opts)
    return create('ped', model, coords, opts)
end

---@param model string|integer
---@param coords vector3|vector4
---@param opts? BridgeEntityOptions
---@return integer
function Entity.CreateVehicle(model, coords, opts)
    return create('vehicle', model, coords, opts)
end

---@class BridgeAttachOptions : BridgeEntityOptions
---@field ped? integer por defecto cache.ped
---@field rotationOrder? integer por defecto 2
---@field collision? boolean

---@param model string|integer
---@param bone integer id del hueso (GetPedBoneIndex se aplica aquí)
---@param offset vector3
---@param rotation vector3
---@param opts? BridgeAttachOptions
---@return integer
function Entity.AttachProp(model, bone, offset, rotation, opts)
    opts = opts or {}
    local ped = opts.ped or cache.ped
    local pos = GetEntityCoords(ped)
    local entity = create('object', model, vec3(pos.x, pos.y, pos.z + 0.2), opts)
    if entity == 0 then return 0 end

    AttachEntityToEntity(entity, ped, GetPedBoneIndex(ped, bone), offset.x, offset.y, offset.z,
        rotation.x, rotation.y, rotation.z, true, true, opts.collision == true, true, opts.rotationOrder or 2, true)
    return entity
end

---@param entity? integer
function Entity.Delete(entity)
    if not entity or entity == 0 or not DoesEntityExist(entity) then return end

    if NetworkGetEntityIsNetworked(entity) and Entity.IsLockdown() and GetResourceState(NS) == 'started' then
        local netId = NetworkGetNetworkIdFromEntity(entity)
        if lib.callback.await(NS .. ':bridgeEntity:delete', false, netId) then return end
    end

    SetEntityAsMissionEntity(entity, true, true)
    DeleteEntity(entity)
end
