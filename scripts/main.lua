-- main.lua
-- Purpose: Mod loader - sources scripts in order, registers lifecycle hooks
-- Author: Ritter

local modDirectory = g_currentModDirectory

-- =============================================================================
-- SOURCE SCRIPTS
-- =============================================================================

source(modDirectory .. "scripts/rmlib/RmLogging.lua")
local Log = RmLogging.getLogger("AlphabeticalHusbandries")

source(modDirectory .. "scripts/rmlib/RmVersion.lua")
local Ver = RmVersion.forMod(g_currentModName, Log)
Log:info("Build: %s", Ver:describe())
-- DEBUG unless this is a released stable version (>= 1.0.0.0 with no -dev suffix).
Ver:applyBuildLogLevel()
-- Log:setLevel(RmLogging.LOG_LEVEL.DEBUG) -- Manual override of log level

source(modDirectory .. "scripts/RmSettings.lua")
source(modDirectory .. "scripts/RmAlphabeticalHusbandries.lua")

-- =============================================================================
-- TESTING (conditional - tests excluded from release builds)
-- =============================================================================

local testRunnerPath = modDirectory .. "scripts/tests/RmTestRunner.lua"
if fileExists(testRunnerPath) then
    source(testRunnerPath)
end

-- =============================================================================
-- LIFECYCLE
-- =============================================================================

addModEventListener(RmAlphabeticalHusbandries)
