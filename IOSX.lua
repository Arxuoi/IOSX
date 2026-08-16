-- IOSX Library - iOS Style UI Library for Roblox Executors
-- Features: Glassmorphism, Modern Design, Smooth Animations, Executor Compatible
-- Additional Features: Discord, Loading, Notifications, Minimize, Logo, Exit, Security
-- Style: Non-OOP, Functional Programming Approach
-- Version: 2.0.0

local IOSX = {}

-- Services
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Lighting = game:GetService("Lighting")
local CoreGui = game:GetService("CoreGui")
local HttpService = game:GetService("HttpService")
local MarketplaceService = game:GetService("MarketplaceService")
local TeleportService = game:GetService("TeleportService")

-- Local Player
local LocalPlayer = Players.LocalPlayer or Players.PlayerAdded:Wait()

-- Configuration
local CONFIG = {
    PrimaryColor = Color3.fromRGB(0, 122, 255),
    SecondaryColor = Color3.fromRGB(50, 50, 50),
    BackgroundTransparency = 0.3,
    CornerSize = UDim.new(0, 16),
    AnimationSpeed = 0.3,
    Font = Enum.Font.Gotham,
    Theme = "Dark",
    DiscordWebhook = "",
    SecurityEnabled = false,
    ValidKeys = {},
    CurrentKey = ""
}

-- Storage
local _instances = {}
local _openWindows = {}
local _notifications = {}
local _callbacks = {}

-- Helper Functions
local function CreateInstance(className, properties)
    local instance = Instance.new(className)
    for prop, value in pairs(properties) do
        if prop ~= "Parent" then
            instance[prop] = value
        end
    end
    return instance
end

local function CreateGlassMaterial(transparency)
    transparency = transparency or 0.7
    return CreateInstance("UIGradient", {
        Rotation = 45,
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, transparency),
            NumberSequenceKeypoint.new(1, transparency + 0.2)
        }),
        Color = ColorSequence.new({
            ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)),
            ColorSequenceKeypoint.new(1, Color3.fromRGB(200, 200, 200))
        })
    })
end

local function CreateShadow(parent, size, zIndex)
    zIndex = zIndex or 0
    local shadow = CreateInstance("Frame", {
        Name = "Shadow",
        Parent = parent,
        BackgroundColor3 = Color3.fromRGB(0, 0, 0),
        BackgroundTransparency = 0.8,
        Position = UDim2.new(0.5, 0, 0.5, 0),
        Size = size + UDim2.new(0, 10, 0, 10),
        BorderSizePixel = 0,
        ZIndex = zIndex
    })
    
    CreateInstance("UICorner", {
        Parent = shadow,
        CornerRadius = CONFIG.CornerSize
    })
    
    return shadow
end

local function Animate(instance, properties, duration, callback, easingStyle)
    easingStyle = easingStyle or Enum.EasingStyle.Quint
    local tweenInfo = TweenInfo.new(duration or CONFIG.AnimationSpeed, easingStyle, Enum.EasingDirection.Out)
    local tween = TweenService:Create(instance, tweenInfo, properties)
    
    if callback then
        tween.Completed:Connect(callback)
    end
    
    tween:Play()
    return tween
end

local function LerpColor(color1, color2, alpha)
    return Color3.new(
        color1.R + (color2.R - color1.R) * alpha,
        color1.G + (color2.G - color1.G) * alpha,
        color1.B + (color2.B - color1.B) * alpha
    )
end

-- Security System
local SecurityModule = {}

function SecurityModule.GenerateKey()
    local key = ""
    local chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789"
    for i = 1, 16 do
        key = key .. chars:sub(math.random(1, #chars), math.random(1, #chars))
    end
    return key
end

function SecurityModule.ValidateKey(key)
    if not CONFIG.SecurityEnabled then
        return true
    end
    
    if #CONFIG.ValidKeys == 0 then
        return true
    end
    
    for _, validKey in ipairs(CONFIG.ValidKeys) do
        if key == validKey then
            CONFIG.CurrentKey = key
            return true
        end
    end
    
    return false
end

function SecurityModule.AddKey(key)
    table.insert(CONFIG.ValidKeys, key)
end

function SecurityModule.EnableSecurity(keys)
    CONFIG.SecurityEnabled = true
    if keys then
        for _, key in ipairs(keys) do
            table.insert(CONFIG.ValidKeys, key)
        end
    end
end

function SecurityModule.DisableSecurity()
    CONFIG.SecurityEnabled = false
    CONFIG.ValidKeys = {}
end

IOSX.Security = SecurityModule

-- Discord Integration
local DiscordModule = {}

function DiscordModule.SendWebhook(title, description, fields, color)
    if CONFIG.DiscordWebhook == "" then
        warn("[IOSX] Discord webhook not configured!")
        return false
    end
    
    local data = {
        username = "IOSX Script",
        avatar_url = "https://i.imgur.com/default.png",
        embeds = {
            {
                title = title,
                description = description,
                color = color or 0x007AFF,
                fields = fields or {},
                footer = {
                    text = "IOSX Library v2.0.0",
                    icon_url = "https://i.imgur.com/default.png"
                },
                timestamp = os.date("!%Y-%m-%dT%H:%M:%SZ")
            }
        }
    }
    
    local success, result = pcall(function()
        local request = (syn and syn.request) or (http and http.request) or http_request
        if request then
            request({
                Url = CONFIG.DiscordWebhook,
                Method = "POST",
                Headers = {["Content-Type"] = "application/json"},
                Body = HttpService:JSONEncode(data)
            })
        else
            warn("[IOSX] No HTTP request method found!")
        end
    end)
    
    return success
end

function DiscordModule.LogAction(action, details)
    local fields = {
        {name = "Player", value = LocalPlayer.Name, inline = true},
        {name = "Action", value = action, inline = true},
        {name = "Details", value = details or "N/A", inline = false}
    }
    return DiscordModule.SendWebhook("Script Action", action, fields, 0x00ff00)
end

function DiscordModule.SetWebhook(url)
    CONFIG.DiscordWebhook = url
end

IOSX.Discord = DiscordModule

-- Notification System
function IOSX.CreateNotification(title, message, duration, notificationType)
    duration = duration or 3
    notificationType = notificationType or "info" -- info, success, warning, error
    
    local notificationColors = {
        info = Color3.fromRGB(0, 122, 255),
        success = Color3.fromRGB(52, 199, 89),
        warning = Color3.fromRGB(255, 149, 0),
        error = Color3.fromRGB(255, 59, 48)
    }
    
    local notificationIcons = {
        info = "ℹ",
        success = "✓",
        warning = "⚠",
        error = "✕"
    }
    
    local screenGui = CreateInstance("ScreenGui", {
        Name = "IOSX_Notification",
        Parent = CoreGui,
        ResetOnSpawn = false,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
        IgnoreGuiInset = true
    })
    
    local notificationFrame = CreateInstance("Frame", {
        Name = "Notification",
        Parent = screenGui,
        BackgroundColor3 = notificationColors[notificationType],
        BackgroundTransparency = 0.2,
        Position = UDim2.new(1, -20, 1, 60),
        Size = UDim2.new(0, 300, 0, 80),
        AnchorPoint = Vector2.new(1, 1)
    })
    
    CreateInstance("UICorner", {
        Parent = notificationFrame,
        CornerRadius = UDim.new(0, 12)
    })
    
    CreateGlassMaterial().Parent = notificationFrame
    
    local iconLabel = CreateInstance("TextLabel", {
        Name = "Icon",
        Parent = notificationFrame,
        BackgroundTransparency = 1,
        Position = UDim2.new(0, 15, 0.5, 0),
        Size = UDim2.new(0, 30, 1, 0),
        Font = CONFIG.Font,
        Text = notificationIcons[notificationType],
        TextColor3 = Color3.fromRGB(255, 255, 255),
        TextSize = 24,
        TextXAlignment = Enum.TextXAlignment.Center
    })
    
    local titleLabel = CreateInstance("TextLabel", {
        Name = "Title",
        Parent = notificationFrame,
        BackgroundTransparency = 1,
        Position = UDim2.new(0, 55, 0, 10),
        Size = UDim2.new(1, -70, 0, 25),
        Font = CONFIG.Font,
        FontWeight = Enum.FontWeight.Bold,
        Text = title,
        TextColor3 = Color3.fromRGB(255, 255, 255),
        TextSize = 16,
        TextXAlignment = Enum.TextXAlignment.Left
    })
    
    local messageLabel = CreateInstance("TextLabel", {
        Name = "Message",
        Parent = notificationFrame,
        BackgroundTransparency = 1,
        Position = UDim2.new(0, 55, 0, 35),
        Size = UDim2.new(1, -70, 0, 35),
        Font = CONFIG.Font,
        Text = message,
        TextColor3 = Color3.fromRGB(255, 255, 255),
        TextSize = 13,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextWrapped = true
    })
    
    local progressBar = CreateInstance("Frame", {
        Name = "ProgressBar",
        Parent = notificationFrame,
        BackgroundColor3 = Color3.fromRGB(255, 255, 255),
        BackgroundTransparency = 0.5,
        Position = UDim2.new(0, 0, 1, -3),
        Size = UDim2.new(1, 0, 0, 3),
        AnchorPoint = Vector2.new(0, 1)
    })
    
    CreateInstance("UICorner", {
        Parent = progressBar,
        CornerRadius = UDim.new(0, 2)
    })
    
    table.insert(_notifications, {
        Frame = notificationFrame,
        ScreenGui = screenGui
    })
    
    -- Animate in
    Animate(notificationFrame, {Position = UDim2.new(1, -20, 1, -20)}, 0.5, nil, Enum.EasingStyle.Back)
    
    -- Animate progress bar
    Animate(progressBar, {Size = UDim2.new(0, 0, 0, 3)}, duration, nil, Enum.EasingStyle.Linear)
    
    -- Animate out and destroy
    delay(duration, function()
        Animate(notificationFrame, {Position = UDim2.new(1, -20, 1, 60)}, 0.5, function()
            screenGui:Destroy()
            for i, notif in ipairs(_notifications) do
                if notif.ScreenGui == screenGui then
                    table.remove(_notifications, i)
                    break
                end
            end
        end)
    end)
    
    return {
        Dismiss = function()
            Animate(notificationFrame, {Position = UDim2.new(1, -20, 1, 60)}, 0.5, function()
                screenGui:Destroy()
            end)
        end,
        UpdateMessage = function(newMessage)
            messageLabel.Text = newMessage
        end,
        UpdateTitle = function(newTitle)
            titleLabel.Text = newTitle
        end
    }
end

-- Loading Screen
function IOSX.CreateLoadingScreen(title, subtitle, logoId)
    local screenGui = CreateInstance("ScreenGui", {
        Name = "IOSX_LoadingScreen",
        Parent = CoreGui,
        ResetOnSpawn = false,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
        IgnoreGuiInset = true,
        DisplayOrder = 100
    })
    
    local mainFrame = CreateInstance("Frame", {
        Name = "MainFrame",
        Parent = screenGui,
        BackgroundColor3 = Color3.fromRGB(0, 0, 0),
        BackgroundTransparency = 0.5,
        Position = UDim2.new(0, 0, 0, 0),
        Size = UDim2.new(1, 0, 1, 0)
    })
    
    local contentFrame = CreateInstance("Frame", {
        Name = "ContentFrame",
        Parent = mainFrame,
        BackgroundColor3 = Color3.fromRGB(30, 30, 30),
        BackgroundTransparency = 0.3,
        Position = UDim2.new(0.5, 0, 0.5, 0),
        Size = UDim2.new(0, 350, 0, 250),
        AnchorPoint = Vector2.new(0.5, 0.5)
    })
    
    CreateInstance("UICorner", {
        Parent = contentFrame,
        CornerRadius = UDim.new(0, 20)
    })
    
    CreateGlassMaterial().Parent = contentFrame
    
    -- Logo
    if logoId then
        local logoImage = CreateInstance("ImageLabel", {
            Name = "Logo",
            Parent = contentFrame,
            BackgroundTransparency = 1,
            Position = UDim2.new(0.5, 0, 0, 30),
            Size = UDim2.new(0, 100, 0, 100),
            AnchorPoint = Vector2.new(0.5, 0),
            Image = logoId,
            ScaleType = Enum.ScaleType.Fit
        })
        
        CreateInstance("UICorner", {
            Parent = logoImage,
            CornerRadius = UDim.new(0, 20)
        })
        
        -- Rotate animation
        spawn(function()
            while contentFrame.Parent do
                for i = 0, 1, 0.02 do
                    if not contentFrame.Parent then break end
                    logoImage.Rotation = i * 360
                    wait()
                end
            end
        end)
    end
    
    local titleLabel = CreateInstance("TextLabel", {
        Name = "Title",
        Parent = contentFrame,
        BackgroundTransparency = 1,
        Position = UDim2.new(0, 0, 0, 140),
        Size = UDim2.new(1, 0, 0, 30),
        Font = CONFIG.Font,
        FontWeight = Enum.FontWeight.Bold,
        Text = title or "Loading...",
        TextColor3 = Color3.fromRGB(255, 255, 255),
        TextSize = 22
    })
    
    local subtitleLabel = CreateInstance("TextLabel", {
        Name = "Subtitle",
        Parent = contentFrame,
        BackgroundTransparency = 1,
        Position = UDim2.new(0, 0, 0, 170),
        Size = UDim2.new(1, 0, 0, 25),
        Font = CONFIG.Font,
        Text = subtitle or "Please wait",
        TextColor3 = Color3.fromRGB(200, 200, 200),
        TextSize = 14
    })
    
    local loadingBarBg = CreateInstance("Frame", {
        Name = "LoadingBarBg",
        Parent = contentFrame,
        BackgroundColor3 = Color3.fromRGB(100, 100, 100),
        BackgroundTransparency = 0.5,
        Position = UDim2.new(0.5, 0, 0, 200),
        Size = UDim2.new(0, 200, 0, 8),
        AnchorPoint = Vector2.new(0.5, 0)
    })
    
    CreateInstance("UICorner", {
        Parent = loadingBarBg,
        CornerRadius = UDim.new(1, 0)
    })
    
    local loadingBar = CreateInstance("Frame", {
        Name = "LoadingBar",
        Parent = loadingBarBg,
        BackgroundColor3 = CONFIG.PrimaryColor,
        BackgroundTransparency = 0,
        Position = UDim2.new(0, 0, 0, 0),
        Size = UDim2.new(0, 0, 1, 0)
    })
    
    CreateInstance("UICorner", {
        Parent = loadingBar,
        CornerRadius = UDim.new(1, 0)
    })
    
    -- Animate loading bar
    spawn(function()
        while loadingBarBg.Parent do
            Animate(loadingBar, {Size = UDim2.new(0, 200, 1, 0)}, 2, function()
                if loadingBarBg.Parent then
                    loadingBar.Size = UDim2.new(0, 0, 1, 0)
                end
            end, Enum.EasingStyle.Linear)
        end
    end)
    
    local loadingData = {
        ScreenGui = screenGui,
        ContentFrame = contentFrame,
        TitleLabel = titleLabel,
        SubtitleLabel = subtitleLabel,
        LoadingBar = loadingBar
    }
    
    return {
        SetTitle = function(newTitle)
            titleLabel.Text = newTitle
        end,
        SetSubtitle = function(newSubtitle)
            subtitleLabel.Text = newSubtitle
        end,
        SetProgress = function(percent)
            percent = math.clamp(percent, 0, 100)
            Animate(loadingBar, {Size = UDim2.new(0, percent * 2, 1, 0)}, 0.3, nil, Enum.EasingStyle.Linear)
        end,
        Close = function(duration)
            duration = duration or 0.5
            Animate(contentFrame, {BackgroundTransparency = 1, Size = UDim2.new(0, 350, 0, 200)}, duration, function()
                screenGui:Destroy()
            end)
        end
    }
end

-- Main Window Creation
function IOSX.CreateWindow(title, options)
    options = options or {}
    local width = options.Width or 400
    local height = options.Height or 500
    local logoId = options.Logo or nil
    
    -- Security check
    if CONFIG.SecurityEnabled then
        local keySystem = options.KeySystem or false
        if keySystem then
            local valid = SecurityModule.ValidateKey(CONFIG.CurrentKey)
            if not valid then
                warn("[IOSX] Invalid key! Access denied.")
                return nil
            end
        end
    end
    
    -- Main ScreenGui
    local screenGui = CreateInstance("ScreenGui", {
        Name = "IOSX_Window_" .. title:gsub(" ", "_"),
        Parent = CoreGui,
        ResetOnSpawn = false,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    })
    
    _instances[title] = { ScreenGui = screenGui, Elements = {}, Tabs = {} }
    
    -- Main Frame with Glassmorphism
    local mainFrame = CreateInstance("Frame", {
        Name = "MainFrame",
        Parent = screenGui,
        BackgroundColor3 = CONFIG.SecondaryColor,
        BackgroundTransparency = CONFIG.BackgroundTransparency,
        Position = UDim2.new(0.5, -width/2, 0.5, -height/2),
        Size = UDim2.new(0, width, 0, height),
        ClipsDescendants = true
    })
    
    CreateInstance("UICorner", {
        Parent = mainFrame,
        CornerRadius = CONFIG.CornerSize
    })
    
    CreateGlassMaterial().Parent = mainFrame
    
    -- Shadow
    CreateShadow(mainFrame, mainFrame.Size)
    
    -- Title Bar
    local titleBar = CreateInstance("Frame", {
        Name = "TitleBar",
        Parent = mainFrame,
        BackgroundColor3 = Color3.fromRGB(255, 255, 255),
        BackgroundTransparency = 0.9,
        Size = UDim2.new(1, 0, 0, 40),
        ClipsDescendants = true
    })
    
    CreateInstance("UICorner", {
        Parent = titleBar,
        CornerRadius = UDim.new(0, 16)
    })
    
    -- Logo (if provided)
    if logoId then
        local logoImage = CreateInstance("ImageLabel", {
            Name = "Logo",
            Parent = titleBar,
            BackgroundTransparency = 1,
            Position = UDim2.new(0, 10, 0.5, 0),
            Size = UDim2.new(0, 25, 0, 25),
            AnchorPoint = Vector2.new(0, 0.5),
            Image = logoId,
            ScaleType = Enum.ScaleType.Fit
        })
        
        local titleLabelWithLogo = CreateInstance("TextLabel", {
            Name = "Title",
            Parent = titleBar,
            BackgroundTransparency = 1,
            Position = UDim2.new(0, 45, 0, 0),
            Size = UDim2.new(0, width - 150, 1, 0),
            Font = CONFIG.Font,
            Text = title,
            TextColor3 = Color3.fromRGB(255, 255, 255),
            TextSize = 18,
            TextXAlignment = Enum.TextXAlignment.Left
        })
    else
        local titleLabelNoLogo = CreateInstance("TextLabel", {
            Name = "Title",
            Parent = titleBar,
            BackgroundTransparency = 1,
            Position = UDim2.new(0, 20, 0, 0),
            Size = UDim2.new(0, width - 100, 1, 0),
            Font = CONFIG.Font,
            Text = title,
            TextColor3 = Color3.fromRGB(255, 255, 255),
            TextSize = 18,
            TextXAlignment = Enum.TextXAlignment.Left
        })
    end
    
    -- Tab Container
    local tabContainer = CreateInstance("Frame", {
        Name = "TabContainer",
        Parent = mainFrame,
        BackgroundTransparency = 1,
        Position = UDim2.new(0, 0, 0, 40),
        Size = UDim2.new(1, 0, 1, -40)
    })
    
    local isMinimizedState = false
    
    -- Minimize Button
    local minimizeButton = CreateInstance("TextButton", {
        Name = "MinimizeButton",
        Parent = titleBar,
        BackgroundColor3 = Color3.fromRGB(255, 193, 7),
        Position = UDim2.new(1, -55, 0.5, -10),
        Size = UDim2.new(0, 20, 0, 20),
        Font = CONFIG.Font,
        Text = "−",
        TextColor3 = Color3.fromRGB(255, 255, 255),
        TextSize = 20,
        AutoButtonColor = false
    })
    
    CreateInstance("UICorner", {
        Parent = minimizeButton,
        CornerRadius = UDim.new(1, 0)
    })
    
    minimizeButton.MouseButton1Click:Connect(function()
        isMinimizedState = not isMinimizedState
        if isMinimizedState then
            Animate(mainFrame, {Size = UDim2.new(0, width, 0, 40)}, 0.3, function()
                tabContainer.Visible = false
            end)
        else
            tabContainer.Visible = true
            Animate(mainFrame, {Size = UDim2.new(0, width, 0, height)}, 0.3)
        end
    end)
    
    -- Close Button
    local closeButton = CreateInstance("TextButton", {
        Name = "CloseButton",
        Parent = titleBar,
        BackgroundColor3 = Color3.fromRGB(255, 59, 48),
        Position = UDim2.new(1, -30, 0.5, -10),
        Size = UDim2.new(0, 20, 0, 20),
        Font = CONFIG.Font,
        Text = "×",
        TextColor3 = Color3.fromRGB(255, 255, 255),
        TextSize = 20,
        AutoButtonColor = false
    })
    
    CreateInstance("UICorner", {
        Parent = closeButton,
        CornerRadius = UDim.new(1, 0)
    })
    
    closeButton.MouseButton1Click:Connect(function()
        Animate(mainFrame, {Position = UDim2.new(0.5, -width/2, 0.5, -height/2 + 50)}, 0.3)
        Animate(mainFrame, {BackgroundTransparency = 1}, 0.3, function()
            screenGui:Destroy()
            _openWindows[title] = nil
        end)
    end)
    
    -- Content Area
    local contentArea = CreateInstance("ScrollingFrame", {
        Name = "ContentArea",
        Parent = tabContainer,
        BackgroundTransparency = 1,
        Position = UDim2.new(0, 20, 0, 60),
        Size = UDim2.new(1, -40, 1, -80),
        CanvasSize = UDim2.new(0, 0, 0, 0),
        ScrollBarThickness = 0,
        AutomaticCanvasSize = Enum.AutomaticSize.Y,
        ClipsDescendants = false
    })
    
    CreateInstance("UIListLayout", {
        Parent = contentArea,
        Padding = UDim.new(0, 10),
        SortOrder = Enum.SortOrder.LayoutOrder
    })
    
    CreateInstance("UIPadding", {
        Parent = contentArea,
        PaddingBottom = UDim.new(0, 20),
        PaddingTop = UDim.new(0, 10)
    })
    
    local windowData = {
        MainFrame = mainFrame,
        ContentArea = contentArea,
        TabContainer = tabContainer,
        Elements = {},
        CurrentTab = nil
    }
    
    _instances[title].WindowData = windowData
    
    return {
        AddTab = function(tabName)
            return IOSX.CreateTab(windowData, tabName)
        end,
        Show = function()
            mainFrame.Visible = true
            Animate(mainFrame, {Position = UDim2.new(0.5, -width/2, 0.5, -height/2)}, 0.5)
        end,
        Hide = function()
            Animate(mainFrame, {Position = UDim2.new(0.5, -width/2, 0.5, -height/2 + 50)}, 0.3)
        end,
        Destroy = function()
            screenGui:Destroy()
            _instances[title] = nil
        end
    }
end

-- Tab Creation
function IOSX.CreateTab(windowData, tabName)
    local tabFrame = CreateInstance("Frame", {
        Name = tabName:gsub(" ", "_"),
        Parent = windowData.ContentArea,
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 0),
        Visible = true,
        ClipsDescendants = false
    })
    
    CreateInstance("UIListLayout", {
        Parent = tabFrame,
        Padding = UDim.new(0, 8),
        SortOrder = Enum.SortOrder.LayoutOrder,
        FillDirection = Enum.FillDirection.Vertical
    })
    
    local tabData = {
        Frame = tabFrame,
        Elements = {}
    }
    
    windowData.Elements[tabName] = tabData
    
    return {
        AddLabel = function(text)
            return IOSX.CreateLabel(tabData, text)
        end,
        AddButton = function(text, callback)
            return IOSX.CreateButton(tabData, text, callback)
        end,
        AddToggle = function(text, default, callback)
            return IOSX.CreateToggle(tabData, text, default, callback)
        end,
        AddSlider = function(text, min, max, default, callback)
            return IOSX.CreateSlider(tabData, text, min, max, default, callback)
        end,
        AddDropdown = function(text, options, default, callback)
            return IOSX.CreateDropdown(tabData, text, options, default, callback)
        end,
        AddTextBox = function(text, placeholder, callback)
            return IOSX.CreateTextBox(tabData, text, placeholder, callback)
        end,
        AddColorPicker = function(text, default, callback)
            return IOSX.CreateColorPicker(tabData, text, default, callback)
        end,
        AddKeybind = function(text, default, callback)
            return IOSX.CreateKeybind(tabData, text, default, callback)
        end,
        AddSection = function(name)
            return IOSX.CreateSection(tabData, name)
        end
    }
end

-- Label Element
function IOSX.CreateLabel(tabData, text)
    local label = CreateInstance("TextLabel", {
        Name = "Label_" .. text:gsub(" ", "_"),
        Parent = tabData.Frame,
        BackgroundColor3 = Color3.fromRGB(255, 255, 255),
        BackgroundTransparency = 0.95,
        Size = UDim2.new(1, -20, 0, 30),
        Font = CONFIG.Font,
        Text = text,
        TextColor3 = Color3.fromRGB(255, 255, 255),
        TextSize = 14,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextWrapped = true
    })
    
    CreateInstance("UICorner", {
        Parent = label,
        CornerRadius = UDim.new(0, 8)
    })
    
    local element = {
        Instance = label,
        SetText = function(newText)
            label.Text = newText
        end,
        GetText = function()
            return label.Text
        end,
        SetVisible = function(visible)
            label.Visible = visible
        end,
        IsVisible = function()
            return label.Visible
        end
    }
    
    table.insert(tabData.Elements, element)
    return element
end

-- Button Element
function IOSX.CreateButton(tabData, text, callback)
    local button = CreateInstance("TextButton", {
        Name = "Button_" .. text:gsub(" ", "_"),
        Parent = tabData.Frame,
        BackgroundColor3 = CONFIG.PrimaryColor,
        BackgroundTransparency = 0.3,
        Size = UDim2.new(1, -20, 0, 40),
        Font = CONFIG.Font,
        Text = text,
        TextColor3 = Color3.fromRGB(255, 255, 255),
        TextSize = 16,
        AutoButtonColor = false
    })
    
    CreateInstance("UICorner", {
        Parent = button,
        CornerRadius = UDim.new(0, 10)
    })
    
    CreateGlassMaterial().Parent = button
    
    local isHovering = false
    
    button.MouseEnter:Connect(function()
        isHovering = true
        Animate(button, {BackgroundTransparency = 0.1}, 0.2)
    end)
    
    button.MouseLeave:Connect(function()
        isHovering = false
        Animate(button, {BackgroundTransparency = 0.3}, 0.2)
    end)
    
    button.MouseButton1Click:Connect(function()
        Animate(button, {Size = UDim2.new(1, -20, 0, 38)}, 0.1, function()
            Animate(button, {Size = UDim2.new(1, -20, 0, 40)}, 0.1)
        end)
        if callback then callback() end
    end)
    
    local element = {
        Instance = button,
        SetText = function(newText)
            button.Text = newText
        end,
        GetText = function()
            return button.Text
        end,
        SetCallback = function(newCallback)
            callback = newCallback
        end,
        SetVisible = function(visible)
            button.Visible = visible
        end,
        IsVisible = function()
            return button.Visible
        end,
        Click = function()
            if callback then callback() end
        end
    }
    
    table.insert(tabData.Elements, element)
    return element
end

-- Toggle Element
function IOSX.CreateToggle(tabData, text, default, callback)
    local toggleFrame = CreateInstance("Frame", {
        Name = "Toggle_" .. text:gsub(" ", "_"),
        Parent = tabData.Frame,
        BackgroundTransparency = 1,
        Size = UDim2.new(1, -20, 0, 35)
    })
    
    local toggleLabel = CreateInstance("TextLabel", {
        Name = "Label",
        Parent = toggleFrame,
        BackgroundTransparency = 1,
        Position = UDim2.new(0, 0, 0, 0),
        Size = UDim2.new(1, -50, 1, 0),
        Font = CONFIG.Font,
        Text = text,
        TextColor3 = Color3.fromRGB(255, 255, 255),
        TextSize = 14,
        TextXAlignment = Enum.TextXAlignment.Left
    })
    
    local toggleButton = CreateInstance("TextButton", {
        Name = "ToggleButton",
        Parent = toggleFrame,
        BackgroundColor3 = default and CONFIG.PrimaryColor or Color3.fromRGB(100, 100, 100),
        Position = UDim2.new(1, -40, 0.5, -12),
        Size = UDim2.new(0, 40, 0, 24),
        Text = "",
        AutoButtonColor = false
    })
    
    CreateInstance("UICorner", {
        Parent = toggleButton,
        CornerRadius = UDim.new(1, 0)
    })
    
    local toggleCircle = CreateInstance("Frame", {
        Name = "Circle",
        Parent = toggleButton,
        BackgroundColor3 = Color3.fromRGB(255, 255, 255),
        Position = default and UDim2.new(1, -22, 0.5, 0) or UDim2.new(0, 2, 0.5, 0),
        Size = UDim2.new(0, 20, 0, 20),
        AnchorPoint = Vector2.new(0, 0.5)
    })
    
    CreateInstance("UICorner", {
        Parent = toggleCircle,
        CornerRadius = UDim.new(1, 0)
    })
    
    local isToggled = default
    
    local function UpdateToggle(state)
        isToggled = state
        Animate(toggleButton, {BackgroundColor3 = state and CONFIG.PrimaryColor or Color3.fromRGB(100, 100, 100)}, 0.2)
        Animate(toggleCircle, {Position = state and UDim2.new(1, -22, 0.5, 0) or UDim2.new(0, 2, 0.5, 0)}, 0.2)
        if callback then callback(state) end
    end
    
    toggleButton.MouseButton1Click:Connect(function()
        UpdateToggle(not isToggled)
    end)
    
    local element = {
        Instance = toggleFrame,
        SetState = function(state)
            UpdateToggle(state)
        end,
        GetState = function()
            return isToggled
        end,
        SetCallback = function(newCallback)
            callback = newCallback
        end,
        SetVisible = function(visible)
            toggleFrame.Visible = visible
        end,
        IsVisible = function()
            return toggleFrame.Visible
        end
    }
    
    table.insert(tabData.Elements, element)
    return element
end

-- Slider Element
function IOSX.CreateSlider(tabData, text, min, max, default, callback)
    local sliderFrame = CreateInstance("Frame", {
        Name = "Slider_" .. text:gsub(" ", "_"),
        Parent = tabData.Frame,
        BackgroundTransparency = 1,
        Size = UDim2.new(1, -20, 0, 60)
    })
    
    local sliderLabel = CreateInstance("TextLabel", {
        Name = "Label",
        Parent = sliderFrame,
        BackgroundTransparency = 1,
        Position = UDim2.new(0, 0, 0, 0),
        Size = UDim2.new(1, 0, 0, 20),
        Font = CONFIG.Font,
        Text = text,
        TextColor3 = Color3.fromRGB(255, 255, 255),
        TextSize = 14,
        TextXAlignment = Enum.TextXAlignment.Left
    })
    
    local valueLabel = CreateInstance("TextLabel", {
        Name = "Value",
        Parent = sliderFrame,
        BackgroundTransparency = 1,
        Position = UDim2.new(1, -60, 0, 0),
        Size = UDim2.new(0, 60, 0, 20),
        Font = CONFIG.Font,
        Text = tostring(default),
        TextColor3 = CONFIG.PrimaryColor,
        TextSize = 14,
        TextXAlignment = Enum.TextXAlignment.Right
    })
    
    local sliderTrack = CreateInstance("Frame", {
        Name = "Track",
        Parent = sliderFrame,
        BackgroundColor3 = Color3.fromRGB(100, 100, 100),
        BackgroundTransparency = 0.5,
        Position = UDim2.new(0, 0, 0, 30),
        Size = UDim2.new(1, 0, 0, 10)
    })
    
    CreateInstance("UICorner", {
        Parent = sliderTrack,
        CornerRadius = UDim.new(1, 0)
    })
    
    local sliderFill = CreateInstance("Frame", {
        Name = "Fill",
        Parent = sliderTrack,
        BackgroundColor3 = CONFIG.PrimaryColor,
        BackgroundTransparency = 0.3,
        Size = UDim2.new((default - min) / (max - min), 0, 1, 0),
        ClipsDescendants = true
    })
    
    CreateInstance("UICorner", {
        Parent = sliderFill,
        CornerRadius = UDim.new(1, 0)
    })
    
    local sliderKnob = CreateInstance("Frame", {
        Name = "Knob",
        Parent = sliderTrack,
        BackgroundColor3 = Color3.fromRGB(255, 255, 255),
        Position = UDim2.new((default - min) / (max - min), -10, 0.5, 0),
        Size = UDim2.new(0, 20, 0, 20),
        AnchorPoint = Vector2.new(0, 0.5)
    })
    
    CreateInstance("UICorner", {
        Parent = sliderKnob,
        CornerRadius = UDim.new(1, 0)
    })
    
    local currentValue = default
    local isDragging = false
    
    local function UpdateSlider(input)
        local relativePos = (input.Position.X - sliderTrack.AbsolutePosition.X) / sliderTrack.AbsoluteSize.X
        relativePos = math.clamp(relativePos, 0, 1)
        
        local newValue = min + (max - min) * relativePos
        currentValue = math.clamp(newValue, min, max)
        
        local percent = (currentValue - min) / (max - min)
        
        Animate(sliderFill, {Size = UDim2.new(percent, 0, 1, 0)}, 0.1)
        Animate(sliderKnob, {Position = UDim2.new(percent, -10, 0.5, 0)}, 0.1)
        valueLabel.Text = tostring(math.floor(currentValue))
        
        if callback then callback(currentValue) end
    end
    
    sliderTrack.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            isDragging = true
            UpdateSlider(input)
        end
    end)
    
    sliderTrack.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            isDragging = false
        end
    end)
    
    UserInputService.InputChanged:Connect(function(input)
        if isDragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
            UpdateSlider(input)
        end
    end)
    
    local element = {
        Instance = sliderFrame,
        SetValue = function(value)
            value = math.clamp(value, min, max)
            currentValue = value
            local percent = (value - min) / (max - min)
            sliderFill.Size = UDim2.new(percent, 0, 1, 0)
            sliderKnob.Position = UDim2.new(percent, -10, 0.5, 0)
            valueLabel.Text = tostring(math.floor(value))
            if callback then callback(value) end
        end,
        GetValue = function()
            return currentValue
        end,
        SetCallback = function(newCallback)
            callback = newCallback
        end,
        SetVisible = function(visible)
            sliderFrame.Visible = visible
        end,
        IsVisible = function()
            return sliderFrame.Visible
        end
    }
    
    table.insert(tabData.Elements, element)
    return element
end

-- Dropdown Element
function IOSX.CreateDropdown(tabData, text, options, default, callback)
    local dropdownFrame = CreateInstance("Frame", {
        Name = "Dropdown_" .. text:gsub(" ", "_"),
        Parent = tabData.Frame,
        BackgroundTransparency = 1,
        Size = UDim2.new(1, -20, 0, 40),
        ClipsDescendants = true
    })
    
    local dropdownLabel = CreateInstance("TextLabel", {
        Name = "Label",
        Parent = dropdownFrame,
        BackgroundTransparency = 1,
        Position = UDim2.new(0, 0, 0, 0),
        Size = UDim2.new(1, -30, 0, 20),
        Font = CONFIG.Font,
        Text = text,
        TextColor3 = Color3.fromRGB(255, 255, 255),
        TextSize = 14,
        TextXAlignment = Enum.TextXAlignment.Left
    })
    
    local selectedValue = default or options[1]
    
    local dropdownButton = CreateInstance("TextButton", {
        Name = "DropdownButton",
        Parent = dropdownFrame,
        BackgroundColor3 = Color3.fromRGB(255, 255, 255),
        BackgroundTransparency = 0.9,
        Position = UDim2.new(0, 0, 0, 20),
        Size = UDim2.new(1, 0, 0, 30),
        Font = CONFIG.Font,
        Text = " " .. selectedValue,
        TextColor3 = Color3.fromRGB(255, 255, 255),
        TextSize = 14,
        TextXAlignment = Enum.TextXAlignment.Left,
        AutoButtonColor = false
    })
    
    CreateInstance("UICorner", {
        Parent = dropdownButton,
        CornerRadius = UDim.new(0, 8)
    })
    
    local arrowLabel = CreateInstance("TextLabel", {
        Name = "Arrow",
        Parent = dropdownButton,
        BackgroundTransparency = 1,
        Position = UDim2.new(1, -20, 0.5, 0),
        Size = UDim2.new(0, 20, 0, 20),
        AnchorPoint = Vector2.new(0, 0.5),
        Font = CONFIG.Font,
        Text = "▼",
        TextColor3 = Color3.fromRGB(255, 255, 255),
        TextSize = 12
    })
    
    local optionList = CreateInstance("Frame", {
        Name = "OptionList",
        Parent = dropdownFrame,
        BackgroundTransparency = 1,
        Position = UDim2.new(0, 0, 0, 50),
        Size = UDim2.new(1, 0, 0, 0),
        ClipsDescendants = true
    })
    
    CreateInstance("UIListLayout", {
        Parent = optionList,
        Padding = UDim.new(0, 2),
        SortOrder = Enum.SortOrder.LayoutOrder
    })
    
    local isOpen = false
    local optionButtons = {}
    
    local function UpdateDropdownHeight()
        if isOpen then
            Animate(dropdownFrame, {Size = UDim2.new(1, -20, 0, 50 + (#options * 30))}, 0.3)
            Animate(optionList, {Size = UDim2.new(1, 0, 0, #options * 30)}, 0.3)
        else
            Animate(dropdownFrame, {Size = UDim2.new(1, -20, 0, 50)}, 0.3)
            Animate(optionList, {Size = UDim2.new(1, 0, 0, 0)}, 0.3)
        end
    end
    
    local function CreateOption(optionText, index)
        local optionButton = CreateInstance("TextButton", {
            Name = "Option_" .. optionText:gsub(" ", "_"),
            Parent = optionList,
            BackgroundColor3 = Color3.fromRGB(255, 255, 255),
            BackgroundTransparency = 0.95,
            Size = UDim2.new(1, 0, 0, 30),
            Font = CONFIG.Font,
            Text = " " .. optionText,
            TextColor3 = Color3.fromRGB(255, 255, 255),
            TextSize = 14,
            TextXAlignment = Enum.TextXAlignment.Left,
            AutoButtonColor = false
        })
        
        CreateInstance("UICorner", {
            Parent = optionButton,
            CornerRadius = UDim.new(0, 8)
        })
        
        optionButton.MouseEnter:Connect(function()
            Animate(optionButton, {BackgroundTransparency = 0.8}, 0.1)
        end)
        
        optionButton.MouseLeave:Connect(function()
            Animate(optionButton, {BackgroundTransparency = 0.95}, 0.1)
        end)
        
        optionButton.MouseButton1Click:Connect(function()
            selectedValue = optionText
            dropdownButton.Text = " " .. selectedValue
            isOpen = false
            UpdateDropdownHeight()
            if callback then callback(selectedValue) end
        end)
        
        table.insert(optionButtons, optionButton)
    end
    
    for i, option in ipairs(options) do
        CreateOption(option, i)
    end
    
    dropdownButton.MouseButton1Click:Connect(function()
        isOpen = not isOpen
        arrowLabel.Text = isOpen and "▲" or "▼"
        UpdateDropdownHeight()
    end)
    
    local element = {
        Instance = dropdownFrame,
        SetSelected = function(value)
            if table.find(options, value) then
                selectedValue = value
                dropdownButton.Text = " " .. selectedValue
                if callback then callback(selectedValue) end
            end
        end,
        GetSelected = function()
            return selectedValue
        end,
        SetOptions = function(newOptions)
            options = newOptions
            for _, btn in ipairs(optionButtons) do
                btn:Destroy()
            end
            optionButtons = {}
            for i, option in ipairs(newOptions) do
                CreateOption(option, i)
            end
        end,
        SetCallback = function(newCallback)
            callback = newCallback
        end,
        SetVisible = function(visible)
            dropdownFrame.Visible = visible
        end,
        IsVisible = function()
            return dropdownFrame.Visible
        end
    }
    
    table.insert(tabData.Elements, element)
    return element
end

-- TextBox Element
function IOSX.CreateTextBox(tabData, text, placeholder, callback)
    local textBoxFrame = CreateInstance("Frame", {
        Name = "TextBox_" .. text:gsub(" ", "_"),
        Parent = tabData.Frame,
        BackgroundTransparency = 1,
        Size = UDim2.new(1, -20, 0, 60)
    })
    
    local textBoxLabel = CreateInstance("TextLabel", {
        Name = "Label",
        Parent = textBoxFrame,
        BackgroundTransparency = 1,
        Position = UDim2.new(0, 0, 0, 0),
        Size = UDim2.new(1, 0, 0, 20),
        Font = CONFIG.Font,
        Text = text,
        TextColor3 = Color3.fromRGB(255, 255, 255),
        TextSize = 14,
        TextXAlignment = Enum.TextXAlignment.Left
    })
    
    local textBox = CreateInstance("TextBox", {
        Name = "InputBox",
        Parent = textBoxFrame,
        BackgroundColor3 = Color3.fromRGB(255, 255, 255),
        BackgroundTransparency = 0.9,
        Position = UDim2.new(0, 0, 0, 25),
        Size = UDim2.new(1, 0, 0, 30),
        Font = CONFIG.Font,
        PlaceholderText = placeholder,
        PlaceholderColor3 = Color3.fromRGB(200, 200, 200),
        Text = "",
        TextColor3 = Color3.fromRGB(255, 255, 255),
        TextSize = 14,
        TextXAlignment = Enum.TextXAlignment.Left,
        ClearTextOnFocus = false
    })
    
    CreateInstance("UICorner", {
        Parent = textBox,
        CornerRadius = UDim.new(0, 8)
    })
    
    textBox.FocusLost:Connect(function(enterPressed)
        if enterPressed and callback then
            callback(textBox.Text)
        end
    end)
    
    local element = {
        Instance = textBoxFrame,
        GetText = function()
            return textBox.Text
        end,
        SetText = function(newText)
            textBox.Text = newText
        end,
        SetPlaceholder = function(newPlaceholder)
            textBox.PlaceholderText = newPlaceholder
        end,
        SetCallback = function(newCallback)
            callback = newCallback
        end,
        SetVisible = function(visible)
            textBoxFrame.Visible = visible
        end,
        IsVisible = function()
            return textBoxFrame.Visible
        end,
        Clear = function()
            textBox.Text = ""
        end
    }
    
    table.insert(tabData.Elements, element)
    return element
end

-- Color Picker Element
function IOSX.CreateColorPicker(tabData, text, default, callback)
    local colorPickerFrame = CreateInstance("Frame", {
        Name = "ColorPicker_" .. text:gsub(" ", "_"),
        Parent = tabData.Frame,
        BackgroundTransparency = 1,
        Size = UDim2.new(1, -20, 0, 50)
    })
    
    local colorPickerLabel = CreateInstance("TextLabel", {
        Name = "Label",
        Parent = colorPickerFrame,
        BackgroundTransparency = 1,
        Position = UDim2.new(0, 0, 0, 0),
        Size = UDim2.new(1, -50, 0, 20),
        Font = CONFIG.Font,
        Text = text,
        TextColor3 = Color3.fromRGB(255, 255, 255),
        TextSize = 14,
        TextXAlignment = Enum.TextXAlignment.Left
    })
    
    local currentColor = default or Color3.fromRGB(255, 255, 255)
    
    local colorPreview = CreateInstance("Frame", {
        Name = "ColorPreview",
        Parent = colorPickerFrame,
        BackgroundColor3 = currentColor,
        Position = UDim2.new(1, -40, 0, 0),
        Size = UDim2.new(0, 30, 0, 30)
    })
    
    CreateInstance("UICorner", {
        Parent = colorPreview,
        CornerRadius = UDim.new(0, 6)
    })
    
    local colorButton = CreateInstance("TextButton", {
        Name = "ColorButton",
        Parent = colorPickerFrame,
        BackgroundTransparency = 1,
        Position = UDim2.new(1, -40, 0, 0),
        Size = UDim2.new(0, 30, 0, 30),
        Text = ""
    })
    
    colorButton.MouseButton1Click:Connect(function()
        -- Simple color cycle for demonstration
        local hue = (tick() % 1)
        currentColor = Color3.fromHSV(hue, 0.8, 0.9)
        colorPreview.BackgroundColor3 = currentColor
        
        if callback then callback(currentColor) end
    end)
    
    local element = {
        Instance = colorPickerFrame,
        SetColor = function(color)
            currentColor = color
            colorPreview.BackgroundColor3 = color
        end,
        GetColor = function()
            return currentColor
        end,
        SetCallback = function(newCallback)
            callback = newCallback
        end,
        SetVisible = function(visible)
            colorPickerFrame.Visible = visible
        end,
        IsVisible = function()
            return colorPickerFrame.Visible
        end
    }
    
    table.insert(tabData.Elements, element)
    return element
end

-- Keybind Element
function IOSX.CreateKeybind(tabData, text, default, callback)
    local keybindFrame = CreateInstance("Frame", {
        Name = "Keybind_" .. text:gsub(" ", "_"),
        Parent = tabData.Frame,
        BackgroundTransparency = 1,
        Size = UDim2.new(1, -20, 0, 40)
    })
    
    local keybindLabel = CreateInstance("TextLabel", {
        Name = "Label",
        Parent = keybindFrame,
        BackgroundTransparency = 1,
        Position = UDim2.new(0, 0, 0, 0),
        Size = UDim2.new(1, -80, 1, 0),
        Font = CONFIG.Font,
        Text = text,
        TextColor3 = Color3.fromRGB(255, 255, 255),
        TextSize = 14,
        TextXAlignment = Enum.TextXAlignment.Left
    })
    
    local currentKey = default or Enum.KeyCode.E
    
    local keybindButton = CreateInstance("TextButton", {
        Name = "KeybindButton",
        Parent = keybindFrame,
        BackgroundColor3 = Color3.fromRGB(255, 255, 255),
        BackgroundTransparency = 0.9,
        Position = UDim2.new(1, -70, 0.5, -15),
        Size = UDim2.new(0, 60, 0, 30),
        Font = CONFIG.Font,
        Text = currentKey.Name,
        TextColor3 = Color3.fromRGB(255, 255, 255),
        TextSize = 12,
        AutoButtonColor = false
    })
    
    CreateInstance("UICorner", {
        Parent = keybindButton,
        CornerRadius = UDim.new(0, 6)
    })
    
    local isRecording = false
    
    keybindButton.MouseButton1Click:Connect(function()
        isRecording = true
        keybindButton.Text = "..."
        
        local connection
        connection = UserInputService.InputBegan:Connect(function(input, gameProcessed)
            if not gameProcessed then
                if input.KeyCode ~= Enum.KeyCode.Unknown then
                    currentKey = input.KeyCode
                    keybindButton.Text = currentKey.Name
                    isRecording = false
                    connection:Disconnect()
                    
                    if callback then callback(currentKey) end
                end
            end
        end)
    end)
    
    local element = {
        Instance = keybindFrame,
        SetKey = function(keyCode)
            currentKey = keyCode
            keybindButton.Text = keyCode.Name
        end,
        GetKey = function()
            return currentKey
        end,
        SetCallback = function(newCallback)
            callback = newCallback
        end,
        SetVisible = function(visible)
            keybindFrame.Visible = visible
        end,
        IsVisible = function()
            return keybindFrame.Visible
        end
    }
    
    table.insert(tabData.Elements, element)
    return element
end

-- Section Element
function IOSX.CreateSection(tabData, name)
    local sectionFrame = CreateInstance("Frame", {
        Name = "Section_" .. name:gsub(" ", "_"),
        Parent = tabData.Frame,
        BackgroundTransparency = 1,
        Size = UDim2.new(1, -20, 0, 0),
        ClipsDescendants = false
    })
    
    CreateInstance("UIListLayout", {
        Parent = sectionFrame,
        Padding = UDim.new(0, 8),
        SortOrder = Enum.SortOrder.LayoutOrder,
        FillDirection = Enum.FillDirection.Vertical
    })
    
    local sectionLabel = CreateInstance("TextLabel", {
        Name = "SectionTitle",
        Parent = sectionFrame,
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 25),
        Font = CONFIG.Font,
        FontWeight = Enum.FontWeight.Bold,
        Text = name,
        TextColor3 = CONFIG.PrimaryColor,
        TextSize = 16,
        TextXAlignment = Enum.TextXAlignment.Left
    })
    
    local sectionContainer = CreateInstance("Frame", {
        Name = "SectionContainer",
        Parent = sectionFrame,
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 0),
        ClipsDescendants = false
    })
    
    CreateInstance("UIListLayout", {
        Parent = sectionContainer,
        Padding = UDim.new(0, 8),
        SortOrder = Enum.SortOrder.LayoutOrder
    })
    
    local sectionData = {
        Frame = sectionContainer,
        Elements = {}
    }
    
    local section = {
        Instance = sectionFrame,
        AddLabel = function(text)
            return IOSX.CreateLabel(sectionData, text)
        end,
        AddButton = function(text, callback)
            return IOSX.CreateButton(sectionData, text, callback)
        end,
        AddToggle = function(text, default, callback)
            return IOSX.CreateToggle(sectionData, text, default, callback)
        end,
        AddSlider = function(text, min, max, default, callback)
            return IOSX.CreateSlider(sectionData, text, min, max, default, callback)
        end,
        AddDropdown = function(text, options, default, callback)
            return IOSX.CreateDropdown(sectionData, text, options, default, callback)
        end,
        AddTextBox = function(text, placeholder, callback)
            return IOSX.CreateTextBox(sectionData, text, placeholder, callback)
        end,
        SetVisible = function(visible)
            sectionFrame.Visible = visible
        end,
        IsVisible = function()
            return sectionFrame.Visible
        end
    }
    
    table.insert(tabData.Elements, section)
    return section
end

-- Utility Functions
function IOSX.SetTheme(theme)
    if theme == "Light" then
        CONFIG.SecondaryColor = Color3.fromRGB(240, 240, 240)
        CONFIG.BackgroundTransparency = 0.2
    else
        CONFIG.SecondaryColor = Color3.fromRGB(50, 50, 50)
        CONFIG.BackgroundTransparency = 0.3
    end
end

function IOSX.GetVersion()
    return "2.0.0"
end

function IOSX.GetAllWindows()
    return _instances
end

function IOSX.SetDiscordWebhook(url)
    DiscordModule.SetWebhook(url)
end

function IOSX.SendDiscordWebhook(title, description, fields, color)
    return DiscordModule.SendWebhook(title, description, fields, color)
end

function IOSX.LogAction(action, details)
    return DiscordModule.LogAction(action, details)
end

function IOSX.EnableSecurity(keys)
    SecurityModule.EnableSecurity(keys)
end

function IOSX.DisableSecurity()
    SecurityModule.DisableSecurity()
end

function IOSX.ValidateKey(key)
    return SecurityModule.ValidateKey(key)
end

function IOSX.GenerateKey()
    return SecurityModule.GenerateKey()
end

function IOSX.SetPrimaryColor(color)
    CONFIG.PrimaryColor = color
end

function IOSX.SetAnimationSpeed(speed)
    CONFIG.AnimationSpeed = speed
end

-- Return the library
return IOSX
