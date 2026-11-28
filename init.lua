if Bridge then return end

Bridge = {
    _version = '0.1.0',
    _resource = 'cuxial_bridge',
}

local function loadModule(path, optional)
    local content = LoadResourceFile(Bridge._resource, path)
    if not content then
        if optional then return end
        error(('[cuxial_bridge] no se pudo leer el módulo "%s"'):format(path), 2)
    end
    local chunk, err = load(content, ('@%s/%s'):format(Bridge._resource, path))
    if not chunk then
        error(('[cuxial_bridge] error compilando "%s": %s'):format(path, err), 2)
    end
    return chunk()
end

Bridge._loadModule = loadModule

loadModule('shared/detect.lua')

Bridge.Config = loadModule('shared/config.lua', true) or {}

local context = IsDuplicityVersion() and 'server' or 'client'
Bridge.context = context

loadModule(context .. '/api.lua')
loadModule(context .. '/adapters/' .. Bridge.framework .. '.lua')

loadModule(context .. '/inventory/' .. Bridge.inventory .. '.lua')

loadModule(context .. '/zones.lua')

if context == 'server' then
    loadModule('server/vehicles/' .. Bridge.framework .. '.lua')
    loadModule('server/db/' .. Bridge.framework .. '.lua')
    loadModule('server/online.lua')
    loadModule('server/version.lua')
    loadModule('server/media.lua', true)
    loadModule('server/phone.lua')
    loadModule('server/business.lua', true)
    loadModule('server/screens.lua', true)
    loadModule('server/fuel.lua')
    loadModule('server/keys.lua')
    loadModule('server/entity.lua')
else
    loadModule('client/target/' .. Bridge.target .. '.lua')
    loadModule('client/media.lua', true)
    loadModule('client/screens.lua', true)
    loadModule('client/anim.lua', true)
    loadModule('client/entity.lua')
end

if GetCurrentResourceName() == Bridge._resource then
    print(('[cuxial_bridge] listo framework=%s inventario=%s target=%s contexto=%s')
        :format(Bridge.framework, Bridge.inventory, Bridge.target, context))
end

return Bridge
