-- RmAlphabeticalHusbandries.lua
-- Purpose: Sorts husbandries alphabetically in the Animals menu
-- Author: Ritter

RmAlphabeticalHusbandries = {}
local RmAlphabeticalHusbandries_mt = Class(RmAlphabeticalHusbandries)

local Log = RmLogging.getLogger("AlphabeticalHusbandries")

function RmAlphabeticalHusbandries.new(customMt)
    local self = setmetatable({}, customMt or RmAlphabeticalHusbandries_mt)
    return self
end

-- =============================================================================
-- CORE LOGIC
-- =============================================================================

--- Sort comparator for husbandry objects - alphabetical by name (case-insensitive)
---@param a table|nil Husbandry object with getName() method
---@param b table|nil Husbandry object with getName() method
---@return boolean true if a should come before b
function RmAlphabeticalHusbandries.alphabeticalSortHusbandries(a, b)
    local nameA = ""
    local nameB = ""

    if a ~= nil and a.getName ~= nil then
        nameA = a:getName() or ""
    end

    if b ~= nil and b.getName ~= nil then
        nameB = b:getName() or ""
    end

    return string.upper(nameA) < string.upper(nameB)
end

-- =============================================================================
-- FILTERING
-- =============================================================================

--- Filter out empty husbandries from a sorted list
--- Only hides husbandries that have getNumOfAnimals AND it returns 0.
--- Husbandries without the method are kept visible (never hide unknowns).
---@param sortedList table Array of husbandry objects
---@return table Filtered array (or original if setting is off)
function RmAlphabeticalHusbandries.filterEmptyHusbandries(sortedList)
    if not RmSettings.isHideEmptyEnabled() then
        return sortedList
    end

    local filtered = {}
    local hiddenCount = 0

    for _, husbandry in ipairs(sortedList) do
        if husbandry ~= nil and husbandry.getNumOfAnimals ~= nil then
            local numAnimals = husbandry:getNumOfAnimals()
            if numAnimals == 0 then
                hiddenCount = hiddenCount + 1
                Log:trace("Hiding empty husbandry: %s", husbandry.getName and husbandry:getName() or "unknown")
            else
                -- Has animals, or nil return (treat unknown count as non-empty)
                table.insert(filtered, husbandry)
            end
        else
            -- Unknown type or missing method -- keep visible
            table.insert(filtered, husbandry)
        end
    end

    if hiddenCount > 0 then
        Log:debug("Filtered %d empty husbandries, showing %d", hiddenCount, #filtered)
    end

    return filtered
end

-- =============================================================================
-- SELECTOR RESYNC
-- =============================================================================

--- Re-sync the subcategory selector, selection, and dot indicators to the
--- sorted and filtered husbandry array.
--- Runs as the appended tail of updateHusbandries on every rebuild path, and is
--- idempotent: a second run lands in the same final state (plus one more raise).
---@param frame table|nil InGameMenuAnimalsFrame instance
function RmAlphabeticalHusbandries.resyncSelector(frame)
    Log:trace(">>> resyncSelector")

    if frame == nil or type(frame.sortedHusbandries) ~= "table" then
        Log:trace("resyncSelector: no husbandry array, nothing to sync")
        return
    end

    -- Selection is restored by husbandry OBJECT identity, never by name:
    -- duplicate barn names are plausible.
    local anchor = frame.selectedHusbandry

    table.sort(frame.sortedHusbandries, RmAlphabeticalHusbandries.alphabeticalSortHusbandries)
    frame.sortedHusbandries = RmAlphabeticalHusbandries.filterEmptyHusbandries(frame.sortedHusbandries)
    local husbandries = frame.sortedHusbandries
    Log:debug("resyncSelector: %d husbandries after sort and filter", #husbandries)

    local selector = frame.subCategorySelector
    if selector ~= nil then
        local texts = {}
        for _, husbandry in ipairs(husbandries) do
            -- Every entry keeps its slot: a missing or nil name becomes an
            -- empty-string label so the texts stay index-aligned with the array.
            local name = ""
            if husbandry ~= nil and husbandry.getName ~= nil then
                name = husbandry:getName() or ""
            end
            table.insert(texts, name)
        end
        selector:setTexts(texts)

        local restoredIndex = nil
        if anchor ~= nil then
            for index, husbandry in ipairs(husbandries) do
                if husbandry == anchor then
                    restoredIndex = index
                    break
                end
            end
        end
        if restoredIndex ~= nil then
            Log:trace("resyncSelector: restored selection by identity at index %d", restoredIndex)
        else
            restoredIndex = math.max(math.min(selector:getState(), math.max(#husbandries, 1)), 1)
            Log:trace("resyncSelector: no identity match, clamped state to %d", restoredIndex)
        end

        -- The forced re-raise is the heal, and it is UNCONDITIONAL: even on an
        -- empty array the state floors to 1 and the raised callback reloads the
        -- list against the final array, which hides the details pane.
        selector:setState(restoredIndex, true)
    else
        Log:warning("subCategorySelector not found in InGameMenuAnimalsFrame")
    end

    local dotBox = frame.subCategoryDotBox
    local dotTemplate = frame.subCategoryDotTemplate
    if dotBox == nil then
        Log:warning("subCategoryDotBox not found in InGameMenuAnimalsFrame")
    elseif dotTemplate == nil then
        Log:warning("subCategoryDotTemplate not found in InGameMenuAnimalsFrame")
    else
        -- Reverse numeric loop: delete() removes the element from its parent's
        -- array itself, so forward iteration would skip the shifted neighbors.
        for i = #dotBox.elements, 1, -1 do
            dotBox.elements[i]:delete()
        end
        for index in ipairs(husbandries) do
            local dot = dotTemplate:clone(dotBox)
            dot.getIsSelected = function()
                local currentSelector = frame.subCategorySelector
                return currentSelector ~= nil and currentSelector:getState() == index
            end
        end
        dotBox:invalidateLayout()
        dotBox:setVisible(1 < #husbandries)
        Log:debug("resyncSelector: rebuilt %d dot indicators", #husbandries)
    end
end

-- =============================================================================
-- HOOKS
-- =============================================================================

--- Install the resync hook on the given frame class, exactly once per process.
--- Parameterized on the class (never hard-wired to the global) so tests can
--- drive the structural-absence branches without touching root globals.
---@param frameClass table|nil InGameMenuAnimalsFrame class table
function RmAlphabeticalHusbandries.installHooks(frameClass)
    Log:trace(">>> installHooks")

    if frameClass == nil then
        Log:warning("InGameMenuAnimalsFrame not found")
        return
    end

    if frameClass.updateHusbandries == nil then
        Log:warning("InGameMenuAnimalsFrame.updateHusbandries not found, cannot install resync hook")
        return
    end

    if frameClass.rmAhResyncInstalled then
        Log:trace("installHooks: resync hook already installed, skipping")
        return
    end

    -- The sentinel lives on the frame class table because that table has process
    -- lifetime; a module-level flag would reset whenever this file is re-sourced.
    frameClass.rmAhResyncInstalled = true
    frameClass.updateHusbandries = Utils.appendedFunction(frameClass.updateHusbandries, function(frame)
        -- Dispatch through the rmAhResync slot resolved at CALL time, so after a
        -- re-source the single installed wrapper runs the current module code.
        local resync = frameClass.rmAhResync
        if resync ~= nil then
            resync(frame)
        end
        local count = 0
        if frame ~= nil and type(frame.sortedHusbandries) == "table" then
            count = #frame.sortedHusbandries
        end
        Log:debug("Sorted and filtered husbandries in updateHusbandries, showing %d", count)
    end)

    Log:info("Successfully hooked InGameMenuAnimalsFrame sorting")
end

--- Mission-start entry point: delegates hook installation to the install seam.
function RmAlphabeticalHusbandries.missionStarted()
    Log:trace(">>> missionStarted")
    -- LOAD-BEARING log line: an external log oracle anchors on this exact text.
    -- Never reword it.
    Log:info("Mission started, hooking into husbandry sorting functions")

    RmAlphabeticalHusbandries.installHooks(InGameMenuAnimalsFrame)
end

-- =============================================================================
-- SOURCE-TIME INSTALLATION
-- =============================================================================

-- Indirection slot on the frame class: the installed wrapper resolves this field
-- at call time, so sourcing this file (again) re-points dispatch to the current
-- module environment without ever re-wrapping the method chain.
if InGameMenuAnimalsFrame ~= nil then
    InGameMenuAnimalsFrame.rmAhResync = function(frame)
        RmAlphabeticalHusbandries.resyncSelector(frame)
    end
end

-- Oneshot: repeated mission starts in one process cannot re-run the install;
-- a re-source re-arms the subscription.
g_messageCenter:subscribeOneshot(MessageType.CURRENT_MISSION_START, RmAlphabeticalHusbandries.missionStarted)
