--[[-------------------------------------------------------------------------
    [Reforger] Base (Framework)

    Unified system for advanced vehicle logic and damage simulation.
    Supports LVS / Simfphys / Gmod Glide. Open-source.

    Created by RareIridium77
    https://github.com/RareIridium77

-------------------------------------------------------------------------]]

--[[
    Banner of the Reforger windows: a sunset with smoke and silhouettes of vehicles, from the icon of Damage Reworked
    - Menu.PaintBanner(width, height, subtitle) paints the top of a window, call it from Paint
    - Menu.DragByBanner(frame, height) lets the player move the window by the whole banner
    - Pictures: materials/reforger/menu/. A client without them sees only the sky and the text
]]

local Menu = Reforger.Menu

local TITLE = "REFORGER"
local HEIGHT = 122 -- sizes of the pictures are for a banner of this height
local STRIP = 2 -- pixels of one color of the sky
local GROUND = 3
local CORNERS = { 3, 1 } -- how much shorter the first strips are, the window has round corners
local SMALL = 80 -- lower banners get a smaller title

-- Distances from the side and from the top or the bottom, then the height.
local PICTURES = {
    { name = "smoke", left = 30, top = -6, tall = 76 },
    { name = "smoke2", right = 112, top = 4, tall = 62 },
    { name = "tank", left = 26, bottom = 0, tall = 56 },
    { name = "tank2", right = 26, bottom = 0, tall = 56 },
}

for _, picture in ipairs(PICTURES) do
    picture.material = Material("reforger/menu/" .. picture.name .. ".png", "smooth")
end

local function PaintSky(width, height)
    local C = Menu.Style.Colors
    local top, bottom = C.skyTop, C.skyBottom

    for y = 0, height - 1, STRIP do
        local part = y / height
        local inset = CORNERS[y / STRIP + 1] or 0

        surface.SetDrawColor(Lerp(part, top.r, bottom.r), Lerp(part, top.g, bottom.g), Lerp(part, top.b, bottom.b), 255)
        surface.DrawRect(inset, y, width - inset * 2, math.min(STRIP, height - y))
    end
end

-- Pictures that would be under the title are left out, titleWidth is its width.
local function PaintPicture(picture, width, height, scale, titleWidth)
    local material = picture.material
    if material:IsError() then return end

    local tall = picture.tall * scale
    local wide = tall * material:Width() / material:Height()
    local x = picture.left and picture.left * scale or width - picture.right * scale - wide
    if x < (width + titleWidth) / 2 and x + wide > (width - titleWidth) / 2 then return end

    local y = picture.top and picture.top * scale or height - picture.bottom * scale - tall

    surface.SetMaterial(material)
    surface.DrawTexturedRect(x, y, wide, tall)
end

function Menu.PaintBanner(width, height, subtitle)
    local C = Menu.Style.Colors
    local sky = height - GROUND

    local font = height < SMALL and "Reforger.Menu.Title" or "Reforger.Menu.Banner"

    surface.SetFont(font)
    local titleWidth = surface.GetTextSize(TITLE)

    PaintSky(width, sky)

    surface.SetDrawColor(255, 255, 255, 255)
    for _, picture in ipairs(PICTURES) do PaintPicture(picture, width, sky, height / HEIGHT, titleWidth) end

    surface.SetDrawColor(C.ground)
    surface.DrawRect(0, sky, width, GROUND)

    if not subtitle then
        draw.SimpleText(TITLE, font, width / 2, sky / 2, C.text, TEXT_ALIGN_CENTER, TEXT_ALIGN_CENTER)
        return
    end

    draw.SimpleText(TITLE, font, width / 2, sky / 2 + 6, C.text, TEXT_ALIGN_CENTER, TEXT_ALIGN_BOTTOM)
    draw.SimpleText(subtitle, "Reforger.Menu.Header", width / 2, sky / 2 + 4, C.text, TEXT_ALIGN_CENTER, TEXT_ALIGN_TOP)
end

-- DFrame alone can be moved only by its first 24 pixels.
function Menu.DragByBanner(frame, height)
    local onPressed = frame.OnMousePressed

    frame.OnMousePressed = function(self, code)
        local _, y = self:CursorPos()
        if y >= height then return onPressed(self, code) end

        self.Dragging = { gui.MouseX() - self.x, gui.MouseY() - self.y }
        self:MouseCapture(true)
    end
end
