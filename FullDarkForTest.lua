-- Full Dark (совместим с Lidar Mesh / EditableMesh / ViewportFrame / Drawing)
local Lighting   = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local Players    = game:GetService("Players")
local Workspace  = game:GetService("Workspace")

local BLACK = Color3.fromRGB(0, 0, 0)

------------------------------------------------------------------
-- 1. Затемнение Lighting
------------------------------------------------------------------
local function applyDark()
    if Lighting.Ambient ~= BLACK then Lighting.Ambient = BLACK end
    if Lighting.OutdoorAmbient ~= BLACK then Lighting.OutdoorAmbient = BLACK end
    if Lighting.Brightness ~= 0 then Lighting.Brightness = 0 end
    if Lighting.ClockTime ~= 0 then Lighting.ClockTime = 0 end
    if Lighting.GeographicLatitude ~= 0 then Lighting.GeographicLatitude = 0 end
    if Lighting.FogColor ~= BLACK then Lighting.FogColor = BLACK end
    if Lighting.FogStart ~= 0 then Lighting.FogStart = 0 end
    if Lighting.FogEnd ~= 100000 then Lighting.FogEnd = 100000 end
    if Lighting.EnvironmentDiffuseScale ~= 0 then Lighting.EnvironmentDiffuseScale = 0 end
    if Lighting.EnvironmentSpecularScale ~= 0 then Lighting.EnvironmentSpecularScale = 0 end
    if Lighting.ExposureCompensation ~= -3 then Lighting.ExposureCompensation = -3 end
end

------------------------------------------------------------------
-- 2. Свет / пост-эффекты / небо
--    ВАЖНО: не трогаем MeshPart и объекты лидаров
------------------------------------------------------------------
local function isLidarObject(v)
    -- Имя/папка/модель лидара
    local name = v.Name
    if name and name:lower():find("lidar") then return true end
    local p = v.Parent
    while p and p ~= Workspace do
        if p.Name and p.Name:lower():find("lidar") then return true end
        p = p.Parent
    end
    return false
end

local function killLight(v)
    if not v then return end
    if isLidarObject(v) then return end

    if v:IsA("Light") then
        if v.Enabled then v.Enabled = false end
        if v.Brightness ~= 0 then v.Brightness = 0 end
        if v.Range ~= 0 then v.Range = 0 end
        if v.Color ~= BLACK then v.Color = BLACK end
    elseif v:IsA("PostEffect") then
        if v.Enabled then v.Enabled = false end
    elseif v:IsA("Sky") then
        if v.StarCount ~= 0 then v.StarCount = 0 end
        if v.CelestialBodiesShown then v.CelestialBodiesShown = false end
    elseif v:IsA("ParticleEmitter") or v:IsA("Fire") or v:IsA("Smoke") or v:IsA("Sparkles") then
        if not isLidarObject(v) and v.Enabled then v.Enabled = false end
    end
end

local function killGlowingPart(v)
    if not v or isLidarObject(v) then return end
    if not v:IsA("BasePart") then return end
    if v:IsA("MeshPart") then return end -- MeshPart лидаров/мешей не трогаем

    local mat = v.Material
    if mat == Enum.Material.Neon or mat == Enum.Material.ForceField then
        v.Material = Enum.Material.SmoothPlastic
        v.Color = BLACK
    elseif mat == Enum.Material.Glass then
        v.Material = Enum.Material.SmoothPlastic
        v.Color = BLACK
        v.Transparency = 1
    end
end

------------------------------------------------------------------
-- 3. События
------------------------------------------------------------------
for _, prop in ipairs({
    "Ambient", "OutdoorAmbient", "Brightness", "ClockTime",
    "GeographicLatitude", "FogColor", "FogStart", "FogEnd",
    "EnvironmentDiffuseScale", "EnvironmentSpecularScale",
    "ExposureCompensation",
}) do
    Lighting:GetPropertyChangedSignal(prop):Connect(applyDark)
end

local function watch(container)
    container.DescendantAdded:Connect(function(v)
        task.defer(function()
            killLight(v)
            killGlowingPart(v)
        end)
    end)
end

watch(Lighting)
watch(Workspace)

------------------------------------------------------------------
-- 4. Персонаж
------------------------------------------------------------------
local function handleChar(char)
    for _, v in ipairs(char:GetDescendants()) do
        killLight(v)
        killGlowingPart(v)
    end
    char.DescendantAdded:Connect(function(v)
        task.defer(function()
            killLight(v)
            killGlowingPart(v)
        end)
    end)
end

Players.LocalPlayer.CharacterAdded:Connect(handleChar)
if Players.LocalPlayer.Character then
    handleChar(Players.LocalPlayer.Character)
end

------------------------------------------------------------------
-- 5. Старт
------------------------------------------------------------------
applyDark()
for _, v in ipairs(Lighting:GetDescendants()) do killLight(v) end
for _, v in ipairs(Workspace:GetDescendants()) do
    killLight(v)
    killGlowingPart(v)
end

------------------------------------------------------------------
-- 6. Непрерывный цикл (лёгкий)
--    Только Lighting + верхний уровень Workspace, без MeshPart
------------------------------------------------------------------
RunService.Heartbeat:Connect(function()
    applyDark()
    for _, v in ipairs(Lighting:GetChildren()) do
        killLight(v)
    end
end)

print("🌑 Full Dark (Mesh-совместимый) запущен")