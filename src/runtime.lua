-- All writes are explicit, scoped to a captured preset and preceded by a fresh preview.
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
  local receiverRows,channelActions,preview={}, {}, nil
  local receiverPage,receiverPageCount=1,1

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
    preview=nil
    Controls.ArmLive.Boolean=false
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
    Controls.MockAlternate.IsDisabled=busy or mode~="Mock" or not loadedSite or loadedSite.id~="mock-home"
    Controls.PresetSlot.IsDisabled=busy
    Controls.PresetName.IsDisabled=busy or not p
    Controls.PrevReceiverPage.IsDisabled=busy or not allowed or receiverPage<=1
    Controls.NextReceiverPage.IsDisabled=busy or not allowed or receiverPage>=receiverPageCount
    for i=1,RECEIVER_ROWS do
      local d=receiverRows[i]
      local included=d and p and Preset.isSelected(p,d.id)
      Controls["IncludeReceiver"..i].IsDisabled=not allowed or not d or
        (not Model.availableReceiver(d) and not included)
      Controls["ReceiverChannels"..i].IsDisabled=not allowed or not d or not included or
        not Model.availableReceiver(d)
    end
    Controls.IncludeAll.IsDisabled=not allowed
    Controls.ClearSelection.IsDisabled=not allowed or #p.selection==0
    Controls.ClearSlot.IsDisabled=busy
    Controls.Capture.IsDisabled=not allowed or not Preset.canCapture(p)
    Controls.Preview.IsDisabled=busy or not sameSite(p) or not p.snapshot
    Controls.ArmLive.IsDisabled=busy or mode~="Director" or preview==nil or preview.changed==0
    Controls.Apply.IsDisabled=busy or preview==nil or
      (mode=="Director" and preview.changed>0 and not Controls.ArmLive.Boolean)
  end

  local function refreshSlotChoices()
    slotLabels={}
    for i=1,SLOT_COUNT do
      slotLabels[i]=string.format("%02d | %s",i,slots[i] and slots[i].name or "(invalid storage)")
    end
    choices(Controls.PresetSlot,slotLabels,slotLabels[slotIndex])
  end

  local function refreshReceiverRows(p)
    receiverRows={}; channelActions={}
    local available,unknown={},0
    if canEdit(p) then
      for _,d in ipairs(inventory) do
        if d.rxKnown and #d.rx>0 then available[#available+1]=d
        elseif not d.rxKnown then unknown=unknown+1 end
      end
    end
    receiverPageCount=math.max(1,math.ceil(#available/RECEIVER_ROWS))
    receiverPage=math.max(1,math.min(receiverPage,receiverPageCount))
    Controls.ReceiverPage.String=string.format("Page %d / %d | %d receivers",receiverPage,receiverPageCount,#available)
    for i=1,RECEIVER_ROWS do
      local d=available[(receiverPage-1)*RECEIVER_ROWS+i]
      receiverRows[i]=d
      local toggle=Controls["IncludeReceiver"..i]
      local dropdown=Controls["ReceiverChannels"..i]
      local name=Controls["ReceiverName"..i]
      local included=d and Preset.isSelected(p,d.id) or false
      toggle.Boolean=included
      toggle.Legend=included and "✓" or ""
      local present=d~=nil
      toggle.IsInvisible=not present
      dropdown.IsInvisible=not present
      name.IsInvisible=not present
      channelActions[i]={}
      if present then
        name.String=d.name.." | "..#d.rx.." RX | "..d.connectivity
        if not included then
          choices(dropdown,{"Not included"},"Not included")
        else
          local scope=p.channelScopes[d.id]
          local summary=scope and string.format("Custom (%d / %d RX)",#scope,#d.rx)
            or string.format("All RX channels (%d)",#d.rx)
          local items={summary,"Select all RX channels","Clear RX selection"}
          local actions={[items[2]]="all",[items[3]]="none"}
          for _,rx in ipairs(d.rx) do
            if type(rx.index)=="number" and rx.index>=1 and rx.index%1==0 then
              local selected=Preset.channelIncluded(p,d.id,rx.index)
              local text=string.format("%s RX %d | %s",selected and "[x]" or "[ ]",rx.index,
                type(rx.name)=="string" and rx.name or "(unnamed)")
              items[#items+1]=text
              actions[text]=rx.index
            end
          end
          channelActions[i]=actions
          choices(dropdown,items,summary)
        end
      else
        name.String=""; choices(dropdown,{})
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
    Controls.ApiKey.String=""
    choices(Controls.Site,{})
    invalidatePreview()
    clearInventory()
    status("Ready. Connect to Director or load mock data.")
    updateButtons()
  end

  -- All HTTP and GraphQL errors are explicitly reported. Never log headers or raw bodies.
  local function request(query,variables,callback)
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
    operation="refresh"; invalidatePreview(); clearInventory(); updateButtons()
    status("Reading devices in "..site.name.."...")
    fetchAndAdopt(site,function(ok,err)
      if not ok then finish("ERROR: "..err); return end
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

  Controls.PrevReceiverPage.EventHandler=function()
    if locked() or receiverPage<=1 then return end
    receiverPage=receiverPage-1; refreshPresetUI()
  end
  Controls.NextReceiverPage.EventHandler=function()
    if locked() or receiverPage>=receiverPageCount then return end
    receiverPage=receiverPage+1; refreshPresetUI()
  end

  for i=1,RECEIVER_ROWS do
    local row=i
    Controls["IncludeReceiver"..row].EventHandler=function(control)
      local d,p=receiverRows[row],currentPreset()
      if locked() or not d or not canEdit(p) then return end
      local include=Controls["IncludeReceiver"..row].Boolean
      local was=Preset.isSelected(p,d.id)
      if include==was then return end
      if include and not Model.availableReceiver(d) then
        refreshPresetUI(); status("Receiver is not currently available."); return
      end
      local ids={}
      for _,id in ipairs(p.selection) do if id~=d.id then ids[#ids+1]=id end end
      if include then ids[#ids+1]=d.id end
      changeSelection(ids,false)
    end

    Controls["ReceiverChannels"..row].EventHandler=function()
      local d,p=receiverRows[row],currentPreset()
      if locked() or not d or not canEdit(p) or not Preset.isSelected(p,d.id) or not Model.availableReceiver(d) then return end
      local dropdown=Controls["ReceiverChannels"..row]
      local action=channelActions[row][dropdown.String]
      if not action then refreshPresetUI(); return end
      local indices
      if action=="all" then indices=nil
      elseif action=="none" then indices={}
      else
        -- Preserve previously selected RX indexes even if a device temporarily
        -- stops advertising one: capture will then fail instead of silently omitting it.
        indices={}
        local scope=p.channelScopes[d.id]
        local existing={}
        if scope then
          for _,index in ipairs(scope) do existing[index]=true end
        else
          for _,rx in ipairs(d.rx) do
            if type(rx.index)=="number" and rx.index>=1 and rx.index%1==0 then existing[rx.index]=true end
          end
        end
        existing[action]=not existing[action]
        for index,selected in pairs(existing) do if selected then indices[#indices+1]=index end end
      end
      invalidatePreview()
      local nextPreset=Preset.withChannels(p,d.id,indices)
      if nextPreset and savePreset(nextPreset) then
        status("Channel selection saved. Capture routing to update this preset.")
      else refreshPresetUI() end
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

  Controls.Preview.EventHandler=function()
    if locked() or not sameSite(currentPreset()) or not currentPreset().snapshot then return end
    local site,p=loadedSite,Model.clone(currentPreset())
    operation="preview"; invalidatePreview(); updateButtons()
    status("Preflight: reading current subscriptions...")
    fetchAndAdopt(site,function(ok,err)
      if not ok then finish("ERROR: Preflight failed: "..err); return end
      local plan,problem=Preset.plan(p,site,inventory,mode)
      if not plan then
        Controls.PreviewInfo.String="Blocked: "..problem
        finish("ERROR: Preflight blocked; no changes made."); return
      end
      preview=plan
      choices(Controls.PreviewRows,plan.rows)
      Controls.PreviewInfo.String=string.format("%s | %d change(s) across %d receiver(s); %d RX checked",
        mode,plan.changed,#plan.groups,plan.total)
      finish("Preview ready. Review changes before applying.")
    end)
  end
  Controls.ArmLive.EventHandler=updateButtons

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

  Controls.Apply.EventHandler=function()
    if locked() or not preview or not sameSite(currentPreset()) then return end
    if mode=="Director" and preview.changed>0 and not Controls.ArmLive.Boolean then
      status("Arm live recall before applying."); return
    end
    local p,site,approved=Model.clone(currentPreset()),loadedSite,preview
    operation="recall"; preview=nil; Controls.ArmLive.Boolean=false
    Controls.PreviewInfo.String="Preview consumed; rechecking before applying."
    updateButtons(); status("Rechecking preview against current routing...")
    fetchAndAdopt(site,function(ok,err)
      if not ok then finish("ERROR: Recall blocked: "..err); return end
      local plan,problem=Preset.plan(p,site,inventory,mode)
      if not plan then
        Controls.PreviewInfo.String="Blocked: "..problem
        finish("ERROR: Recall blocked; no writes made."); return
      end
      if plan.signature~=approved.signature then
        Controls.PreviewInfo.String="Routing changed since preview. Preview again."
        finish("ERROR: Recall blocked; no writes made."); return
      end
      applyGroups(p,site,plan)
    end)
  end

  restoreSlots()
  reset()
end
