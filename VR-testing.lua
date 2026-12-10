local qot = queue_on_teleport or (syn and syn.queue_on_teleport)
local checks = {
    { "getrawmetatable",   getrawmetatable   },
    { "setreadonly",       setreadonly       },
    { "newcclosure",       newcclosure       },
    { "getnamecallmethod", getnamecallmethod },
    { "getgc",             getgc             },
    { "queue_on_teleport", qot               },
}
local missing, report = {}, "[VR Hands No-VR] UNC test:\n"
for _, c in ipairs(checks) do
    local ok = type(c[2]) == "function"
    report = report .. ("  [%s] %s\n"):format(ok and "+" or "-", c[1])
    if not ok then table.insert(missing, c[1]) end
end
print(report)
if #missing > 0 then
    warn("[VR Hands No-VR] Missing functions: " .. table.concat(missing, ", "))
    warn("[VR Hands No-VR] Executor not supported - aborting (no teleport).")
    return
end
print("[VR Hands No-VR] UNC test passed - launching.")

local Players         = game:GetService("Players")
local TeleportService = game:GetService("TeleportService")

local hrs = [==[
local VRService   = game:GetService("VRService")
local UIS         = game:GetService("UserInputService")
local RunService  = game:GetService("RunService")
local Players     = game:GetService("Players")
local identity    = CFrame.identity

do
    local mt = getrawmetatable(game)
    local oldIndex    = mt.__index
    local oldNamecall = mt.__namecall
    setreadonly(mt, false)
    mt.__index = newcclosure(function(self, k)
        if k == "VREnabled" and (self == VRService or self == UIS) then return true end
        return oldIndex(self, k)
    end)
    mt.__namecall = newcclosure(function(self, ...)
        if self == VRService then
            local m = getnamecallmethod()
            if m == "GetUserCFrameEnabled" then return true end
            if m == "GetUserCFrame" then return identity end
        end
        return oldNamecall(self, ...)
    end)
    setreadonly(mt, true)
end

task.spawn(function()
    local function ensureFolder(p, n)
        local f = p:FindFirstChild(n)
        if not f then f = Instance.new("Folder"); f.Name = n; f.Parent = p end
        return f
    end
    local function ensurePart(p, n)
        local x = p:FindFirstChild(n)
        if not x then
            x = Instance.new("Part"); x.Name = n
            x.Anchored = true; x.CanCollide = false; x.Transparency = 1
            x.Size = Vector3.new(1,1,1); x.Parent = p
        end
        return x
    end
    local function populate(cam)
        if not cam then return end
        ensurePart(ensureFolder(cam, "VRCoreEffectParts"), "Cursor")
        ensurePart(ensureFolder(cam, "VRCorePanelParts"), "BottomBar_Part")
    end
    populate(workspace.CurrentCamera)
    workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
        populate(workspace.CurrentCamera)
    end)
    local t0 = os.clock()
    while os.clock() - t0 < 30 do
        populate(workspace.CurrentCamera)
        task.wait(0.1)
    end
end)

task.spawn(function()
    local lp = Players.LocalPlayer
    while not lp do task.wait() lp = Players.LocalPlayer end
    local uid = tostring(lp.UserId)
    local isMobile = UIS.TouchEnabled and not UIS.KeyboardEnabled

    local vrPlayers = workspace:WaitForChild("VRPlayers", 60)
    if not vrPlayers then warn("[NoVR] no VRPlayers") return end
    local rig = vrPlayers:WaitForChild(uid, 60)
    if not rig then warn("[NoVR] The server did not issue a rig") return end
    rig:WaitForChild("VRHead", 20)
    rig:WaitForChild("LeftHand", 20)
    rig:WaitForChild("RightHand", 20)
    local scaleVal = rig:FindFirstChild("VRScale")
    local cam = workspace.CurrentCamera

    local S = {
        reach   = 0.55, spread = 0.34, height = -0.25,
        sens    = isMobile and 0.0045 or 0.0025,
        moveK   = 0.16,
        look    = not isMobile,
        scale   = 10,
        vertDir = 0,
        padMove = Vector3.zero,
        rMode   = nil,
        lMode   = nil,
        forceReleaseTicks = 0,
    }

    local ok, VRUtils = pcall(function()
        return require(lp.PlayerScripts.ClientLoader.PlayerModule.VRModule.VRUtils)
    end)
    if ok and type(VRUtils) == "table" then
        VRUtils.GetUserCFrame = function(uc, scale)
            scale = scale or cam.HeadScale
            if scale <= 1 then scale = math.max((scaleVal and scaleVal.Value or 1) * 60, 6) end
            if uc == Enum.UserCFrame.LeftHand then
                local c = CFrame.new(-S.spread, S.height, -S.reach)
                return c.Rotation + c.Position * scale
            elseif uc == Enum.UserCFrame.RightHand then
                local c = CFrame.new(S.spread, S.height, -S.reach)
                return c.Rotation + c.Position * scale
            end
            return identity
        end
    else
        warn("[NoVR] failed to intercept VRUtils")
    end

    local vrm, Input
    for _ = 1, 250 do
        for _, o in pairs(getgc(true)) do
            if type(o) == "table"
               and rawget(o,"HeadsetPart") ~= nil and rawget(o,"Input") ~= nil
               and rawget(o,"CharacterScale") ~= nil and rawget(o,"DataManager") ~= nil then
                vrm = o; Input = rawget(o,"Input"); break
            end
        end
        if Input then break end
        for _, o in pairs(getgc(true)) do
            if type(o) == "table" and rawget(o,"directionLateral") ~= nil
               and rawget(o,"rFist") ~= nil and rawget(o,"turnDirection") ~= nil then
                Input = o; break
            end
        end
        if Input then break end
        task.wait(0.1)
    end
    if not Input then warn("[NoVR] Input object not found - grip will not work") end

    local function setZeroIfPresent(inp, k)
        if rawget(inp, k) ~= nil then
            inp[k] = 0
        end
    end

    local function syncHand(inp, side, mode)
        if not inp then return end
        pcall(function()
            if S.forceReleaseTicks > 0 then
                if side == "R" then
                    inp.rFist = 0; inp.rIndex = 0
                    setZeroIfPresent(inp, "rThumb")
                    setZeroIfPresent(inp, "rGrip")
                    setZeroIfPresent(inp, "rPinch")
                else
                    inp.lFist = 0; inp.lIndex = 0
                    setZeroIfPresent(inp, "lThumb")
                    setZeroIfPresent(inp, "lGrip")
                    setZeroIfPresent(inp, "lPinch")
                end
                return
            end

            if side == "R" then
                if mode == "grab" then
                    inp.rFist = 1
                    inp.rIndex = 1
                elseif mode == "pinch" then
                    inp.rIndex = 1
                    inp.rFist = 0
                    setZeroIfPresent(inp, "rThumb")
                else
                    inp.rFist = 0
                    inp.rIndex = 0
                end
            else
                if mode == "grab" then
                    inp.lFist = 1
                    inp.lIndex = 1
                elseif mode == "pinch" then
                    inp.lIndex = 1
                    inp.lFist = 0
                    setZeroIfPresent(inp, "lThumb")
                else
                    inp.lFist = 0
                    inp.lIndex = 0
                end
            end
        end)
    end

    task.spawn(function()
        for _ = 1, 25 do
            pcall(function() RunService:UnbindFromRenderStep("Inputs") end)
            task.wait(0.15)
        end
    end)

    pcall(function()
        local pmMT = getrawmetatable(vrm.PropManager)
        if pmMT and rawget(pmMT, "GetBestGrabPartInRadius") then
            local orig = pmMT.GetBestGrabPartInRadius
            setreadonly(pmMT, false)
            pmMT.GetBestGrabPartInRadius = function(self, root, prox, radius, scale, ...)
                return orig(self, root, prox, (radius or 0) * 3.5, scale, ...)
            end
            setreadonly(pmMT, true)
        end
        local cmMT = getrawmetatable(vrm.CharacterManager)
        if cmMT and rawget(cmMT, "GetClosestCharacterInRadius") then
            local orig = cmMT.GetClosestCharacterInRadius
            setreadonly(cmMT, false)
            cmMT.GetClosestCharacterInRadius = function(self, pos, radius, ...)
                return orig(self, pos, (radius or 0) * 3.5, ...)
            end
            setreadonly(cmMT, true)
        end
    end)

    local function setScale(n)
        n = math.clamp(math.floor(n + 0.5), 1, 10)
        S.scale = n
        if scaleVal then pcall(function() scaleVal.Value = n / 10 end) end
        if vrm and vrm.DataManager and vrm.DataManager.SettingsManager then
            pcall(function() vrm.DataManager.SettingsManager:SetValue("vrscale", n) end)
        end
    end
    setScale(10)

    cam.HeadLocked = true
    local yaw, pitch
    do
        local lv = cam.CFrame.LookVector
        yaw   = math.atan2(-lv.X, -lv.Z)
        pitch = math.asin(math.clamp(lv.Y, -1, 1))
    end
    local camPos = cam.CFrame.Position
    local keys = {}
    local activeTouches = {}
    local touchActions = {}

    local grabR, grabL, pinchR, pinchL, upBtn, dnBtn, btnFwd, btnBack, btnLeft, btnRight

    local function refreshHandBtns()
        if not grabR then return end
        grabR.BackgroundColor3  = (S.rMode == "grab")  and Color3.fromRGB(70,130,200) or Color3.fromRGB(30,30,30)
        pinchR.BackgroundColor3 = (S.rMode == "pinch") and Color3.fromRGB(70,130,200) or Color3.fromRGB(30,30,30)
        grabL.BackgroundColor3  = (S.lMode == "grab")  and Color3.fromRGB(70,130,200) or Color3.fromRGB(30,30,30)
        pinchL.BackgroundColor3 = (S.lMode == "pinch") and Color3.fromRGB(70,130,200) or Color3.fromRGB(30,30,30)
    end

    local function triggerCleanRelease()
        table.clear(touchActions)
        S.rMode = nil
        S.lMode = nil
        S.vertDir = 0
        S.padMove = Vector3.zero
        S.forceReleaseTicks = 12
        refreshHandBtns()
    end

    local function recomputeTouchStates()
        local prevR, prevL = S.rMode, S.lMode
        local rGrabHeld, rPinchHeld = false, false
        local lGrabHeld, lPinchHeld = false, false
        local upHeld, dnHeld = false, false
        local fwd, back, left, right = false, false, false, false

        for _, act in pairs(touchActions) do
            if act == "grabR"  then rGrabHeld = true
            elseif act == "pinchR" then rPinchHeld = true
            elseif act == "grabL"  then lGrabHeld = true
            elseif act == "pinchL" then lPinchHeld = true
            elseif act == "up"     then upHeld = true
            elseif act == "down"   then dnHeld = true
            elseif act == "fwd"    then fwd = true
            elseif act == "back"   then back = true
            elseif act == "left"   then left = true
            elseif act == "right"  then right = true
            end
        end

        if rGrabHeld then S.rMode = "grab"
        elseif rPinchHeld then S.rMode = "pinch"
        else S.rMode = nil end

        if lGrabHeld then S.lMode = "grab"
        elseif lPinchHeld then S.lMode = "pinch"
        else S.lMode = nil end

        if (prevR ~= nil and S.rMode == nil) or (prevL ~= nil and S.lMode == nil) then
            S.forceReleaseTicks = math.max(S.forceReleaseTicks, 6)
        elseif S.rMode ~= nil or S.lMode ~= nil then
            S.forceReleaseTicks = 0
        end

        if upHeld then S.vertDir = 1
        elseif dnHeld then S.vertDir = -1
        else S.vertDir = 0 end

        local x, z = 0, 0
        if left then x -= 1 end
        if right then x += 1 end
        if fwd then z -= 1 end
        if back then z += 1 end
        S.padMove = Vector3.new(x, 0, z)

        refreshHandBtns()
    end

    local function pointInGui(guiObj, pos)
        if not guiObj or not guiObj.Visible then return false end
        local ap = guiObj.AbsolutePosition
        local as = guiObj.AbsoluteSize
        return pos.X >= ap.X and pos.X <= (ap.X + as.X)
           and pos.Y >= ap.Y and pos.Y <= (ap.Y + as.Y)
    end

    local function detectButtonAt(pos)
        if pointInGui(grabR, pos)  then return "grabR" end
        if pointInGui(grabL, pos)  then return "grabL" end
        if pointInGui(pinchR, pos) then return "pinchR" end
        if pointInGui(pinchL, pos) then return "pinchL" end
        if pointInGui(upBtn, pos)  then return "up" end
        if pointInGui(dnBtn, pos)  then return "down" end
        if pointInGui(btnFwd, pos) then return "fwd" end
        if pointInGui(btnBack, pos)then return "back" end
        if pointInGui(btnLeft, pos)then return "left" end
        if pointInGui(btnRight,pos)then return "right" end
        return nil
    end

    local function setLook(v)
        S.look = v
        if not isMobile then
            UIS.MouseBehavior    = v and Enum.MouseBehavior.LockCenter or Enum.MouseBehavior.Default
            UIS.MouseIconEnabled = not v
        end
    end
    setLook(not isMobile)

    UIS.InputBegan:Connect(function(io, gp)
        if io.UserInputType == Enum.UserInputType.Keyboard then
            if gp then return end
            keys[io.KeyCode] = true
            if io.KeyCode == Enum.KeyCode.LeftAlt then setLook(not S.look) end
            if io.KeyCode == Enum.KeyCode.Equals  then setScale(S.scale + 1) end
            if io.KeyCode == Enum.KeyCode.Minus   then setScale(S.scale - 1) end
            if io.KeyCode == Enum.KeyCode.E then S.forceReleaseTicks = 0; S.rMode = "pinch" end
            if io.KeyCode == Enum.KeyCode.Q then S.forceReleaseTicks = 0; S.lMode = "pinch" end
            if io.KeyCode == Enum.KeyCode.R then triggerCleanRelease() end
        elseif io.UserInputType == Enum.UserInputType.MouseButton1 then
            if gp then return end
            S.forceReleaseTicks = 0
            S.rMode = "grab"
        elseif io.UserInputType == Enum.UserInputType.MouseButton2 then
            if gp then return end
            S.forceReleaseTicks = 0
            S.lMode = "grab"
        elseif io.UserInputType == Enum.UserInputType.Touch then
            local act = detectButtonAt(io.Position)
            if act then
                touchActions[io] = act
                recomputeTouchStates()
            elseif not gp and io.Position.X > cam.ViewportSize.X * 0.45 and io.Position.Y < cam.ViewportSize.Y * 0.72 then
                activeTouches[io] = io.Position
            end
        end
    end)

    UIS.InputChanged:Connect(function(io, gp)
        if io.UserInputType == Enum.UserInputType.MouseWheel and not gp then
            S.reach = math.clamp(S.reach - io.Position.Z * 0.07, 0.15, 2.5)
        elseif io.UserInputType == Enum.UserInputType.Touch then
            if touchActions[io] then
                local newAct = detectButtonAt(io.Position)
                if newAct ~= touchActions[io] then
                    touchActions[io] = newAct
                    recomputeTouchStates()
                end
            elseif activeTouches[io] then
                local prev = activeTouches[io]
                local dx = io.Position.X - prev.X
                local dy = io.Position.Y - prev.Y
                activeTouches[io] = io.Position
                yaw   = yaw - dx * S.sens
                pitch = math.clamp(pitch - dy * S.sens, -1.45, 1.45)
            end
        end
    end)

    UIS.InputEnded:Connect(function(io)
        if io.UserInputType == Enum.UserInputType.Keyboard then
            keys[io.KeyCode] = false
            if io.KeyCode == Enum.KeyCode.E and S.rMode == "pinch" then
                S.rMode = nil
                S.forceReleaseTicks = math.max(S.forceReleaseTicks, 6)
            end
            if io.KeyCode == Enum.KeyCode.Q and S.lMode == "pinch" then
                S.lMode = nil
                S.forceReleaseTicks = math.max(S.forceReleaseTicks, 6)
            end
        elseif io.UserInputType == Enum.UserInputType.MouseButton1 then
            if S.rMode == "grab" then
                S.rMode = nil
                S.forceReleaseTicks = math.max(S.forceReleaseTicks, 6)
            end
        elseif io.UserInputType == Enum.UserInputType.MouseButton2 then
            if S.lMode == "grab" then
                S.lMode = nil
                S.forceReleaseTicks = math.max(S.forceReleaseTicks, 6)
            end
        elseif io.UserInputType == Enum.UserInputType.Touch then
            if touchActions[io] then
                touchActions[io] = nil
                recomputeTouchStates()
            end
            activeTouches[io] = nil
        end
    end)

    RunService:BindToRenderStep("NoVR_Control", Enum.RenderPriority.Camera.Value + 1, function(dt)
        if not isMobile and S.look then
            local d = UIS:GetMouseDelta()
            yaw   = yaw - d.X * S.sens
            pitch = math.clamp(pitch - d.Y * S.sens, -1.45, 1.45)
            UIS.MouseBehavior = Enum.MouseBehavior.LockCenter
        end
        local rot = CFrame.fromEulerAnglesYXZ(pitch, yaw, 0)

        local hs  = cam.HeadScale; if hs <= 1 then hs = S.scale * 6 end
        local spd = (10 + S.scale * 4) * hs * S.moveK
        local mv  = Vector3.zero

        if keys[Enum.KeyCode.W] then mv += Vector3.new(0,0,-1) end
        if keys[Enum.KeyCode.S] then mv += Vector3.new(0,0, 1) end
        if keys[Enum.KeyCode.A] then mv += Vector3.new(-1,0,0) end
        if keys[Enum.KeyCode.D] then mv += Vector3.new( 1,0,0) end

        if S.padMove.Magnitude > 0 then
            mv += S.padMove
        elseif lp.Character then
            local hum = lp.Character:FindFirstChildOfClass("Humanoid")
            if hum and hum.MoveDirection.Magnitude > 0.05 then
                local flatLook = Vector3.new(rot.LookVector.X, 0, rot.LookVector.Z)
                if flatLook.Magnitude > 0.001 then
                    flatLook = flatLook.Unit
                    local flatRight = Vector3.new(flatLook.Z, 0, -flatLook.X)
                    mv = Vector3.new(
                        hum.MoveDirection:Dot(flatRight),
                        0,
                        -hum.MoveDirection:Dot(flatLook)
                    )
                end
            end
        end

        if keys[Enum.KeyCode.Space]     then mv += Vector3.new(0, 1,0) end
        if keys[Enum.KeyCode.LeftShift] then mv += Vector3.new(0,-1,0) end
        if S.vertDir ~= 0              then mv += Vector3.new(0, S.vertDir, 0) end

        if mv.Magnitude > 0 then camPos = camPos + (rot * mv.Unit) * spd * dt end

        cam.CameraType = Enum.CameraType.Scriptable
        cam.CFrame = CFrame.new(camPos) * rot

        if Input then
            pcall(function()
                Input.directionLateral  = Vector2.zero
                Input.directionVertical = 0
                Input.turnDirection     = 0
            end)
            syncHand(Input, "R", S.rMode)
            syncHand(Input, "L", S.lMode)
            if S.forceReleaseTicks > 0 then
                S.forceReleaseTicks -= 1
            end
        end
    end)

    pcall(function()
        local gui = Instance.new("ScreenGui")
        gui.Name = "NoVR_HUD"; gui.ResetOnSpawn = false; gui.IgnoreGuiInset = true
        gui.Parent = lp:WaitForChild("PlayerGui")

        local lbl = Instance.new("TextLabel", gui)
        lbl.AnchorPoint = Vector2.new(0,1)
        lbl.Position = UDim2.new(0,10,1,-10)
        lbl.Size = isMobile and UDim2.new(0,250,0,75) or UDim2.new(0,340,0,170)
        lbl.BackgroundColor3 = Color3.fromRGB(0,0,0); lbl.BackgroundTransparency = 0.45
        lbl.TextColor3 = Color3.fromRGB(255,255,255)
        lbl.TextXAlignment = Enum.TextXAlignment.Left; lbl.TextYAlignment = Enum.TextYAlignment.Top
        lbl.Font = Enum.Font.Code; lbl.TextSize = isMobile and 11 or 14

        if isMobile then
            local function makeBtn(txt, pos, size)
                local b = Instance.new("TextButton", gui)
                b.Text = txt
                b.Position = pos
                b.Size = size
                b.Active = false
                b.AutoButtonColor = false
                b.BackgroundColor3 = Color3.fromRGB(30,30,30)
                b.BackgroundTransparency = 0.25
                b.TextColor3 = Color3.fromRGB(255,255,255)
                b.Font = Enum.Font.Code
                b.TextSize = 13
                return b
            end

            btnFwd   = makeBtn("W / Maju",   UDim2.new(0, 75, 1, -210), UDim2.new(0, 62, 0, 38))
            btnBack  = makeBtn("S / Mundur", UDim2.new(0, 75, 1, -124), UDim2.new(0, 62, 0, 38))
            btnLeft  = makeBtn("A / Kiri",   UDim2.new(0, 10, 1, -167), UDim2.new(0, 62, 0, 38))
            btnRight = makeBtn("D / Kanan",  UDim2.new(0,140, 1, -167), UDim2.new(0, 62, 0, 38))

            grabR  = makeBtn("Grab R",  UDim2.new(1,-170,1,-180), UDim2.new(0,75,0,40))
            grabL  = makeBtn("Grab L",  UDim2.new(1,-85, 1,-180), UDim2.new(0,75,0,40))
            pinchR = makeBtn("Pinch R", UDim2.new(1,-170,1,-130), UDim2.new(0,75,0,40))
            pinchL = makeBtn("Pinch L", UDim2.new(1,-85, 1,-130), UDim2.new(0,75,0,40))
            upBtn  = makeBtn("Up",      UDim2.new(1,-170,1,-80),  UDim2.new(0,75,0,40))
            dnBtn  = makeBtn("Down",    UDim2.new(1,-85, 1,-80),  UDim2.new(0,75,0,40))
            local szPlus = makeBtn("Size +",  UDim2.new(1,-170,1,-230), UDim2.new(0,75,0,36))
            local szMin  = makeBtn("Size -",  UDim2.new(1,-85, 1,-230),  UDim2.new(0,75,0,36))
            local relBtn = makeBtn("Lepas",   UDim2.new(1,-170,1,-270), UDim2.new(0,160,0,34))
            relBtn.BackgroundColor3 = Color3.fromRGB(130,45,45)
            relBtn.Active = true
            szPlus.Active = true
            szMin.Active = true

            relBtn.MouseButton1Click:Connect(function()
                triggerCleanRelease()
            end)
            szPlus.MouseButton1Click:Connect(function() setScale(S.scale + 1) end)
            szMin.MouseButton1Click:Connect(function()  setScale(S.scale - 1) end)
        end

        RunService.Heartbeat:Connect(function()
            if isMobile then
                lbl.Text = ("[VR Hands :: Mobile No-VR]\n"
                    .."D-Pad/Stick - move | Drag - look\n"
                    .."Buttons - grab / up / size / lepas\n"
                    .."Body size: %d/10"):format(math.floor(S.scale))
            else
                lbl.Text = ("[VR Hands :: No-VR]\n"
                    .."Mouse - look  |  WASD - fly\n"
                    .."Space/Shift - up / down\n"
                    .."LMB/RMB - grab objects (R/L)\n"
                    .."E/Q - pinch: grab PLAYERS (R/L)\n"
                    .."R - force release | Wheel - reach\n"
                    .."+/- - body size: %d/10\n"
                    .."LeftAlt - free the cursor")
                    :format(math.floor(S.scale))
            end
        end)
    end)

    print("[NoVR] control active.")
end)
]==]

if queue_on_teleport then
    queue_on_teleport(hrs)
elseif syn and syn.queue_on_teleport then
    syn.queue_on_teleport(hrs)
end

TeleportService:Teleport(game.PlaceId, Players.LocalPlayer)
