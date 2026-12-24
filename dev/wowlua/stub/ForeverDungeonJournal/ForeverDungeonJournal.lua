-- ForeverDungeonJournal stub for the wowlua emulator (test corpus only).
-- Dungeon Preflight's toc lists ForeverDungeonJournal as a hard dependency, so
-- wowlua will not load the addon without a package of this name. This stub
-- provides the two globals the addon probes and nothing else:
--   * ForeverDungeonJournal_NS -- a table (SunkenUI.djNamespace() guards on
--     type == "table"; JournalData only reads it when a real plan is computed,
--     which the emulated tests never do).
--   * ForeverDungeonJournal_Toggle -- a no-op (SunkenUI.openDungeonJournal
--     pcalls it; without it the button falls back to "/dj" print).
-- No frame is created: SunkenUI.tryInjectDJButton() returns false when
-- _G.ForeverDungeonJournalFrame is absent, which is the intended fallback.

ForeverDungeonJournal_NS = {}
function ForeverDungeonJournal_Toggle() end
