local http_server = require('http.server')
local http_client = require('http.client')
local fiber = require('fiber')
local clock = require('clock')
local json = require('json')

local UPSTREAM = os.getenv('UPSTREAM_URL') or 'http://backend:80'
local TTL = tonumber(os.getenv('CACHE_TTL')) or 300

box.cfg{}

-- хранилище страниц; вторичный индекс по сроку жизни нужен для быстрой очистки
box.once('init_pages', function()
    local s = box.schema.space.create('pages')
    s:format({
        {'url', 'string'},
        {'code', 'unsigned'},
        {'ctype', 'string'},
        {'payload', 'string'},
        {'valid_until', 'number'},
    })
    s:create_index('pk', {parts = {'url'}})
    s:create_index('by_expiry', {parts = {'valid_until'}, unique = false})
end)

local stats = {hits = 0, misses = 0, bypass = 0}

-- сборщик мусора: каждые 10 сек удаляет записи с истёкшим сроком
fiber.create(function()
    fiber.name('gc')
    while true do
        fiber.sleep(10)
        local old = box.space.pages.index.by_expiry:select({clock.time()}, {iterator = 'LT'})
        for _, t in ipairs(old) do
            box.space.pages:delete(t.url)
        end
    end
end)

local function reply(code, ctype, body, state, extra)
    local h = {['content-type'] = ctype, ['x-cache'] = state}
    for k, v in pairs(extra or {}) do h[k] = v end
    return {status = code, headers = h, body = body}
end

local function proxy(req)
    local url = req.path
    if req.query and req.query ~= '' then
        url = url .. '?' .. req.query
    end
    local now = clock.time()

    local rec = box.space.pages:get(url)
    if rec and rec.valid_until > now then
        stats.hits = stats.hits + 1
        return reply(rec.code, rec.ctype, rec.payload, 'HIT',
            {['x-cache-ttl'] = tostring(math.floor(rec.valid_until - now))})
    end

    local ok, resp = pcall(http_client.get, UPSTREAM .. url, {timeout = 5})
    if not ok or resp == nil then
        stats.bypass = stats.bypass + 1
        return reply(502, 'text/plain', 'upstream error\n', 'BYPASS')
    end

    local ctype = (resp.headers and resp.headers['content-type']) or 'text/plain'
    local payload = resp.body or ''

    if resp.status == 200 then
        stats.misses = stats.misses + 1
        box.space.pages:replace({url, 200, ctype, payload, now + TTL})
        return reply(200, ctype, payload, 'MISS', {['x-cache-ttl'] = tostring(TTL)})
    end

    stats.bypass = stats.bypass + 1
    return reply(resp.status, ctype, payload, 'BYPASS')
end

local srv = http_server.new('0.0.0.0', 8080, {log_requests = true})

-- служебные маршруты (должны идти раньше общего)
srv:route({path = '/_stats'}, function()
    return {status = 200, headers = {['content-type'] = 'application/json'},
            body = json.encode({hits = stats.hits, misses = stats.misses,
                                bypass = stats.bypass, entries = box.space.pages:count()})}
end)
srv:route({path = '/_purge', method = 'POST'}, function()
    box.space.pages:truncate()
    return {status = 200, headers = {['content-type'] = 'text/plain'}, body = 'purged\n'}
end)

srv:route({path = '/'}, proxy)
srv:route({path = '/*path'}, proxy)
srv:start()
