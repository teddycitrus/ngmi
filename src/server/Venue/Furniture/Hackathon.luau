--!strict
--------------------------------------------------------------------------------
-- Hackathon.luau
-- Event furniture the organisers brought in: a plastic folding table, pizza
-- box stacks, a shrink-wrapped case of water, and a whiteboard covered in a
-- box-and-arrow architecture sketch.
--
-- Origin at floor level, front facing -Z. WhiteboardDiagram is wall-hung
-- (back on the origin plane, same frame as Office's Whiteboard); the rest
-- are centred on their footprint. Box stacks and the water case are small
-- clutter: no collisions, no raycasts.
--------------------------------------------------------------------------------

local Kit = require(script.Parent.Parent.Kit)

local V = Vector3.new
local CF = CFrame.new
local M = Enum.Material

local CARDBOARD = Color3.fromRGB(206, 176, 136)
local ALU = Color3.fromRGB(176, 180, 186)
local INK = Color3.fromRGB(28, 44, 120)

local function inert(m: Model): Model
	for _, d in m:GetDescendants() do
		if d:IsA("BasePart") then
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
		end
	end
	return m
end

--- Folding banquet table: white plastic top at 2.75, two leg frames.
local function foldingTable(): Model
	local m = Kit.model("FoldingTable")
	Kit.part(m, "TableTop", V(7, 0.2, 2.8), CF(0, 2.65, 0), Color3.fromRGB(226, 226, 220), M.SmoothPlastic)
	for _, sx in { -1, 1 } do
		Kit.part(m, "TableLeg", V(0.14, 2.62, 2.3), CF(sx * 2.9, 1.31, 0), Color3.fromRGB(70, 72, 78), M.Metal)
	end
	return m
end

--- An open box on top of a stack: tray, pizza, lid swung back.
local function openBox(m: Model, y: number, yaw: number)
	local base = CF(0, y, 0) * CFrame.Angles(0, yaw, 0)
	Kit.trim(m, "PizzaTray", V(2.0, 0.08, 2.0), base * CF(0, 0.04, 0), CARDBOARD, M.Cardboard)
	Kit.cylY(m, "Pizza", 0.06, 1.7, base * CF(0, 0.1, 0), Color3.fromRGB(226, 156, 64), M.SmoothPlastic)
	Kit.trim(m, "PizzaLid", V(2.0, 0.06, 2.0), base * CF(0, 0.08, 1.0) * CFrame.Angles(math.rad(100), 0, 0) * CF(0, 0.03, -1.0), CARDBOARD, M.Cardboard)
end

local function stack(name: string, closed: number, open: boolean): () -> Model
	return function()
		local m = Kit.model(name)
		local y = 0
		for i = 1, closed do
			-- a few degrees of stagger, the way boxes really get stacked
			local yaw = math.rad(((i * 7) % 11) - 5)
			Kit.trim(m, "PizzaBox", V(2.0, 0.24, 2.0), CF(0, y + 0.12, 0) * CFrame.Angles(0, yaw, 0), CARDBOARD:Lerp(Color3.new(), (i % 3) * 0.04), M.Cardboard)
			y += 0.24
		end
		if open then
			openBox(m, y, math.rad(-8))
		end
		return inert(m)
	end
end

--- A 24-pack of bottled water in shrink wrap.
local function waterCase(): Model
	local m = Kit.model("WaterCase")
	Kit.trim(m, "Bottles", V(1.9, 0.76, 1.3), CF(0, 0.4, 0), Color3.fromRGB(170, 206, 236), M.Glass, { transparency = 0.25 })
	Kit.trim(m, "Caps", V(1.86, 0.06, 1.26), CF(0, 0.8, 0), Color3.fromRGB(40, 90, 190), M.SmoothPlastic)
	Kit.trim(m, "Wrap", V(2.0, 0.84, 1.4), CF(0, 0.42, 0), Color3.fromRGB(220, 236, 248), M.Glass, { transparency = 0.6 })
	return inert(m)
end

--------------------------------------------------------------------------------
-- WhiteboardDiagram
--------------------------------------------------------------------------------

type Box = { x: number, y: number, w: number, h: number, text: string }

local BOXES: { Box } = {
	{ x = 0.04, y = 0.28, w = 0.2, h = 0.2, text = "FRONTEND" },
	{ x = 0.38, y = 0.28, w = 0.16, h = 0.2, text = "API" },
	{ x = 0.68, y = 0.28, w = 0.16, h = 0.2, text = "DB" },
	{ x = 0.36, y = 0.7, w = 0.2, h = 0.2, text = "LLM ???" },
}

local function stroke(parent: Instance, x: number, y: number, w: number, h: number, color: Color3)
	local f = Instance.new("Frame")
	f.Position = UDim2.fromScale(x, y)
	f.Size = UDim2.fromScale(w, h)
	f.BackgroundColor3 = color
	f.BorderSizePixel = 0
	f.Parent = parent
end

local function text(parent: Instance, x: number, y: number, w: number, h: number, s: string, color: Color3)
	local t = Instance.new("TextLabel")
	t.Position = UDim2.fromScale(x, y)
	t.Size = UDim2.fromScale(w, h)
	t.BackgroundTransparency = 1
	t.Text = s
	t.TextColor3 = color
	t.TextScaled = true
	t.Font = Enum.Font.PermanentMarker
	t.Parent = parent
end

local function drawDiagram(board: BasePart)
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 24
	gui.Parent = board
	local red = Color3.fromRGB(180, 30, 30)
	text(gui, 0.04, 0.03, 0.5, 0.14, "ARCH v3 (final FINAL)", INK)
	for _, b in BOXES do
		local f = Instance.new("Frame")
		f.Position = UDim2.fromScale(b.x, b.y)
		f.Size = UDim2.fromScale(b.w, b.h)
		f.BackgroundTransparency = 1
		f.Parent = gui
		local s = Instance.new("UIStroke")
		s.Color = INK
		s.Thickness = 2
		s.Parent = f
		text(f, 0.08, 0.15, 0.84, 0.7, b.text, INK)
	end
	-- arrows: FRONTEND -> API -> DB, API down to the LLM box
	stroke(gui, 0.245, 0.375, 0.12, 0.012, INK)
	text(gui, 0.345, 0.33, 0.04, 0.1, ">", INK)
	stroke(gui, 0.545, 0.375, 0.12, 0.012, INK)
	text(gui, 0.645, 0.33, 0.04, 0.1, ">", INK)
	stroke(gui, 0.457, 0.485, 0.005, 0.18, INK)
	text(gui, 0.44, 0.6, 0.04, 0.1, "v", INK)
	text(gui, 0.6, 0.62, 0.36, 0.12, "TODO: auth??", red)
	text(gui, 0.6, 0.76, 0.36, 0.12, "demo at 4!!", red)
	stroke(gui, 0.86, 0.3, 0.1, 0.01, red)
	text(gui, 0.86, 0.32, 0.1, 0.12, "cache", red)
end

--- Wall-hung whiteboard (same frame as Office's) with an architecture sketch.
local function whiteboardDiagram(): Model
	local m = Kit.model("WhiteboardDiagram")
	local board = Kit.part(m, "Board", V(10, 4.6, 0.1), CF(0, 6, -0.12), Kit.COLORS.WHITEBOARD, M.SmoothPlastic, { reflectance = 0.04 })
	for _, sy in { -1, 1 } do
		Kit.trim(m, "Frame", V(10.3, 0.2, 0.24), CF(0, 6 + sy * 2.4, -0.12), ALU, M.Metal)
	end
	for _, sx in { -1, 1 } do
		Kit.trim(m, "Frame", V(0.2, 4.6, 0.24), CF(sx * 5.05, 6, -0.12), ALU, M.Metal)
	end
	Kit.trim(m, "Tray", V(8, 0.1, 0.5), CF(0, 3.57, -0.4), ALU, M.Metal)
	Kit.trim(m, "TrayLip", V(8.04, 0.18, 0.06), CF(0, 3.62, -0.64), ALU, M.Metal)
	Kit.cyl(m, "Marker", 0.62, 0.13, CF(-2.4, 3.68, -0.42), Color3.fromRGB(30, 60, 160), M.SmoothPlastic, { collide = false })
	Kit.cyl(m, "Marker", 0.62, 0.13, CF(-1.6, 3.68, -0.42) * CFrame.Angles(0, math.rad(20), 0), Color3.fromRGB(180, 30, 30), M.SmoothPlastic, { collide = false })
	drawDiagram(board)
	return m
end

return {
	builders = {
		FoldingTable = foldingTable,
		PizzaStack = stack("PizzaStack", 6, true),
		PizzaStackShort = stack("PizzaStackShort", 3, false),
		PizzaOpen = stack("PizzaOpen", 0, true),
		WaterCase = waterCase,
		WhiteboardDiagram = whiteboardDiagram,
	} :: { [string]: () -> Model },
}
