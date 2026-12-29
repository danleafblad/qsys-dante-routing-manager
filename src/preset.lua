-- Preset capture, safety preflight, comparison and verification. Pure Lua.
local Preset = {}
local function str(v) return type(v)=="string" and v or "" end
local function channelIndex(v)
  return type(v)=="number" and v>=1 and v%1==0
end
local function equalRoute(a,b)
  return a.subscribedDevice==b.subscribedDevice and a.subscribedChannel==b.subscribedChannel
end
local function rxAssignment(rx)
  local device,channel=str(rx.subscribedDevice),str(rx.subscribedChannel)
  if (device=="")~=(channel=="") then return nil,"incomplete source metadata" end
  if device=="" and rx.status~="NONE" then return nil,"unassigned state cannot be confirmed" end
  if device~="" and rx.status=="NONE" then return nil,"conflicting subscription metadata" end
  return {rxChannelIndex=rx.index,rxName=str(rx.name),subscribedDevice=device,
    subscribedChannel=channel,status=str(rx.status)}
end
local function routeText(route)
  if route.subscribedDevice=="" then return "(clear)" end
  return route.subscribedDevice.." / "..route.subscribedChannel
end
local function selectedSet(p)
  local set={}
  for _,id in ipairs(p.selection) do set[id]=true end
  return set
end

function Preset.empty(i)
  return {schemaVersion=3,name="Preset "..i,siteId="",siteName="",mode="",selection={},channelScopes={}}
end

function Preset.validate(p)
  if type(p)~="table" or p.schemaVersion~=3 or type(p.name)~="string"
      or type(p.siteId)~="string" or type(p.siteName)~="string"
      or type(p.mode)~="string" or type(p.selection)~="table" or type(p.channelScopes)~="table" then return false end
  local ids={}
  for _,id in ipairs(p.selection) do
    if type(id)~="string" or id=="" or ids[id] then return false end
    ids[id]=true
  end
  if p.mode~="" and p.mode~="Director" then return false end
  if #p.selection>0 and (p.siteId=="" or p.mode~="Director") then return false end
  for id,indices in pairs(p.channelScopes) do
    if not ids[id] or type(indices)~="table" then return false end
    local seen={}
    for k,index in pairs(indices) do
      if type(k)~="number" or k<1 or k%1~=0 or k>#indices or not channelIndex(index) or seen[index] then return false end
      seen[index]=true
    end
  end
  if p.snapshot==nil then return true end
  local snap=p.snapshot
  if type(snap)~="table" or type(snap.receivers)~="table" or #snap.receivers~=#p.selection or #snap.receivers==0 then return false end
  for _,r in ipairs(snap.receivers) do
    if type(r)~="table" or type(r.deviceId)~="string" or not ids[r.deviceId]
      or type(r.deviceName)~="string" or type(r.routes)~="table" or #r.routes==0 then return false end
    ids[r.deviceId]=nil
    local scope=p.channelScopes[r.deviceId]
    local expected={}
    if scope then
      if #scope~=#r.routes then return false end
      for _,index in ipairs(scope) do expected[index]=true end
    end
    local rxIds={}
    for _,rx in ipairs(r.routes) do
      if type(rx)~="table" or not channelIndex(rx.rxChannelIndex) or rxIds[rx.rxChannelIndex]
        or type(rx.rxName)~="string" or type(rx.subscribedDevice)~="string" or type(rx.subscribedChannel)~="string"
        or ((rx.subscribedDevice=="")~=(rx.subscribedChannel=="")) then return false end
      if scope and not expected[rx.rxChannelIndex] then return false end
      rxIds[rx.rxChannelIndex]=true
    end
  end
  return next(ids)==nil
end

-- v0.2 snapshots represented all RX channels on selected receivers.
-- Preserve the capture and upgrade it as an all-channel preset.
function Preset.migrate(p)
  if type(p)=="table" and p.schemaVersion==2 then
    p=Model.clone(p); p.schemaVersion=3; p.channelScopes={}
  end
  if Preset.validate(p) then return p end
  return nil
end

function Preset.channelIncluded(p,id,index)
  local scope=p.channelScopes[id]
  if not scope then return true end
  for _,i in ipairs(scope) do if i==index then return true end end
  return false
end

function Preset.canCapture(p)
  if not p or #p.selection==0 then return false end
  for _,id in ipairs(p.selection) do
    local scope=p.channelScopes[id]
    if scope and #scope==0 then return false end
  end
  return true
end

function Preset.withChannels(p,id,indices)
  if not Preset.isSelected(p,id) then return nil end
  local new=Model.clone(p)
  new.channelScopes[id]=indices and Model.clone(indices) or nil
  if indices then table.sort(new.channelScopes[id]) end
  new.snapshot=nil
  return new
end

function Preset.matches(p,site,mode)
  return site and p.siteId==site.id and p.mode==mode
end
function Preset.isSelected(p,id) return selectedSet(p)[id]==true end
function Preset.withSelection(p,ids,site,mode,resetChannels)
  local new=Model.clone(p)
  new.selection=Model.clone(ids)
  table.sort(new.selection)
  local included=selectedSet(new)
  for id in pairs(new.channelScopes) do
    if resetChannels or not included[id] then new.channelScopes[id]=nil end
  end
  new.siteId,new.siteName,new.mode=site.id,site.name,mode
  new.snapshot=nil
  return new
end

function Preset.capture(p,site,devices,mode)
  if not Preset.matches(p,site,mode) then return nil,"Preset belongs to a different site or mode." end
  if not Preset.canCapture(p) then return nil,"Select a receiver and at least one RX channel on each included receiver." end
  local byId=Model.byId(devices)
  local result={receivers={}}
  for _,id in ipairs(p.selection) do
    local d=byId[id]
    if not Model.availableReceiver(d) then return nil,"Unavailable receiver: "..(d and d.name or id) end
    local receiver={deviceId=id,deviceName=d.name,routes={}}
    local seen={}
    for _,rx in ipairs(d.rx) do
      if not channelIndex(rx.index) or seen[rx.index] then return nil,"Invalid RX index on "..d.name end
      seen[rx.index]=true
      if Preset.channelIncluded(p,id,rx.index) then
        local route,err=rxAssignment(rx)
        if not route then return nil,d.name.." RX "..rx.index..": "..err end
        receiver.routes[#receiver.routes+1]=route
      end
    end
    local scope=p.channelScopes[id]
    if scope and #receiver.routes~=#scope then return nil,"Selected RX channel unavailable: "..d.name end
    if #receiver.routes==0 then return nil,"No RX channels selected: "..d.name end
    result.receivers[#result.receivers+1]=receiver
  end
  local new=Model.clone(p); new.snapshot=result
  return new
end

function Preset.rows(p)
  local rows,assigned,total={},0,0
  if not p.snapshot then return rows,assigned,total end
  for _,receiver in ipairs(p.snapshot.receivers) do
    for _,rx in ipairs(receiver.routes) do
      total=total+1
      if rx.subscribedDevice~="" then assigned=assigned+1 end
      rows[#rows+1]=string.format("%s RX %d | %s <- %s",receiver.deviceName,rx.rxChannelIndex,
        rx.rxName,routeText(rx))
    end
  end
  return rows,assigned,total
end

local function txAvailable(devices,route)
  if route.subscribedDevice=="" then return true end
  local tx
  for _,d in ipairs(devices) do
    if d.name==route.subscribedDevice then
      if tx then return false,"ambiguous transmitter "..route.subscribedDevice end
      tx=d
    end
  end
  if not tx or tx.connectivity~="OK" then return false,"transmitter unavailable: "..route.subscribedDevice end
  local count=0
  for _,ch in ipairs(tx.tx) do if ch.name==route.subscribedChannel then count=count+1 end end
  if count~=1 then return false,"TX channel missing or ambiguous: "..route.subscribedChannel end
  return true
end

-- Preview only differences. Abort all writes if any selected receiver or source is invalid.
function Preset.plan(p,site,devices,mode)
  if not Preset.validate(p) or not p.snapshot then return nil,"Capture a valid preset first." end
  if not Preset.matches(p,site,mode) then return nil,"Preset belongs to a different site or mode." end
  local byId=Model.byId(devices)
  local plan={groups={},rows={},changed=0,total=0,signatureParts={}}
  local function sign(s)
    s=tostring(s)
    plan.signatureParts[#plan.signatureParts+1]=#s..":"..s
  end
  for _,saved in ipairs(p.snapshot.receivers) do
    local d=byId[saved.deviceId]
    if not Model.availableReceiver(d) then return nil,"Unavailable receiver: "..saved.deviceName end
    if not p.channelScopes[saved.deviceId] and #d.rx~=#saved.routes then return nil,"RX channel count changed: "..d.name end
    local current={}
    for _,rx in ipairs(d.rx) do
      if not channelIndex(rx.index) or current[rx.index]~=nil then return nil,"Invalid RX index on "..d.name end
      if Preset.channelIncluded(p,saved.deviceId,rx.index) then
        local route,err=rxAssignment(rx)
        if not route then return nil,d.name.." RX "..rx.index..": "..err end
        current[rx.index]=route
      else
        -- Only track index uniqueness; do not inspect or change excluded subscriptions.
        current[rx.index]=false
      end
    end
    local group={deviceId=d.id,subscriptions={}}
    for _,desired in ipairs(saved.routes) do
      local actual=current[desired.rxChannelIndex]
      if not actual or actual.rxName~=desired.rxName then
        return nil,"RX identity changed: "..d.name.." channel "..desired.rxChannelIndex
      end
      local valid,err=txAvailable(devices,desired)
      if not valid then return nil,d.name.." RX "..desired.rxChannelIndex..": "..err end
      plan.total=plan.total+1
      sign(d.id); sign(d.name); sign(desired.rxChannelIndex); sign(desired.rxName)
      sign(actual.subscribedDevice); sign(actual.subscribedChannel); sign(desired.subscribedDevice); sign(desired.subscribedChannel)
      if not equalRoute(actual,desired) then
        group.subscriptions[#group.subscriptions+1]={
          rxChannelIndex=desired.rxChannelIndex,
          subscribedDevice=desired.subscribedDevice,
          subscribedChannel=desired.subscribedChannel
        }
        plan.changed=plan.changed+1
        plan.rows[#plan.rows+1]=string.format("%s RX %d | %s -> %s",d.name,desired.rxChannelIndex,
          routeText(actual),routeText(desired))
      end
    end
    if #group.subscriptions>0 then plan.groups[#plan.groups+1]=group end
  end
  plan.signature=table.concat(plan.signatureParts,"|")
  plan.signatureParts=nil
  return plan
end

function Preset.verify(p,devices)
  local byId=Model.byId(devices)
  local result={total=0,verified=0,rows={}}
  local established={DYNAMIC=true,STATIC=true,SUBSCRIBE_SELF=true}
  for _,saved in ipairs(p.snapshot.receivers) do
    local d=byId[saved.deviceId]
    local current={}
    local valid=d and d.rxKnown and (p.channelScopes[saved.deviceId]~=nil or #d.rx==#saved.routes)
    if valid then
      for _,rx in ipairs(d.rx) do
        if not channelIndex(rx.index) or current[rx.index] then valid=false; break end
        current[rx.index]=rx
      end
    end
    for _,desired in ipairs(saved.routes) do
      result.total=result.total+1
      local rx=current[desired.rxChannelIndex]
      local actual=rx and rxAssignment(rx)
      local ok=valid and d.connectivity=="OK" and actual and actual.rxName==desired.rxName
        and equalRoute(actual,desired)
        and ((desired.subscribedDevice=="" and rx.status=="NONE")
          or (desired.subscribedDevice~="" and established[rx.status]))
      if ok then result.verified=result.verified+1 end
      result.rows[#result.rows+1]=string.format("%s RX %d | %s | %s",saved.deviceName,
        desired.rxChannelIndex,ok and "Verified" or "NOT verified",rx and str(rx.status) or "unavailable")
    end
  end
  return result
end
