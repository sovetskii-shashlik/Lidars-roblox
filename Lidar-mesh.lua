--// Lidar Mesh: сканирует всё вокруг и строит контуры одним EditableMesh
local player = game.Players.LocalPlayer
local AssetService = game:GetService("AssetService")

local CONFIG = {
    SECTORS = 6,            -- круг вокруг тебя делится на столько кусков
    COLS = 60,              -- лучей по ширине в одном куске
    ROWS = 70,              -- лучей по высоте
    PITCH = 60,             -- охват вверх и вниз, градусов
    BUDGET = 2500,           -- лучей за кадр
    MAX_DISTANCE = 1000,    -- одна MeshPart не больше 2048 студов
    COLOR = Color3.fromRGB(0, 170, 140),
    WIDTH = 0.0025,         -- толщина контура (растёт с расстоянием, на экране постоянна)
    GRID = 6,               -- самый крупный шаг сетки (вблизи), 0 = только контуры
    REF_DIST = 15,          -- на этом расстоянии шаг равен GRID, дальше гуще
    LIFT = 0.15,            -- отступ от стены, чтобы не мерцало
}

local env = getgenv and getgenv() or _G
if env.LidarMeshStop then env.LidarMeshStop() end

local params = RaycastParams.new()
params.FilterType = Enum.RaycastFilterType.Exclude
params.RespectCanCollide = true

local parts, meshes = {}, {}
local run = 0 -- номер запуска: старый цикл сам остановится

local function removeMesh(k)
    if parts[k] then parts[k]:Destroy() parts[k] = nil end
    if meshes[k] then meshes[k]:Destroy() meshes[k] = nil end
end

local function scan(id, sector)
    local origin = workspace.CurrentCamera.CFrame.Position
    params.FilterDescendantsInstances = { player.Character }
    local width, height = math.pi * 2 / CONFIG.SECTORS, math.rad(CONFIG.PITCH)
    local hits, count = {}, 0
    for row = 0, CONFIG.ROWS - 1 do
        local pitch = height - 2 * height * row / (CONFIG.ROWS - 1)
        for col = 0, CONFIG.COLS - 1 do
            -- крайние лучи совпадают с соседним куском, поэтому швов нет
            local yaw = (sector + 1) * width - width * col / (CONFIG.COLS - 1)
            local dir = CFrame.fromOrientation(pitch, yaw, 0).LookVector
            local hit = workspace:Raycast(origin, dir * CONFIG.MAX_DISTANCE, params)
            if hit then
                hits[row * CONFIG.COLS + col] = {
                    pos = hit.Position - dir * CONFIG.LIFT,
                    normal = hit.Normal,
                    dist = hit.Distance,
                }
            end
            count += 1
            if count % CONFIG.BUDGET == 0 then
                task.wait()
                if id ~= run then return nil end
            end
        end
    end
    return hits
end

local function build(hits)
    local n, rows = CONFIG.COLS, CONFIG.ROWS
    local eye = workspace.CurrentCamera.CFrame.Position

    -- точка контура: рядом пустота, излом поверхности или обрыв по глубине
    local edge = {}
    for i, h in pairs(hits) do
        local row, col = math.floor(i / n), i % n
        local function differs(r, c)
            if r < 0 or r >= rows or c < 0 or c >= n then return false end
            local o = hits[r * n + c]
            if not o then return true end
            if o.dist - h.dist > math.max(2, h.dist * 0.1) then return true end
            return h.normal:Dot(o.normal) < 0.8 and o.dist >= h.dist
        end
        if differs(row - 1, col) or differs(row + 1, col)
            or differs(row, col - 1) or differs(row, col + 1) then
            edge[i] = h
        end
    end

    local quads = {}
    local low, high = Vector3.one * math.huge, -Vector3.one * math.huge

    local function line(a, b)
        if not (a and b) or #quads >= 9900 then return end -- лимит треугольников меша
        local d = b.pos - a.pos
        if d.Magnitude > math.max(4, a.dist * 0.12) then return end
        local side = d:Cross(a.pos - eye)
        if side.Magnitude < 1e-6 then return end
        side = side.Unit * a.dist * CONFIG.WIDTH
        local quad = { a.pos - side, a.pos + side, b.pos + side, b.pos - side }
        table.insert(quads, quad)
        for _, v in ipairs(quad) do
            low, high = low:Min(v), high:Max(v)
        end
    end

    for i, h in pairs(edge) do
        local col = i % n
        local right = col < n - 1 and edge[i + 1] or nil
        local left = col > 0 and edge[i - 1] or nil
        local down = edge[i + n]
        line(h, right)
        line(h, down)
        -- по диагонали, только если нет прямого пути
        if col < n - 1 and not right and not down then line(h, edge[i + n + 1]) end
        if col > 0 and not left and not down then line(h, edge[i + n - 1]) end
    end
    -- редкая сетка, чтобы ровные стены и пол тоже подсвечивались
    if CONFIG.GRID > 0 then
        for i = 0, n * rows - 1 do
            local h = hits[i]
            if not h then continue end
            local row, col = math.floor(i / n), i % n
            local right = col < n - 1 and hits[i + 1]
            local down = hits[i + n]
            -- чем дальше точка, тем чаще линии: клетка в мире остаётся примерно той же
            local step = math.clamp(math.floor(CONFIG.GRID * CONFIG.REF_DIST / h.dist + 0.5), 1, CONFIG.GRID)
            if row % step == 0 and right and h.normal:Dot(right.normal) > 0.3 then
                line(h, right)
            end
            if col % step == 0 and down and h.normal:Dot(down.normal) > 0.3 then
                line(h, down)
            end
        end
    end
    if #quads == 0 then return nil end

    local center = (low + high) / 2
    local newMesh = AssetService:CreateEditableMesh()
    for _, q in ipairs(quads) do
        local v = {}
        for k = 1, 4 do v[k] = newMesh:AddVertex(q[k] - center) end
        newMesh:AddTriangle(v[1], v[2], v[3])
        newMesh:AddTriangle(v[1], v[3], v[4])
    end

    local newPart = AssetService:CreateMeshPartAsync(Content.fromObject(newMesh))
    newPart.Anchored, newPart.CanCollide, newPart.CanQuery, newPart.CanTouch = true, false, false, false
    newPart.CastShadow, newPart.DoubleSided = false, true
    newPart.Material, newPart.Color = Enum.Material.Neon, CONFIG.COLOR
    newPart.Position = center
    return newPart, newMesh
end

local function start()
    run += 1
    local id = run
    task.spawn(function()
        local turn, other = 0, 0
        while id == run do
            -- через раз: то, что перед глазами, и остальной круг по очереди
            local _, yaw = workspace.CurrentCamera.CFrame:ToOrientation()
            local facing = math.floor(yaw / (math.pi * 2) * CONFIG.SECTORS)
            local k
            turn += 1
            if turn % 2 == 1 then
                k = (facing + (turn // 2) % 3 - 1) % CONFIG.SECTORS
            else
                k = other
                other = (other + 1) % CONFIG.SECTORS
            end

            local hits = scan(id, k)
            if not hits then break end
            local ok, newPart, newMesh = pcall(build, hits)
            if not ok then
                warn("Lidar Mesh:", newPart)
                break
            end
            if id ~= run then
                if newPart then newPart:Destroy() newMesh:Destroy() end
                break
            end
            -- сначала ставим новую поверхность, потом убираем старую: без мигания
            if newPart then newPart.Parent = workspace end
            removeMesh(k)
            parts[k], meshes[k] = newPart, newMesh
            task.wait()
        end
    end)
end

local function stop()
    run += 1
    for k = 0, CONFIG.SECTORS - 1 do removeMesh(k) end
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
