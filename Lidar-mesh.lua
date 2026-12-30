local player = game.Players.LocalPlayer
local camera = workspace.CurrentCamera
local RunService = game:GetService("RunService")

local CONFIG = {
    CELL_SIZE = 1.8,
    STEP = math.rad(1.8),
    BUDGET = 320,
    MAX_EDGE_DIST = 10,
    DIAGONALS = true,
    STALE_TIME = 1,
    CLEANUP_INTERVAL = 0.0001,
    LINE_COLOR = Color3.fromRGB(0, 170, 140),
    WIDTH = 0.0007,
    CHUNK = 38,
    JOBS = 10,
    RELINK = 0.5,
    CHECKS = 150,
    EDGES = true,
    EDGE_STEPS = 3,
    EDGE_RAYS = 90,
    EDGE_CELL = 0.35,
    SURFACE = 0.35,
}

local env = getgenv and getgenv() or _G
if env.LidarMeshStop then env.LidarMeshStop() end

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

local chunks = {}
local run, jobs = 0, 0

local function segment(from, to)
    local n = CONFIG.CHUNK
    local mid = (from + to) / 2
    local id = math.floor(mid.X / n) .. "_" .. math.floor(mid.Y / n) .. "_" .. math.floor(mid.Z / n)
    local chunk = chunks[id]
    if not chunk then
        chunk = { edges = {} }
        chunks[id] = chunk
    end
    local edge = { from = from, to = to }
    function edge:Destroy()
        chunk.edges[self] = nil
        chunk.dirty = true
    end
    chunk.edges[edge] = true
    chunk.dirty = true
    return edge
end

local function removeMesh(chunk)
    if chunk.part then chunk.part:Destroy() chunk.part = nil end
    if chunk.mesh then chunk.mesh:Destroy() chunk.mesh = nil end
end

local function build(chunk)
    local eye = workspace.CurrentCamera.CFrame.Position
    local quads = {}
    local low, high = Vector3.one * math.huge, -Vector3.one * math.huge
    for edge in pairs(chunk.edges) do
        local va, vb = edge.from - eye, edge.to - eye
        local la, lb = va.Magnitude, vb.Magnitude
        local side = (vb - va):Cross(va)
        if side.Magnitude > 1e-6 and #quads < 9900 then
            side = side.Unit * CONFIG.WIDTH
            local a = edge.from - va.Unit * (0.1 + la * 0.004)
            local b = edge.to - vb.Unit * (0.1 + lb * 0.004)
            local quad = { a - side * la, a + side * la, b + side * lb, b - side * lb }
            table.insert(quads, quad)
            for _, v in ipairs(quad) do
                low, high = low:Min(v), high:Max(v)
            end
        end
    end
    if #quads == 0 then return nil end

    local center = (low + high) / 2
    local service = game:GetService("AssetService")
    local newMesh = service:CreateEditableMesh()
    for _, q in ipairs(quads) do
        local v = {}
        for k = 1, 4 do v[k] = newMesh:AddVertex(q[k] - center) end
        newMesh:AddTriangle(v[1], v[2], v[3])
        newMesh:AddTriangle(v[1], v[3], v[4])
    end
    local newPart = service:CreateMeshPartAsync(Content.fromObject(newMesh))
    newPart.Anchored, newPart.CanCollide, newPart.CanQuery, newPart.CanTouch = true, false, false, false
    newPart.CastShadow, newPart.DoubleSided = false, true
    newPart.Material, newPart.Color = Enum.Material.Neon, CONFIG.LINE_COLOR
    newPart.Position = center
    return newPart, newMesh
end

local function update(id, chunk, myRun)
    chunk.dirty, chunk.busy = false, true
    jobs += 1
    local ok, newPart, newMesh = pcall(build, chunk)
    jobs -= 1
    chunk.busy = false
    if not ok then
        warn("Lidar Mesh:", newPart)
        chunk.dirty = true
        return
    end
    if myRun ~= run then
        if newPart then newPart:Destroy() newMesh:Destroy() end
        return
    end
    if newPart then newPart.Parent = workspace end
    removeMesh(chunk)
    chunk.part, chunk.mesh = newPart, newMesh
    if not next(chunk.edges) then
        removeMesh(chunk)
        chunks[id] = nil
    end
end

local function draw(a, b, corner)
    local from, to = points[a].pos, points[b].pos
    if not corner then return segment(from, to) end
    local first, second = segment(from, corner), segment(corner, to)
    return {
        Destroy = function()
            first:Destroy()
            second:Destroy()
        end,
    }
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

local function start()
    if scanConn then return end
    scanConn = RunService.Heartbeat:Connect(scanTick)
    run += 1
    local myRun = run
    task.spawn(function()
        while myRun == run do
            for id, chunk in pairs(chunks) do
                if jobs >= CONFIG.JOBS then break end
                if chunk.dirty and not chunk.busy then
                    task.spawn(update, id, chunk, myRun)
                end
            end
            task.wait()
        end
    end)
end

local function stop()
    if scanConn then scanConn:Disconnect() scanConn = nil end
    run += 1
    for _, chunk in pairs(chunks) do removeMesh(chunk) end
    table.clear(chunks)
    for key in pairs(points) do removePoint(key) end
    table.clear(grid)
    table.clear(hitGrid)
    table.clear(cells)
end

local tool = Instance.new("Tool")
tool.Name = "Lidar Mesh"
tool.RequiresHandle = false
tool.Parent = player:WaitForChild("Backpack")
tool.Equipped:Connect(start)
tool.Unequipped:Connect(stop)

local respawn = player.CharacterAdded:Connect(function()
    stop()
    tool.Parent = player:WaitForChild("Backpack")
end)

env.LidarMeshStop = function()
    stop()
    respawn:Disconnect()
    tool:Destroy()
end
