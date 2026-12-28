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
    LINE_COLOR = Color3.new(1, 1, 1),
    LINE_THICKNESS = 1,
    SHIFT = Vector2.new(0, 0),
}

local env = getgenv and getgenv() or _G
if env.LidarPathStop then env.LidarPathStop() end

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

local fresh = {}

local function link(a, b)
    if not (a and b and a ~= b and points[a] and points[b]) then return end
    local far = (points[a].pos - camera.CFrame.Position).Magnitude * CONFIG.STEP * 2.5
    if (points[a].pos - points[b].pos).Magnitude > math.max(CONFIG.MAX_EDGE_DIST, far) then return end
    if adj[a][b] then return end
    adj[a][b] = true
    adj[b][a] = true
    table.insert(fresh, { a, b })
end

local function linkNear(key)
    local p = points[key]
    if p.near then return end
    p.near = true
    local c = CONFIG.CELL_SIZE
    local x = math.floor(p.pos.X / c + 0.5)
    local y = math.floor(p.pos.Y / c + 0.5)
    local z = math.floor(p.pos.Z / c + 0.5)
    local r = math.ceil(CONFIG.NEAR_DIST / c)
    for dx = -r, r do
        for dy = -r, r do
            for dz = -r, r do
                local other = (x + dx) .. "_" .. (y + dy) .. "_" .. (z + dz)
                local q = points[other]
                if q and (q.pos - p.pos).Magnitude <= CONFIG.NEAR_DIST then
                    link(key, other)
                end
            end
        end
    end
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
            linkNear(key)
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

local chains = {}
local lastBuild, drawnView = 0, nil

local function alive(a, b)
    return adj[a] and adj[a][b] and points[a] and points[b]
end

local function build(camera)
    local kept, retired = {}, {}
    for _, chain in ipairs(chains) do
        local keys, ok = chain.keys, true
        for i = 1, #keys - 1 do
            if not alive(keys[i], keys[i + 1]) then ok = false break end
        end
        if ok then
            table.insert(kept, chain)
        else
            table.insert(retired, chain.path)
            for i = 1, #keys - 1 do
                if alive(keys[i], keys[i + 1]) then table.insert(fresh, { keys[i], keys[i + 1] }) end
            end
        end
    end

    local from, done = {}, {}
    for _, e in ipairs(fresh) do
        if alive(e[1], e[2]) then
            for _, k in ipairs(e) do
                from[k] = from[k] or {}
                table.insert(from[k], e)
            end
        end
    end
    for _, e in ipairs(fresh) do
        if alive(e[1], e[2]) and not done[e] then
            done[e] = true
            local keys = { e[1], e[2] }
            local tip = e[2]
            while #keys < 20 do
                local found
                for _, o in ipairs(from[tip]) do
                    if not done[o] then found = o break end
                end
                if not found then break end
                done[found] = true
                tip = found[1] == tip and found[2] or found[1]
                table.insert(keys, tip)
            end
            local path = Instance.new("Path2D")
            path.Color3 = CONFIG.LINE_COLOR
            path.Thickness = CONFIG.LINE_THICKNESS
            table.insert(kept, { keys = keys, path = path, new = true })
        end
    end
    table.clear(fresh)
    chains = kept
    return retired
end

local function place(camera, chain, cache)
    local list = {}
    for _, key in ipairs(chain.keys) do
        local p = cache[key]
        if not p then
            p = camera:WorldToScreenPoint(points[key].pos) - Vector3.new(root.AbsolutePosition.X, root.AbsolutePosition.Y, 0)
            cache[key] = p
        end
        if p.Z <= 0 then
            chain.path.Visible = false
            return
        end
        table.insert(list, Path2DControlPoint.new(UDim2.fromOffset(p.X, p.Y)))
    end
    chain.path:SetControlPoints(list)
    chain.path.Visible = true
end

local function render()
    local camera = workspace.CurrentCamera
    local retired
    if os.clock() - lastBuild >= 0.12 then
        lastBuild = os.clock()
        retired = build(camera)
    end
    local moved = camera.CFrame ~= drawnView
    drawnView = camera.CFrame
    local cache = {}
    for _, chain in ipairs(chains) do
        local whole = true
        for _, key in ipairs(chain.keys) do
            if not points[key] then whole = false break end
        end
        if whole and (moved or chain.new) then
            place(camera, chain, cache)
            if chain.new then
                chain.path.Parent = root
                chain.new = false
            end
        end
    end
    if retired then
        for _, path in ipairs(retired) do path:Destroy() end
    end
end

local function start()
    if scanConn then return end
    gui.Enabled = true
    task.defer(function()
        local inset = game:GetService("GuiService"):GetGuiInset()
        print("Lidar Path2D замер: слой", root.AbsolutePosition, root.AbsoluteSize,
            "inset", inset, "экран", workspace.CurrentCamera.ViewportSize)
    end)
    scanConn = RunService.Heartbeat:Connect(scanTick)
    RunService:BindToRenderStep("LidarPathRender", Enum.RenderPriority.Camera.Value + 1, render)
    renderConn = true
end

local function stop()
    if scanConn then scanConn:Disconnect() scanConn = nil end
    if renderConn then RunService:UnbindFromRenderStep("LidarPathRender") renderConn = nil end
    gui.Enabled = false
    for _, chain in ipairs(chains) do chain.path:Destroy() end
    chains, drawnView = {}, nil
    table.clear(points)
    table.clear(adj)
    table.clear(grid)
    table.clear(fresh)
end

local tool = Instance.new("Tool")
tool.Name = "Lidar Path2D"
tool.RequiresHandle = false
tool.Parent = player:WaitForChild("Backpack")
tool.Equipped:Connect(start)
tool.Unequipped:Connect(stop)

local respawn = player.CharacterAdded:Connect(function()
    stop()
    tool.Parent = player:WaitForChild("Backpack")
end)

env.LidarPathStop = function()
    stop()
    respawn:Disconnect()
    gui:Destroy()
    tool:Destroy()
end