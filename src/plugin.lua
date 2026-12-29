-- Dante Routing Manager: independent Q-SYS control plugin.
PluginInfo = {
  Name = "Dante Routing Manager",
  Version = "0.1.0.0",
  BuildVersion = "0.1.0.0",
  Id = "b562fc8e-3ff9-4ec6-9f72-cf5b8af1b269",
  Description = "Read-only Dante Director site, device and routing discovery",
  Author = "Dante Routing Manager contributors"
}

function GetColor(props) return {40, 87, 115} end
function GetPrettyName(props) return "Dante Routing Manager" end
function GetProperties() return {} end

function GetControls(props)
  local controls = {}
  local function add(name, kind, options)
    local c = {Name=name, ControlType=kind, Count=1, UserPin=false}
    for k,v in pairs(options or {}) do c[k]=v end
    controls[#controls+1]=c
  end
  for _, name in ipairs({"ApiKey","Site","Device","Channels","CaptureRows"}) do
    add(name, "Text")
  end
  for _, name in ipairs({"Status","DeviceInfo","CaptureInfo"}) do
    add(name, "Indicator", {IndicatorType="Text"})
  end
  for _, name in ipairs({"Connect","Mock","Reset","Refresh","Capture"}) do
    add(name, "Button", {ButtonType="Trigger"})
  end
  return controls
end

function GetControlLayout(props)
  local layout, graphics = {}, {}
  local function label(s,x,y,w,h,size)
    graphics[#graphics+1]={Type="Label",Text=s,Position={x,y},Size={w,h},
      FontSize=size or 12,HTextAlign="Left"}
  end
  local function field(name,x,y,w,h,style,readonly)
    layout[name]={Style=style or "Text",Position={x,y},Size={w,h},
      FontSize=12,HTextAlign="Left",IsReadOnly=readonly or false}
  end
  local function button(name,legend,x,y,w)
    layout[name]={Style="Button",ButtonStyle="Trigger",Legend=legend,
      Position={x,y},Size={w,30},FontSize=12,Color={40,87,115},TextColor={255,255,255}}
  end
  label("Dante Routing Manager  |  v0.1.0  |  Read-only",16,12,704,28,19)
  label("Director API key (temporary; cleared when connecting)",16,49,704,18)
  field("ApiKey",16,72,704,27)
  button("Connect","Connect to Director",16,108,200)
  button("Mock","Load mock data",226,108,165)
  button("Reset","Reset / clear key",401,108,160)
  field("Status",16,148,704,52,"Text",true)
  layout.Status.WordWrap=true
  label("Site",16,208,280,18)
  field("Site",16,230,532,30,"ComboBox")
  button("Refresh","Refresh devices",558,230,162)
  label("Receiver / transmitter device",16,270,704,18)
  field("Device",16,292,704,28,"ComboBox")
  field("DeviceInfo",16,327,704,40,"Text",true)
  layout.DeviceInfo.WordWrap=true
  label("Channel inventory and current subscriptions",16,374,704,20)
  field("Channels",16,398,704,186,"ListBox")
  button("Capture","Capture site routing",16,596,200)
  field("CaptureInfo",226,596,494,42,"Text",true)
  layout.CaptureInfo.WordWrap=true
  label("Captured receiver assignments (session only; no recall)",16,645,704,20)
  field("CaptureRows",16,669,704,151,"ListBox")
  return layout, graphics
end
