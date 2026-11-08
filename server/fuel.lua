Bridge.Fuel = Bridge.Fuel or {}

---@param vehicle integer  entidad del vehículo
---@return number level  0-100 (0 si la entidad no existe)
function Bridge.Fuel.Get(vehicle)
    if type(vehicle) ~= 'number' or not DoesEntityExist(vehicle) then return 0 end
    if GetResourceState('cuxial_fuel') == 'started' then
        local ok, level = pcall(function() return exports.cuxial_fuel:GetFuel(vehicle) end)
        if ok and tonumber(level) then return tonumber(level) end
    end
    return tonumber(Entity(vehicle).state.fuel) or 100.0
end

---@param vehicle integer  entidad del vehículo
---@param level number  0-100
---@return boolean ok
function Bridge.Fuel.Set(vehicle, level)
    level = tonumber(level)
    if type(vehicle) ~= 'number' or not level or not DoesEntityExist(vehicle) then return false end
    level = math.max(0.0, math.min(100.0, level + 0.0))
    if GetResourceState('cuxial_fuel') == 'started' then
        local ok, res = pcall(function() return exports.cuxial_fuel:SetFuel(vehicle, level) end)
        if ok and res then return true end
    end
    Entity(vehicle).state:set('fuel', level, true)
    return true
end
