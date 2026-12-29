-- Run with Lua 5.3 or 5.4 from the repository root: lua tests/run.lua
-- A fake Q-SYS host and fake JSON codec exercise the actual packaged runtime.
local definitions, controls, pending = {}, {}, {}
local payloads, replies = {}, {}
local encodedCount = 0
local function eq(actual,expected,message)
  assert(actual==expected,(message or "Mismatch").." expected "..tostring(expected).." got "..tostring(actual))
end
local function checkContains(s,needle) assert(type(s)=="string" and s:find(needle,1,true),tostring(s).." missing "..needle) end
package.preload.rapidjson = function()
  return {
    encode=function(payload)
      encodedCount=encodedCount+1
      local token="request-"..encodedCount
      payloads[token]=payload
      return token
    end,
    decode=function(body)
      if not replies[body] then error("invalid JSON fixture") end
      return replies[body]
    end
  }
end
HttpClient = {Upload=function(args) pending[#pending+1]=args end}
-- Designer evaluates design-time functions without runtime Controls.
dofile("dist/Dante Routing Manager.qplug")
assert(PluginInfo.Version=="0.1.0.0")
for _,def in ipairs(GetControls({})) do
  assert(not definitions[def.Name],"Duplicate control")
  definitions[def.Name]=def
  controls[def.Name]={String="",Choices={}}
end
local layout,graphics=GetControlLayout({})
for name in pairs(definitions) do assert(layout[name],"Missing layout for "..name) end
for name in pairs(layout) do assert(definitions[name],"Unknown control in layout "..name) end
assert(#graphics>0)
Controls=controls
dofile("dist/Dante Routing Manager.qplug")
local function press(name) assert(Controls[name].EventHandler); Controls[name].EventHandler(Controls[name]) end
local function selectChoice(name,choice) Controls[name].String=choice; press(name) end
local function respond(code,body,reply)
  local request=table.remove(pending,1)
  assert(request,"No pending request")
  if reply then replies[body]=reply end
  request.EventHandler(request,code,body,nil,{})
  return request
end

-- Mock mode never touches the network.
press("Mock")
eq(#pending,0)
eq(Controls.Site.String,"Home test site")
eq(#Controls.Device.Choices,4)
selectChoice("Device","Demo Receiver")
eq(#Controls.Channels.Choices,4)
checkContains(Controls.Channels.Choices[1],"Demo Mixer / Left")
checkContains(Controls.Channels.Choices[4],"(unassigned)")
press("Capture")
eq(#Controls.CaptureRows.Choices,4)
checkContains(Controls.CaptureInfo.String,"3 assigned / 4 RX captured; 1 unavailable")
selectChoice("Site","Spare empty test site")
eq(#Controls.Device.Choices,0)
press("Capture")
checkContains(Controls.CaptureInfo.String,"0 assigned / 0 RX captured")
press("Reset")
eq(Controls.ApiKey.String,"")
eq(#Controls.Site.Choices,0)
eq(Controls.Capture.IsDisabled,true)

-- Live mode authenticates, discovers sites, automatically reads first site.
Controls.ApiKey.String="test-key-not-real"
press("Connect")
eq(Controls.ApiKey.String,"")
eq(#pending,1)
local req=pending[1]
eq(req.Headers.Authorization,"test-key-not-real")
eq(req.Url,"https://api.director.dante.cloud/graphql")
eq(req.Method,"POST")
checkContains(payloads[req.Data].query,"domains")
respond(200,"sites",{data={domains={{id="site-1",name="Lab"},{id="site-2",name="Lab"}}}})
eq(#Controls.Site.Choices,2)
eq(#pending,1)
req=pending[1]
eq(payloads[req.Data].variables.domainId,"site-1")
checkContains(payloads[req.Data].query,"rxChannels")
respond(200,"devices",{data={domain={id="site-1",name="Lab",devices={
  {id="rx",name="Receiver",status={connectivity="OK",subscriptions="OK"},
   rxChannels={{index=2,name="Second",status="NONE"},{index=1,name="First",subscribedDevice="Source",subscribedChannel="L",status="DYNAMIC"}},
   txChannels={}}
}}}})
eq(#Controls.Device.Choices,1)
checkContains(Controls.Channels.Choices[1],"RX 1")
press("Capture")
checkContains(Controls.CaptureInfo.String,"1 assigned / 2 RX captured; 0 unavailable")

-- Refresh invalidates old inventory; a 200 with GraphQL errors is a failure.
press("Refresh")
respond(200,"graph-error",{errors={{message="server error"}}})
checkContains(Controls.Status.String,"GraphQL rejected")
eq(Controls.Capture.IsDisabled,true)

-- Race: switch site while request pending; ignore stale callback.
press("Refresh")
selectChoice("Site","Lab [site-2]")
eq(#pending,2)
respond(200,"stale",{data={domain={id="site-1",devices={}}}})
eq(Controls.Capture.IsDisabled,true)
respond(200,"fresh",{data={domain={id="site-2",devices={}}}})
checkContains(Controls.Status.String,"0 devices")
eq(Controls.Capture.IsDisabled,false)

-- Reset invalidates in-flight callbacks and clears secrets.
press("Refresh")
press("Reset")
respond(200,"after-reset",{data={domain={id="site-2",devices={}}}})
checkContains(Controls.Status.String,"Ready")
eq(#Controls.Site.Choices,0)
Controls.ApiKey.String="bad-test-key"
press("Connect")
respond(401,"unauthorized")
checkContains(Controls.Status.String,"401")
eq(Controls.Connect.IsDisabled,false)
Controls.ApiKey.String="bad-test-key"
press("Connect")
respond(200,"not-json")
checkContains(Controls.Status.String,"Invalid JSON")
Controls.ApiKey.String="bad-test-key"
press("Connect")
respond(0,"network-failure")
checkContains(Controls.Status.String,"HTTPS connection failed")
for _,payload in pairs(payloads) do
  assert(payload.query:match("^query"),"All requests must be read-only GraphQL queries")
end
print("PASS: design-time controls, mock capture, live request shape, API errors, reset and stale response handling")
