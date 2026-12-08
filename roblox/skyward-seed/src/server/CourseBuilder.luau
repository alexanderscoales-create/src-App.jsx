--!strict
-- Turns Course specs into parts in Workspace and runs the platform behaviours.

local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Course = require(game:GetService("ReplicatedStorage").Shared.Course)

local CourseBuilder = {}

-- Colours climb from warm dusk to cold night sky as you go up.
local BOTTOM = Color3.fromRGB(255, 170, 90)
local TOP = Color3.fromRGB(120, 140, 255)

local KIND_STYLE: { [string]: { color: Color3?, material: Enum.Material } } = {
	start = { color = Color3.fromRGB(235, 235, 235), material = Enum.Material.SmoothPlastic },
	normal = { color = nil, material = Enum.Material.SmoothPlastic },
	narrow = { color = nil, material = Enum.Material.WoodPlanks },
	phase = { color = Color3.fromRGB(140, 255, 230), material = Enum.Material.ForceField },
	crumble = { color = Color3.fromRGB(170, 120, 90), material = Enum.Material.Slate },
	bounce = { color = Color3.fromRGB(255, 90, 200), material = Enum.Material.Neon },
	checkpoint = { color = Color3.fromRGB(110, 230, 120), material = Enum.Material.Neon },
	summit = { color = Color3.fromRGB(255, 215, 80), material = Enum.Material.Neon },
}

export type Built = {
	model: Model,
	platforms: { Course.Platform },
	parts: { [number]: BasePart },
}

local function label(part: BasePart, text: string)
	local gui = Instance.new("BillboardGui")
	gui.Size = UDim2.fromOffset(160, 40)
	gui.StudsOffset = Vector3.new(0, 4, 0)
	gui.AlwaysOnTop = false
	gui.MaxDistance = 120
	local t = Instance.new("TextLabel")
	t.Size = UDim2.fromScale(1, 1)
	t.BackgroundTransparency = 1
	t.Font = Enum.Font.GothamBlack
	t.TextScaled = true
	t.TextColor3 = Color3.new(1, 1, 1)
	t.TextStrokeTransparency = 0.3
	t.Text = text
	t.Parent = gui
	gui.Parent = part
end

local function runPhase(part: BasePart, offset: number)
	task.spawn(function()
		task.wait(offset)
		while part.Parent do
			part.Transparency = 0.15
			part.CanCollide = true
			task.wait(2.2)
			-- Blink warning
			for _ = 1, 3 do
				part.Transparency = 0.6
				task.wait(0.15)
				part.Transparency = 0.15
				task.wait(0.15)
			end
			part.Transparency = 0.9
			part.CanCollide = false
			task.wait(1.4)
		end
	end)
end

local function hookCrumble(part: BasePart)
	local busy = false
	part.Touched:Connect(function(hit)
		if busy or not hit.Parent or not hit.Parent:FindFirstChildOfClass("Humanoid") then
			return
		end
		busy = true
		local shake = TweenService:Create(part, TweenInfo.new(0.08, Enum.EasingStyle.Linear, Enum.EasingDirection.InOut, 6, true), {
			CFrame = part.CFrame * CFrame.new(0.15, 0, 0),
		})
		local home = part.CFrame
		shake:Play()
		task.wait(0.9)
		part.CFrame = home
		part.Transparency = 1
		part.CanCollide = false
		task.wait(3)
		part.Transparency = 0
		part.CanCollide = true
		busy = false
	end)
end

local function hookBounce(part: BasePart)
	local last: { [Model]: number } = {}
	part.Touched:Connect(function(hit)
		local character = hit.Parent
		if not character or not character:IsA("Model") then
			return
		end
		local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not root then
			return
		end
		local now = os.clock()
		if (last[character] or 0) > now - 0.5 then
			return
		end
		last[character] = now
		-- Velocity for ~BOUNCE_RISE + 3 studs: v = sqrt(2 g h)
		local h = Course.BOUNCE_RISE + 3
		local v = math.sqrt(2 * Workspace.Gravity * h)
		root.AssemblyLinearVelocity = Vector3.new(root.AssemblyLinearVelocity.X, v, root.AssemblyLinearVelocity.Z)
	end)
end

function CourseBuilder.build(platforms: { Course.Platform }, stageCount: number): Built
	local old = Workspace:FindFirstChild("DailyTower")
	if old then
		old:Destroy()
	end
	local model = Instance.new("Model")
	model.Name = "DailyTower"

	local parts: { [number]: BasePart } = {}
	for _, p in platforms do
		local part = Instance.new("Part")
		part.Name = `Stage{p.index}`
		part.Anchored = true
		part.TopSurface = Enum.SurfaceType.Smooth
		part.BottomSurface = Enum.SurfaceType.Smooth
		part.Size = Vector3.new(p.sx, p.sy, p.sz)
		part.CFrame = CFrame.new(p.x, p.y, p.z) * CFrame.Angles(0, math.rad(p.yaw), 0)
		local style = KIND_STYLE[p.kind]
		part.Material = style.material
		part.Color = style.color or BOTTOM:Lerp(TOP, p.index / stageCount)
		part:SetAttribute("Stage", p.index)
		part:SetAttribute("Kind", p.kind)
		part.Parent = model

		if p.kind == "phase" then
			runPhase(part, p.phaseOffset)
		elseif p.kind == "crumble" then
			hookCrumble(part)
		elseif p.kind == "bounce" then
			hookBounce(part)
		elseif p.kind == "checkpoint" then
			label(part, `Checkpoint {p.index}`)
			local fx = Instance.new("ParticleEmitter")
			fx.Rate = 6
			fx.Lifetime = NumberRange.new(1, 2)
			fx.Speed = NumberRange.new(2, 4)
			fx.Color = ColorSequence.new(Color3.fromRGB(120, 255, 140))
			fx.Parent = part
		elseif p.kind == "summit" then
			label(part, "SUMMIT")
			local fx = Instance.new("ParticleEmitter")
			fx.Rate = 25
			fx.Speed = NumberRange.new(6, 12)
			fx.SpreadAngle = Vector2.new(40, 40)
			fx.Color = ColorSequence.new(Color3.fromRGB(255, 220, 90), Color3.fromRGB(255, 120, 200))
			fx.Parent = part
		elseif p.kind == "start" then
			label(part, "DAILY TOWER")
		end
		parts[p.index] = part
	end

	model.Parent = Workspace
	return { model = model, platforms = platforms, parts = parts }
end

return CourseBuilder
