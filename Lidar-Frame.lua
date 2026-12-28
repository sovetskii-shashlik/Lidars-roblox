local player = game.Players.LocalPlayer
local camera = workspace.CurrentCamera
local RunService = game:GetService("RunService")

local CONFIG = {
    CELL_SIZE = 3.5,
    NEAR_DIST = 4.5,
    HALF_FOV = math.rad(35),
    STEP = math.rad(2.2),
    BUDGET = 120,
    MAX_DISTANCE = 15000,
    MAX_EDGE_DIST = 10,
    STALE_TIME = 1.5,
    CLEANUP_INTERVAL = 0.1,
    THICKNESS = 1,
    LINE_COLOR = Color3.new(1, 1, 1),
    LINE_THICKNESS = 1,
    SHIFT = Vector2.new(0, 0),
}

local env = getgenv and getgenv() or _G
if env.LidarFrameStop then env.LidarFrameStop() end

local points, adj, grid, pool = {}, {}, {}, {}
local size = math.floor((2 * CONFIG.HALF_FOV) / CONFIG.STEP)
local scanIndex, lastClean = 0, 0
local scanConn, renderConn

local params = RaycastParams.new()
params.FilterType = Enum.RaycastFilterType.Exclude
params.RespectCanCollide = true

local function touchPoint(pos)
    local c = CONFIG.CELL_SIZE
    local key = math.floor(pos.X / c + 0.5) .. "_"
        .. math.floor(pos.Y / c + 0.5) .. "_"
        .. math.floor(pos.Z / c + 0.5)
    if points[key] then
        points[key].t = os.clock()
    else
        points[key] = { pos = pos, t = os.clock() }
        adj[key] = {}
    end
    return key
end

local function link(a, b)
    if not (a and b and a ~= b and points[a] and points[b]) then return end
    local far = (points[a].pos - camera.CFrame.Position).Magnitude * CONFIG.STEP * 2.5
    if (points[a].pos - points[b].pos).Magnitude > math.max(CONFIG.MAX_EDGE_DIST, far) then return end
    if adj[a][b] then return end
    adj[a][b] = true
    adj[b][a] = true
end

local function cleanup()
    local now = os.clock()
    local camera = workspace.CurrentCamera
    local vp = camera.ViewportSize
    for key, data in pairs(points) do
        local p = camera:WorldToViewportPoint(data.pos)
        local outside = p.Z <= 0 or p.X < 0 or p.X > vp.X or p.Y < 0 or p.Y > vp.Y
        if outside or now - data.t > CONFIG.STALE_TIME then
            for n in pairs(adj[key]) do
                if adj[n] then adj[n][key] = nil end
            end
            adj[key], points[key] = nil, nil
        end
    end
end

local function scanTick()
    camera = workspace.CurrentCamera
    params.FilterDescendantsInstances = { player.Character }
    local base = camera.CFrame
    for _ = 1, CONFIG.BUDGET do
        local row, col = math.floor(scanIndex / size), scanIndex % size
        scanIndex = (scanIndex + 1) % (size * size)

        local rot = CFrame.Angles((row - size / 2) * CONFIG.STEP, (col - size / 2) * CONFIG.STEP, 0)
        local hit = workspace:Raycast(base.Position, (base * rot).LookVector * CONFIG.MAX_DISTANCE, params)
        local key = hit and touchPoint(hit.Position) or nil

        grid[row] = grid[row] or {}
        if key then
            if col > 0 then link(key, grid[row][col - 1]) end
            if grid[row - 1] then link(key, grid[row - 1][col]) end
        end
        grid[row][col] = key
    end

    if os.clock() - lastClean >= CONFIG.CLEANUP_INTERVAL then
        lastClean = os.clock()
        cleanup()
    end
end

local gui = Instance.new("ScreenGui")
gui.IgnoreGuiInset, gui.ResetOnSpawn, gui.Enabled = true, false, false
pcall(function() gui.ScreenInsets = Enum.ScreenInsets.None end)
gui.Parent = player:WaitForChild("PlayerGui")

local root = Instance.new("Frame")
root.Size, root.BackgroundTransparency = UDim2.fromScale(1, 1), 1
root.Parent = gui

local shown = 0

local function render()
    local cam = workspace.CurrentCamera
    local origin, used = root.AbsolutePosition, 0
    local cache = {}
    local function project(key)
        local p = cache[key]
        if not p then
            p = cam:WorldToScreenPoint(points[key].pos)
            cache[key] = p
        end
        return p
    end
    for key in pairs(points) do
        for n in pairs(adj[key]) do
            if key < n and points[n] then
                local a, b = project(key), project(n)
                if a.Z > 0 and b.Z > 0 then
                    used += 1
                    local line = pool[used]
                    if not line then
                        line = Instance.new("Frame")
                        line.AnchorPoint = Vector2.new(0.5, 0.5)
                        line.BorderSizePixel = 0
                        line.BackgroundColor3 = CONFIG.LINE_COLOR
                        line.Parent = root
                        pool[used] = line
                    end
                    local dx, dy = b.X - a.X, b.Y - a.Y
                    line.Position = UDim2.fromOffset((a.X + b.X) / 2 - origin.X, (a.Y + b.Y) / 2 - origin.Y)
                    line.Size = UDim2.fromOffset(math.sqrt(dx * dx + dy * dy), CONFIG.THICKNESS)
                    line.Rotation = math.deg(math.atan2(dy, dx))
                    line.Visible = true
                end
            end
        end
    end
    for i = used + 1, shown do
        pool[i].Visible = false
    end
    shown = used
end

local function start()
    if scanConn then return end
    gui.Enabled = true
    scanConn = RunService.Heartbeat:Connect(scanTick)
    RunService:BindToRenderStep("LidarFrameRender", Enum.RenderPriority.Camera.Value + 1, render)
end

local function stop()
    if scanConn then
        scanConn:Disconnect()
        scanConn = nil
        RunService:UnbindFromRenderStep("LidarFrameRender")
    end
    gui.Enabled = false
    table.clear(points)
    table.clear(adj)
    table.clear(grid)
end

local tool = Instance.new("Tool")
tool.Name = "Lidar Frame"
tool.RequiresHandle = false
tool.Parent = player:WaitForChild("Backpack")
tool.Equipped:Connect(start)
tool.Unequipped:Connect(stop)

local respawn = player.CharacterAdded:Connect(function()
    stop()
    tool.Parent = player:WaitForChild("Backpack")
end)

env.LidarFrameStop = function()
    stop()
    respawn:Disconnect()
    tool:Destroy()
    gui:Destroy()
end