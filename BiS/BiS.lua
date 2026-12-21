local _, ns = ...
local Codec=ns.Codec
local BiS={}
ns.BiS=BiS

local function trim(s) return s:match("^%s*(.-)%s*$") end
local function integer(n,min,max) return type(n)=="number" and n>=min and n<=max and n==math.floor(n) end
local function text(s,max)
    return type(s)=="string" and #s>0 and #s<=max and not s:find("[%c|]")
end
local function optInt(n,min,max) return n==nil or n==Codec.NULL or integer(n,min,max) end
local function copy(t)
    if type(t)~="table" then return t end
    local r={}; for k,v in pairs(t) do r[k]=copy(v) end; return r
end
local function normalizeOwner(scope,owner)
    if scope=="guild" then return "" end
    if scope~="personal" or type(owner)~="string" then return nil end
    owner=trim(owner)
    -- Forever character names contain a space (first name + surname), so only ":" is refused.
    if not text(owner,100) or owner:find(":",1,true) then return nil end
    return owner:lower(),owner
end
local function keyOf(d,scope,owner)
    return table.concat({d.expansion,d.wowClass,d.spec:lower(),tostring(d.phase),scope,owner}, "\31")
end
function BiS.Parse(raw)
    if type(raw)~="string" or #raw>Codec.MAX_EXPORT then return nil,"Export missing or too large" end
    raw=trim(raw)
    if raw:sub(1,4)~="OXM:" then return nil,"Expected OXM: export" end
    local payload=raw:sub(5):gsub("%s","")
    local json,err=Codec.DecodeBase64(payload)
    if not json then return nil,err end
    local d; d,err=Codec.DecodeJSON(json)
    if not d then return nil,err end
    if not Codec.IsObject(d) or d.version~=2 or d.type~="bis" then return nil,"Only OXM BiS export version 2 is supported" end
    if d.expansion~="CLASSIC_PLUS" then return nil,"Not a CLASSIC_PLUS BiS export" end
    if not text(d.wowClass,32) or not d.wowClass:match("^[A-Z_]+$") or not text(d.spec,64) then
        return nil,"Invalid class or specialisation"
    end
    if not integer(d.phase,0,10000) then return nil,"Invalid phase identifier" end
    if not Codec.IsArray(d.entries) or #d.entries<1 or #d.entries>500 then return nil,"Expected 1 to 500 entries" end
    local result={version=2,type="bis",expansion=d.expansion,wowClass=d.wowClass,spec=d.spec,phase=d.phase,entries={},source="OXM:"..payload}
    local seen={}
    for i,e in ipairs(d.entries) do
        if not Codec.IsObject(e) or not text(e.slot,64) or not e.slot:match("^[A-Z0-9_]+$") or
           not integer(e.itemId,1,2147483647) or not integer(e.priority,0,100000) or
           not integer(e.slotIndex,0,10000) or not optInt(e.enchantEffectId,0,2147483647) or
           (e.notes~=nil and e.notes~=Codec.NULL and (type(e.notes)~="string" or #e.notes>4096)) then
            return nil,"Invalid entry #" .. i
        end
        local k=table.concat({e.slot,e.slotIndex,e.itemId},":")
        if seen[k] then return nil,"Duplicate slot/item in entry #"..i end
        seen[k]=true
        result.entries[i]={slot=e.slot,itemId=e.itemId,priority=e.priority,slotIndex=e.slotIndex,
            enchantEffectId=e.enchantEffectId~=Codec.NULL and e.enchantEffectId or nil,
            notes=e.notes~=Codec.NULL and e.notes or nil}
    end
    -- Keep optional extension metadata in the original source; never infer semantics.
    return result
end

function BiS.New(storage)
    if type(storage)~="table" then return nil,"Storage must be a table" end
    if storage.schema~=nil and storage.schema~=1 then return nil,"Unsupported saved database schema" end
    if storage.lists~=nil and type(storage.lists)~="table" then return nil,"Invalid saved database" end
    storage.schema=1; storage.lists=storage.lists or {}
    local self={db=storage,index={}}
    setmetatable(self,{__index=BiS})
    self:Rebuild()
    return self
end

function BiS:Rebuild()
    local nextIndex={}
    for key,record in pairs(self.db.lists) do
        if type(record)=="table" and type(record.source)=="string" then
            local d=BiS.Parse(record.source)
            local owner=normalizeOwner(record.scope,record.owner)
            if d and owner and key==keyOf(d,record.scope,owner) then
                for _,entry in ipairs(d.entries) do
                    local bucket=nextIndex[entry.itemId] or {}
                    nextIndex[entry.itemId]=bucket
                    bucket[#bucket+1]={listKey=key,scope=record.scope,owner=record.owner or "",expansion=d.expansion,
                        wowClass=d.wowClass,spec=d.spec,phase=d.phase,slot=entry.slot,
                        priority=entry.priority,slotIndex=entry.slotIndex}
                end
            end
        end
    end
    self.index=nextIndex
end

function BiS:Preview(raw,scope,owner)
    local d,err=BiS.Parse(raw)
    if not d then return nil,err end
    local normalized,display=normalizeOwner(scope,owner)
    if not normalized then return nil,"Choose Guild or enter a character identifier for Personal" end
    local k=keyOf(d,scope,normalized)
    d.listKey=k; d.scope=scope; d.owner=display or normalized
    local old=self.db.lists[k]
    d.status=not old and "new" or (old.source==d.source and "unchanged" or "replace")
    return d
end

function BiS:Import(raw,scope,owner,allowReplace,actor,stamp)
    local d,err=self:Preview(raw,scope,owner)
    if not d then return nil,err end
    if d.status=="replace" and not allowReplace then return nil,"Existing list differs; explicit replacement required" end
    if d.status=="unchanged" then return d,"unchanged" end
    local count=0; for _ in pairs(self.db.lists) do count=count+1 end
    if d.status=="new" and count>=250 then return nil,"Local list limit (250) reached" end
    self.db.lists[d.listKey]={source=d.source,scope=scope,owner=d.owner,importedBy=actor,importedAt=stamp}
    self:Rebuild()
    return d,d.status
end

function BiS:List()
    local result={}
    for _,r in pairs(self.db.lists) do
        if type(r)=="table" then
            local d=self:Preview(r.source,r.scope,r.owner)
            if d then
                d.importedBy=r.importedBy; d.importedAt=r.importedAt
                result[#result+1]=d
            end
        end
    end
    table.sort(result,function(a,b) return a.listKey<b.listKey end)
    return result
end

function BiS:Remove(key)
    if not self.db.lists[key] then return false end
    self.db.lists[key]=nil
    self:Rebuild()
    return true
end

function BiS:Find(item,phase,owner)
    local id=type(item)=="number" and item or (type(item)=="string" and tonumber(item:match("item:(%d+)") or item))
    if not integer(id,1,2147483647) then return {} end
    local normalized=normalizeOwner("personal",owner)
    local result={}
    for _,m in ipairs(self.index[id] or {}) do
        if (phase==nil or m.phase==phase) and (m.scope=="guild" or (normalized and (m.owner or ""):lower()==normalized)) then
            result[#result+1]=copy(m)
        end
    end
    table.sort(result,function(a,b)
        if a.listKey~=b.listKey then return a.listKey<b.listKey end
        if a.slot~=b.slot then return a.slot<b.slot end
        return a.slotIndex<b.slotIndex
    end)
    return result
end
