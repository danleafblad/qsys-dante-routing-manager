-- Run with Lua 5.3 or 5.4 from the repository root: lua tests/run.lua.
-- Fake Q-SYS host and codec exercise the built runtime, not actual Q-SYS/TLS.
local controls, definitions, pending, timers = {}, {}, {}, {}
local payloads, replies = {}, {}
local sequence=0
local function clone(v)
  if type(v)~="table" then return v end
  local out={}
  for k,val in pairs(v) do out[k]=clone(val) end
  return out
end
local function eq(actual,expected,msg)
  assert(actual==expected,(msg or "Mismatch").." expected "..tostring(expected).." got "..tostring(actual))
end
local function contains(s,needle)
  assert(type(s)=="string" and s:find(needle,1,true),tostring(s).." missing "..needle)
end
package.preload.rapidjson=function()
  return {
    encode=function(payload)
      sequence=sequence+1
      local token="encoded-"..sequence
      payloads[token]=clone(payload)
      return token
    end,
    decode=function(body)
      local data=replies[body] or payloads[body]
      if not data then error("invalid JSON fixture") end
      return clone(data)
    end
  }
end
HttpClient={Upload=function(args) pending[#pending+1]=args end}
Timer={CallAfter=function(fn,delay) timers[#timers+1]=fn end}
local function tick()
  local timer=table.remove(timers,1)
  assert(timer,"No pending timer")
  timer()
end

dofile("dist/Dante Routing Manager.qplug")
eq(PluginInfo.Version,"1.0.0.0")
for _,def in ipairs(GetControls({})) do
  assert(not definitions[def.Name],"Duplicate control")
  definitions[def.Name]=def
  controls[def.Name]={String="",Choices={},Boolean=false}
end
local visible={}
local receiverRows=0
for name in pairs(definitions) do if name:match("^ReceiverName%d+$") then receiverRows=receiverRows+1 end end
eq(receiverRows,19)
assert(not definitions.Mock and not definitions.MockAlternate)
for index,page in ipairs(GetPages({})) do
  local layout,graphics=GetControlLayout({page_index={Value=index}})
  assert(#graphics>0)
  assert(layout.ActiveMode)
  if index==3 then
    for i=1,8 do
      assert(layout["RecallSlot"..i] and layout["PreviewSlot"..i])
      eq(definitions["RecallSlot"..i].UserPin,true); eq(definitions["RecallSlot"..i].PinStyle,"Input")
      eq(definitions["RecallSlot"..i].ButtonType,"Trigger")
      eq(definitions["PreviewSlot"..i].UserPin,false)
    end
    eq(definitions.ActiveMode.UserPin,false)
  end
  if index==2 then
    assert(layout.Refresh and layout.ChannelSubscription1 and layout.ChannelStatus1)
    assert(not layout.ChannelNameRight1)
    for row=1,receiverRows do
      local name,source,state=layout["ChannelName"..row],layout["ChannelSubscription"..row],layout["ChannelStatus"..row]
      eq(name.Position[2],source.Position[2]); eq(source.Position[2],state.Position[2])
      assert(name.Position[1]+name.Size[1]<=source.Position[1])
      assert(source.Position[1]+source.Size[1]<=state.Position[1])
      assert(state.Position[2]+state.Size[2]<layout.PrevReceiverPage.Position[2])
    end
  end
  for name in pairs(layout) do assert(definitions[name],"Unknown control "..name); visible[name]=true end
end
for name in pairs(definitions) do assert(visible[name],"Missing control layout: "..name) end
local components=GetComponents({})
eq(#components,1); eq(components[1].Name,"SecretStorage")
eq(components[1].Type,"custom_controls")
eq(components[1].Properties.type_1,13); eq(components[1].Properties.count_1,1)
eq(definitions.RoutingReady.PinStyle,"Output"); eq(definitions.Busy.PinStyle,"Output")
eq(definitions.RoutingReady.UserPin,true); eq(definitions.StartupActive.UserPin,false)
SecretStorage={["text.1"]={String=""}}
Controls=controls
local function restart() dofile("dist/Dante Routing Manager.qplug") end
restart()
local function slotButton(prefix)
  return Controls[prefix..tonumber(Controls.PresetSlot.String:match("^%d+"))]
end
local function press(name)
  -- Compatibility aliases in the test harness: select the corresponding row.
  if name=="Preview" or name=="Apply" then
    name=(name=="Preview" and "PreviewSlot" or "RecallSlot")..tonumber(Controls.PresetSlot.String:match("^%d+"))
  end
  assert(Controls[name].EventHandler,name.." missing handler")
  Controls[name].EventHandler(Controls[name])
end
local function selectChoice(name,choice) Controls[name].String=choice; press(name) end
local function selectContains(name,fragment)
  for _,row in ipairs(Controls[name].Choices) do
    if row:find(fragment,1,true) then
      Controls[name].String=row
      if Controls[name].EventHandler then press(name) end
      return
    end
  end
  error("No choice containing "..fragment.." for "..name)
end
local function slot(n) selectChoice("PresetSlot",Controls.PresetSlot.Choices[n]) end
local function name(s) selectChoice("PresetName",s) end
local function receiverRow(fragment)
  for i=1,receiverRows do
    if Controls["ReceiverName"..i].String:find(fragment,1,true) then return i end
  end
  error("Receiver row not found: "..fragment)
end
local function toggle(fragment)
  local i=receiverRow(fragment)
  local c=Controls["IncludeReceiver"..i]
  c.Boolean=not c.Boolean; press("IncludeReceiver"..i)
end
local function expand(fragment)
  local row=receiverRow(fragment)
  press("ExpandReceiver"..row)
end
local function ensureExpanded(fragment)
  local row=receiverRow(fragment)
  if Controls["ExpandReceiver"..row].Legend~="▾" then expand(fragment) end
end
local function channelRow(fragment,index)
  ensureExpanded(fragment)
  local start=receiverRow(fragment)+1
  local prefix="RX "..index.." |"
  for i=start,receiverRows do
    if Controls["ReceiverName"..i].String~="" then break end
    if Controls["ChannelName"..i].String:sub(1,#prefix)==prefix then return i,"IncludeChannel" end
  end
  error("Channel not visible: "..fragment.." RX "..index)
end
local function setChannel(fragment,index,state)
  local i,kind=channelRow(fragment,index)
  local control=Controls[kind..i]
  if control.Boolean~=state then
    control.Boolean=state; press(kind..i)
  end
end
local function respond(code,reply)
  local request=table.remove(pending,1)
  assert(request,"No pending HTTP request")
  sequence=sequence+1
  local token="response-"..sequence
  if reply then replies[token]=reply end
  request.EventHandler(request,code,token,nil,{})
  return request
end
local function outgoing()
  assert(#pending>0,"No pending request")
  return payloads[pending[1].Data]
end
local function noHttp() eq(#pending,0,"Unexpected live HTTP request") end
local function arm() Controls.ActiveMode.Boolean=true; press("ActiveMode") end
local function disarm() Controls.ActiveMode.Boolean=false; press("ActiveMode") end

local Demo = {
  sites={{id="fixture-home",name="Home test site"},{id="fixture-empty",name="Spare empty test site"}},
  devices={
    {id="fixture-tx-1",name="Demo Mixer",status={connectivity="OK",subscriptions="OK"},
      rxChannels={},txChannels={{index=1,name="Left"},{index=2,name="Right"}}},
    {id="fixture-tx-2",name="Demo Playback",status={connectivity="OK",subscriptions="OK"},
      rxChannels={},txChannels={{index=1,name="Left"},{index=2,name="Right"}}},
    {id="fixture-rx-1",name="Demo Receiver",status={connectivity="OK",subscriptions="WARNING"},
      rxChannels={
        {index=1,name="Input 1",subscribedDevice="Demo Mixer",subscribedChannel="Left",status="DYNAMIC"},
        {index=2,name="Input 2",subscribedDevice="Demo Mixer",subscribedChannel="Right",status="STATIC"},
        {index=3,name="Input 3",subscribedDevice="Demo Playback",subscribedChannel="Left",status="UNRESOLVED"},
        {index=4,name="Input 4",subscribedDevice="",subscribedChannel="",status="NONE"}},
      txChannels={}},
    {id="fixture-offline",name="Demo Offline",status={connectivity="ERROR",subscriptions="UNKNOWN"}}
  }
}

-- Extra receiver proves that scoped recall leaves other receivers alone.
Demo.devices[#Demo.devices+1]={
  id="fixture-lobby",name="Demo Lobby",status={connectivity="OK",subscriptions="OK"},
  rxChannels={{index=1,name="Lobby input",subscribedDevice="Demo Mixer",
    subscribedChannel="Right",status="DYNAMIC"}},txChannels={}
}

local function demoApply(raw, group)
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

-- Simulate API responses, not a runtime bypass. Fixtures never enter the qplug.
local demoInventory
local function drainDemo()
  local steps=0
  while #pending>0 or #timers>0 do
    steps=steps+1; assert(steps<40,"Unexpected Director test loop")
    if #pending==0 then tick()
    else
      local request=outgoing()
      if request.query:find("query Sites",1,true) then
        respond(200,{data={domains=Demo.sites}})
      elseif request.query:find("query Devices",1,true) then
        local id=request.variables.domainId
        local site=id=="fixture-home" and Demo.sites[1] or Demo.sites[2]
        respond(200,{data={domain={id=site.id,name=site.name,devices=id=="fixture-home" and demoInventory or {}}}})
      elseif request.query:find("mutation SetRouting",1,true) then
        demoApply(demoInventory,request.variables.input)
        respond(200,{data={DeviceRxChannelsSubscriptionSet={ok=true}}})
      else error("Unexpected Director query") end
    end
  end
end
local function demoPress(name) press(name); drainDemo() end
local function demoConnect()
  demoInventory=clone(Demo.devices)
  Controls.ApiKey.String="fixture-key-not-real"
  demoPress("Connect")
end
local function demoAlternate()
  demoApply(demoInventory,{deviceId="fixture-rx-1",subscriptions={
    {rxChannelIndex=1,subscribedDevice="Demo Playback",subscribedChannel="Left"},
    {rxChannelIndex=2,subscribedDevice="Demo Playback",subscribedChannel="Right"},
    {rxChannelIndex=3,subscribedDevice="Demo Mixer",subscribedChannel="Left"},
    {rxChannelIndex=4,subscribedDevice="Demo Playback",subscribedChannel="Right"}}})
  demoApply(demoInventory,{deviceId="fixture-lobby",subscriptions={
    {rxChannelIndex=1,subscribedDevice="Demo Playback",subscribedChannel="Left"}}})
  demoPress("Refresh")
end
-- Test-only Director fixtures: capture and independent slot selection.
demoConnect()
noHttp()
eq(Controls.Site.String,"Home test site")
eq(#Controls.Device.Choices,5)
contains(Controls.ReceiverPage.String,"2 rows")
eq(receiverRow("Demo Receiver"),2)
expand("Demo Lobby")
eq(receiverRow("Demo Receiver"),3)
eq(Controls["IncludeChannel"..(receiverRow("Demo Lobby")+1)].Boolean,false)
eq(Controls["ChannelSubscription"..(receiverRow("Demo Lobby")+1)].String,"Right@Demo Mixer")
eq(Controls["ChannelStatus"..(receiverRow("Demo Lobby")+1)].String,"DYNAMIC")
expand("Demo Receiver")
eq(Controls["ExpandReceiver"..receiverRow("Demo Lobby")].Legend,"▾")
eq(Controls["ExpandReceiver"..receiverRow("Demo Receiver")].Legend,"▾")
toggle("Demo Receiver")
eq(Controls["ExpandReceiver"..receiverRow("Demo Receiver")].Legend,"▾")
eq(Controls["IncludeChannel"..(receiverRow("Demo Receiver")+1)].Boolean,true)
toggle("Demo Receiver")
expand("Demo Receiver")
expand("Demo Lobby")
eq(receiverRow("Demo Receiver"),2)
eq(Controls.Capture.IsDisabled,true)
name("Auditorium")
toggle("Demo Receiver")
contains(Controls.PresetInfo.String,"1 selected")
demoPress("Capture")
contains(Controls.CaptureInfo.String,"3 assigned / 4 RX saved")
contains(Controls.CaptureRows.Choices[4],"(clear)")
local store1=Controls.PresetData1.String

slot(2)
name("Lobby only")
toggle("Demo Lobby")
demoPress("Capture")
contains(Controls.CaptureInfo.String,"1 assigned / 1 RX saved")
contains(Controls.CaptureRows.Choices[1],"Demo Lobby")
eq(Controls.PresetData1.String,store1)

-- Simulate both receivers changing. First recall must not affect second receiver.
demoAlternate()
slot(1)
arm()
demoPress("Preview")
contains(Controls.PreviewInfo.String,"4 change(s) across 1 receiver(s)")
eq(#Controls.PreviewRows.Choices,4)
demoPress("Apply")
contains(Controls.ResultInfo.String,"4 / 4 captured RX verified")
noHttp()
selectChoice("Device","Demo Lobby")
contains(Controls.Channels.Choices[1],"Demo Playback / Left")
-- Preview a different slot without changing the editor, then recall it.
demoPress("PreviewSlot2")
contains(Controls.PreviewInfo.String,"Slot 02")
contains(Controls.PreviewInfo.String,"1 change(s) across 1 receiver(s)")
eq(Controls.PresetName.String,"Auditorium")
disarm(); press("RecallSlot2"); noHttp()
contains(Controls.Status.String,"Read Only")
arm(); demoPress("RecallSlot2")
contains(Controls.ResultInfo.String,"1 / 1 captured RX verified")
selectChoice("Device","Demo Lobby")
contains(Controls.Channels.Choices[1],"Demo Mixer / Right")
noHttp()

-- Changing selection invalidates its capture but not the other preset.
slot(1)
local store2=Controls.PresetData2.String
toggle("Demo Lobby")
contains(Controls.PresetInfo.String,"2 selected")
eq(slotButton("PreviewSlot").IsDisabled,true)
contains(Controls.CaptureInfo.String,"Not captured")
eq(Controls.PresetData2.String,store2)
demoPress("Capture")
contains(Controls.CaptureInfo.String,"4 assigned / 5 RX saved")
press("Reset")
eq(Controls.ApiKey.String,"")
contains(Controls.PresetSlot.Choices[2],"Lobby only")
restart()
demoConnect()
slot(2)
contains(Controls.CaptureInfo.String,"1 assigned / 1 RX saved")
eq(Controls["IncludeReceiver"..receiverRow("Demo Lobby")].Boolean,true)
selectChoice("Site","Spare empty test site"); drainDemo()
eq(slotButton("PreviewSlot").IsDisabled,true)
eq(Controls.Capture.IsDisabled,true)
selectChoice("Site","Home test site"); drainDemo()
eq(slotButton("PreviewSlot").IsDisabled,false)

-- Parent checkbox selects all. Expand and uncheck individual RX.
slot(5); name("Only RX 1 and 4")
toggle("Demo Receiver")
local demoRow=receiverRow("Demo Receiver")
eq(Controls["ReceiverSummary"..demoRow].String,"4 / 4 RX")
eq(Controls["IncludeReceiver"..demoRow].Legend,"✓")
ensureExpanded("Demo Receiver")
eq((channelRow("Demo Receiver",1)),demoRow+1)
local row2=channelRow("Demo Receiver",2)
local row3=channelRow("Demo Receiver",3)
local row4,kind4=channelRow("Demo Receiver",4)
eq(row2,demoRow+2); eq(row3,demoRow+3); eq(row4,demoRow+4)
eq(Controls["ChannelSubscription"..(demoRow+1)].String,"Left@Demo Mixer")
eq(Controls["ChannelSubscription"..row3].String,"Left@Demo Playback")
eq(Controls["ChannelStatus"..row3].String,"UNRESOLVED")
eq(Controls["ChannelSubscription"..row4].String,"Unassigned")
eq(Controls["ChannelStatus"..row4].String,"NONE")
local scopeBeforeRefresh=Controls.PresetData5.String
demoPress("Refresh")
eq(Controls["ExpandReceiver"..demoRow].Legend,"▾")
eq(Controls.PresetData5.String,scopeBeforeRefresh)
eq(Controls[kind4..row4].Boolean,true)
setChannel("Demo Receiver",2,false)
setChannel("Demo Receiver",3,false)
eq(Controls["ReceiverSummary"..demoRow].String,"2 / 4 RX")
eq(Controls["IncludeReceiver"..demoRow].Legend,"−")
eq(Controls.Capture.IsDisabled,false)
-- Collapse does not change the selection.
expand("Demo Receiver")
eq(Controls["ExpandReceiver"..demoRow].Legend,"▸")
eq(Controls["ReceiverSummary"..demoRow].String,"2 / 4 RX")
demoPress("Capture")
contains(Controls.CaptureInfo.String,"1 assigned / 2 RX saved")
contains(Controls.CaptureRows.Choices[2],"RX 4")
ensureExpanded("Demo Receiver")
demoAlternate()
arm()
eq(Controls["ExpandReceiver"..demoRow].Legend,"▾")
eq(Controls["ChannelSubscription"..(demoRow+1)].String,"Left@Demo Playback")
eq(Controls["ChannelSubscription"..row4].String,"Right@Demo Playback")
demoPress("Preview")
contains(Controls.PreviewInfo.String,"2 change(s) across 1 receiver(s)")
demoPress("Apply")
contains(Controls.ResultInfo.String,"2 / 2 captured RX verified")
eq(Controls["ChannelSubscription"..row4].String,"Unassigned")
eq(Controls["ChannelSubscription"..row2].String,"Right@Demo Playback")
selectChoice("Device","Demo Receiver")
contains(Controls.Channels.Choices[1],"Demo Mixer / Left")
contains(Controls.Channels.Choices[2],"Demo Playback / Right")
contains(Controls.Channels.Choices[3],"Demo Mixer / Left")
contains(Controls.Channels.Choices[4],"(unassigned)")
noHttp()

-- A v0.2 all-RX capture is readable in the new storage model without erasing it.
local old=clone(payloads[Controls.PresetData2.String])
old.schemaVersion=2; old.channelScopes=nil; old.name="Migrated Lobby"
Controls.PresetData8.String=require("rapidjson").encode(old)
restart(); demoConnect(); slot(8)
contains(Controls.PresetName.String,"Migrated Lobby")
contains(Controls.CaptureInfo.String,"1 assigned / 1 RX saved")
eq(Controls["ReceiverSummary"..receiverRow("Demo Lobby")].String,"1 / 1 RX")
slot(5)
eq(Controls["ReceiverSummary"..receiverRow("Demo Receiver")].String,"2 / 4 RX")
contains(Controls.CaptureInfo.String,"1 assigned / 2 RX saved")

-- A prior test-mode preset must remain blocked and not silently become live.
local legacy=clone(payloads[Controls.PresetData8.String])
legacy.mode="Mock"
local legacyRaw=require("rapidjson").encode(legacy)
Controls.PresetData8.String=legacyRaw
restart(); demoConnect(); slot(8)
contains(Controls.PresetInfo.String,"Legacy test preset")
eq(Controls.RecallSlot8.IsDisabled,true)
arm(); press("RecallSlot8"); noHttp()
eq(Controls.PresetData8.String,legacyRaw)
press("ClearSlot")
eq(Controls.PresetName.String,"Preset 8")
eq(Controls.RecallSlot8.IsDisabled,true)
press("Reset")

-- Live data fixtures. The selected receiver has two channels, one explicitly unassigned.
local function liveDevices(a,b,lobby)
  return {
    {id="tx-a",name="Source A",status={connectivity="OK",subscriptions="OK"},rxChannels={},txChannels={{index=1,name="L"}}},
    {id="tx-b",name="Source B",status={connectivity="OK",subscriptions="OK"},rxChannels={},txChannels={{index=1,name="L"}}},
    {id="rx",name="House Receiver",status={connectivity="OK",subscriptions="OK"},rxChannels={
      {index=1,name="Input",subscribedDevice=a,subscribedChannel=a~="" and "L" or "",status=a~="" and "DYNAMIC" or "NONE"},
      {index=2,name="Input 2",subscribedDevice=b,subscribedChannel=b~="" and "L" or "",status=b~="" and "DYNAMIC" or "NONE"}},txChannels={}},
    {id="lobby",name="Lobby Receiver",status={connectivity="OK",subscriptions="OK"},rxChannels={
      {index=1,name="Lobby",subscribedDevice=lobby,subscribedChannel="L",status="DYNAMIC"}},txChannels={}}
  }
end
local function deviceReply(a,b,lobby,modify)
  local raw=liveDevices(a,b,lobby)
  if modify then modify(raw) end
  respond(200,{data={domain={id="site-1",name="Lab",devices=raw}}})
end
Controls.ApiKey.String="test-key-not-real"
press("Connect")
eq(Controls.ApiKey.String,"")
eq(pending[1].Headers.Authorization,"test-key-not-real")
eq(pending[1].Url,"https://api.director.dante.cloud/graphql")
contains(outgoing().query,"query Sites")
respond(200,{data={domains={{id="site-1",name="Lab"}}}})
eq(outgoing().variables.domainId,"site-1")
deviceReply("Source A","","Source A")
slot(3); name("Live house")
toggle("House Receiver")
press("Capture")
contains(outgoing().query,"query Devices")
deviceReply("Source A","","Source A")
contains(Controls.CaptureInfo.String,"1 assigned / 2 RX saved")

-- Preview reads only; cannot apply a live change without arm.
press("Preview")
deviceReply("Source B","Source B","Source B")
contains(Controls.PreviewInfo.String,"2 change(s) across 1 receiver(s)")
eq(slotButton("RecallSlot").IsDisabled,true)
press("Apply")
noHttp()
arm()
press("Apply")
contains(outgoing().query,"query Devices")
-- Recheck changed since preview: no mutation.
deviceReply("Source A","Source B","Source B")
noHttp()
contains(Controls.Status.String,"no writes made")

-- Apply exactly two changed RX on selected receiver; no lobby writes.
press("Preview")
deviceReply("Source B","Source B","Source B")
arm(); press("Apply")
deviceReply("Source B","Source B","Source B")
local mutation=outgoing()
contains(mutation.query,"mutation SetRouting")
local input=mutation.variables.input
eq(input.deviceId,"rx")
eq(#input.subscriptions,2)
eq(input.subscriptions[1].subscribedDevice,"Source A")
eq(input.subscriptions[2].subscribedDevice,"")
eq(input.subscriptions[2].subscribedChannel,"")
respond(200,{data={DeviceRxChannelsSubscriptionSet={ok=true}}})
tick()
contains(outgoing().query,"query Devices")
-- First readback hasn't converged, second verifies.
deviceReply("Source A","Source B","Source B")
tick()
deviceReply("Source A","","Source B")
contains(Controls.ResultInfo.String,"2 / 2 captured RX verified")
contains(Controls.Status.String,"Recall verified")
eq(Controls.ActiveMode.Boolean,true)
disarm()
noHttp()

-- Preflight blocks missing TX or changed receiver topology.
press("Preview")
deviceReply("Source B","Source B","Source B",function(raw) raw[1].status.connectivity="ERROR" end)
contains(Controls.PreviewInfo.String,"transmitter unavailable")
eq(slotButton("RecallSlot").IsDisabled,true)
noHttp()
press("Preview")
deviceReply("Source B","Source B","Source B",function(raw) raw[3].rxChannels[1].name="Changed" end)
contains(Controls.PreviewInfo.String,"RX identity changed")
eq(slotButton("RecallSlot").IsDisabled,true)

-- Include-all preset, failure on first receiver stops all remaining writes.
slot(4); name("All available")
press("IncludeAll")
contains(Controls.PresetInfo.String,"2 selected")
press("Capture"); deviceReply("Source A","","Source A")
press("Preview"); deviceReply("Source B","Source B","Source B")
arm(); press("Apply"); deviceReply("Source B","Source B","Source B")
contains(outgoing().query,"mutation")
eq(outgoing().variables.input.deviceId,"lobby")
respond(200,{errors={{message="simulated write failure"}}})
for i=1,4 do
  tick()
  contains(outgoing().query,"query Devices")
  deviceReply("Source B","Source B","Source B")
end
noHttp()
contains(Controls.ResultInfo.String,"write error")
contains(Controls.Status.String,"Incomplete recall")

-- Real request shape with only one channel selected; unrelated RX metadata
-- can change while the preview is open without writing that channel.
slot(6); name("Selective live")
-- Expand an unchecked device and select just one channel.
ensureExpanded("House Receiver")
setChannel("House Receiver",1,true)
eq(Controls["ReceiverSummary"..receiverRow("House Receiver")].String,"1 / 2 RX")
eq(Controls["IncludeReceiver"..receiverRow("House Receiver")].Legend,"−")
press("Capture")
deviceReply("Source A","","Source A")
contains(Controls.CaptureInfo.String,"1 assigned / 1 RX saved")
press("Preview")
deviceReply("Source B","Source B","Source B")
contains(Controls.PreviewInfo.String,"1 change(s)")
arm(); press("Apply")
deviceReply("Source B","","Source B")
eq(outgoing().variables.input.deviceId,"rx")
eq(#outgoing().variables.input.subscriptions,1)
eq(outgoing().variables.input.subscriptions[1].rxChannelIndex,1)
respond(200,{data={DeviceRxChannelsSubscriptionSet={ok=true}}})
tick(); deviceReply("Source A","Source B","Source B")
contains(Controls.ResultInfo.String,"1 / 1 captured RX verified")
noHttp()

-- Pagination: more receivers than render slots. Page 2 maps to its own device.
press("Refresh")
deviceReply("Source A","Source B","Source B",function(raw)
  for i=1,10 do
    local rx={}
    for j=1,(i==10 and 24 or 1) do rx[#rx+1]={index=j,name="Input "..j,status="NONE"} end
    if i==10 then
      rx[1].status="UNKNOWN"
      rx[2].subscribedDevice="Source A"; rx[2].status="DYNAMIC"
      rx[3].subscribedDevice="Source A"; rx[3].subscribedChannel="L"
    end
    raw[#raw+1]={id="extra-"..i,name=string.format("ZZ Extra %02d",i),status={connectivity="OK"},
      rxChannels=rx,txChannels={}}
  end
end)
slot(7)
if Controls["ExpandReceiver"..receiverRow("House Receiver")].Legend=="▾" then expand("House Receiver") end
contains(Controls.ReceiverPage.String,"12 rows")
eq(Controls.NextReceiverPage.IsDisabled,true)
toggle("ZZ Extra 10")
contains(Controls.PresetInfo.String,"1 selected")
local stored=payloads[Controls.PresetData7.String]
eq(stored.selection[1],"extra-10")
ensureExpanded("ZZ Extra 10")
local first=channelRow("ZZ Extra 10",1)
eq(Controls["ChannelSubscription"..first].String,"Unknown assignment")
eq(Controls["ChannelStatus"..first].String,"UNKNOWN")
eq(Controls["ChannelStatus"..(first+1)].String,"INCOMPLETE")
eq(Controls["ChannelStatus"..(first+2)].String,"CONFLICT")
contains(Controls.ReceiverPage.String,"36 rows")
press("NextReceiverPage")
eq(receiverRow("ZZ Extra 10"),1)
eq(Controls["ExpandReceiver1"].Legend,"▾")
setChannel("ZZ Extra 10",24,false)
eq(Controls["ReceiverSummary1"].String,"23 / 24 RX")
eq(#payloads[Controls.PresetData7.String].channelScopes["extra-10"],23)
toggle("ZZ Extra 10")
eq(Controls["ReceiverSummary1"].String,"24 / 24 RX")
eq(Controls["ExpandReceiver1"].Legend,"▾")
eq(payloads[Controls.PresetData7.String].channelScopes["extra-10"],nil)
toggle("ZZ Extra 10")
eq(Controls["ReceiverSummary1"].String,"0 / 24 RX")
eq(Controls.Capture.IsDisabled,true)
press("PrevReceiverPage"); contains(Controls.ReceiverPage.String,"1–19")
setChannel("ZZ Extra 10",1,true)
eq(Controls["ReceiverSummary"..receiverRow("ZZ Extra 10")].String,"1 / 24 RX")
setChannel("ZZ Extra 10",1,false)
eq(Controls.Capture.IsDisabled,true)
press("ScrollDown"); contains(Controls.ReceiverPage.String,"2–")
press("ScrollUp"); contains(Controls.ReceiverPage.String,"1–")
-- Direct pin trigger with no preview, independent of selected editor slot.
disarm(); press("RecallSlot6"); noHttp()
contains(Controls.Status.String,"Read Only")
arm(); press("RecallSlot6")
contains(outgoing().query,"query Devices")
-- Turning Read Only on during the preflight blocks all writes.
disarm(); deviceReply("Source B","Source B","Source B"); noHttp()
contains(Controls.Status.String,"no writes made")
arm(); press("RecallSlot6"); deviceReply("Source B","Source B","Source B")
eq(outgoing().variables.input.deviceId,"rx")
eq(#outgoing().variables.input.subscriptions,1)
eq(outgoing().variables.input.subscriptions[1].rxChannelIndex,1)
respond(200,{data={DeviceRxChannelsSubscriptionSet={ok=true}}})
tick(); deviceReply("Source A","Source B","Source B")
contains(Controls.ResultInfo.String,"1 / 1 captured RX verified")
eq(Controls.PresetName.String,"Preset 7")
noHttp()
-- Disarm while a multi-device write is in flight: the next write MUST NOT dispatch.
arm(); press("RecallSlot4"); deviceReply("Source B","Source B","Source B")
eq(outgoing().variables.input.deviceId,"lobby")
disarm(); respond(200,{data={DeviceRxChannelsSubscriptionSet={ok=true}}})
for i=1,4 do
  tick(); contains(outgoing().query,"query Devices")
  deviceReply("Source B","Source B","Source A")
end
noHttp()
contains(Controls.ResultInfo.String,"remaining writes stopped")
eq(Controls.ActiveMode.Boolean,false)
press("Reset")
eq(Controls.ApiKey.String,"")
eq(#Controls.Site.Choices,0)
Controls.ApiKey.String="bad-key"
press("Connect"); respond(401,nil)
contains(Controls.Status.String,"401")
Controls.ApiKey.String="bad-key"
press("Connect"); respond(200,nil)
contains(Controls.Status.String,"Invalid JSON")
Controls.ApiKey.String="bad-key"
press("Connect"); respond(0,nil)
contains(Controls.Status.String,"HTTPS connection failed")
-- Persistent startup connection: opt-in, exact site ID, read-only by default.
local function sitesReply()
  respond(200,{data={domains={{id="other-site",name="A different site"},{id="site-1",name="Lab"}}}})
end
Controls.ApiKey.String="persistent-test-key-not-real"
press("Connect"); sitesReply()
eq(outgoing().variables.domainId,"other-site")
respond(200,{data={domain={id="other-site",name="A different site",devices={}}}})
selectChoice("Site","Lab"); deviceReply("Source A","","Source A")
eq(Controls.SaveStartup.IsDisabled,false)
press("SaveStartup")
local saved=payloads[SecretStorage["text.1"].String]
eq(saved.siteId,"site-1"); eq(saved.apiKey,"persistent-test-key-not-real")
eq(saved.startActive,false)
eq(Controls.ApiKey.String,"")
contains(Controls.StartupInfo.String,"Lab")
assert(not Controls.StartupInfo.String:find(saved.apiKey,1,true))
eq(Controls.RoutingReady.Boolean,false)

-- Reboot restores saved key and site, but not live Active unless configured.
restart(); noHttp()
eq(Controls.ActiveMode.Boolean,false)
eq(Controls.RoutingReady.Boolean,false)
press("RecallSlot6"); noHttp()
tick(); eq(pending[1].Headers.Authorization,saved.apiKey)
eq(Controls.Busy.Boolean,true); eq(Controls.RoutingReady.Boolean,false)
sitesReply(); eq(outgoing().variables.domainId,"site-1")
deviceReply("Source A","","Source A")
eq(Controls.Site.String,"Lab")
eq(Controls.ActiveMode.Boolean,false); eq(Controls.RoutingReady.Boolean,false)
press("RecallSlot6"); noHttp()
Controls.StartupActive.Boolean=true; press("StartupActive")
eq(payloads[SecretStorage["text.1"].String].startActive,true)
eq(Controls.ActiveMode.Boolean,false) -- startup preference does not unlock current session

-- Boot Active only after a successful exact-site inventory read.
restart()
eq(Controls.ActiveMode.Boolean,false)
tick(); eq(Controls.Busy.Boolean,true)
respond(0,nil); noHttp()
eq(Controls.Busy.Boolean,false); eq(Controls.RoutingReady.Boolean,false)
contains(Controls.Status.String,"retry in 5s")
press("RecallSlot6"); noHttp()
tick(); sitesReply(); eq(outgoing().variables.domainId,"site-1")
eq(Controls.RoutingReady.Boolean,false)
respond(503,nil); noHttp()
contains(Controls.Status.String,"retry in 15s")
tick(); sitesReply(); deviceReply("Source B","Source B","Source B")
eq(Controls.ActiveMode.Boolean,true); eq(Controls.RoutingReady.Boolean,true)
eq(Controls.Busy.Boolean,false); noHttp()
-- No automatic recall at startup. External pin works on the saved site.
press("RecallSlot6")
eq(Controls.Busy.Boolean,true); eq(Controls.RoutingReady.Boolean,true)
deviceReply("Source B","Source B","Source B")
eq(outgoing().variables.input.deviceId,"rx")
eq(#outgoing().variables.input.subscriptions,1)
respond(200,{data={DeviceRxChannelsSubscriptionSet={ok=true}}})
tick(); deviceReply("Source A","Source B","Source B")
contains(Controls.ResultInfo.String,"1 / 1 captured RX verified")
eq(Controls.RoutingReady.Boolean,true); eq(Controls.Busy.Boolean,false)
disarm()
eq(Controls.RoutingReady.Boolean,false)
eq(payloads[SecretStorage["text.1"].String].startActive,true)

-- Missing or unauthorized saved site fails closed, never uses another site.
restart(); tick()
respond(200,{data={domains={{id="other-site",name="A different site"}}}})
noHttp(); eq(#timers,0)
contains(Controls.Status.String,"Saved site not accessible")
eq(Controls.RoutingReady.Boolean,false)
eq(Controls.ActiveMode.Boolean,false)
press("ReconnectSaved"); respond(401,nil)
noHttp(); eq(#timers,0); contains(Controls.Status.String,"401")
eq(Controls.ActiveMode.Boolean,false)
-- Disconnect cancels retries, preserving the startup configuration.
press("ReconnectSaved"); respond(0,nil); eq(#timers,1)
press("Reset"); tick(); noHttp()
assert(SecretStorage["text.1"].String~="")
-- Forget clears saved credential, disables auto-connect, and disconnects.
press("ForgetStartup"); eq(SecretStorage["text.1"].String,"")
eq(Controls.RoutingReady.Boolean,false)
restart(); noHttp(); eq(#timers,0)
eq(Controls.StartupActive.IsDisabled,true)
-- Malformed storage must never start a connection or activate routing.
SecretStorage["text.1"].String="corrupt-fixture"
restart(); noHttp(); eq(#timers,0)
contains(Controls.StartupInfo.String,"invalid")
eq(Controls.ActiveMode.Boolean,false)
press("ForgetStartup")
eq(SecretStorage["text.1"].String,"")
print("PASS: persistent secret storage, exact-site boot, Read Only/Active startup, retry and fail-closed behavior, ready/busy outputs, external recall, prior routing safeguards")
