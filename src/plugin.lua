-- Dante Routing Manager: independent Q-SYS control plugin.
PluginInfo = {
  Name = "Dante Routing Manager",
  Version = "0.7.0.0",
  BuildVersion = "0.7.0.0",
  Id = "b562fc8e-3ff9-4ec6-9f72-cf5b8af1b269",
  Description = "Site-scoped Dante Director routing presets with selective receivers and RX channels",
  Author = "Dante Routing Manager contributors"
}
local SLOT_COUNT = 8
-- Fixed viewport for a scrollable tree of expanded receivers.
local RECEIVER_ROWS = 19
local PageNames = {"Connection", "Presets", "Recall"}

function GetColor(props) return {40,87,115} end
function GetPrettyName(props) return "Dante Routing Manager" end
function GetProperties() return {} end
-- Q-SYS documented embedded storage pattern for plugin secrets. Not a vault:
-- stored control values are retained as part of design state.
function GetComponents(props)
  return {{Name="SecretStorage",Type="custom_controls",Properties={type_1=13,count_1=1}}}
end
function GetPages(props)
  local pages={}
  for _,name in ipairs(PageNames) do pages[#pages+1]={name=name} end
  return pages
end

function GetControls(props)
  local controls={}
  local function add(name,kind,options)
    local c={Name=name,ControlType=kind,Count=1,UserPin=false}
    for k,v in pairs(options or {}) do c[k]=v end
    controls[#controls+1]=c
  end
  for _,name in ipairs({"ApiKey","Site","Device","Channels","PresetSlot","PresetName",
      "CaptureRows","PreviewRows","ResultRows"}) do add(name,"Text") end
  for _,name in ipairs({"Status","DeviceInfo","PresetInfo","CaptureInfo","PreviewInfo","ResultInfo","ReceiverPage","StartupInfo"}) do
    add(name,"Indicator",{IndicatorType="Text"})
  end
  for _,name in ipairs({"Connect","Mock","Reset","Refresh","MockAlternate","PrevReceiverPage","NextReceiverPage",
      "IncludeAll","ClearSelection","ClearSlot","Capture","ScrollUp","ScrollDown","SaveStartup","ForgetStartup","ReconnectSaved"}) do
    add(name,"Button",{ButtonType="Trigger"})
  end
  add("ActiveMode","Button",{ButtonType="Toggle"})
  add("StartupActive","Button",{ButtonType="Toggle"})
  add("RoutingReady","Indicator",{IndicatorType="Led",UserPin=true,PinStyle="Output"})
  add("Busy","Indicator",{IndicatorType="Led",UserPin=true,PinStyle="Output"})
  for i=1,SLOT_COUNT do
    add("RecallName"..i,"Indicator",{IndicatorType="Text"})
    add("RecallState"..i,"Indicator",{IndicatorType="Text"})
    add("PreviewSlot"..i,"Button",{ButtonType="Trigger"})
    add("RecallSlot"..i,"Button",{ButtonType="Trigger",UserPin=true,PinStyle="Input"})
  end
  for i=1,RECEIVER_ROWS do
    add("IncludeReceiver"..i,"Button",{ButtonType="Toggle"})
    add("ReceiverName"..i,"Indicator",{IndicatorType="Text"})
    add("ReceiverSummary"..i,"Indicator",{IndicatorType="Text"})
    add("ExpandReceiver"..i,"Button",{ButtonType="Trigger"})
    add("IncludeChannel"..i,"Button",{ButtonType="Toggle"})
    add("ChannelName"..i,"Indicator",{IndicatorType="Text"})
    add("ChannelSubscription"..i,"Indicator",{IndicatorType="Text"})
    add("ChannelStatus"..i,"Indicator",{IndicatorType="Text"})
  end
  -- One hidden persistent text control per slot; no API credentials in these stores.
  for i=1,SLOT_COUNT do add("PresetData"..i,"Text") end
  return controls
end

function GetControlLayout(props)
  local layout,graphics={},{}
  local function label(s,x,y,w,h,size)
    graphics[#graphics+1]={Type="Label",Text=s,Position={x,y},Size={w,h},
      FontSize=size or 12,HTextAlign="Left"}
  end
  local function field(name,x,y,w,h,style,readonly)
    layout[name]={Style=style or "Text",Position={x,y},Size={w,h},
      FontSize=12,HTextAlign="Left",IsReadOnly=readonly or false}
  end
  local function button(name,legend,x,y,w,toggle)
    layout[name]={Style="Button",ButtonStyle=toggle and "Toggle" or "Trigger",Legend=legend,
      Position={x,y},Size={w,30},FontSize=12,
      Color=toggle and {175,85,40} or {40,87,115},TextColor={255,255,255}}
  end
  local function readout(name,x,y,w,h)
    field(name,x,y,w,h,"Text",true); layout[name].WordWrap=true
  end
  label("Dante Routing Manager | v0.7.0",16,10,548,28,19)
  button("ActiveMode","READ ONLY",570,8,224,true)
  layout.ActiveMode.UnlinkOffColor=true
  layout.ActiveMode.OffColor={40,95,120}
  layout.ActiveMode.Color={175,85,40}
  readout("Status",16,42,778,48)
  local page=(props and props.page_index and props.page_index.Value) or 1
  if page==1 then
    label("Director API key (entry cleared on Connect)",16,100,778,18)
    field("ApiKey",16,122,778,27)
    button("Connect","Connect to Director",16,158,200)
    button("Mock","Load mock data",226,158,165)
    button("Reset","Disconnect",401,158,160)
    label("Startup connection",16,202,778,18,14)
    readout("StartupInfo",16,224,778,48)
    button("SaveStartup","Save current key + site",16,280,203)
    button("ReconnectSaved","Reconnect saved",229,280,165)
    button("ForgetStartup","Forget saved key",404,280,170)
    button("StartupActive","Boot: Read Only",584,280,210,true)
    label("Saved credentials are part of the design state. Protect design files.",16,318,778,20)
    label("Routing ready",16,346,94,20)
    layout.RoutingReady={Style="Led",PrettyName="Routing Ready",Position={117,346},Size={18,18},
      Color={40,170,85},OffColor={75,75,75},UnlinkOffColor=true}
    label("Busy",160,346,42,20)
    layout.Busy={Style="Led",PrettyName="Busy",Position={207,346},Size={18,18},
      Color={220,130,40},OffColor={75,75,75},UnlinkOffColor=true}
    label("Site",16,378,778,18)
    field("Site",16,400,600,30,"ComboBox")
    button("Refresh","Refresh devices",626,400,168)
    label("Device",16,441,778,18)
    field("Device",16,463,778,28,"ComboBox")
    readout("DeviceInfo",16,498,778,48)
    label("Channel inventory and current subscriptions",16,556,778,20)
    field("Channels",16,580,778,253,"ListBox")
    button("MockAlternate","Simulate alternate routing (mock only)",16,843,330)
  elseif page==2 then
    label("Preset slot",16,102,275,18)
    label("Preset name",310,102,484,18)
    field("PresetSlot",16,124,280,28,"ComboBox")
    field("PresetName",310,124,484,28)
    readout("PresetInfo",16,160,778,45)
    label("Include",16,216,56,18)
    layout.PresetInfo.Size={605,45}
    button("Refresh","Refresh routing",631,166,163)
    label("Receiver / RX channel",78,216,250,18)
    label("Current subscription (last read)",342,216,300,18)
    label("Status",650,216,144,18)
    local function checkbox(name,x,y)
      layout[name]={Style="Button",ButtonStyle="Toggle",ButtonVisualStyle="Flat",
        Legend="",Position={x,y},Size={23,23},FontSize=15,Color={40,120,85},
        UnlinkOffColor=true,OffColor={100,100,100},StrokeColor={70,70,70},
        StrokeWidth=1,CornerRadius=3,TextColor={255,255,255}}
    end
    local function smallButton(name,legend,x,y,w)
      layout[name]={Style="Button",ButtonStyle="Trigger",ButtonVisualStyle="Flat",
        Legend=legend,Position={x,y},Size={w,23},FontSize=11,
        Color={40,87,115},TextColor={255,255,255}}
    end
    for i=1,RECEIVER_ROWS do
      local y=238+(i-1)*26
      checkbox("IncludeReceiver"..i,28,y)
      field("ReceiverName"..i,78,y,255,23,"Text",true)
      field("ReceiverSummary"..i,342,y,300,23,"Text",true)
      smallButton("ExpandReceiver"..i,"▸",755,y,39)
      checkbox("IncludeChannel"..i,77,y)
      field("ChannelName"..i,110,y,223,23,"Text",true)
      field("ChannelSubscription"..i,342,y,300,23,"Text",true)
      field("ChannelStatus"..i,650,y,144,23,"Text",true)
    end
    local footer=238+RECEIVER_ROWS*26+6
    button("PrevReceiverPage","« Page",16,footer,72)
    button("ScrollUp","▲ Up",94,footer,69)
    button("ScrollDown","▼ Down",169,footer,78)
    button("NextReceiverPage","Page »",253,footer,73)
    readout("ReceiverPage",332,footer,124,30)
    button("IncludeAll","Include all RX",466,footer,155)
    button("ClearSelection","Clear selection",631,footer,163)
    button("Capture","Capture selected routing",16,footer+38,225)
    readout("CaptureInfo",251,footer+38,406,40)
    button("ClearSlot","Clear slot",667,footer+38,127)
    label("Saved receiver assignments (including explicitly unassigned RX)",16,footer+85,778,18)
    field("CaptureRows",16,footer+109,778,120,"ListBox")
  else
    label("Preset",16,104,300,18)
    label("Capture status",338,104,210,18)
    for i=1,SLOT_COUNT do
      local y=126+(i-1)*38
      field("RecallName"..i,16,y,310,30,"Text",true)
      field("RecallState"..i,338,y,210,30,"Text",true)
      button("PreviewSlot"..i,"Preview",558,y,110)
      button("RecallSlot"..i,"Recall",678,y,116)
      layout["RecallSlot"..i].PrettyName=string.format("Recall Slot %02d",i)
    end
    readout("PreviewInfo",16,438,778,48)
    field("PreviewRows",16,492,778,140,"ListBox")
    readout("ResultInfo",16,642,778,44)
    field("ResultRows",16,692,778,140,"ListBox")
  end
  for i=1,SLOT_COUNT do
    layout["PresetData"..i]={Style="None",Position={0,0},Size={1,1}}
  end
  return layout,graphics
end
