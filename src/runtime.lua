-- Runtime-only code. The first release deliberately has no mutation requests.
if Controls then
  local json = require("rapidjson")
  local endpoint = "https://api.director.dante.cloud/graphql"
  local domainsQuery = [[query Sites { domains { id name } }]]
  local devicesQuery = [[query Devices($domainId: ID!) {
    domain(id: $domainId) {
      id name
      devices {
        id name
        status { connectivity subscriptions }
        rxChannels { id index name subscribedDevice subscribedChannel status }
        txChannels { id index name }
      }
    }
  }]]

  local mode, key = "none", nil
  local generation, pending = 0, false
  local sites, devices, inventory = {}, {}, {}
  local loadedSite, snapshot = nil, nil

  local function status(message) Controls.Status.String=message end
  local function setChoices(control,items,selection)
    control.Choices=items
    control.String=selection or ""
  end

  local function updateButtons()
    Controls.Connect.IsDisabled=pending
    Controls.Refresh.IsDisabled=pending or not sites[Controls.Site.String]
    Controls.Capture.IsDisabled=pending or loadedSite==nil
  end

  local function clearInventory()
    loadedSite=nil; devices={}; inventory={}; snapshot=nil
    setChoices(Controls.Device,{})
    setChoices(Controls.Channels,{})
    setChoices(Controls.CaptureRows,{})
    Controls.DeviceInfo.String=""
    Controls.CaptureInfo.String="No capture"
  end

  local function reset()
    generation=generation+1
    pending=false; key=nil; mode="none"; sites={}
    Controls.ApiKey.String=""
    setChoices(Controls.Site,{})
    clearInventory()
    updateButtons()
    status("Ready. Connect to Director or load mock data.")
  end

  local function showDevice()
    local d=devices[Controls.Device.String]
    if not d then
      setChoices(Controls.Channels,{})
      Controls.DeviceInfo.String=""
      return
    end
    Controls.DeviceInfo.String=string.format("%s | %d RX / %d TX | Connectivity: %s | Subscriptions: %s%s",
      d.name,#d.rx,#d.tx,d.connectivity,d.subscriptionStatus,d.rxKnown and "" or " | RX data unavailable")
    setChoices(Controls.Channels,Model.channelRows(d))
  end

  local function loadDevices(site, raw)
    if type(raw)~="table" then
      status("ERROR: Director did not return device data for this site.")
      updateButtons(); return
    end
    local choices
    choices,devices,inventory=Model.devices(raw)
    loadedSite=site
    setChoices(Controls.Device,choices,choices[1])
    showDevice()
    status(string.format("%s | %s | %d devices | Read-only",mode,site.name,#inventory))
    updateButtons()
  end

  local function request(query,variables,callback)
    if pending or mode~="Director" or not key then return end
    pending=true
    updateButtons()
    local serial=generation
    local payload={query=query}
    if variables then payload.variables=variables end
    local encoded=json.encode(payload)
    if type(encoded)~="string" then
      pending=false; updateButtons(); status("ERROR: Could not encode request."); return
    end
    local function completed(_,code,data,err)
      if serial~=generation then return end -- ignore old responses after reset
      pending=false
      if tonumber(code)~=200 then
        local detail="HTTP "..tostring(code or "unknown")
        if tonumber(code)==0 then detail="HTTPS connection failed (check DNS, network, TLS)" end
        if tonumber(code)==401 or tonumber(code)==403 then detail=detail.." (check API key and site permissions)" end
        status("ERROR: "..detail)
        updateButtons(); return
      end
      local ok,response=pcall(json.decode,data)
      if not ok or type(response)~="table" then
        status("ERROR: Invalid JSON response."); updateButtons(); return
      end
      if type(response.errors)=="table" and next(response.errors)~=nil then
        -- Do not expose untrusted server content or credentials in logs.
        status("ERROR: GraphQL rejected the query. Check the key/site and API schema.")
        updateButtons(); return
      end
      if type(response.data)~="table" then
        status("ERROR: No GraphQL data returned."); updateButtons(); return
      end
      callback(response.data)
      updateButtons()
    end
    local ok=pcall(HttpClient.Upload,{
      Url=endpoint,Method="POST",
      Headers={["Content-Type"]="application/json",["Authorization"]=key},
      Data=encoded,Timeout=20,EventHandler=completed
    })
    if not ok and serial==generation then
      pending=false; updateButtons(); status("ERROR: Could not start HTTPS request.")
    end
  end

  local function refresh()
    if pending then return end
    local site=sites[Controls.Site.String]
    if not site then status("Select a site first."); return end
    clearInventory()
    status("Reading devices in "..site.name.."...")
    if mode=="Mock" then
      loadDevices(site,site.id=="mock-home" and Mock.devices or {})
    elseif mode=="Director" then
      request(devicesQuery,{domainId=site.id},function(data)
        if type(data.domain)~="table" or data.domain.id~=site.id then
          status("ERROR: Requested site not returned."); return
        end
        loadDevices(site,data.domain.devices)
      end)
    end
  end

  local function loadSites(raw)
    if type(raw)~="table" then
      status("ERROR: Director did not return a site list."); return
    end
    local choices
    choices,sites=Model.sites(raw)
    setChoices(Controls.Site,choices,choices[1])
    if #choices==0 then
      status("Connected, but no sites are accessible to this API key.")
    else
      status(mode.." | "..#choices.." sites found. Select a site and refresh.")
      refresh()
    end
    updateButtons()
  end

  Controls.Connect.EventHandler=function()
    if pending then return end
    local value=Controls.ApiKey.String or ""
    value=value:match("^%s*(.-)%s*$")
    if value=="" then status("Enter a temporary Director API key."); return end
    reset()
    key=value; mode="Director"
    status("Connecting to Dante Director...")
    request(domainsQuery,nil,function(data) loadSites(data.domains) end)
  end

  Controls.Mock.EventHandler=function()
    reset()
    mode="Mock"
    loadSites(Mock.sites)
  end

  Controls.Reset.EventHandler=reset
  Controls.Refresh.EventHandler=refresh
  Controls.Site.EventHandler=function()
    if pending then
      -- Invalidate an in-flight query rather than displaying data from the wrong site.
      generation=generation+1; pending=false
    end
    clearInventory()
    updateButtons()
    if sites[Controls.Site.String] then refresh() else status("Select a known site.") end
  end
  Controls.Device.EventHandler=showDevice

  Controls.Capture.EventHandler=function()
    if pending or not loadedSite then return end
    local rows
    snapshot,rows=Model.capture(loadedSite,inventory,mode)
    setChoices(Controls.CaptureRows,rows)
    Controls.CaptureInfo.String=string.format("%d assigned / %d RX captured; %d unavailable. Session only.",
      snapshot.assigned,snapshot.channels,snapshot.unavailable)
  end

  reset()
end
