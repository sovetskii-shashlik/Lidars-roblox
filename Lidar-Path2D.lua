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
    CLEANUP_INTERVAL = 0.01,
    LINE_COLOR = Color3.new(1, 1, 1),
    LINE_THICKNESS = 1,
    RELINK = 0.5,
    CHECKS = 150,
    EDGES = true,
    EDGE_STEPS = 3,
    EDGE_RAYS = 90,
    EDGE_CELL = 0.35,
    SURFACE = 0.35,
}

local env = getgenv and getgenv() or _G
if env.LidarPathStop then env.LidarPathStop() end

local points, adj, grid, cells, hitGrid = {}, {}, {}, {}, {}
local scanIndex, lastClean = 0, 0
local checks, spare = 0, 0
local scanConn

local params = RaycastParams.new()
params.FilterType = Enum.RaycastFilterType.Exclude
params.RespectCanCollide = true

local function surfaceAt(pos, n)
    return workspace:Raycast(pos + n * CONFIG.SURFACE, -n * CONFIG.SURFACE * 2, params)
end

local function cellId(x, y, z)
    return ((x + 32768) * 65536 + y + 32768) * 65536 + z + 32768
end

local function faceOf(n)
    local ax, ay, az = math.abs(n.X), math.abs(n.Y), math.abs(n.Z)
    if ax >= ay and ax >= az then return n.X > 0 and 1 or 2 end
    if ay >= az then return n.Y > 0 and 3 or 4 end
    return n.Z > 0 and 5 or 6
end

local function addPoint(key, point)
    points[key] = point
    adj[key] = {}
end

local function touchPoint(pos, normal)
    local c = CONFIG.CELL_SIZE
    local x = math.floor(pos.X / c + 0.5)
    local y = math.floor(pos.Y / c + 0.5)
    local z = math.floor(pos.Z / c + 0.5)
    local face = faceOf(normal)
    local key = x .. "_" .. y .. "_" .. z .. "_" .. face
    if not points[key] then
        local center = Vector3.new(x, y, z) * c
        local snapped = center - normal * (center - pos):Dot(normal)
        local under = surfaceAt(snapped, normal)
        if (snapped - pos).Magnitude > c or not (under and under.Normal:Dot(normal) > 0.9) then
            snapped = pos
        end
        local cell = cellId(x, y, z)
        addPoint(key, { pos = snapped, normal = normal, x = x, y = y, z = z, cell = cell, face = face })
        cells[cell] = cells[cell] or {}
        cells[cell][face] = key
    end
    points[key].t = os.clock()
    return key
end

local function bend(p, q)
    local n1, n2 = p.normal, q.normal
    local k = n1:Dot(n2)
    if k >= 0.7 or k < -0.9 then return nil end
    local m = (p.pos + q.pos) / 2
    local r1, r2 = n1:Dot(p.pos - m), n2:Dot(q.pos - m)
    local det = 1 - k * k
    local c = m + n1 * ((r1 - k * r2) / det) + n2 * ((r2 - k * r1) / det)
    if (c - m).Magnitude > (q.pos - p.pos).Magnitude then return nil end
    return c
end

local function halfOk(from, corner, n)
    if (corner - from).Magnitude < 0.3 then return true end
    checks -= 1
    local hit = surfaceAt(from:Lerp(corner, 0.6), n)
    return hit ~= nil and hit.Normal:Dot(n) > 0.9
end

local function fits(a, b)
    local p, q = points[a], points[b]
    local c = bend(p, q)
    if c then
        return halfOk(p.pos, c, p.normal) and halfOk(q.pos, c, q.normal), c
    end
    local delta = q.pos - p.pos
    if p.normal:Dot(q.normal) < 0.7 then
        if a:sub(1, 1) ~= "e" or b:sub(1, 1) ~= "e" then return false end
    elseif delta.Magnitude < CONFIG.CELL_SIZE * 1.5 and math.abs(delta:Dot(p.normal)) < 0.3 then
        return true
    end
    checks -= 1
    local mid = p.pos + delta / 2
    return (surfaceAt(mid, p.normal) or surfaceAt(mid, q.normal)) ~= nil
end

local fresh = {}

local function draw(a, b, corner)
    table.insert(fresh, { a, b })
    if not corner then return true end
    return { corner = corner, Destroy = function() end }
end

local function link(a, b)
    if not (a and b and a ~= b and points[a] and points[b]) then return end
    if adj[a][b] ~= nil then return end
    if b < a then a, b = b, a end
    local from, to = points[a].pos, points[b].pos
    local far = (from - camera.CFrame.Position).Magnitude * CONFIG.STEP * 2.5
    if (from - to).Magnitude > math.max(CONFIG.MAX_EDGE_DIST, far) then return end
    if checks <= 0 then return end
    local ok, corner = fits(a, b)
    local object = ok and draw(a, b, corner)
    adj[a][b] = object
    adj[b][a] = object
end

local function removePoint(key)
    for n, object in pairs(adj[key]) do
        if typeof(object) ~= "boolean" then object:Destroy() end
        if adj[n] then adj[n][key] = nil end
    end
    local point = points[key]
    if point.att then point.att:Destroy() end
    local list = point.cell and cells[point.cell]
    if list then
        list[point.face] = nil
        if not next(list) then cells[point.cell] = nil end
    end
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

local function cellAt(x, y, z)
    return cells[cellId(x, y, z)]
end

local function stitch(key)
    local p = points[key]
    for dx = -1, 1 do
        for dy = -1, 1 do
            for dz = -1, 1 do
                local list = cellAt(p.x + dx, p.y + dy, p.z + dz)
                if list then
                    for _, other in pairs(list) do
                        local q = points[other]
                        if q and q.normal:Dot(p.normal) < 0.7 then link(key, other) end
                    end
                end
            end
        end
    end
end

local function linkAxes(key)
    local p = points[key]
    for _, d in ipairs(DIRECTIONS) do
        for step = 1, 2 do
            local list = cellAt(p.x + d[1] * step, p.y + d[2] * step, p.z + d[3] * step)
            if list then
                for _, other in pairs(list) do
                    local q = points[other]
                    if q then
                        local delta = q.pos - p.pos
                        if delta.Magnitude < 3 or math.abs(delta:Dot(p.normal)) < 0.8 then
                            link(key, other)
                        end
                    end
                end
                break
            end
        end
    end
    stitch(key)
    if not CONFIG.DIAGONALS then return end
    for _, d in ipairs(DIAGONALS) do
        local list = cellAt(p.x + d[1], p.y + d[2], p.z + d[3])
        if list then
            for _, other in pairs(list) do
                local q = points[other]
                if q and math.abs((q.pos - p.pos):Dot(p.normal)) < 0.6 then
                    link(key, other)
                end
            end
        end
    end
end

local function samePlane(a, b)
    return a and b and a.Normal:Dot(b.Normal) > 0.9
        and math.abs((b.Position - a.Position):Dot(a.Normal)) < 0.15 + a.Distance * 0.002
end

local function edgePoint(hit)
    local pos, c = hit.Position, CONFIG.EDGE_CELL
    local key = "e" .. math.floor(pos.X / c + 0.5) .. "_"
        .. math.floor(pos.Y / c + 0.5) .. "_" .. math.floor(pos.Z / c + 0.5)
    if not points[key] then
        addPoint(key, { pos = pos, normal = hit.Normal })
    end
    points[key].t = os.clock()
    return key
end

local function findEdge(a, b, origin)
    if not a.hit or (b.hit and b.hit.Distance < a.hit.Distance) then a, b = b, a end
    local best, low, high = a.hit, a.dir, b.dir
    for _ = 1, CONFIG.EDGE_STEPS do
        local mid = (low + high).Unit
        local hit = workspace:Raycast(origin, mid * 15000, params)
        spare -= 1
        if samePlane(best, hit) then
            best, low = hit, mid
        else
            high = mid
        end
    end
    return edgePoint(best)
end

local function detail(row, col, hit, dir, origin)
    hitGrid[row] = hitGrid[row] or {}
    local here = { hit = hit, dir = dir }
    hitGrid[row][col] = here
    local above = hitGrid[row - 1]
    local sides = { hitGrid[row][col - 1], above and above[col] }
    for i = 1, 2 do
        local other = sides[i]
        if other and spare > 0 and (hit or other.hit) and not samePlane(hit, other.hit)
            and dir:Dot(other.dir) > math.cos(CONFIG.STEP * 1.5) then
            local key = findEdge(here, other, origin)
            here.edge = key
            local near = { hitGrid[row][col - 1], above and above[col - 1], above and above[col], above and above[col + 1] }
            for k = 1, 4 do
                local n = near[k]
                if n and n.edge and points[n.edge] and n.edge ~= key then
                    local limit = math.max(0.8, (points[key].pos - origin).Magnitude * CONFIG.STEP * 2.5)
                    if (points[n.edge].pos - points[key].pos).Magnitude < limit then
                        link(key, n.edge)
                    end
                end
            end
        end
    end
end

local function scanTick()
    camera = workspace.CurrentCamera
    params.FilterDescendantsInstances = { player.Character }
    local origin = camera.CFrame.Position
    local rx, ry = camera.CFrame:ToOrientation()
    local s = CONFIG.STEP
    rx = math.floor(rx / s + 0.5) * s
    ry = math.floor(ry / s + 0.5) * s
    local vp = camera.ViewportSize
    local halfV = math.rad(camera.FieldOfView) / 2
    local halfH = math.atan(math.tan(halfV) * vp.X / vp.Y)
    local rows = math.ceil(2 * halfV / s)
    local cols = math.ceil(2 * halfH / s)
    if grid.rows ~= rows or grid.cols ~= cols then
        table.clear(grid)
        table.clear(hitGrid)
        grid.rows, grid.cols = rows, cols
    end
    checks, spare = CONFIG.CHECKS, CONFIG.EDGE_RAYS
    for _ = 1, CONFIG.BUDGET do
        scanIndex = scanIndex % (rows * cols)
        local row, col = math.floor(scanIndex / cols), scanIndex % cols
        scanIndex += 1

        local dir = CFrame.fromOrientation(rx + (row - rows // 2) * s, ry + (col - cols // 2) * s, 0).LookVector
        local hit = workspace:Raycast(origin, dir * 15000, params)
        if CONFIG.EDGES then detail(row, col, hit, dir, origin) end
        local key = hit and touchPoint(hit.Position, hit.Normal) or nil

        grid[row] = grid[row] or {}
        if key then
            local point, now = points[key], os.clock()
            if now - (point.linked or 0) > CONFIG.RELINK then
                point.linked = now
                linkAxes(key)
            end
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

local gui = Instance.new("ScreenGui")
gui.IgnoreGuiInset, gui.ResetOnSpawn, gui.Enabled = true, false, false
pcall(function() gui.ScreenInsets = Enum.ScreenInsets.None end)
gui.Parent = player:WaitForChild("PlayerGui")
local root = Instance.new("Frame")
root.Size, root.BackgroundTransparency = UDim2.fromScale(1, 1), 1
root.Parent = gui
local chains, lastBuild, drawnView = {}, 0, nil

local function alive(a, b)
    return points[a] and points[b] and adj[a][b]
end

local function build()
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
            local keys, tip = { e[1], e[2] }, e[2]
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

local function render()
    local cam = workspace.CurrentCamera
    local retired
    if os.clock() - lastBuild >= 0.12 then
        lastBuild = os.clock()
        retired = build()
    end
    local moved = cam.CFrame ~= drawnView
    drawnView = cam.CFrame
    local origin, cache = root.AbsolutePosition, {}
    for _, chain in ipairs(chains) do
        if moved or chain.new then
            local list, visible = {}, true
            local function add(pos)
                local p = cache[pos] or cam:WorldToScreenPoint(pos)
                cache[pos] = p
                if p.Z <= 0 then return false end
                table.insert(list, Path2DControlPoint.new(UDim2.fromOffset(p.X - origin.X, p.Y - origin.Y)))
                return true
            end
            local previous
            for _, key in ipairs(chain.keys) do
                if not points[key] then visible = nil break end
                local object = previous and adj[previous] and adj[previous][key]
                if type(object) == "table" and not add(object.corner) then visible = false break end
                if not add(points[key].pos) then visible = false break end
                previous = key
            end
            if visible then
                chain.path:SetControlPoints(list)
                chain.path.Visible = true
                if chain.new then
                    chain.path.Parent = root
                    chain.new = false
                end
            elseif visible == false then
                chain.path.Visible = false
            end
        end
    end
    if retired then
        for _, path in ipairs(retired) do path:Destroy() end
    end
end

local function start()
    if scanConn then return end
    scanConn = RunService.Heartbeat:Connect(scanTick)
    gui.Enabled = true
    RunService:BindToRenderStep("LidarPathRender", Enum.RenderPriority.Camera.Value + 1, render)
end

local function stop()
    if scanConn then scanConn:Disconnect() scanConn = nil end
    RunService:UnbindFromRenderStep("LidarPathRender")
    gui.Enabled = false
    for _, chain in ipairs(chains) do chain.path:Destroy() end
    chains, drawnView = {}, nil
    table.clear(fresh)
    for key in pairs(points) do removePoint(key) end
    table.clear(grid)
    table.clear(hitGrid)
    table.clear(cells)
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
    tool:Destroy()
    gui:Destroy()
end
