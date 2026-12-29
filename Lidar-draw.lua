local player = game.Players.LocalPlayer
local camera = workspace.CurrentCamera
local RunService = game:GetService("RunService")

local CONFIG = {
    CELL_SIZE = 1.8,
    STEP = math.rad(1.8),
    BUDGET = 250,
    MAX_EDGE_DIST = 10,
    DIAGONALS = true,
    STALE_TIME = 4,
    CLEANUP_INTERVAL = 0.001,
    LINE_COLOR = Color3.new(1, 1, 1),
    LINE_THICKNESS = 1,
    SHIFT = Vector2.new(0, 0),
}

local env = getgenv and getgenv() or _G
if env.LidarDrawStop then env.LidarDrawStop() end

local points, adj, grid = {}, {}, {}
local scanIndex, lastClean = 0, 0
local scanConn

local params = RaycastParams.new()
params.FilterType = Enum.RaycastFilterType.Exclude
params.RespectCanCollide = true

local function autoShift()
    local inset = game:GetService("GuiService"):GetGuiInset()
    local left = 0
    pcall(function()
        local function probe(mode)
            local gui = Instance.new("ScreenGui")
            gui.ScreenInsets = mode
            local frame = Instance.new("Frame")
            frame.Size, frame.BackgroundTransparency = UDim2.fromScale(1, 1), 1
            frame.Parent = gui
            gui.Parent = player:WaitForChild("PlayerGui")
            return gui, frame
        end
        local g1, full = probe(Enum.ScreenInsets.None)
        local g2, safe = probe(Enum.ScreenInsets.DeviceSafeInsets)
        task.wait(0.2)
        left = safe.AbsolutePosition.X - full.AbsolutePosition.X
        g1:Destroy()
        g2:Destroy()
    end)
    return Vector2.new(left, -inset.Y)
end

local function measure()
    local roots = { player:WaitForChild("PlayerGui") }
    pcall(function() table.insert(roots, game:GetService("CoreGui")) end)
    pcall(function() table.insert(roots, gethui()) end)

    local ref = Instance.new("ScreenGui")
    ref.IgnoreGuiInset = true
    pcall(function() ref.ScreenInsets = Enum.ScreenInsets.None end)
    local origin = Instance.new("Frame")
    origin.BackgroundTransparency, origin.Size = 1, UDim2.fromScale(1, 1)
    origin.Parent = ref
    ref.Parent = roots[1]

    local vp = workspace.CurrentCamera.ViewportSize
    local LENGTH = 200

    local function probe(at)
        local added, conns = {}, {}
        for _, root in ipairs(roots) do
            pcall(function()
                table.insert(conns, root.DescendantAdded:Connect(function(obj)
                    table.insert(added, obj)
                end))
            end)
        end
        local line = Drawing.new("Line")
        line.Thickness, line.Color = 2, Color3.new(1, 0, 0)
        line.From = at - Vector2.new(LENGTH / 2, 0)
        line.To = at + Vector2.new(LENGTH / 2, 0)
        line.Visible = true
        task.wait(0.2)

        local result, size
        for _, obj in ipairs(added) do
            pcall(function()
                local s = obj.AbsoluteSize
                if obj:IsA("GuiObject") and s.X > LENGTH * 0.3 and s.X < LENGTH * 3 and s.Y < 10 then
                    result = obj.AbsolutePosition + s / 2 - origin.AbsolutePosition
                    size = s.X / LENGTH
                end
            end)
        end
        for _, c in ipairs(conns) do c:Disconnect() end
        line:Remove()
        return result, size
    end

    local a, b = vp * 0.25, vp * 0.75
    local seenA, kA = probe(a)
    local seenB, kB = probe(b)
    ref:Destroy()
    if not (seenA and seenB) then return nil end

    local scale = Vector2.new((seenB.X - seenA.X) / (b.X - a.X), (seenB.Y - seenA.Y) / (b.Y - a.Y))
    if scale.X < 0.3 or scale.Y < 0.3 or math.abs(scale.X - (kA + kB) / 2) > 0.2 then return nil end
    return scale, seenA - a * scale
end

local scale, offset = Vector2.new(1, 1), Vector2.zero
if env.DrawingOriginal then
    print("Lidar Draw: найден фиксер Drawing, своя поправка выключена")
else
    local ok, s, o = pcall(measure)
    if ok and s then
        scale, offset = s, o
    else
        offset = -autoShift()
    end
    print("Lidar Draw: scale", scale, "offset", offset)
end

local function fix(x, y)
    return (Vector2.new(x, y) - offset) / scale + CONFIG.SHIFT
end

local pool = {}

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

local function draw()
    return true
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
        local outside = false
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

local function render()
    local used = 0
    local cam = workspace.CurrentCamera
    local cache = {}
    local function project(key)
        local p = cache[key]
        if not p then
            p = cam:WorldToViewportPoint(points[key].pos)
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
                        line = Drawing.new("Line")
                        line.Color = CONFIG.LINE_COLOR
                        line.Thickness = CONFIG.LINE_THICKNESS
                        pool[used] = line
                    end
                    line.From, line.To = fix(a.X, a.Y), fix(b.X, b.Y)
                    line.Visible = true
                end
            end
        end
    end
    for i = used + 1, #pool do pool[i].Visible = false end
end

local function start()
    if scanConn then return end
    scanConn = RunService.Heartbeat:Connect(scanTick)
    RunService:BindToRenderStep("LidarDrawRender", Enum.RenderPriority.Camera.Value + 1, render)
end

local function stop()
    if scanConn then scanConn:Disconnect() scanConn = nil end
    RunService:UnbindFromRenderStep("LidarDrawRender")
    for _, line in ipairs(pool) do line.Visible = false end
    for key in pairs(points) do removePoint(key) end
    table.clear(grid)
end

local tool = Instance.new("Tool")
tool.Name = "Lidar Draw"
tool.RequiresHandle = false
tool.Parent = player:WaitForChild("Backpack")
tool.Equipped:Connect(start)
tool.Unequipped:Connect(stop)

local respawn = player.CharacterAdded:Connect(function()
    stop()
    tool.Parent = player:WaitForChild("Backpack")
end)

env.LidarDrawStop = function()
    stop()
    respawn:Disconnect()
    tool:Destroy()
    for _, line in ipairs(pool) do line:Remove() end
end
