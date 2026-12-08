--!strict
-- Bounce pads. The local client owns its character's physics, so the launch has
-- to happen here, not on the server. Pads are found by their "Kind" attribute,
-- including ones that stream in later (StreamingEnabled).

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer
local lastBounce = 0

local function launch(pad: BasePart)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return
	end
	local now = os.clock()
	if now - lastBounce < 0.5 then
		return
	end
	lastBounce = now
	local height = (pad:GetAttribute("BounceHeight") :: number?) or 17
	-- v = sqrt(2 g h) reaches `height` studs above the pad.
	local v = math.sqrt(2 * Workspace.Gravity * height)
	local current = root.AssemblyLinearVelocity
	root.AssemblyLinearVelocity = Vector3.new(current.X, v, current.Z)
end

local function hook(inst: Instance)
	if inst:IsA("BasePart") and inst:GetAttribute("Kind") == "bounce" then
		inst.Touched:Connect(function(hit)
			local character = player.Character
			if character and hit:IsDescendantOf(character) then
				launch(inst)
			end
		end)
	end
end

local tower = Workspace:WaitForChild("DailyTower")
for _, d in tower:GetDescendants() do
	hook(d)
end
tower.DescendantAdded:Connect(hook)
