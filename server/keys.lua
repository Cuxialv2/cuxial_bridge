Bridge.Vehicles = Bridge.Vehicles or {}

local V = Bridge.Vehicles

local KEYS_RESOURCE = 'cuxial_garages'

---@param plateOrVehicle string|integer  matrícula o entidad del vehículo
---@return string?
local function resolvePlate(plateOrVehicle)
    if type(plateOrVehicle) == 'number' then
        if not DoesEntityExist(plateOrVehicle) then return nil end
        plateOrVehicle = GetVehicleNumberPlateText(plateOrVehicle)
    end
    if type(plateOrVehicle) ~= 'string' then return nil end
    local plate = plateOrVehicle:gsub('^%s*(.-)%s*$', '%1'):upper()
    if plate == '' then return nil end
    return plate
end

---@param fn string
---@param src integer
---@param plateOrVehicle string|integer
---@return boolean
local function call(fn, src, plateOrVehicle)
    src = tonumber(src)
    if not src or src <= 0 or not GetPlayerName(src) then return false end
    local plate = resolvePlate(plateOrVehicle)
    if not plate or GetResourceState(KEYS_RESOURCE) ~= 'started' then return false end
    local ok, res = pcall(function()
        local garages = exports[KEYS_RESOURCE]
        return garages[fn](garages, src, plate)
    end)
    return ok and res and true or false
end

---@param src integer
---@param plateOrVehicle string|integer  matrícula o entidad del vehículo
---@return boolean ok
function V.GiveKeys(src, plateOrVehicle)
    return call('GiveKeys', src, plateOrVehicle)
end

---@param src integer
---@param plateOrVehicle string|integer  matrícula o entidad del vehículo
---@return boolean removed
function V.RemoveKeys(src, plateOrVehicle)
    return call('RemoveKeys', src, plateOrVehicle)
end

---@param src integer
---@param plateOrVehicle string|integer  matrícula o entidad del vehículo
---@return boolean
function V.HasKeys(src, plateOrVehicle)
    return call('HasKeys', src, plateOrVehicle)
end
