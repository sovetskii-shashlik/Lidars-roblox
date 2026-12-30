local player = game.Players.LocalPlayer
local camera = workspace.CurrentCamera
local RunService = game:GetService("RunService")

local CONFIG = {
    CELL_SIZE = 1.8,
    STEP = math.rad(1.8),
    BUDGET = 270,
    MAX_EDGE_DIST = 10,
    DIAGONALS = true,
    STALE_TIME = 1,
    CLEANUP_INTERVAL = 0.001,
    WIDTH = 0.0021,
    NEAR_COLOR = Color3.fromRGB(255, 255, 255),
    FAR_COLOR = Color3.fromRGB(255, 255, 255),
    FAR_DIST = 300,
}

local env = getgenv and getgenv() or _G
if env.LidarVPStop then env.LidarVPStop() end

local points, adj, grid = {}, {}, {}
local scanIndex, lastClean = 0, 0
local scanConn

local params = RaycastParams.new()
params.FilterType = Enum.RaycastFilterType.Exclude
params.RespectCanCollide = true


local function touchPoint(pos, normal)
    local c = CONFIG.CELL_SIZE
    local x = math.floor(pos.X / c + 0.5)
    local y = math.floor(pos.Y / c + 0.5)
    local z = math.floor(pos.Z / c + 0.5)
    local key = x .. "_" .. y .. "_" .. z
    local point = points[key]
    if not point then
        local center = Vector3.new(x, y, z) * c
        local snapped = center - normal * (center - pos):Dot(normal)
        if (snapped - pos).Magnitude > c then snapped = pos end
        point = { pos = snapped, normal = normal, x = x, y = y, z = z }
        points[key] = point
        adj[key] = {}
    end
    point.t = os.clock()
    return key
end

local gui = Instance.new("ScreenGui")
gui.IgnoreGuiInset, gui.ResetOnSpawn, gui.Enabled = true, false, false
pcall(function() gui.ScreenInsets = Enum.ScreenInsets.None end)
gui.Parent = player:WaitForChild("PlayerGui")

local view = Instance.new("ViewportFrame")
view.Size, view.BackgroundTransparency = UDim2.fromScale(1, 1), 1
view.Ambient, view.LightColor = Color3.new(1, 1, 1), Color3.new(0, 0, 0)
view.Parent = gui

local viewCamera = Instance.new("Camera")
viewCamera.Parent = view
view.CurrentCamera = viewCamera

local active, free = {}, {}
local lastEye

local function draw(a, b)
    local part = table.remove(free)
    if not part then
        part = Instance.new("Part")
        part.Anchored, part.CanCollide, part.CanQuery, part.CanTouch = true, false, false, false
        part.CastShadow, part.Material = false, Enum.Material.SmoothPlastic
    end
    local edge = { from = points[a].pos, to = points[b].pos, part = part, new = true }
    function edge:Destroy()
        if not active[self] then return end
        active[self] = nil
        self.part.Parent = nil
        table.insert(free, self.part)
    end
    active[edge] = true
    return edge
end

local function place(edge, eye)
    local from, to = edge.from, edge.to
    local middle = (from + to) / 2
    local length = (to - from).Magnitude
    local look = middle - eye
    local right = (to - from):Cross(look)
    if length < 0.01 or right.Magnitude < 1e-4 then return end
    local dist = look.Magnitude
    local width = dist * CONFIG.WIDTH
    local x = (to - from).Unit
    local z = right.Unit
    local y = z:Cross(x)
    edge.part.Size = Vector3.new(length + width, 0.001, width)
    edge.part.CFrame = CFrame.fromMatrix(middle, x, y, z)
    edge.part.Color = CONFIG.NEAR_COLOR:Lerp(CONFIG.FAR_COLOR, math.min(dist / CONFIG.FAR_DIST, 1))
    edge.part.Parent = view
    edge.new = false
end

local function render()
    local cam = workspace.CurrentCamera
    viewCamera.CFrame, viewCamera.FieldOfView = cam.CFrame, cam.FieldOfView
    local eye = cam.CFrame.Position
    local moved = not lastEye or (eye - lastEye).Magnitude > 0.3
    if moved then lastEye = eye end
    for edge in pairs(active) do
        if moved or edge.new then place(edge, eye) end
    end
end

local function link(a, b)
    if not (a and b and a ~= b and points[a] and points[b]) then return end
    if adj[a][b] then return end
    local from, to = points[a].pos, points[b].pos
    local far = (from - camera.CFrame.Position).Magnitude * CONFIG.STEP * 2.5
    if (from - to).Magnitude > math.max(CONFIG.MAX_EDGE_DIST, far) then return end
    local object = draw(a, b)
    adj[a][b] = object
    adj[b][a] = object
end

local DIRECTIONS = {
    { 1, 0, 0 }, { -1, 0, 0 }, { 0, 1, 0 }, { 0, -1, 0 }, { 0, 0, 1 }, { 0, 0, -1 },
}

local DIAGONALS = {}
for _, a in ipairs({ -1, 1 }) do
    for _, b in ipairs({ -1, 1 }) do
        table.insert(DIAGONALS, { a, b, 0 })
        table.insert(DIAGONALS, { a, 0, b })
        table.insert(DIAGONALS, { 0, a, b })
    end
end

local function linkAxes(key)
    local p = points[key]
    for _, d in ipairs(DIRECTIONS) do
        for step = 1, 2 do
            local other = (p.x + d[1] * step) .. "_" .. (p.y + d[2] * step) .. "_" .. (p.z + d[3] * step)
            local q = points[other]
            if q then
                local delta = q.pos - p.pos
                if delta.Magnitude < 3 or math.abs(delta:Dot(p.normal)) < 0.8 then
                    link(key, other)
                end
                break
            end
        end
    end
    if not CONFIG.DIAGONALS then return end
    for _, d in ipairs(DIAGONALS) do
        local other = (p.x + d[1]) .. "_" .. (p.y + d[2]) .. "_" .. (p.z + d[3])
        local q = points[other]
        if q and math.abs((q.pos - p.pos):Dot(p.normal)) < 0.6 then
            link(key, other)
        end
    end
end

local function removePoint(key)
    for n, object in pairs(adj[key]) do
        if typeof(object) ~= "boolean" then object:Destroy() end
        if adj[n] then adj[n][key] = nil end
    end
    local att = points[key].att
    if att then att:Destroy() end
    adj[key], points[key] = nil, nil
end

local function cleanup()
    local now = os.clock()
    local cam = workspace.CurrentCamera
    local vp = cam.ViewportSize
    for key, data in pairs(points) do
        local p = cam:WorldToViewportPoint(data.pos)
        local outside = p.Z <= 0 or p.X < 0 or p.X > vp.X or p.Y < 0 or p.Y > vp.Y
        if outside or now - data.t > CONFIG.STALE_TIME then
            removePoint(key)
        end
    end
end

local function scanTick()
    camera = workspace.CurrentCamera
    params.FilterDescendantsInstances = { player.Character }
    local origin = camera.CFrame.Position
    local rx, ry = camera.CFrame:ToOrientation()
    local angle = CONFIG.STEP
    rx = math.floor(rx / angle + 0.5) * angle
    ry = math.floor(ry / angle + 0.5) * angle
    local vp = camera.ViewportSize
    local halfV = math.rad(camera.FieldOfView) / 2
    local halfH = math.atan(math.tan(halfV) * vp.X / vp.Y)
    local rows = math.ceil(2 * halfV / angle)
    local cols = math.ceil(2 * halfH / angle)
    if grid.rows ~= rows or grid.cols ~= cols then
        table.clear(grid)
        grid.rows, grid.cols = rows, cols
    end
    for _ = 1, CONFIG.BUDGET do
        scanIndex = scanIndex % (rows * cols)
        local row, col = math.floor(scanIndex / cols), scanIndex % cols
        scanIndex += 1

        local dir = CFrame.fromOrientation(rx + (row - rows // 2) * angle, ry + (col - cols // 2) * angle, 0).LookVector
        local hit = workspace:Raycast(origin, dir * 15000, params)
        local key = hit and touchPoint(hit.Position, hit.Normal) or nil

        grid[row] = grid[row] or {}
        if key then
            linkAxes(key)
            if hit.Distance > 90 and col > 0 then link(key, grid[row][col - 1]) end
            if hit.Distance > 90 and grid[row - 1] then link(key, grid[row - 1][col]) end
        end
        grid[row][col] = key
    end

    if os.clock() - lastClean >= CONFIG.CLEANUP_INTERVAL then
        lastClean = os.clock()
        cleanup()
    end
end


local function start()
    if scanConn then return end
    scanConn = RunService.Heartbeat:Connect(scanTick)
    gui.Enabled = true
    RunService:BindToRenderStep("LidarVPRender", Enum.RenderPriority.Camera.Value + 1, render)
end

local function stop()
    if scanConn then scanConn:Disconnect() scanConn = nil end
    RunService:UnbindFromRenderStep("LidarVPRender")
    gui.Enabled = false
    for key in pairs(points) do removePoint(key) end
    table.clear(grid)
end

local tool = Instance.new("Tool")
tool.Name = "Lidar Viewport"
tool.RequiresHandle = false
tool.Parent = player:WaitForChild("Backpack")
tool.Equipped:Connect(start)
tool.Unequipped:Connect(stop)

local respawn = player.CharacterAdded:Connect(function()
    stop()
    tool.Parent = player:WaitForChild("Backpack")
end)

env.LidarVPStop = function()
    stop()
    respawn:Disconnect()
    tool:Destroy()
    gui:Destroy()
end
