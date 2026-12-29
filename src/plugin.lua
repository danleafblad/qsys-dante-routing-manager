-- Dante Routing Manager: independent Q-SYS control plugin.
PluginInfo = {
  Name = "Dante Routing Manager",
  Version = "0.3.0.0",
  BuildVersion = "0.3.0.0",
  Id = "b562fc8e-3ff9-4ec6-9f72-cf5b8af1b269",
  Description = "Site-scoped Dante Director routing presets with selective receivers and RX channels",
  Author = "Dante Routing Manager contributors"
}
local SLOT_COUNT = 8
local RECEIVER_ROWS = 8
local PageNames = {"Connection", "Presets", "Recall"}

function GetColor(props) return {40,87,115} end
function GetPrettyName(props) return "Dante Routing Manager" end
function GetProperties() return {} end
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
  for _,name in ipairs({"Status","DeviceInfo","PresetInfo","CaptureInfo","PreviewInfo","ResultInfo","ReceiverPage"}) do
    add(name,"Indicator",{IndicatorType="Text"})
  end
  for _,name in ipairs({"Connect","Mock","Reset","Refresh","MockAlternate","PrevReceiverPage","NextReceiverPage",
      "IncludeAll","ClearSelection","ClearSlot","Capture","Preview","Apply"}) do
    add(name,"Button",{ButtonType="Trigger"})
  end
  add("ArmLive","Button",{ButtonType="Toggle"})
  for i=1,RECEIVER_ROWS do
    add("IncludeReceiver"..i,"Button",{ButtonType="Toggle"})
    add("ReceiverName"..i,"Indicator",{IndicatorType="Text"})
    add("ReceiverChannels"..i,"Text")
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
  label("Dante Routing Manager | v0.3.0",16,10,778,28,19)
  readout("Status",16,42,778,48)
  local page=(props and props.page_index and props.page_index.Value) or 1
  if page==1 then
    label("Director API key (temporary; cleared when connecting)",16,100,778,18)
    field("ApiKey",16,122,778,27)
    button("Connect","Connect to Director",16,158,200)
    button("Mock","Load mock data",226,158,165)
    button("Reset","Reset / clear key",401,158,160)
    label("Site",16,202,778,18)
    field("Site",16,224,600,30,"ComboBox")
    button("Refresh","Refresh devices",626,224,168)
    label("Device",16,267,778,18)
    field("Device",16,289,778,28,"ComboBox")
    readout("DeviceInfo",16,324,778,48)
    label("Channel inventory and current subscriptions",16,382,778,20)
    field("Channels",16,406,778,285,"ListBox")
    button("MockAlternate","Simulate alternate routing (mock only)",16,702,330)
    label("Use Presets to capture routing and Recall to preview/apply it.",16,743,778,25)
  else
    label("Preset slot",16,102,275,18)
    label("Preset name",310,102,484,18)
    field("PresetSlot",16,124,280,28,"ComboBox")
    field("PresetName",310,124,484,28)
    readout("PresetInfo",16,160,778,45)
    if page==2 then
      label("Include",16,216,56,18)
      label("Receiving device",78,216,405,18)
      label("RX channel selection",490,216,304,18)
      for i=1,RECEIVER_ROWS do
        local y=238+(i-1)*32
        local name="IncludeReceiver"..i
        layout[name]={Style="Button",ButtonStyle="Toggle",ButtonVisualStyle="Flat",
          Legend="",Position={28,y},Size={26,26},FontSize=16,Color={40,120,85},
          UnlinkOffColor=true,OffColor={100,100,100},StrokeColor={70,70,70},
          StrokeWidth=1,CornerRadius=3,TextColor={255,255,255}}
        field("ReceiverName"..i,78,y,405,26,"Text",true)
        field("ReceiverChannels"..i,490,y,304,26,"ComboBox")
      end
      button("PrevReceiverPage","Previous",16,500,105)
      readout("ReceiverPage",131,500,210,32)
      button("NextReceiverPage","Next",351,500,105)
      button("IncludeAll","Include all RX",466,500,155)
      button("ClearSelection","Clear selection",631,500,163)
      button("Capture","Capture selected routing",16,540,225)
      readout("CaptureInfo",251,540,406,40)
      button("ClearSlot","Clear slot",667,540,127)
      label("Saved receiver assignments (including explicitly unassigned RX)",16,589,778,18)
      field("CaptureRows",16,612,778,150,"ListBox")
    else
      label("Review the proposed changes before applying. Live recall must be armed.",16,216,778,20)
      button("Preview","Preview recall",16,246,175)
      button("ArmLive","Arm live recall",201,246,175,true)
      button("Apply","Apply preview",386,246,175)
      readout("PreviewInfo",16,286,778,44)
      field("PreviewRows",16,340,778,186,"ListBox")
      readout("ResultInfo",16,536,778,44)
      field("ResultRows",16,590,778,186,"ListBox")
    end
  end
  for i=1,SLOT_COUNT do
    layout["PresetData"..i]={Style="None",Position={0,0},Size={1,1}}
  end
  return layout,graphics
end
