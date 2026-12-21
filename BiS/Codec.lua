-- Bounded Base64 and JSON parser. Data is never executed as Lua.
local _, ns = ...
local Codec = {}
ns.Codec = Codec
local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local values = {}
for i = 1, #alphabet do values[alphabet:sub(i,i)] = i - 1 end
Codec.MAX_EXPORT = 131072

function Codec.DecodeBase64(s)
    if type(s) ~= "string" or #s > Codec.MAX_EXPORT then return nil, "Export too large or not text" end
    s = s:gsub("%s", "")
    if #s == 0 or #s % 4 ~= 0 or s:find("[^A-Za-z0-9+/=]") then return nil, "Invalid Base64" end
    local out = {}
    for i = 1, #s, 4 do
        local a,b,c,d = s:sub(i,i),s:sub(i+1,i+1),s:sub(i+2,i+2),s:sub(i+3,i+3)
        local x,y,z,w = values[a],values[b],values[c],values[d]
        if not x or not y or (not z and c ~= "=") or (not w and d ~= "=") then return nil,"Invalid Base64" end
        if c == "=" and (d ~= "=" or y % 16 ~= 0) then return nil,"Invalid Base64 padding" end
        if d == "=" and c ~= "=" and z % 4 ~= 0 then return nil,"Invalid Base64 padding" end
        if (c == "=" or d == "=") and i+3 ~= #s then return nil,"Unexpected padding" end
        out[#out+1] = string.char(x*4 + math.floor(y/16))
        if z then out[#out+1] = string.char((y%16)*16 + math.floor(z/4)) end
        if w then out[#out+1] = string.char((z%4)*64 + w) end
    end
    return table.concat(out)
end

local NULL = {}
Codec.NULL = NULL
local OBJECT, ARRAY = {}, {}
function Codec.IsObject(v) return type(v) == "table" and getmetatable(v) == OBJECT end
function Codec.IsArray(v) return type(v) == "table" and getmetatable(v) == ARRAY end

local function utf8code(n)
    if n <= 127 then return string.char(n)
    elseif n <= 2047 then return string.char(192+math.floor(n/64),128+n%64)
    elseif n <= 65535 then return string.char(224+math.floor(n/4096),128+math.floor(n/64)%64,128+n%64)
    else return string.char(240+math.floor(n/262144),128+math.floor(n/4096)%64,128+math.floor(n/64)%64,128+n%64) end
end

function Codec.DecodeJSON(s)
    if type(s) ~= "string" or #s > Codec.MAX_EXPORT then return nil,"JSON too large or not text" end
    local p, nodes = 1, 0
    local function fail(msg) error(msg .. " at byte " .. p, 0) end
    local function ws()
        while p <= #s and s:sub(p,p):match("[ \t\r\n]") do p=p+1 end
    end
    local esc = { ['"']='"', ['\\']='\\', ['/']='/', b='\b', f='\f', n='\n', r='\r', t='\t' }
    local function hex4()
        local h=s:sub(p,p+3)
        if #h~=4 or h:find("[^0-9a-fA-F]") then fail("Invalid Unicode escape") end
        p=p+4
        return tonumber(h,16)
    end
    local function str()
        if s:sub(p,p) ~= '"' then fail("Expected string") end
        p=p+1
        local out={}
        while p<=#s do
            local c=s:sub(p,p); p=p+1
            if c=='"' then return table.concat(out) end
            if c=='\\' then
                c=s:sub(p,p); p=p+1
                if c=='u' then
                    local n=hex4()
                    if n>=0xD800 and n<=0xDBFF then
                        if s:sub(p,p+1)~="\\u" then fail("Missing low surrogate") end
                        p=p+2
                        local l=hex4()
                        if l<0xDC00 or l>0xDFFF then fail("Invalid low surrogate") end
                        n=0x10000+(n-0xD800)*1024+(l-0xDC00)
                    elseif n>=0xDC00 and n<=0xDFFF then fail("Unpaired surrogate") end
                    out[#out+1]=utf8code(n)
                elseif esc[c] then out[#out+1]=esc[c] else fail("Invalid escape") end
            elseif c:byte()<32 then fail("Control character in string")
            else out[#out+1]=c end
        end
        fail("Unterminated string")
    end
    local function num()
        local start=p
        if s:sub(p,p)=="-" then p=p+1 end
        local function digit() return s:sub(p,p):match("%d") ~= nil end
        if s:sub(p,p)=="0" then p=p+1; if digit() then fail("Leading zero") end
        elseif digit() then repeat p=p+1 until not digit()
        else fail("Expected number") end
        if s:sub(p,p)=="." then
            p=p+1; if not digit() then fail("Expected decimal digit") end
            repeat p=p+1 until not digit()
        end
        if s:sub(p,p):match("[eE]") then
            p=p+1
            if s:sub(p,p):match("[+-]") then p=p+1 end
            if not digit() then fail("Expected exponent digit") end
            repeat p=p+1 until not digit()
        end
        local n=tonumber(s:sub(start,p-1))
        if not n or n~=n or n==math.huge or n==-math.huge then fail("Non-finite number") end
        return n
    end
    local parse
    parse=function(depth)
        if depth>32 then fail("JSON nesting too deep") end
        nodes=nodes+1; if nodes>12000 then fail("Too many JSON values") end
        ws()
        local c=s:sub(p,p)
        if c=='"' then return str()
        elseif c=='{' or c=='[' then
            local object=c=='{'
            local closing=object and '}' or ']'
            local result=setmetatable({},object and OBJECT or ARRAY)
            p=p+1; ws()
            if s:sub(p,p)==closing then p=p+1; return result end
            while true do
                if object then
                    ws(); local k=str(); ws()
                    if result[k] ~= nil then fail("Duplicate key") end
                    if s:sub(p,p)~=':' then fail("Expected colon") end
                    p=p+1; result[k]=parse(depth+1)
                else result[#result+1]=parse(depth+1) end
                ws(); c=s:sub(p,p); p=p+1
                if c==closing then return result end
                if c~=',' then fail("Expected comma or closing delimiter") end
            end
        elseif s:sub(p,p+3)=="true" then p=p+4; return true
        elseif s:sub(p,p+4)=="false" then p=p+5; return false
        elseif s:sub(p,p+3)=="null" then p=p+4; return NULL
        elseif c=="-" or c:match("%d") then return num()
        else fail("Unexpected token") end
    end
    local ok,result=pcall(function()
        local v=parse(0); ws(); if p<=#s then fail("Trailing data") end; return v
    end)
    if not ok then return nil,result end
    return result
end
