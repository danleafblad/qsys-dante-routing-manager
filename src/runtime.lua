-- Every recall requires Active mode, fresh preflight and a captured preset.
if Controls then
  local json=require("rapidjson")
  local endpoint="https://api.director.dante.cloud/graphql"
  local domainsQuery=[[query Sites { domains { id name } }]]
  local devicesQuery=[[query Devices($domainId: ID!) {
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
  local setSubscription=[[mutation SetRouting($input: DeviceRxChannelsSubscriptionSetInput!) {
    DeviceRxChannelsSubscriptionSet(input: $input) { ok }
  }]]

  local mode,key="none",nil
  local sites,devices,inventory={}, {}, {}
  local loadedSite,mockInventory=nil,nil
  local pending,operation,generation=false,nil,0
  local slots,slotLabels,slotIndex={}, {}, 1
  local renderRows,preview,previewSlot={},nil,nil
  local scrollOffset,maxOffset=1,1
  local expanded={}
  local active,cancelRecall=false,false
  local startup,storage,storageIssue=nil,nil,nil
  -- The embedded component is accessible only inside this plugin runtime.
  local storageOK,secretControl=pcall(function() return SecretStorage["text.1"] end)
  if storageOK and secretControl then storage=secretControl
  else storageIssue="Startup storage unavailable" end
  local function validStartup(value)
    return type(value)=="table" and value.schemaVersion==1
      and type(value.apiKey)=="string" and value.apiKey~=""
      and type(value.siteId)=="string" and value.siteId~=""
      and type(value.siteName)=="string" and type(value.startActive)=="boolean"
  end
  local function restoreStartup()
    if not storage then return end
    local raw=storage.String or ""
    if raw=="" then return end
    local ok,value=pcall(json.decode,raw)
    if ok and validStartup(value) then startup=value
    else storageIssue="Saved startup settings invalid; forget and save again" end
  end
  local function saveStartup(value)
    if not storage or (value and not validStartup(value)) then return false end
    local encoded=""
    if value then
      local ok,result=pcall(json.encode,value)
      if not ok or type(result)~="string" then return false end
      encoded=result
    end
    local previous=storage.String
    storage.String=encoded
    if storage.String~=encoded then storage.String=previous; return false end
    startup=value; storageIssue=nil
    return true
  end

  local function status(s) Controls.Status.String=s end
  local function choices(c,items,selection)
    c.Choices=items
    c.String=selection or ""
  end
  local function selectedSite() return sites[Controls.Site.String] end
  local function currentPreset() return slots[slotIndex] end
  local function locked() return pending or operation~=nil end
  local function sameSite(p)
    return loadedSite and p and Preset.matches(p,loadedSite,mode)
  end
  local function canEdit(p)
    return p and loadedSite and (p.siteId=="" or sameSite(p))
  end

  local function invalidatePreview()
    preview=nil; previewSlot=nil
    choices(Controls.PreviewRows,{})
    Controls.PreviewInfo.String="No current preview"
    choices(Controls.ResultRows,{})
    Controls.ResultInfo.String="No recall result"
  end

  local function updateButtons()
    local busy=locked()
    local p=currentPreset()
    local allowed=not busy and canEdit(p)
    Controls.Connect.IsDisabled=busy
    Controls.Mock.IsDisabled=busy
    Controls.Reset.IsDisabled=busy
    Controls.Site.IsDisabled=busy
    Controls.Refresh.IsDisabled=busy or not selectedSite()
    Controls.SaveStartup.IsDisabled=busy or not storage or mode~="Director" or not key or not loadedSite
    Controls.ReconnectSaved.IsDisabled=busy or not startup
    Controls.ForgetStartup.IsDisabled=busy or not storage or (not startup and not storageIssue)
    Controls.StartupActive.IsDisabled=busy or not startup
    Controls.StartupActive.Boolean=startup and startup.startActive or false
    Controls.StartupActive.Legend=startup and startup.startActive and "Boot: Active" or "Boot: Read Only"
    Controls.StartupInfo.String=storageIssue or (startup and
      string.format("Auto-connect saved: %s | Boot: %s",startup.siteName,
        startup.startActive and "Active" or "Read Only") or "No saved startup connection. Connect, select a site, then save.")
    Controls.MockAlternate.IsDisabled=busy or mode~="Mock" or not loadedSite or loadedSite.id~="mock-home"
    Controls.PresetSlot.IsDisabled=busy
    Controls.PresetName.IsDisabled=busy or not p
    Controls.PrevReceiverPage.IsDisabled=busy or not allowed or scrollOffset<=1
    Controls.ScrollUp.IsDisabled=Controls.PrevReceiverPage.IsDisabled
    Controls.NextReceiverPage.IsDisabled=busy or not allowed or scrollOffset>=maxOffset
    Controls.ScrollDown.IsDisabled=Controls.NextReceiverPage.IsDisabled
    Controls.ActiveMode.Boolean=active
    Controls.ActiveMode.Legend=active and "ACTIVE — routing enabled" or "READ ONLY — routing locked"
    Controls.ActiveMode.IsDisabled=not active and (busy or not loadedSite)
    for i=1,RECEIVER_ROWS do
      local r=renderRows[i]
      local header=r and r.kind=="device"
      local channel=r and r.kind=="channel"
      local included=header and p and Preset.isSelected(p,r.device.id)
      Controls["IncludeReceiver"..i].IsDisabled=not allowed or not header or
        (not Model.availableReceiver(r.device) and not included)
      Controls["ExpandReceiver"..i].IsDisabled=not allowed or not header
      Controls["IncludeChannel"..i].IsDisabled=not allowed or not channel or
        not Model.availableReceiver(r.device)
    end
    Controls.IncludeAll.IsDisabled=not allowed
    Controls.ClearSelection.IsDisabled=not allowed or #p.selection==0
    Controls.ClearSlot.IsDisabled=busy
    Controls.Capture.IsDisabled=not allowed or not Preset.canCapture(p)
    for i=1,SLOT_COUNT do
      local item=slots[i]
      local ready=item and item.snapshot and sameSite(item)
      Controls["RecallName"..i].String=string.format("%02d | %s",i,item and item.name or "(invalid storage)")
      local total=0
      if item and item.snapshot then local _,_,count=Preset.rows(item); total=count end
      Controls["RecallState"..i].String=not item and "Invalid storage" or not item.snapshot and "Not captured"
        or not sameSite(item) and "Different site / offline" or string.format("%d RX saved",total)
      Controls["PreviewSlot"..i].IsDisabled=busy or not ready
      Controls["RecallSlot"..i].IsDisabled=busy or not ready or not active
    end
    Controls.Busy.Boolean=busy
    -- A steady connection/active gate, not an idle pulse after every recall.
    Controls.RoutingReady.Boolean=mode=="Director" and loadedSite~=nil and active
  end

  local function refreshSlotChoices()
    slotLabels={}
    for i=1,SLOT_COUNT do
      slotLabels[i]=string.format("%02d | %s",i,slots[i] and slots[i].name or "(invalid storage)")
    end
    choices(Controls.PresetSlot,slotLabels,slotLabels[slotIndex])
  end

  local function validChannels(d)
    local list={}
    for _,rx in ipairs(d.rx) do
      if type(rx.index)=="number" and rx.index>=1 and rx.index%1==0 then
        list[#list+1]=rx
      end
    end
    return list
  end

  local function scopeState(p,d)
    if not Preset.isSelected(p,d.id) then return "none",0 end
    local scope=p.channelScopes[d.id]
    if not scope then return "all",#d.rx end
    local count=#scope
    if count==0 then return "none",0 end
    if count==#d.rx then
      local all=true
      for _,rx in ipairs(d.rx) do
        if not Preset.channelIncluded(p,d.id,rx.index) then all=false; break end
      end
      if all then return "all",count end
    end
    return "partial",count
  end

  -- Flatten the expanded device tree into a fixed-size viewport. A
  -- continuation header keeps the device context visible while scrolling RX.
  local function refreshReceiverRows(p)
    renderRows={}
    local all,unknown={},0
    if canEdit(p) then
      for _,d in ipairs(inventory) do
        if d.rxKnown and #d.rx>0 then
          local headerIndex=#all+1
          all[#all+1]={kind="device",device=d,headerIndex=headerIndex}
          if expanded[d.id] then
            for _,rx in ipairs(validChannels(d)) do
              all[#all+1]={kind="channel",device=d,rx=rx,headerIndex=headerIndex}
            end
          end
        elseif not d.rxKnown then unknown=unknown+1 end
      end
    end
    maxOffset=math.max(1,#all-RECEIVER_ROWS+2)
    if #all<=RECEIVER_ROWS then maxOffset=1 end
    scrollOffset=math.max(1,math.min(scrollOffset,maxOffset))
    local first=all[scrollOffset]
    local continuation=first and first.kind=="channel"
    if continuation then
      renderRows[1]={kind="device",device=first.device,headerIndex=first.headerIndex,continuation=true}
    end
    local last=math.min(#all,scrollOffset+RECEIVER_ROWS-1-(continuation and 1 or 0))
    for i=scrollOffset,last do renderRows[#renderRows+1]=all[i] end
    Controls.ReceiverPage.String=#all==0 and "No receivers" or string.format("%d–%d / %d rows",scrollOffset,last,#all)

    for i=1,RECEIVER_ROWS do
      local r=renderRows[i]
      local header=r and r.kind=="device"
      local channel=r and r.kind=="channel"
      local toggle=Controls["IncludeReceiver"..i]
      local name=Controls["ReceiverName"..i]
      local summary=Controls["ReceiverSummary"..i]
      local expand=Controls["ExpandReceiver"..i]
      local rxToggle=Controls["IncludeChannel"..i]
      local rxName=Controls["ChannelName"..i]
      local subscription=Controls["ChannelSubscription"..i]
      local rxStatus=Controls["ChannelStatus"..i]
      toggle.IsInvisible=not header; name.IsInvisible=not header
      summary.IsInvisible=not header; expand.IsInvisible=not header
      rxToggle.IsInvisible=not channel; rxName.IsInvisible=not channel
      subscription.IsInvisible=not channel
      rxStatus.IsInvisible=not channel
      toggle.Boolean=false; toggle.Legend=""; name.String=""; summary.String=""
      rxToggle.Boolean=false; rxToggle.Legend=""; rxName.String=""
      subscription.String=""; rxStatus.String=""
      if header then
        local d=r.device
        local state,count=scopeState(p,d)
        toggle.Boolean=state=="all"
        toggle.Legend=state=="all" and "✓" or (state=="partial" and "−" or "")
        name.String=d.name.." | "..d.connectivity..(r.continuation and " (cont.)" or "")
        summary.String=string.format("%d / %d RX",count,#d.rx)
        expand.Legend=expanded[d.id] and "▾" or "▸"
      elseif channel then
        local d=r.device
        local rx=r.rx
        local included=Preset.isSelected(p,d.id) and Preset.channelIncluded(p,d.id,rx.index)
        rxToggle.Boolean=included
        rxToggle.Legend=included and "✓" or ""
        rxName.String=string.format("RX %d | %s",rx.index,
          type(rx.name)=="string" and rx.name or "(unnamed)")
        subscription.String,rxStatus.String=Model.subscriptionDisplay(rx)
      end
    end
    return unknown
  end

  local function refreshPresetUI()
    local p=currentPreset()
    Controls.PresetName.String=p and p.name or ""
    local unknown=refreshReceiverRows(p)
    if not p then
      Controls.PresetInfo.String="Invalid slot storage. Clear slot to initialize it."
      choices(Controls.CaptureRows,{})
      Controls.CaptureInfo.String="No valid capture"
      updateButtons()
      return
    end
    local detail=p.siteId=="" and "Not bound to a site" or (p.mode.." | "..p.siteName)
    if p.siteId~="" and not sameSite(p) then detail=detail.." | select its matching site to edit/recall" end
    Controls.PresetInfo.String=string.format("%s | %d selected receiver(s)",detail,#p.selection)
    if unknown>0 then
      Controls.PresetInfo.String=Controls.PresetInfo.String.." | "..unknown.." devices have unknown RX data"
    end
    if #p.selection>0 and not Preset.canCapture(p) then
      Controls.PresetInfo.String=Controls.PresetInfo.String.." | select at least one RX for each included device"
    end
    local captured,assigned,total=Preset.rows(p)
    choices(Controls.CaptureRows,captured)
    Controls.CaptureInfo.String=p.snapshot and string.format("%d assigned / %d RX saved",assigned,total)
      or "Not captured. Select receivers and channels, then capture."
    updateButtons()
  end

  local function savePreset(new)
    if not Preset.validate(new) then status("ERROR: Invalid preset data."); return false end
    local ok,encoded=pcall(json.encode,new)
    if not ok or type(encoded)~="string" then status("ERROR: Could not serialize preset."); return false end
    local storage=Controls["PresetData"..slotIndex]
    local previous=storage.String
    storage.String=encoded
    if storage.String~=encoded then
      storage.String=previous
      status("ERROR: Preset storage did not accept all data.")
      return false
    end
    -- A JSON decode round trip catches storage truncation or malformed encoding.
    local decodeOk,decoded=pcall(json.decode,storage.String)
    if not decodeOk or not Preset.validate(decoded) then
      storage.String=previous; status("ERROR: Preset storage validation failed."); return false
    end
    slots[slotIndex]=decoded
    refreshSlotChoices()
    refreshPresetUI()
    return true
  end

  local function restoreSlots()
    for i=1,SLOT_COUNT do
      local raw=Controls["PresetData"..i].String or ""
      if raw=="" then slots[i]=Preset.empty(i)
      else
        local ok,decoded=pcall(json.decode,raw)
        if ok then slots[i]=Preset.migrate(decoded) or false else slots[i]=false end
      end
    end
    refreshSlotChoices()
  end

  local function showDevice()
    local d=devices[Controls.Device.String]
    if not d then choices(Controls.Channels,{}); Controls.DeviceInfo.String=""; return end
    Controls.DeviceInfo.String=string.format("%s | %d RX / %d TX | Connectivity: %s | Subscriptions: %s%s",
      d.name,#d.rx,#d.tx,d.connectivity,d.subscriptionStatus,d.rxKnown and "" or " | RX data unavailable")
    choices(Controls.Channels,Model.channelRows(d))
  end

  local function clearInventory()
    loadedSite=nil; devices={}; inventory={}
    choices(Controls.Device,{})
    choices(Controls.Channels,{})
    Controls.DeviceInfo.String=""
    refreshPresetUI()
  end

  local function adoptInventory(site,raw)
    if type(raw)~="table" then return false end
    local previous=devices[Controls.Device.String]
    local labels
    labels,devices,inventory=Model.devices(raw)
    loadedSite=site
    local selection
    if previous then for _,label in ipairs(labels) do if devices[label].id==previous.id then selection=label end end end
    choices(Controls.Device,labels,selection or labels[1])
    showDevice(); refreshPresetUI()
    return true
  end

  local function finish(message)
    operation=nil
    if message then status(message) end
    updateButtons()
  end

  local function reset()
    if locked() then return end
    generation=generation+1; key=nil; mode="none"; mockInventory=nil; sites={}
    active=false; cancelRecall=false; expanded={}; scrollOffset=1
    Controls.ApiKey.String=""
    choices(Controls.Site,{})
    invalidatePreview()
    clearInventory()
    status("Ready. Connect to Director, reconnect saved, or load mock data.")
    updateButtons()
  end

  -- All HTTP and GraphQL errors are explicitly reported. Never log headers or raw bodies.
  local function request(query,variables,callback)
    if query==setSubscription and (not active or cancelRecall or operation~="recall") then callback(nil,"Read Only: mutation blocked"); return end
    if pending or mode~="Director" or not key then callback(nil,"Not connected or request pending"); return end
    pending=true; updateButtons()
    local serial=generation
    local payload={query=query}
    if variables then payload.variables=variables end
    local ok,encoded=pcall(json.encode,payload)
    if not ok or type(encoded)~="string" then
      pending=false; callback(nil,"Could not encode request"); updateButtons(); return
    end
    local completedOnce=false
    local function completed(_,code,data,err)
      if completedOnce or serial~=generation then return end
      completedOnce=true; pending=false
      local result,problem
      if tonumber(code)~=200 then
        problem="HTTP "..tostring(code or "unknown")
        if tonumber(code)==0 then problem="HTTPS connection failed (check DNS, network, TLS)" end
        if tonumber(code)==401 or tonumber(code)==403 then problem=problem.." (check key/site permissions)" end
      else
        local decoded,response=pcall(json.decode,data)
        if not decoded or type(response)~="table" then problem="Invalid JSON response"
        elseif type(response.errors)=="table" and next(response.errors)~=nil then problem="GraphQL rejected the query/request"
        elseif type(response.data)~="table" then problem="No GraphQL data returned"
        else result=response.data end
      end
      callback(result,problem)
      updateButtons()
    end
    local started=pcall(HttpClient.Upload,{
      Url=endpoint,Method="POST",
      Headers={["Content-Type"]="application/json",["Authorization"]=key},
      Data=encoded,Timeout=20,EventHandler=completed
    })
    if not started and not completedOnce and serial==generation then
      completedOnce=true; pending=false; callback(nil,"Could not start HTTPS request"); updateButtons()
    end
  end

  local function fetchDevices(site,callback)
    if mode=="Mock" then callback(site.id=="mock-home" and mockInventory or {},nil)
    elseif mode=="Director" then
      request(devicesQuery,{domainId=site.id},function(data,err)
        if err then callback(nil,err); return end
        if type(data.domain)~="table" or data.domain.id~=site.id or type(data.domain.devices)~="table" then
          callback(nil,"Requested site/device data not returned"); return
        end
        callback(data.domain.devices,nil)
      end)
    else callback(nil,"Not connected") end
  end

  local function fetchAndAdopt(site,callback)
    fetchDevices(site,function(raw,err)
      if err or not adoptInventory(site,raw) then callback(false,err or "No device data"); return end
      callback(true)
    end)
  end

  local function refresh()
    if locked() then return end
    local site=selectedSite()
    if not site then status("Select a site first."); return end
    local same=loadedSite and loadedSite.id==site.id
    local oldExpanded,oldOffset=expanded,scrollOffset
    if not same then active=false; expanded={}; scrollOffset=1 end
    operation="refresh"; invalidatePreview(); clearInventory(); updateButtons()
    status("Reading devices in "..site.name.."...")
    fetchDevices(site,function(raw,err)
      if err or type(raw)~="table" then active=false; finish("ERROR: "..(err or "No device data").." | Read Only"); return end
      if same then expanded,scrollOffset=oldExpanded,oldOffset end
      if not adoptInventory(site,raw) then finish("ERROR: No device data"); return end
      finish(string.format("%s | %s | %d devices",mode,site.name,#inventory))
    end)
  end

  local function loadSites(raw)
    if type(raw)~="table" then finish("ERROR: No site list returned."); return end
    local labels
    labels,sites=Model.sites(raw)
    choices(Controls.Site,labels,labels[1])
    if #labels==0 then finish("Connected, but no sites accessible.")
    else
      finish(mode.." | "..#labels.." sites found")
      refresh()
    end
  end

  Controls.Connect.EventHandler=function()
    if locked() then return end
    local value=(Controls.ApiKey.String or ""):match("^%s*(.-)%s*$")
    if value=="" then status("Enter a temporary Director API key."); return end
    reset(); key=value; mode="Director"; operation="connect"
    status("Connecting to Dante Director...")
    request(domainsQuery,nil,function(data,err)
      if err then key=nil; mode="none"; finish("ERROR: "..err); return end
      loadSites(data.domains)
    end)
  end
  -- Restore the *exact* saved site ID. Never fall back to the first site.
  -- Retry only transient transport/rate-limit/server errors, and never send
  -- a mutation while connecting or waiting for the network.
  local function transient(err)
    if type(err)~="string" then return false end
    local code=tonumber(err:match("^HTTP (%d+)"))
    return err:find("HTTPS connection failed",1,true)~=nil or
      err=="Could not start HTTPS request" or code==429 or (code and code>=500 and code<=599)
  end
  local connectSaved
  connectSaved=function(attempt)
    if locked() or not startup then return end
    local config=startup
    active=false; key=config.apiKey; mode="Director"; operation="startup"
    local serial=generation
    updateButtons(); status("Connecting to saved Director site...")
    local function failed(err)
      key=nil; mode="none"; active=false
      clearInventory()
      choices(Controls.Site,{}); sites={}
      if transient(err) then
        local delay=({5,15,30,60})[math.min(attempt,4)]
        finish("Startup connection unavailable; retry in "..delay.."s | "..err)
        Timer.CallAfter(function()
          if serial==generation and startup and not locked() then connectSaved(attempt+1) end
        end,delay)
      else finish("ERROR: Saved connection blocked: "..err) end
    end
    request(domainsQuery,nil,function(data,err)
      if err then failed(err); return end
      local labels
      labels,sites=Model.sites(data.domains)
      local site,label
      for _,candidate in ipairs(labels) do
        if sites[candidate].id==config.siteId then site,label=sites[candidate],candidate; break end
      end
      if not site then failed("Saved site not accessible; select and save the correct site."); return end
      choices(Controls.Site,labels,label)
      fetchAndAdopt(site,function(ok,problem)
        if not ok then failed(problem); return end
        active=config.startActive
        finish("Saved site connected: "..site.name..(active and " | ACTIVE" or " | READ ONLY"))
      end)
    end)
  end
  Controls.SaveStartup.EventHandler=function()
    if locked() or mode~="Director" or not key or not loadedSite then return end
    -- A new key or different target must explicitly opt into boot Active.
    local keepActive=startup and startup.apiKey==key and startup.siteId==loadedSite.id and startup.startActive or false
    if saveStartup({schemaVersion=1,apiKey=key,siteId=loadedSite.id,
        siteName=loadedSite.name,startActive=keepActive}) then
      status("Startup connection saved. Protect this design and its backups.")
    else status("ERROR: Could not save startup connection.") end
    updateButtons()
  end
  Controls.StartupActive.EventHandler=function()
    if not locked() and startup then
      local nextConfig=Model.clone(startup)
      nextConfig.startActive=Controls.StartupActive.Boolean==true
      if saveStartup(nextConfig) then
        status(nextConfig.startActive and "Boot Active enabled for saved site; current mode unchanged."
          or "Boot Read Only saved; current mode unchanged.")
      else status("ERROR: Could not save startup mode.") end
    end
    updateButtons()
  end
  Controls.ReconnectSaved.EventHandler=function()
    if locked() or not startup then return end
    reset(); connectSaved(1)
  end
  Controls.ForgetStartup.EventHandler=function()
    if locked() then return end
    local cleared=saveStartup(nil)
    reset()
    status(cleared and "Saved credential removed; disconnected. Older backups may still contain it."
      or "ERROR: Could not clear saved credential; disconnected.")
    updateButtons()
  end
  Controls.Mock.EventHandler=function()
    if locked() then return end
    reset(); mode="Mock"; mockInventory=Model.clone(Mock.devices)
    loadSites(Mock.sites)
  end
  Controls.Reset.EventHandler=reset
  Controls.Refresh.EventHandler=refresh
  Controls.Site.EventHandler=refresh
  Controls.Device.EventHandler=showDevice

  Controls.MockAlternate.EventHandler=function()
    if locked() or mode~="Mock" or not loadedSite or loadedSite.id~="mock-home" then return end
    -- Change both selected and unselected receivers; scope can be demonstrated without API writes.
    Model.mockApply(mockInventory,{deviceId="mock-rx-1",subscriptions={
      {rxChannelIndex=1,subscribedDevice="Demo Playback",subscribedChannel="Left"},
      {rxChannelIndex=2,subscribedDevice="Demo Playback",subscribedChannel="Right"},
      {rxChannelIndex=3,subscribedDevice="Demo Mixer",subscribedChannel="Left"},
      {rxChannelIndex=4,subscribedDevice="Demo Playback",subscribedChannel="Right"}}})
    Model.mockApply(mockInventory,{deviceId="mock-lobby",subscriptions={
      {rxChannelIndex=1,subscribedDevice="Demo Playback",subscribedChannel="Left"}}})
    refresh()
  end

  Controls.PresetSlot.EventHandler=function()
    if locked() then return end
    for i,label in ipairs(slotLabels) do if label==Controls.PresetSlot.String then slotIndex=i; break end end
    invalidatePreview(); refreshPresetUI()
  end
  Controls.PresetName.EventHandler=function()
    if locked() or not currentPreset() then return end
    local name=(Controls.PresetName.String or ""):match("^%s*(.-)%s*$")
    if name=="" then name="Preset "..slotIndex end
    if #name>80 then status("Preset name is limited to 80 bytes."); refreshPresetUI(); return end
    local new=Model.clone(currentPreset()); new.name=name
    invalidatePreview()
    if savePreset(new) then status("Preset name saved.") end
  end

  local function changeSelection(ids,resetChannels)
    if locked() or not canEdit(currentPreset()) then return end
    invalidatePreview()
    if savePreset(Preset.withSelection(currentPreset(),ids,loadedSite,mode,resetChannels)) then
      status("Device/channel selection saved. Capture routing to update this preset.")
    else refreshPresetUI() end
  end

  local function scroll(delta)
    if locked() or not canEdit(currentPreset()) then return end
    scrollOffset=math.max(1,math.min(maxOffset,scrollOffset+delta))
    refreshPresetUI()
  end
  Controls.PrevReceiverPage.EventHandler=function() scroll(-(RECEIVER_ROWS-1)) end
  Controls.NextReceiverPage.EventHandler=function() scroll(RECEIVER_ROWS-1) end
  Controls.ScrollUp.EventHandler=function() scroll(-1) end
  Controls.ScrollDown.EventHandler=function() scroll(1) end

  local function editScope(nextPreset)
    invalidatePreview()
    if nextPreset and savePreset(nextPreset) then
      status("Device/channel selection saved. Capture routing to update this preset.")
    else refreshPresetUI() end
  end

  local function idsWith(p,id,include)
    local ids={}
    for _,existing in ipairs(p.selection) do
      if existing~=id then ids[#ids+1]=existing end
    end
    if include then ids[#ids+1]=id end
    return ids
  end

  for i=1,RECEIVER_ROWS do
    local row=i
    Controls["IncludeReceiver"..row].EventHandler=function()
      local r,p=renderRows[row],currentPreset()
      if locked() or not r or r.kind~="device" or not canEdit(p) then return end
      local d=r.device
      local include=Controls["IncludeReceiver"..row].Boolean
      if include and not Model.availableReceiver(d) then
        refreshPresetUI(); status("Receiver is not currently available."); return
      end
      -- Mixed checkboxes are displayed with a dash and select all on click.
      -- Unchecking an all-selected parent excludes every channel on that device.
      if include then
        local nextPreset=Preset.withSelection(p,idsWith(p,d.id,true),loadedSite,mode,false)
        editScope(Preset.withChannels(nextPreset,d.id,nil))
      else
        changeSelection(idsWith(p,d.id,false),false)
      end
    end

    Controls["ExpandReceiver"..row].EventHandler=function()
      local r,p=renderRows[row],currentPreset()
      if locked() or not r or r.kind~="device" or not canEdit(p) then return end
      expanded[r.device.id]=not expanded[r.device.id]
      if r.continuation and not expanded[r.device.id] then scrollOffset=r.headerIndex end
      refreshPresetUI()
    end

    Controls["IncludeChannel"..row].EventHandler=function()
      local r,p=renderRows[row],currentPreset()
      if locked() or not r or r.kind~="channel" or not canEdit(p)
          or not Model.availableReceiver(r.device) then return end
      local d,index=r.device,r.rx.index
      local control=Controls["IncludeChannel"..row]
      local include=control.Boolean
      local already=Preset.isSelected(p,d.id)
      local existing={}
      if already then
        local scope=p.channelScopes[d.id]
        if scope then
          for _,n in ipairs(scope) do existing[n]=true end
        else
          for _,item in ipairs(validChannels(d)) do existing[item.index]=true end
        end
      end
      existing[index]=include
      local indices={}
      for n,selected in pairs(existing) do if selected then indices[#indices+1]=n end end
      if #indices==0 then
        changeSelection(idsWith(p,d.id,false),false)
      else
        local nextPreset=Preset.withSelection(p,idsWith(p,d.id,true),loadedSite,mode,false)
        editScope(Preset.withChannels(nextPreset,d.id,indices))
      end
    end

  end
  Controls.IncludeAll.EventHandler=function()
    if locked() or not canEdit(currentPreset()) then return end
    local ids={}
    for _,d in ipairs(inventory) do if Model.availableReceiver(d) then ids[#ids+1]=d.id end end
    changeSelection(ids,true)
  end
  Controls.ClearSelection.EventHandler=function() changeSelection({},true) end
  Controls.ClearSlot.EventHandler=function()
    if locked() then return end
    invalidatePreview()
    if savePreset(Preset.empty(slotIndex)) then status("Preset slot cleared.") end
  end

  Controls.Capture.EventHandler=function()
    if locked() or not sameSite(currentPreset()) or not Preset.canCapture(currentPreset()) then return end
    local p=Model.clone(currentPreset())
    local site=loadedSite
    operation="capture"; invalidatePreview(); updateButtons()
    status("Reading fresh routing for selected receivers...")
    fetchAndAdopt(site,function(ok,err)
      if not ok then finish("ERROR: Capture failed: "..err); return end
      local saved,problem=Preset.capture(p,site,inventory,mode)
      if not saved then finish("ERROR: Capture failed: "..problem); return end
      if savePreset(saved) then finish("Captured preset: "..saved.name)
      else finish() end
    end)
  end

  local function showPlan(index,plan)
    choices(Controls.PreviewRows,plan.rows)
    Controls.PreviewInfo.String=string.format("Slot %02d | %s | %d change(s) across %d receiver(s); %d RX checked",
      index,slots[index].name,plan.changed,#plan.groups,plan.total)
  end

  local function previewPreset(index)
    local item=slots[index]
    if locked() or not sameSite(item) or not item.snapshot then return end
    local site,p=loadedSite,Model.clone(item)
    operation="preview"; invalidatePreview(); updateButtons()
    status("Preflight: reading current subscriptions...")
    fetchAndAdopt(site,function(ok,err)
      if not ok then finish("ERROR: Preflight failed: "..err); return end
      local plan,problem=Preset.plan(p,site,inventory,mode)
      if not plan then
        Controls.PreviewInfo.String=string.format("Slot %02d | Blocked: %s",index,problem)
        finish("ERROR: Preflight blocked; no changes made."); return
      end
      preview,previewSlot=plan,index
      showPlan(index,plan)
      finish("Preview ready. No routing changes made.")
    end)
  end

  Controls.ActiveMode.EventHandler=function()
    if not Controls.ActiveMode.Boolean then
      active=false
      if operation=="recall" then cancelRecall=true end
      status(locked() and "Read Only: remaining writes blocked; in-flight requests cannot be cancelled."
        or "Read Only: routing writes locked.")
    elseif not locked() and loadedSite then
      active=true; status("Active: routing recall buttons and pins enabled.")
    end
    updateButtons()
  end

  local function verifyRecall(p,site,writeError,attempt)
    status("Reading back subscription state (attempt "..attempt..")...")
    fetchAndAdopt(site,function(ok,err)
      if not ok then
        if attempt<4 then Timer.CallAfter(function() verifyRecall(p,site,writeError,attempt+1) end,2); return end
        Controls.ResultInfo.String="Recall not verified: "..err
        finish(writeError and "ERROR: Write failed; readback unavailable. Inspect Dante Controller."
          or "WARNING: Recall could not be verified. Inspect Dante Controller.")
        return
      end
      local result=Preset.verify(p,inventory)
      choices(Controls.ResultRows,result.rows)
      Controls.ResultInfo.String=string.format("%d / %d captured RX verified%s",result.verified,result.total,
        writeError and " | write error: "..writeError or "")
      if result.verified==result.total then
        finish(writeError and "WARNING: Write reported an error; final routing matches preset."
          or "Recall verified: "..p.name)
      elseif attempt<4 then
        Timer.CallAfter(function() verifyRecall(p,site,writeError,attempt+1) end,2)
      else
        finish("WARNING: Incomplete recall; inspect result rows and Dante Controller.")
      end
    end)
  end

  local function applyGroups(p,site,plan)
    local index=1
    local function verify(err)
      if mode=="Mock" then verifyRecall(p,site,err,1)
      else Timer.CallAfter(function() verifyRecall(p,site,err,1) end,1) end
    end
    local function sendNext()
      local group=plan.groups[index]
      if not group then verify(nil); return end
      if not active or cancelRecall then verify("Read Only enabled; remaining writes stopped"); return end
      status(string.format("Applying receiver %d of %d...",index,#plan.groups))
      if mode=="Mock" then
        Model.mockApply(mockInventory,group); index=index+1; sendNext()
      else
        request(setSubscription,{input=group},function(data,err)
          if err or type(data.DeviceRxChannelsSubscriptionSet)~="table" or
            data.DeviceRxChannelsSubscriptionSet.ok~=true then
            verify(err or "Director rejected a receiver request")
            return
          end
          index=index+1; sendNext()
        end)
      end
    end
    sendNext()
  end

  local function recallPreset(index)
    if locked() then return end
    if not active then status("Read Only: recall blocked (including input pins)."); return end
    local item=slots[index]
    if not sameSite(item) or not item.snapshot then status("Recall blocked: slot not captured for this site."); return end
    local p,site=Model.clone(item),loadedSite
    local approved=previewSlot==index and preview or nil
    operation="recall"; cancelRecall=false; invalidatePreview()
    updateButtons(); status(string.format("Slot %02d: reading current routing for recall...",index))
    fetchAndAdopt(site,function(ok,err)
      if not ok then finish("ERROR: Recall blocked: "..err); return end
      if not active or cancelRecall then finish("Read Only: recall blocked; no writes made."); return end
      local plan,problem=Preset.plan(p,site,inventory,mode)
      if not plan then
        Controls.PreviewInfo.String="Blocked: "..problem
        finish("ERROR: Recall blocked; no writes made."); return
      end
      if approved and plan.signature~=approved.signature then
        Controls.PreviewInfo.String="Routing changed since preview. Preview again."
        finish("ERROR: Recall blocked; no writes made."); return
      end
      showPlan(index,plan)
      applyGroups(p,site,plan)
    end)
  end

  for i=1,SLOT_COUNT do
    local index=i
    Controls["PreviewSlot"..index].EventHandler=function() previewPreset(index) end
    Controls["RecallSlot"..index].EventHandler=function() recallPreset(index) end
  end

  restoreSlots()
  restoreStartup()
  reset()
  if startup then
    local serial=generation
    status("Saved Director connection: waiting for startup...")
    Timer.CallAfter(function()
      if serial==generation and startup and not locked() then connectSaved(1) end
    end,1)
  end
end
