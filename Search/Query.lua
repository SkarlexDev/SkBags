local _, ns = ...
-- words | name:a,"b c" | q:epic,rare | type:gear,materials | ilvl>=200 | boe | -anything

local QUALITY = {}
for i, name in ipairs(ns.QUALITY_LABELS) do QUALITY[name] = i - 1 end

function ns.Split(text, separator)
    local out, current, quoted = {}, "", false
    for c in text:gmatch(".") do
        if c == '"' then quoted = not quoted end
        if not quoted and c:match(separator) then
            if current ~= "" then out[#out + 1] = current end
            current = ""
        else
            current = current .. c
        end
    end
    if current ~= "" then out[#out + 1] = current end
    return out
end

local function ParseTerm(token)
    local neg = #token > 1 and token:sub(1, 1) == "-"
    local body = neg and token:sub(2) or token
    local t = { neg = neg, raw = token }
    local op, n = body:match("^ilvl:?([<>]=?)(%d+)$")
    local field, value = body:match("^(%a+):(.*)$")
    if op then
        t.field, t.op, t.n = "ilvl", op, tonumber(n)
    elseif body == "boe" then
        t.field = "boe"
    elseif field == "q" or field == "type" then
        t.field, t.set = field, {}
        for _, v in ipairs(ns.Split(value, ",")) do
            local key = field == "q" and (QUALITY[v] or tonumber(v)) or v
            if key then t.set[key] = true end
        end
        if not next(t.set) then return nil end -- still being typed
    elseif field == "name" then
        t.field, t.values, t.value = "name", {}, value
        for _, v in ipairs(ns.Split(value, ",")) do t.values[#t.values + 1] = (v:gsub('"', "")) end
        if #t.values == 0 then return nil end
    else
        t.field, t.values = "word", { (body:gsub('"', "")) }
    end
    return t
end

function ns.ParseQuery(text, terms)
    wipe(terms)
    for _, token in ipairs(ns.Split(text:lower(), "%s")) do
        terms[#terms + 1] = ParseTerm(token)
    end
end

local function Test(item, t)
    if t.field == "ilvl" then
        local v, n = item.ilvl or 0, t.n
        if t.op == ">" then return v > n end
        if t.op == "<" then return v > 0 and v < n end
        if t.op == ">=" then return v >= n end
        return v > 0 and v <= n
    elseif t.field == "boe" then
        return item.boe and true or false
    elseif t.field == "q" then
        return t.set[item.quality] or false
    elseif t.field == "type" then
        return t.set[(item.cat or ""):lower()] or false
    end
    local name = (item.name or ""):lower()
    for _, v in ipairs(t.values) do
        if name:find(v, 1, true) then return true end
    end
    return false
end

function ns.MatchTerms(terms, item)
    if not item then return #terms == 0 end
    for _, t in ipairs(terms) do
        if Test(item, t) == t.neg then return false end
    end
    return true
end
