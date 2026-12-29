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
eq(PluginInfo.Version,"0.2.0.0")
for _,def in ipairs(GetControls({})) do
  assert(not definitions[def.Name],"Duplicate control")
  definitions[def.Name]=def
  controls[def.Name]={String="",Choices={},Boolean=false}
end
local visible={}
for index,page in ipairs(GetPages({})) do
  local layout,graphics=GetControlLayout({page_index={Value=index}})
  assert(#graphics>0)
  for name in pairs(layout) do assert(definitions[name],"Unknown control "..name); visible[name]=true end
end
for name in pairs(definitions) do assert(visible[name],"Missing control layout: "..name) end
Controls=controls
local function restart() dofile("dist/Dante Routing Manager.qplug") end
restart()
local function press(name)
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
local function toggle(fragment) selectContains("Receivers",fragment); press("ToggleReceiver") end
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
local function arm() Controls.ArmLive.Boolean=true; press("ArmLive") end

-- Mock capture and independent slot selection.
press("Mock")
noHttp()
eq(Controls.Site.String,"Home test site")
eq(#Controls.Device.Choices,5)
eq(#Controls.Receivers.Choices,2)
eq(Controls.Capture.IsDisabled,true)
name("Auditorium")
toggle("Demo Receiver")
contains(Controls.PresetInfo.String,"1 selected")
press("Capture")
contains(Controls.CaptureInfo.String,"3 assigned / 4 RX saved")
contains(Controls.CaptureRows.Choices[4],"(clear)")
local store1=Controls.PresetData1.String

slot(2)
name("Lobby only")
toggle("Demo Lobby")
press("Capture")
contains(Controls.CaptureInfo.String,"1 assigned / 1 RX saved")
contains(Controls.CaptureRows.Choices[1],"Demo Lobby")
eq(Controls.PresetData1.String,store1)

-- Simulate both receivers changing. First recall must not affect second receiver.
press("MockAlternate")
slot(1)
press("Preview")
contains(Controls.PreviewInfo.String,"4 change(s) across 1 receiver(s)")
eq(#Controls.PreviewRows.Choices,4)
press("Apply")
contains(Controls.ResultInfo.String,"4 / 4 captured RX verified")
noHttp()
selectChoice("Device","Demo Lobby")
contains(Controls.Channels.Choices[1],"Demo Playback / Left")
slot(2)
press("Preview")
contains(Controls.PreviewInfo.String,"1 change(s) across 1 receiver(s)")
press("Apply")
contains(Controls.ResultInfo.String,"1 / 1 captured RX verified")
selectChoice("Device","Demo Lobby")
contains(Controls.Channels.Choices[1],"Demo Mixer / Right")
noHttp()

-- Changing selection invalidates its capture but not the other preset.
slot(1)
local store2=Controls.PresetData2.String
toggle("Demo Lobby")
contains(Controls.PresetInfo.String,"2 selected")
eq(Controls.Preview.IsDisabled,true)
contains(Controls.CaptureInfo.String,"Not captured")
eq(Controls.PresetData2.String,store2)
press("Capture")
contains(Controls.CaptureInfo.String,"4 assigned / 5 RX saved")
press("Reset")
eq(Controls.ApiKey.String,"")
contains(Controls.PresetSlot.Choices[2],"Lobby only")
restart()
press("Mock")
slot(2)
contains(Controls.CaptureInfo.String,"1 assigned / 1 RX saved")
contains(Controls.Receivers.Choices[1],"[x] Demo Lobby")
selectChoice("Site","Spare empty test site")
eq(Controls.Preview.IsDisabled,true)
eq(Controls.Capture.IsDisabled,true)
selectChoice("Site","Home test site")
eq(Controls.Preview.IsDisabled,false)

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
eq(Controls.Apply.IsDisabled,true)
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
eq(Controls.ArmLive.Boolean,false)
noHttp()

-- Preflight blocks missing TX or changed receiver topology.
press("Preview")
deviceReply("Source B","Source B","Source B",function(raw) raw[1].status.connectivity="ERROR" end)
contains(Controls.PreviewInfo.String,"transmitter unavailable")
eq(Controls.Apply.IsDisabled,true)
noHttp()
press("Preview")
deviceReply("Source B","Source B","Source B",function(raw) raw[3].rxChannels[1].name="Changed" end)
contains(Controls.PreviewInfo.String,"RX identity changed")
eq(Controls.Apply.IsDisabled,true)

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
print("PASS: persistent per-slot scope, mock isolated recall, live preview/arm/recheck, explicit clearing, verified readback, partial failure, errors")
