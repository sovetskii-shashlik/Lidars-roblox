local player = game.Players.LocalPlayer
local camera = workspace.CurrentCamera
local RunService = game:GetService("RunService")

local CONFIG = {
    CELL_SIZE = 2.5,
    NEAR_DIST = 4.5,
    HALF_FOV = math.rad(55),
    STEP = math.rad(1.8),
    BUDGET = 250,
    MAX_DISTANCE = 15000,
    MAX_EDGE_DIST = 10,
    STALE_TIME = 1.5,
    CLEANUP_INTERVAL = 0.01,
    WIDTH = 0.0025,
    MAX_BEAMS = 2500,
    NEAR_COLOR = Color3.fromRGB(255, 60, 60),
    FAR_COLOR = Color3.fromRGB(60, 140, 255),
    FAR_DIST = 100,
    LINE_THICKNESS = 1,
    SHIFT = Vector2.new(0, 0),
}

local env = getgenv and getgenv() or _G
if env.LidarBeamStop then env.LidarBeamStop() end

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

local beamCount = 0

local function attachmentOf(data)
    if not data.att then
        local att = Instance.new("Attachment")
        att.Position = data.pos
        att.Parent = workspace.Terrain
        data.att = att
    end
    return data.att
end

local function link(a, b)
    if not (a and b and a ~= b and points[a] and points[b]) then return end
    local far = (points[a].pos - camera.CFrame.Position).Magnitude * CONFIG.STEP * 2.5
    if (points[a].pos - points[b].pos).Magnitude > math.max(CONFIG.MAX_EDGE_DIST, far) then return end
    if adj[a][b] then return end
    if beamCount >= CONFIG.MAX_BEAMS then return end

    local dist = (points[a].pos - camera.CFrame.Position).Magnitude
    local beam = Instance.new("Beam")
    beam.Attachment0 = attachmentOf(points[a])
    beam.Attachment1 = attachmentOf(points[b])
    beam.Width0, beam.Width1 = dist * CONFIG.WIDTH, dist * CONFIG.WIDTH
    beam.Color = ColorSequence.new(CONFIG.NEAR_COLOR:Lerp(CONFIG.FAR_COLOR, math.min(dist / CONFIG.FAR_DIST, 1)))
    beam.Transparency = NumberSequence.new(0)
    beam.LightEmission, beam.LightInfluence = 1, 0
    beam.FaceCamera, beam.Segments = true, 1
    beam.ZOffset = 0.3
    beam.Parent = workspace.Terrain

    adj[a][b] = beam
    adj[b][a] = beam
    beamCount += 1
end

local function cleanup()
    local now = os.clock()
    local camera = workspace.CurrentCamera
    local vp = camera.ViewportSize
    for key, data in pairs(points) do
        local p = camera:WorldToViewportPoint(data.pos)
        local outside = p.Z <= 0 or p.X < 0 or p.X > vp.X or p.Y < 0 or p.Y > vp.Y
        if outside or now - data.t > CONFIG.STALE_TIME then
            for n, beam in pairs(adj[key]) do
                beam:Destroy()
                beamCount -= 1
                if adj[n] then adj[n][key] = nil end
            end
            if data.att then data.att:Destroy() end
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

local function start()
    if scanConn then return end
    scanConn = RunService.Heartbeat:Connect(scanTick)
end

local function stop()
    if scanConn then scanConn:Disconnect() scanConn = nil end
    for _, data in pairs(points) do
        if data.att then data.att:Destroy() end
    end
    for _, list in pairs(adj) do
        for _, beam in pairs(list) do beam:Destroy() end
    end
    beamCount = 0
    table.clear(points)
    table.clear(adj)
    table.clear(grid)
end

local tool = Instance.new("Tool")
tool.Name = "Lidar Beam"
tool.RequiresHandle = false
tool.Parent = player:WaitForChild("Backpack")
tool.Equipped:Connect(start)
tool.Unequipped:Connect(stop)

local respawn = player.CharacterAdded:Connect(function()
    stop()
    tool.Parent = player:WaitForChild("Backpack")
end)

env.LidarBeamStop = function()
    stop()
    respawn:Disconnect()
    tool:Destroy()
end