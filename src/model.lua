-- Pure model: normalization and immutable-in-practice snapshot construction.
local Model = {}

local function asText(value, fallback)
  if type(value) == "string" and value ~= "" then return value end
  if type(value) == "number" then return tostring(value) end
  return fallback or ""
end

local function asList(value)
  if type(value) == "table" then return value end
  return {}
end

local function sortedChannels(value)
  local out={}
  for _,channel in ipairs(asList(value)) do
    if type(channel)=="table" then out[#out+1]=channel end
  end
  table.sort(out,function(a,b) return (tonumber(a.index) or 0)<(tonumber(b.index) or 0) end)
  return out
end

function Model.sites(raw)
  local sites, labels, map = {}, {}, {}
  for _,s in ipairs(asList(raw)) do
    if type(s)=="table" and type(s.id)=="string" and s.id~="" then
      sites[#sites+1]={id=s.id,name=asText(s.name,"Unnamed site")}
    end
  end
  table.sort(sites,function(a,b)
    if a.name==b.name then return a.id<b.id end
    return a.name:lower()<b.name:lower()
  end)
  local counts={}
  for _,site in ipairs(sites) do counts[site.name]=(counts[site.name] or 0)+1 end
  for _,site in ipairs(sites) do
    local name=site.name
    if counts[name]>1 then name=name.." ["..site.id.."]" end
    -- Guard against labels that happen to collide with a literal device/site name.
    while map[name] do name=name.." ["..site.id.."]" end
    labels[#labels+1]=name; map[name]=site
  end
  return labels,map
end

function Model.devices(raw)
  local valid, labels, map = {}, {}, {}
  for _,d in ipairs(asList(raw)) do
    if type(d)=="table" and type(d.id)=="string" and d.id~="" then
      local status=type(d.status)=="table" and d.status or {}
      valid[#valid+1]={
        id=d.id,name=asText(d.name,"Unnamed device"),
        connectivity=asText(status.connectivity,"UNKNOWN"),
        subscriptionStatus=asText(status.subscriptions,"UNKNOWN"),
        rxKnown=type(d.rxChannels)=="table",
        rx=sortedChannels(d.rxChannels),tx=sortedChannels(d.txChannels)
      }
    end
  end
  table.sort(valid,function(a,b)
    if a.name==b.name then return a.id<b.id end
    return a.name:lower()<b.name:lower()
  end)
  local counts={}
  for _,d in ipairs(valid) do counts[d.name]=(counts[d.name] or 0)+1 end
  for _,d in ipairs(valid) do
    local label=d.name
    if counts[label]>1 then label=label.." ["..d.id.."]" end
    while map[label] do label=label.." ["..d.id.."]" end
    labels[#labels+1]=label; map[label]=d
  end
  return labels,map,valid
end

local function routeLabel(rx)
  local tx=asText(rx.subscribedDevice)
  local ch=asText(rx.subscribedChannel)
  if tx=="" and ch=="" then return "(unassigned)" end
  if tx=="" or ch=="" then return "(incomplete metadata) "..tx.." / "..ch end
  return tx.." / "..ch
end

-- Display the reported transmitter assignment independently of its health.
-- Missing or conflicting metadata must not be shown as a clean unassigned RX.
function Model.subscriptionDisplay(rx)
  local tx,ch=asText(rx.subscribedDevice),asText(rx.subscribedChannel)
  local status=asText(rx.status,"UNKNOWN")
  if tx=="" and ch=="" then
    return status=="NONE" and "Unassigned" or "Unknown assignment",status
  end
  if tx=="" or ch=="" then
    return (ch=="" and "(unknown TX channel)" or ch).."@"..
      (tx=="" and "(unknown TX device)" or tx),"INCOMPLETE"
  end
  return ch.."@"..tx,status=="NONE" and "CONFLICT" or status
end

function Model.channelRows(device)
  local rows={}
  for _,rx in ipairs(device.rx) do
    rows[#rows+1]=string.format("RX %s  %s  <-  %s  [%s]",asText(rx.index,"?"),
      asText(rx.name,"Unnamed"),routeLabel(rx),asText(rx.status,"UNKNOWN"))
  end
  for _,tx in ipairs(device.tx) do
    rows[#rows+1]=string.format("TX %s  %s",asText(tx.index,"?"),asText(tx.name,"Unnamed"))
  end
  return rows
end

local Mock = {
  sites={{id="mock-home",name="Home test site"},{id="mock-empty",name="Spare empty test site"}},
  devices={
    {id="mock-tx-1",name="Demo Mixer",status={connectivity="OK",subscriptions="OK"},
      rxChannels={},txChannels={{index=1,name="Left"},{index=2,name="Right"}}},
    {id="mock-tx-2",name="Demo Playback",status={connectivity="OK",subscriptions="OK"},
      rxChannels={},txChannels={{index=1,name="Left"},{index=2,name="Right"}}},
    {id="mock-rx-1",name="Demo Receiver",status={connectivity="OK",subscriptions="WARNING"},
      rxChannels={
        {index=1,name="Input 1",subscribedDevice="Demo Mixer",subscribedChannel="Left",status="DYNAMIC"},
        {index=2,name="Input 2",subscribedDevice="Demo Mixer",subscribedChannel="Right",status="STATIC"},
        {index=3,name="Input 3",subscribedDevice="Demo Playback",subscribedChannel="Left",status="UNRESOLVED"},
        {index=4,name="Input 4",subscribedDevice="",subscribedChannel="",status="NONE"}},
      txChannels={}},
    {id="mock-offline",name="Demo Offline",status={connectivity="ERROR",subscriptions="UNKNOWN"}}
  }
}

-- Extra receiver proves that scoped recall leaves other receivers alone.
Mock.devices[#Mock.devices+1]={
  id="mock-lobby",name="Demo Lobby",status={connectivity="OK",subscriptions="OK"},
  rxChannels={{index=1,name="Lobby input",subscribedDevice="Demo Mixer",
    subscribedChannel="Right",status="DYNAMIC"}},txChannels={}
}

function Model.clone(value)
  if type(value)~="table" then return value end
  local result={}
  for k,v in pairs(value) do result[k]=Model.clone(v) end
  return result
end

function Model.byId(devices)
  local map={}
  for _,d in ipairs(devices) do map[d.id]=d end
  return map
end

function Model.availableReceiver(d)
  return d and d.connectivity=="OK" and d.rxKnown and #d.rx>0
end

function Model.mockApply(raw, group)
  for _,d in ipairs(raw) do
    if d.id==group.deviceId then
      for _,change in ipairs(group.subscriptions) do
        for _,rx in ipairs(d.rxChannels or {}) do
          if rx.index==change.rxChannelIndex then
            rx.subscribedDevice=change.subscribedDevice
            rx.subscribedChannel=change.subscribedChannel
            rx.status=change.subscribedDevice=="" and "NONE" or "DYNAMIC"
          end
        end
      end
    end
  end
end
