local function notify(text)
	print("[miru]", text)
	pcall(function()
		game:GetService("StarterGui"):SetCore("SendNotification", { Title = "miru changes", Text = text, Duration = 20 })
	end)
end

local function main()
-- Client-side avatar changer: only you see the change.
local Players = game:GetService("Players")
local player = Players.LocalPlayer

local COSMETIC = { "Accessory", "Shirt", "Pants", "ShirtGraphic", "BodyColors", "CharacterMesh" }

local sourceModel -- template built from the target user's avatar
local equipped = {} -- assetId -> { template, worn }
local sourceUserId -- account whose avatar is being copied
local stripReal = false -- remove every accessory not picked in the menu

-- executors expose getgenv; a normal LocalScript falls back to shared
local env = getgenv and getgenv() or shared
if env.AvatarChangerConnection then
	env.AvatarChangerConnection:Disconnect()
end

local function isCosmetic(obj)
	for _, class in ipairs(COSMETIC) do
		if obj:IsA(class) then
			return true
		end
	end
	return false
end

local function weldAccessory(character, accessory)
	local handle = accessory:FindFirstChild("Handle")
	if not handle then
		return
	end
	for _, obj in ipairs(handle:GetChildren()) do
		if obj:IsA("Weld") or obj:IsA("Motor6D") then
			obj:Destroy()
		end
	end
	handle.Anchored = false
	handle.CanCollide = false
	handle.Massless = true
	accessory.Parent = character

	local handleAttachment = handle:FindFirstChildOfClass("Attachment")
	if not handleAttachment then
		warn("[Avatar] no attachment:", accessory.Name)
		return
	end
	for _, part in ipairs(character:GetChildren()) do
		local target = part:IsA("BasePart") and part:FindFirstChild(handleAttachment.Name)
		if target and target:IsA("Attachment") then
			local weld = Instance.new("Weld")
			weld.Name = "AccessoryWeld"
			weld.Part0 = part
			weld.Part1 = handle
			weld.C0 = target.CFrame
			weld.C1 = handleAttachment.CFrame
			weld.Parent = handle
			return
		end
	end
	warn("[Avatar] no matching body attachment:", accessory.Name)
end

local bodyModel -- rig built from the picked body bundle
local bodyId

local function applyBody(character)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not bodyModel or not humanoid then
		return
	end
	if humanoid.RigType == Enum.HumanoidRigType.R6 then
		-- R6 bodies are CharacterMesh objects layered over the default parts
		local meshes = {}
		for _, obj in ipairs(bodyModel:GetChildren()) do
			if obj:IsA("CharacterMesh") then
				table.insert(meshes, obj)
			end
		end
		assert(#meshes > 0, "this bundle has no R6 body")
		for _, obj in ipairs(character:GetChildren()) do
			if obj:IsA("CharacterMesh") then
				obj:Destroy()
			end
		end
		for _, mesh in ipairs(meshes) do
			mesh:Clone().Parent = character
		end
		return
	end
	for _, source in ipairs(bodyModel:GetChildren()) do
		local target = character:FindFirstChild(source.Name)
		if source:IsA("MeshPart") and source.Name ~= "Head" and target and target:IsA("MeshPart") then
			target:ApplyMesh(source)
			target.Size = source.Size
			for _, attachment in ipairs(source:GetChildren()) do
				local mine = attachment:IsA("Attachment") and target:FindFirstChild(attachment.Name)
				if mine then
					mine.CFrame = attachment.CFrame
				end
			end
		end
	end
	humanoid:BuildRigFromAttachments()
	local sourceHumanoid = bodyModel:FindFirstChildOfClass("Humanoid")
	if sourceHumanoid then
		humanoid.HipHeight = sourceHumanoid.HipHeight
	end
end

local function pickBody(id)
	if bodyId == id then
		bodyId, bodyModel = nil, nil -- the real body returns on respawn
		return false
	end
	local details = game:GetService("AssetService"):GetBundleDetailsAsync(id)
	local outfitId
	for _, item in ipairs(details.Items) do
		if item.Type == "UserOutfit" then
			outfitId = item.Id
			break
		end
	end
	assert(outfitId, "bundle has no outfit")
	local description = Players:GetHumanoidDescriptionFromOutfitId(outfitId)
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	assert(humanoid, "character not ready")
	bodyModel = Players:CreateHumanoidModelFromDescription(description, humanoid.RigType)
	local ok, err = pcall(applyBody, player.Character)
	if not ok then
		bodyId, bodyModel = nil, nil
		error(err, 0)
	end
	bodyId = id
	return true
end

local headModel -- rig built from the picked dynamic head
local headId

local function applyHead(character)
	if not headModel then
		return
	end
	local head = character:FindFirstChild("Head")
	local source = headModel:FindFirstChild("Head")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.RigType == Enum.HumanoidRigType.R6 then
		-- R6 heads cannot animate; show the same mesh through a SpecialMesh
		assert(head and source and source:IsA("MeshPart"), "head not ready")
		local mesh = head:FindFirstChildOfClass("SpecialMesh") or Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.FileMesh
		mesh.MeshId = source.MeshId
		mesh.TextureId = source.TextureID
		mesh.Scale = source.Size / source.MeshSize
		mesh.Parent = head
		local face = head:FindFirstChildOfClass("Decal")
		if face then
			face:Destroy()
		end
		return
	end
	assert(head and head:IsA("MeshPart") and source and source:IsA("MeshPart"), "dynamic head needs an R15 MeshPart head")
	head:ApplyMesh(source)
	head.TextureID = source.TextureID
	head.Size = source.Size
	for _, obj in ipairs(head:GetChildren()) do
		if obj:IsA("Decal") or obj:IsA("FaceControls") or obj:IsA("SurfaceAppearance") then
			obj:Destroy()
		end
	end
	for _, obj in ipairs(source:GetChildren()) do
		if obj:IsA("Attachment") then
			local mine = head:FindFirstChild(obj.Name)
			if mine then
				mine.CFrame = obj.CFrame
			end
		elseif obj:IsA("FaceControls") or obj:IsA("SurfaceAppearance") then
			obj:Clone().Parent = head
		end
	end
	character:FindFirstChildOfClass("Humanoid"):BuildRigFromAttachments()
end

local function wearHead(character)
	local ok, err = pcall(applyHead, character)
	if not ok then
		warn("[Avatar] head:", err)
	end
end

local function pickHead(id)
	if headId == id then
		headId, headModel = nil, nil -- the real head returns on respawn
		return false
	end
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	assert(humanoid, "character not ready")
	local description = Instance.new("HumanoidDescription")
	description.Head = id
	headModel = Players:CreateHumanoidModelFromDescription(description, Enum.HumanoidRigType.R15)
	local ok, err = pcall(applyHead, player.Character)
	if not ok then
		headId, headModel = nil, nil
		error(err, 0)
	end
	headId = id
	return true
end

local function wearItem(character, item)
	if item.worn then
		item.worn:Destroy()
	end
	item.worn = item.template:Clone()
	if item.worn:IsA("Accessory") then
		weldAccessory(character, item.worn)
		return
	end
	-- a character can show only one shirt, one pants and one T-shirt
	for _, obj in ipairs(character:GetChildren()) do
		if obj.ClassName == item.worn.ClassName then
			obj:Destroy()
		end
	end
	item.worn.Parent = character
end

local function wearBody(character)
	local ok, err = pcall(applyBody, character)
	if not ok then
		warn("[Avatar] body:", err)
	end
end

local function removeReal(character)
	local picked = {}
	for _, item in pairs(equipped) do
		if item.worn then
			picked[item.worn] = true
		end
	end
	for _, obj in ipairs(character:GetChildren()) do
		if obj:IsA("Accessory") and not picked[obj] then
			obj:Destroy()
		end
	end
end

local function wearExtras(character)
	for _, item in pairs(equipped) do
		wearItem(character, item)
	end
end

local function apply(character)
	if not sourceModel and not stripReal and not bodyModel and not headModel and next(equipped) == nil then
		return
	end
	if not character:WaitForChild("Humanoid", 10) or not character:WaitForChild("Head", 10) then
		return
	end

	if not sourceModel then
		if stripReal then
			removeReal(character)
		end
		wearHead(character)
		wearExtras(character)
		wearBody(character)
		return
	end

	for _, obj in ipairs(character:GetChildren()) do
		if isCosmetic(obj) then
			obj:Destroy()
		end
	end

	for _, obj in ipairs(sourceModel:GetChildren()) do
		if obj:IsA("Accessory") then
			weldAccessory(character, obj:Clone())
		elseif isCosmetic(obj) then
			obj:Clone().Parent = character
		end
	end

	-- classic face only; dynamic heads are not swapped
	local sourceHead = sourceModel:FindFirstChild("Head")
	local sourceFace = sourceHead and sourceHead:FindFirstChildOfClass("Decal")
	local face = character.Head:FindFirstChildOfClass("Decal")
	if sourceFace and face then
		face.Texture = sourceFace.Texture
	end
	wearHead(character)
	wearExtras(character)
	if stripReal then
		removeReal(character)
	end
	wearBody(character)
end

-- returns true when the item is now worn, false when it was taken off
local function toggleAccessory(assetId)
	local item = equipped[assetId]
	if item then
		if item.worn then
			item.worn:Destroy()
		end
		item.template:Destroy()
		equipped[assetId] = nil
		return false
	end

	-- GetObjects is only allowed from an executor
	local objects = game:GetObjects("rbxassetid://" .. assetId)
	local template = objects[1]
	assert(template and (template:IsA("Accessory") or template:IsA("Shirt") or template:IsA("Pants")
		or template:IsA("ShirtGraphic")), "unsupported asset type")
	if not template:IsA("Accessory") then
		for otherId, other in pairs(equipped) do
			if other.template.ClassName == template.ClassName then
				other.template:Destroy()
				equipped[otherId] = nil
			end
		end
	end
	item = { template = template }
	equipped[assetId] = item
	if player.Character then
		wearItem(player.Character, item)
	end
	return true
end

local function changeAvatar(input)
	local userId
	local ok, result = pcall(function()
		userId = tonumber(input) or Players:GetUserIdFromNameAsync(input)
		return Players:CreateHumanoidModelFromUserId(userId)
	end)
	if not ok then
		return false, tostring(result)
	end
	if sourceModel then
		sourceModel:Destroy()
	end
	sourceModel = result
	sourceUserId = userId
	stripReal = false
	if player.Character then
		apply(player.Character)
	end
	return true
end

local playerGui = player:WaitForChild("PlayerGui")
-- gethui keeps the menu out of reach of games that clear PlayerGui
local guiParent = gethui and gethui() or playerGui
local old = guiParent:FindFirstChild("AvatarChanger")
if old then
	old:Destroy()
end

local gui = Instance.new("ScreenGui")
gui.Name = "AvatarChanger"
gui.ResetOnSpawn = false
gui.DisplayOrder = 999 -- above the game's own screens

local box = Instance.new("TextBox")
box.Size = UDim2.fromOffset(240, 40)
box.Position = UDim2.new(0.5, -120, 0, 60)
box.PlaceholderText = "Username / UserId + Enter"
box.Text = ""
box.ClearTextOnFocus = false
box.Parent = gui
gui.Parent = guiParent

local function make(class, parent, props)
	local obj = Instance.new(class)
	for key, value in pairs(props) do
		obj[key] = value
	end
	obj.Parent = parent
	return obj
end

local CATEGORIES = {
	{ "Đầu", "DynamicHead" },
	{ "Áo", "Shirt" },
	{ "Quần", "Pants" },
	{ "T-Shirt", "TShirt" },
	{ "Body Nam", "BodyMale" },
	{ "Body Nữ", "BodyFemale" },
	{ "Hats", "Hat" },
	{ "Hair", "HairAccessory" },
	{ "Face", "FaceAccessory" },
	{ "Neck", "NeckAccessory" },
	{ "Shoulder", "ShoulderAccessory" },
	{ "Front", "FrontAccessory" },
	{ "Back", "BackAccessory" },
	{ "Waist", "WaistAccessory" },
}
local UserInputService = game:GetService("UserInputService")
local isPhone = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
local BG = Color3.fromRGB(96, 99, 108)
local IDLE, WORN = Color3.fromRGB(64, 66, 74), Color3.fromRGB(158, 163, 176)
local DANGER = Color3.fromRGB(150, 78, 86)
local WHITE = Color3.new(1, 1, 1)

local function round(obj, radius)
	make("UICorner", obj, { CornerRadius = UDim.new(0, radius or 8) })
	return obj
end

local HttpService = game:GetService("HttpService")
local SETTINGS_FILE = "miru_changes_settings.json"
local settings = { glass = true }
pcall(function()
	if isfile and isfile(SETTINGS_FILE) then
		local data = HttpService:JSONDecode(readfile(SETTINGS_FILE))
		settings.glass = data.glass ~= false
	end
end)

local glassed = {} -- object -> function that redraws it for the current setting

-- frosted look: translucent fill, top-to-bottom shading and a bright rim
local function glass(obj, transparency)
	local shade = make("UIGradient", obj, {
		Rotation = 90,
		Color = ColorSequence.new(WHITE, Color3.fromRGB(185, 188, 198)),
	})
	local rim = make("UIStroke", obj, {
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Color = WHITE,
		Thickness = 1,
	})
	make("UIGradient", rim, {
		Rotation = 60,
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.25),
			NumberSequenceKeypoint.new(0.5, 0.85),
			NumberSequenceKeypoint.new(1, 0.5),
		}),
	})
	local function redraw()
		obj.BackgroundTransparency = settings.glass and transparency or 0
		shade.Enabled = settings.glass
		rim.Enabled = settings.glass
	end
	redraw()
	glassed[obj] = redraw
	obj.Destroying:Connect(function()
		glassed[obj] = nil
	end)
	return obj
end

local function button(parent, text, props)
	local b = make("TextButton", parent, {
		Text = text,
		TextColor3 = WHITE,
		BackgroundColor3 = IDLE,
		BorderSizePixel = 0,
		Font = Enum.Font.GothamMedium,
		TextSize = 13,
	})
	for key, value in pairs(props or {}) do
		b[key] = value
	end
	return glass(round(b, 10), 0.3)
end

local function styleInput(input, placeholder)
	input.PlaceholderText = placeholder
	input.TextColor3 = WHITE
	input.PlaceholderColor3 = Color3.fromRGB(150, 150, 165)
	input.BackgroundColor3 = IDLE
	input.BorderSizePixel = 0
	input.Font = Enum.Font.Gotham
	input.TextSize = 13
	input.TextTruncate = Enum.TextTruncate.AtEnd
	glass(round(input, 10), 0.4)
end

local panel = round(make("Frame", gui, {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromScale(0.9, 0.85),
	BackgroundColor3 = BG,
	BorderSizePixel = 0,
}), 14)
make("UISizeConstraint", panel, { MaxSize = isPhone and Vector2.new(560, 420) or Vector2.new(430, 390) })
if isPhone then
	panel.Size = UDim2.fromScale(0.94, 0.94)
end
glass(panel, 0.28)
panel:FindFirstChildOfClass("UICorner").CornerRadius = UDim.new(0, 22)

local title = make("TextLabel", panel, {
	Position = UDim2.fromOffset(12, 0),
	Size = UDim2.new(1, -50, 0, 34),
	BackgroundTransparency = 1,
	Active = true,
	Text = "miru changes",
	TextColor3 = WHITE,
	TextXAlignment = Enum.TextXAlignment.Left,
	Font = Enum.Font.GothamBold,
	TextSize = 15,
})
local close = button(panel, "X", { Position = UDim2.new(1, -34, 0, 5), Size = UDim2.fromOffset(26, 24) })

box.Parent = panel
box.Position = UDim2.fromOffset(8, 36)
box.Size = UDim2.new(0.5, -11, 0, 30)
styleInput(box, "Username + Enter")

local search = make("TextBox", panel, {
	Position = UDim2.new(0.5, 3, 0, 36),
	Size = UDim2.new(0.5, -11, 0, 30),
	Text = "",
	ClearTextOnFocus = false,
})
styleInput(search, "Search + Enter")

local tabs = make("ScrollingFrame", panel, {
	Position = UDim2.fromOffset(8, 72),
	Size = UDim2.new(1, -16, 0, 30),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	CanvasSize = UDim2.new(),
	AutomaticCanvasSize = Enum.AutomaticSize.X,
	ScrollingDirection = Enum.ScrollingDirection.X,
	ScrollBarThickness = 2,
})
make("UIListLayout", tabs, { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 4) })

local grid = make("ScrollingFrame", panel, {
	Position = UDim2.fromOffset(8, 108),
	Size = UDim2.new(1, -16, 1, -150),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	CanvasSize = UDim2.new(),
	AutomaticCanvasSize = Enum.AutomaticSize.Y,
	ScrollBarThickness = 4,
})
make("UIGridLayout", grid, {
	CellSize = isPhone and UDim2.fromOffset(76, 92) or UDim2.fromOffset(92, 108),
	CellPadding = UDim2.fromOffset(6, 6),
	HorizontalAlignment = Enum.HorizontalAlignment.Center,
})

local function bottomButton(text, index, color)
	return button(panel, text, {
		Position = UDim2.new((index - 1) / 3, 6, 1, -36),
		Size = UDim2.new(1 / 3, -8, 0, 30),
		BackgroundColor3 = color,
	})
end
local more = bottomButton("Load more", 1, IDLE)
local clear = bottomButton("Undo picks", 2, IDLE)
local strip = bottomButton("Remove real", 3, DANGER)
strip.Name = "Strip"

local function refreshStrip()
	strip.Text = stripReal and "Real: OFF" or "Remove real"
end
strip.Activated:Connect(function()
	stripReal = not stripReal
	refreshStrip()
	-- turning it off brings the real accessories back on the next respawn
	if stripReal and player.Character then
		removeReal(player.Character)
	end
end)

local toggle = button(gui, "miru", {
	Position = UDim2.new(0, 8, 0.5, -22),
	Size = UDim2.fromOffset(44, 44),
	BackgroundColor3 = WORN,
})
round(toggle, 22)
toggle:FindFirstChildOfClass("UICorner").CornerRadius = UDim.new(1, 0)
toggle.Size = UDim2.fromOffset(52, 52)
do
	-- executors can show a local file as an image through getcustomasset
	local ICON = [[
/9j/4AAQSkZJRgABAQAAAQABAAD/2wBDAAUDBAQEAwUEBAQFBQUGBwwIBwcHBw8LCwkMEQ8SEhEPERETFhwXExQaFRERGCEYGh0d
Hx8fExciJCIeJBweHx7/2wBDAQUFBQcGBw4ICA4eFBEUHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4eHh4e
Hh4eHh4eHh7/wAARCACAAIADASIAAhEBAxEB/8QAHwAAAQUBAQEBAQEAAAAAAAAAAAECAwQFBgcICQoL/8QAtRAAAgEDAwIEAwUF
BAQAAAF9AQIDAAQRBRIhMUEGE1FhByJxFDKBkaEII0KxwRVS0fAkM2JyggkKFhcYGRolJicoKSo0NTY3ODk6Q0RFRkdISUpTVFVW
V1hZWmNkZWZnaGlqc3R1dnd4eXqDhIWGh4iJipKTlJWWl5iZmqKjpKWmp6ipqrKztLW2t7i5usLDxMXGx8jJytLT1NXW19jZ2uHi
4+Tl5ufo6erx8vP09fb3+Pn6/8QAHwEAAwEBAQEBAQEBAQAAAAAAAAECAwQFBgcICQoL/8QAtREAAgECBAQDBAcFBAQAAQJ3AAEC
AxEEBSExBhJBUQdhcRMiMoEIFEKRobHBCSMzUvAVYnLRChYkNOEl8RcYGRomJygpKjU2Nzg5OkNERUZHSElKU1RVVldYWVpjZGVm
Z2hpanN0dXZ3eHl6goOEhYaHiImKkpOUlZaXmJmaoqOkpaanqKmqsrO0tba3uLm6wsPExcbHyMnK0tPU1dbX2Nna4uPk5ebn6Onq
8vP09fb3+Pn6/9oADAMBAAIRAxEAPwD638VNjQ5gDje0af8AfTqP61zbyX0t7MsFqLi0ihUzqmTLly2Co/iGFOR15GM9K6Dxek76
Qpt4JZytxE7pGu5iocE4Hes/wml8ur3Ty6fcwW8tvH+8mUL86s3AGcnIb07VpF2iS1dmNdR211og0uyYJFchbGPy/wDlmG+QjB5B
VdxweRiqWpW0moPZ6WrAanHKbWaHB5QD5nOOQmNrBv8Aax1OK9Al0jTpNVi1RrZftkWdsgJBOQV5A4Y4JAJzjJxVpYIFuHuFhjEz
qFaQKNzAZwCepAyfzodS4KNjmNE8PX73d5eaxO3m3EBg+SQF8Hb82VVQCNi4wPUnrgak0WiaBpUU15JDBb2Ku6TXL7imcljuPOTk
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]]
	local ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
	local function decodeBase64(data)
		local out, buffer, bits = {}, 0, 0
		for char in data:gmatch("[A-Za-z0-9+/]") do
			buffer = buffer * 64 + ALPHABET:find(char, 1, true) - 1
			bits += 6
			if bits >= 8 then
				bits -= 8
				table.insert(out, string.char(math.floor(buffer / 2 ^ bits)))
				buffer %= 2 ^ bits
			end
		end
		return table.concat(out)
	end
	local ok, err = pcall(function()
		assert(writefile and getcustomasset, "executor has no writefile/getcustomasset")
		writefile("miru_changes_icon.jpg", decodeBase64(ICON))
		local icon = make("ImageLabel", toggle, {
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			Image = getcustomasset("miru_changes_icon.jpg"),
		})
		make("UICorner", icon, { CornerRadius = UDim.new(1, 0) })
		toggle.Text = ""
	end)
	if not ok then
		warn("[Avatar] icon:", err)
	end
end
local Lighting = game:GetService("Lighting")
local oldBlur = Lighting:FindFirstChild("MiruBlur")
if oldBlur then
	oldBlur:Destroy()
end
local toggleStart, togglePosition
local toggleMoved = false
if env.MiruPosition then
	toggle.Position = env.MiruPosition
end
toggle.InputBegan:Connect(function(input)
	local kind = input.UserInputType
	if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
		toggleStart, togglePosition, toggleMoved = input.Position, toggle.AbsolutePosition, false
		local ended
		ended = input.Changed:Connect(function()
			if input.UserInputState == Enum.UserInputState.End then
				toggleStart = nil
				ended:Disconnect()
			end
		end)
	end
end)
toggle.Activated:Connect(function()
	if not toggleMoved then -- a drag must not open the menu
		panel.Visible = not panel.Visible
	end
end)
close.Activated:Connect(function()
	panel.Visible = false
end)

local dragStart, startPosition
title.InputBegan:Connect(function(input)
	local kind = input.UserInputType
	if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
		dragStart, startPosition = input.Position, panel.Position
		local ended
		ended = input.Changed:Connect(function()
			if input.UserInputState == Enum.UserInputState.End then
				dragStart = nil
				ended:Disconnect()
			end
		end)
	end
end)
if env.AvatarChangerDrag then
	env.AvatarChangerDrag:Disconnect()
end
env.AvatarChangerDrag = UserInputService.InputChanged:Connect(function(input)
	local kind = input.UserInputType
	local pointer = kind == Enum.UserInputType.MouseMovement or kind == Enum.UserInputType.Touch
	if toggleStart and pointer then
		local delta = input.Position - toggleStart
		if toggleMoved or delta.Magnitude > 8 then
			toggleMoved = true
			local screen, size = gui.AbsoluteSize, toggle.AbsoluteSize
			toggle.Position = UDim2.fromOffset(
				math.clamp(togglePosition.X - gui.AbsolutePosition.X + delta.X, 0, math.max(0, screen.X - size.X)),
				math.clamp(togglePosition.Y - gui.AbsolutePosition.Y + delta.Y, 0, math.max(0, screen.Y - size.Y))
			)
			env.MiruPosition = toggle.Position
		end
	end
	if dragStart and (kind == Enum.UserInputType.MouseMovement or kind == Enum.UserInputType.Touch) then
		local delta = input.Position - dragStart
		panel.Position = startPosition + UDim2.fromOffset(delta.X, delta.Y)
	end
end)

local cards = {} -- assetId -> button currently on screen
local pending = {} -- assetId -> true while loading
local pages
local request = 0
local currentType = "Hat"
local BODY_KEYWORDS = { BodyMale = "man", BodyFemale = "woman" }

local function addCard(entry)
	local id = entry.Id
	local isBody = BODY_KEYWORDS[currentType] ~= nil
	local isHead = currentType == "DynamicHead"
	local function isPicked(otherId)
		if isBody then
			return bodyId == otherId
		elseif isHead then
			return headId == otherId
		end
		return equipped[otherId] ~= nil
	end
	local card = button(grid, "", { BackgroundColor3 = isPicked(id) and WORN or IDLE })
	cards[id] = card
	-- dozens of cards are on screen, so they skip the per-button glass effects
	for _, effect in ipairs(card:GetChildren()) do
		if effect:IsA("UIGradient") or effect:IsA("UIStroke") then
			effect:Destroy()
		end
	end
	make("ImageLabel", card, {
		Position = UDim2.fromOffset(6, 4),
		Size = UDim2.new(1, -12, 1, -28),
		ScaleType = Enum.ScaleType.Fit,
		BackgroundTransparency = 1,
		Image = ("rbxthumb://type=%s&id=%d&w=150&h=150"):format(isBody and "BundleThumbnail" or "Asset", id),
	})
	local label = make("TextLabel", card, {
		Position = UDim2.new(0, 2, 1, -22),
		Size = UDim2.new(1, -4, 0, 20),
		BackgroundTransparency = 1,
		TextColor3 = WHITE,
		TextSize = 11,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Text = entry.Name,
	})
	card.Activated:Connect(function()
		if pending[id] then
			return
		end
		pending[id] = true
		label.Text = "..."
		local ok, worn = pcall(isBody and pickBody or isHead and pickHead or toggleAccessory, id)
		pending[id] = nil
		label.Text = ok and entry.Name or "ERROR (F9)"
		if not ok then
			warn("[Avatar]", id, worn)
		end
		if cards[id] then
			-- picking one shirt, head or body unselects the previous one
			for otherId, other in pairs(cards) do
				other.BackgroundColor3 = isPicked(otherId) and WORN or IDLE
			end
		end
	end)
end

local function addPage()
	for _, entry in ipairs(pages:GetCurrentPage()) do
		addCard(entry)
	end
	more.Visible = not pages.IsFinished and grid.Visible
end

local function load()
	request += 1
	local mine = request
	pages = nil
	cards = {}
	for _, obj in ipairs(grid:GetChildren()) do
		if obj:IsA("TextButton") then
			obj:Destroy()
		end
	end
	grid.CanvasPosition = Vector2.zero
	more.Visible = false
	local ok, result = pcall(function()
		local params = CatalogSearchParams.new()
		local keyword = BODY_KEYWORDS[currentType]
		if keyword then
			params.SearchKeyword = search.Text == "" and keyword or (keyword .. " " .. search.Text)
			params.BundleTypes = { Enum.BundleType.BodyParts }
		else
			params.SearchKeyword = search.Text
			params.AssetTypes = { Enum.AvatarAssetType[currentType] }
		end
		return game:GetService("AvatarEditorService"):SearchCatalog(params)
	end)
	if mine ~= request then
		return -- a newer tab or search replaced this one
	end
	if not ok then
		warn("[Avatar] search failed:", result)
		return
	end
	pages = result
	addPage()
end

local tabButtons = {}
for _, category in ipairs(CATEGORIES) do
	local name, assetType = category[1], category[2]
	local tab = button(tabs, name, { Size = UDim2.fromOffset(74, 30) })
	tabButtons[assetType] = tab
	tab.Activated:Connect(function()
		tabButtons[currentType].BackgroundColor3 = IDLE
		currentType = assetType
		tab.BackgroundColor3 = WORN
		search.Text = ""
		load()
	end)
end
tabButtons[currentType].BackgroundColor3 = WORN

search.FocusLost:Connect(function(enterPressed)
	if enterPressed then
		load()
	end
end)

local loadingMore = false
more.Activated:Connect(function()
	if loadingMore or not pages or pages.IsFinished then
		return
	end
	loadingMore = true
	local mine, target = request, pages
	local ok, err = pcall(function()
		target:AdvanceToNextPageAsync()
	end)
	loadingMore = false
	if not ok then
		warn("[Avatar] next page failed:", err)
	elseif mine == request then
		addPage()
	end
end)

clear.Activated:Connect(function()
	bodyId, bodyModel = nil, nil
	headId, headModel = nil, nil
	for _, card in pairs(cards) do
		card.BackgroundColor3 = IDLE
	end
	for id, item in pairs(equipped) do
		if item.worn then
			item.worn:Destroy()
		end
		item.template:Destroy()
		equipped[id] = nil
		if cards[id] then
			cards[id].BackgroundColor3 = IDLE
		end
	end
end)

do
	local HttpService = game:GetService("HttpService")
	local FILE = "AvatarChanger_outfits.json"
	local canUseFiles = writefile ~= nil and readfile ~= nil and isfile ~= nil

	local outfits = env.AvatarChangerOutfits or {}
	if canUseFiles then
		local ok, data = pcall(function()
			return isfile(FILE) and HttpService:JSONDecode(readfile(FILE)) or {}
		end)
		if ok and type(data) == "table" then
			outfits = data
		else
			canUseFiles = false -- never overwrite a file that could not be read
			warn("[Avatar] cannot read", FILE, data)
		end
	end
	env.AvatarChangerOutfits = outfits

	local function store()
		if canUseFiles then
			local ok, err = pcall(function()
				writefile(FILE, HttpService:JSONEncode(outfits))
			end)
			if not ok then
				warn("[Avatar] save failed:", err)
			end
		end
	end

	local side = round(make("Frame", panel, {
		Position = UDim2.new(1, 8, 0, 0),
		Size = UDim2.new(0, 150, 1, 0),
		BackgroundColor3 = BG,
		BorderSizePixel = 0,
	}), 14)
	glass(side, 0.28)
	side:FindFirstChildOfClass("UICorner").CornerRadius = UDim.new(0, 22)

	round(make("ImageLabel", side, {
		Position = UDim2.fromOffset(8, 8),
		Size = UDim2.fromOffset(44, 44),
		BackgroundColor3 = IDLE,
		Image = ("rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150"):format(player.UserId),
	}), 22)
	local function nameLabel(text, y, font, size)
		make("TextLabel", side, {
			Position = UDim2.fromOffset(58, y),
			Size = UDim2.new(1, -62, 0, 18),
			BackgroundTransparency = 1,
			Text = text,
			TextColor3 = WHITE,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Font = font,
			TextSize = size,
		})
	end
	nameLabel(player.DisplayName, 12, Enum.Font.GothamBold, 13)
	nameLabel("@" .. player.Name, 30, Enum.Font.Gotham, 11)

	local nameBox = make("TextBox", side, {
		Position = UDim2.fromOffset(8, 60),
		Size = UDim2.new(1, -16, 0, 28),
		Text = "",
		ClearTextOnFocus = false,
	})
	styleInput(nameBox, "Tên avatar")
	local save = button(side, "Lưu avatar", {
		Position = UDim2.fromOffset(8, 92),
		Size = UDim2.new(1, -16, 0, 28),
		BackgroundColor3 = WORN,
	})
	local saved = make("ScrollingFrame", side, {
		Position = UDim2.fromOffset(8, 126),
		Size = UDim2.new(1, -16, 1, -134),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 3,
	})
	make("UIListLayout", saved, { Padding = UDim.new(0, 4) })

	local busy = false
	local function wear(outfit)
		-- drop the current picks first so the toggles below only add
		for id, item in pairs(equipped) do
			if item.worn then
				item.worn:Destroy()
			end
			item.template:Destroy()
			equipped[id] = nil
		end
		bodyId, bodyModel = nil, nil
		headId, headModel = nil, nil
		if outfit.userId then
			local ok, err = changeAvatar(tostring(outfit.userId))
			if not ok then
				warn("[Avatar]", err)
			end
		else
			sourceModel, sourceUserId = nil, nil
		end
		for _, id in ipairs(outfit.accessories or {}) do
			local ok, err = pcall(toggleAccessory, id)
			if not ok then
				warn("[Avatar]", id, err)
			end
		end
		if outfit.headId then
			local ok, err = pcall(pickHead, outfit.headId)
			if not ok then
				warn("[Avatar] head:", err)
			end
		end
		if outfit.bodyId then
			local ok, err = pcall(pickBody, outfit.bodyId)
			if not ok then
				warn("[Avatar] body:", err)
			end
		end
		stripReal = outfit.stripReal == true
		refreshStrip()
		if stripReal and player.Character then
			removeReal(player.Character)
		end
		task.spawn(load) -- redraw the highlights
	end

	local function redraw()
		for _, obj in ipairs(saved:GetChildren()) do
			if obj:IsA("Frame") then
				obj:Destroy()
			end
		end
		for index, outfit in ipairs(outfits) do
			local row = make("Frame", saved, {
				Size = UDim2.new(1, -5, 0, 28),
				BackgroundTransparency = 1,
			})
			local use = button(row, tostring(outfit.name), {
				Size = UDim2.new(1, -30, 1, 0),
				TextTruncate = Enum.TextTruncate.AtEnd,
			})
			local remove = button(row, "X", {
				Position = UDim2.new(1, -26, 0, 0),
				Size = UDim2.fromOffset(26, 28),
				BackgroundColor3 = DANGER,
			})
			use.Activated:Connect(function()
				if busy then
					return
				end
				busy = true
				use.Text = "..."
				local ok, err = pcall(wear, outfit)
				busy = false
				use.Text = tostring(outfit.name)
				if not ok then
					warn("[Avatar]", err)
				end
			end)
			remove.Activated:Connect(function()
				if busy then
					return
				end
				table.remove(outfits, index)
				store()
				redraw()
			end)
		end
	end

	save.Activated:Connect(function()
		if busy then
			return
		end
		local ids = {}
		for id in pairs(equipped) do
			table.insert(ids, id)
		end
		local name = nameBox.Text ~= "" and nameBox.Text or ("Avatar " .. (#outfits + 1))
		table.insert(outfits, {
			name = name,
			userId = sourceUserId,
			accessories = ids,
			bodyId = bodyId,
			headId = headId,
			stripReal = stripReal,
		})
		nameBox.Text = ""
		store()
		redraw()
	end)
	redraw()

	-- shrink the whole menu when both sides do not fit on a narrow screen
	if isPhone then
		side.Position = UDim2.fromOffset(8, 36)
		side.Size = UDim2.new(1, -16, 1, -44)
		side.Visible = false
		local page = { box, search, tabs, grid, clear, strip }
		local account = button(panel, "Acc", {
			Position = UDim2.new(1, -90, 0, 5),
			Size = UDim2.fromOffset(50, 26),
		})
		account.Activated:Connect(function()
			side.Visible = not side.Visible
			account.Text = side.Visible and "Back" or "Acc"
			for _, obj in ipairs(page) do
				obj.Visible = not side.Visible
			end
			more.Visible = not side.Visible and pages ~= nil and not pages.IsFinished
		end)
	end

	local scale = make("UIScale", panel, {})
	local function fit()
		local width = gui.AbsoluteSize.X
		if width > 0 and not isPhone then
			local needed = math.min(430, width * 0.9) + 2 * 158
			scale.Scale = math.min(1, width / needed)
		end
	end
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	fit()
end

do
	local popup = round(make("Frame", panel, {
		Position = UDim2.new(1, -188, 0, 34),
		Size = UDim2.fromOffset(180, 44),
		BackgroundColor3 = BG,
		BorderSizePixel = 0,
		Active = true,
		Visible = false,
		ZIndex = 10,
	}), 12)

	local open = button(panel, "Cài đặt", {
		Position = UDim2.new(1, isPhone and -152 or -96, 0, 5),
		Size = UDim2.fromOffset(56, 26),
	})
	open.Activated:Connect(function()
		popup.Visible = not popup.Visible
	end)

	local function option(label, key, y)
		local row = button(popup, "", {
			Position = UDim2.fromOffset(8, y),
			Size = UDim2.new(1, -16, 0, 28),
		})
		local function show()
			row.Text = label .. (settings[key] and ": BẬT" or ": TẮT")
		end
		show()
		row.Activated:Connect(function()
			settings[key] = not settings[key]
			show()
			for _, redraw in pairs(glassed) do
				redraw()
			end
			pcall(function()
				writefile(SETTINGS_FILE, HttpService:JSONEncode(settings))
			end)
		end)
	end
	option("Liquid glass", "glass", 8)
end

do
	local TweenService = game:GetService("TweenService")
	panel.Visible = false
	toggle.Visible = false

	local splash = round(make("Frame", gui, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(220, 180),
		BackgroundColor3 = BG,
		BorderSizePixel = 0,
	}), 22)
	glass(splash, 0.28)

	local picture = round(make("ImageLabel", splash, {
		Position = UDim2.new(0.5, -40, 0, 16),
		Size = UDim2.fromOffset(80, 80),
		BackgroundColor3 = IDLE,
	}), 40)
	pcall(function()
		picture.Image = getcustomasset("miru_changes_icon.jpg")
	end)

	local function caption(text, y, size)
		return make("TextLabel", splash, {
			Position = UDim2.fromOffset(0, y),
			Size = UDim2.new(1, 0, 0, 20),
			BackgroundTransparency = 1,
			Text = text,
			TextColor3 = WHITE,
			Font = Enum.Font.GothamBold,
			TextSize = size,
		})
	end
	caption("miru changes", 104, 16)
	local status = caption("Loading...", 128, 12)

	local track = round(make("Frame", splash, {
		Position = UDim2.new(0, 20, 1, -22),
		Size = UDim2.new(1, -40, 0, 8),
		BackgroundColor3 = IDLE,
		BorderSizePixel = 0,
	}), 4)
	local bar = round(make("Frame", track, {
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = WHITE,
		BorderSizePixel = 0,
	}), 4)

	local loaded = false
	task.spawn(function()
		local ok, err = pcall(load)
		if not ok then
			warn("[Avatar] catalog:", err)
		end
		loaded = true
	end)

	TweenService:Create(bar, TweenInfo.new(1.5), { Size = UDim2.fromScale(0.9, 1) }):Play()
	task.wait(1.5)
	local deadline = os.clock() + 6 -- open anyway if the catalog stays silent
	while not loaded and os.clock() < deadline do
		task.wait(0.1)
	end
	status.Text = loaded and "Done" or "Catalog still loading"
	TweenService:Create(bar, TweenInfo.new(0.25), { Size = UDim2.fromScale(1, 1) }):Play()
	task.wait(0.4)

	splash:Destroy()
	panel.Visible = true
	toggle.Visible = true
end

box.FocusLost:Connect(function(enterPressed)
	if not enterPressed or box.Text == "" then
		return
	end
	local ok, err = changeAvatar(box.Text)
	if ok then
		local strip = gui:FindFirstChild("Strip", true)
		if strip then
			strip.Text = "Remove real"
		end
		box.PlaceholderText = "OK: " .. box.Text
	else
		box.PlaceholderText = "Error, see F9 console"
		warn("[Avatar]", err)
	end
	box.Text = ""
end)

-- CharacterAppearanceLoaded never fires in games that build characters themselves
env.AvatarChangerConnection = player.CharacterAdded:Connect(function(character)
	local deadline = os.clock() + 5
	while not player:HasAppearanceLoaded() and os.clock() < deadline do
		task.wait(0.1)
	end
	task.wait(0.5) -- let the game finish dressing the character
	if player.Character == character then
		apply(character)
	end
end)
end

notify("dang chay...")
local ok, err = xpcall(main, debug.traceback)
if ok then
	notify("menu da tai xong")
else
	warn("[miru]", err)
	notify("LOI: " .. tostring(err):sub(1, 180))
end
