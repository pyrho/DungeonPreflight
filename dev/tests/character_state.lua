-- Captures current quest and character state, not inferred defaults.
local ns = {}
assert(loadfile('DungeonPreflight/CharacterState.lua'))('DungeonPreflight', ns)
UnitLevel = function() return 50 end
UnitFactionGroup = function() return 'Alliance' end
UnitClass = function() return 'Hunter', 'HUNTER', 3 end
local done = {[2]=true}
local active = {{questID=1,isComplete=false}, {questID=3,isComplete=true}}
C_QuestLog = {
    GetNumQuestLogEntries=function() return #active end,
    GetInfo=function(i) return active[i] end,
    IsQuestFlaggedCompleted=function(id) return done[id] or false end,
}
local snapshot = { quests={ [1]={id=1},[2]={id=2},[3]={id=3},[4]={id=4} } }
local state, err = ns.CharacterState.Read(snapshot)
assert(state, err)
assert(state.level == 50 and state.faction == 'Alliance' and state.class == 'HUNTER')
assert(state.quest[1] == 'active' and state.quest[2] == 'done' and state.quest[3] == 'complete' and state.quest[4] == 'available', 'quest status must preserve active, ready, done and untaken states')
print('ok   live character state distinguishes active, complete and turned-in')
C_QuestLog.IsQuestFlaggedCompleted = nil
local no, why = ns.CharacterState.Read(snapshot)
assert(not no and why, 'missing quest-completion API must fail closed')
print('ok   missing quest state fails closed')
C_QuestLog.IsQuestFlaggedCompleted = function() return false end
C_QuestLog.GetInfo = function() return nil end
local unreadable, unreadableWhy = ns.CharacterState.Read(snapshot)
assert(not unreadable and unreadableWhy, 'an unreadable log entry must not be treated as an untaken quest')
print('ok   unreadable log entries fail closed')
C_QuestLog.GetInfo = function(i) return active[i] end
C_QuestLog.IsQuestFlaggedCompleted = function() return false end
active[1].isComplete = nil
local incomplete = assert(ns.CharacterState.Read(snapshot))
assert(incomplete.quest[1] == 'active', 'a non-complete active quest must stay active')
print('ok   nil log completion remains active')
-- GetInfo.isComplete can stay false for a quest whose objectives are done;
-- C_QuestLog.IsComplete is the client's own ready-to-turn-in answer.
active = {{questID=1,isComplete=false}}
C_QuestLog.IsComplete = function(id) return id == 1 end
local readyByAPI = assert(ns.CharacterState.Read(snapshot))
assert(readyByAPI.quest[1] == 'complete', 'IsComplete=true marks an active quest ready to hand in')
C_QuestLog.IsComplete = function() return false end
local notReady = assert(ns.CharacterState.Read(snapshot))
assert(notReady.quest[1] == 'active', 'IsComplete=false keeps the quest active')
C_QuestLog.IsComplete = nil
local noAPI = assert(ns.CharacterState.Read(snapshot))
assert(noAPI.quest[1] == 'active', 'missing IsComplete falls back to GetInfo.isComplete')
print('ok   ready-to-turn-in reads C_QuestLog.IsComplete over GetInfo.isComplete')
active = {}
C_QuestLog.IsQuestFlaggedCompleted = function() return false end
snapshot.quests[5] = {id=5, repeatable=true}
local repeats = assert(ns.CharacterState.Read(snapshot))
assert(repeats.quest[5] ~= 'available', 'repeatable quest readiness cannot be inferred from historical completion')
print('ok   repeatable quest availability is not guessed')
snapshot.quests[5] = nil
C_QuestLog.IsQuestFlaggedCompleted = function() return false end
active = {{questID=1,isComplete=-1}}
local failed = assert(ns.CharacterState.Read(snapshot))
assert(failed.quest[1] == 'failed', 'a failed quest must not be presented as an unfinished objective')
print('ok   failed quest state remains distinct')
active={}
snapshot.quests[5]={id=5,assumed=true}
local unknownID=assert(ns.CharacterState.Read(snapshot))
assert(unknownID.quest[5]=='unknown', 'synthetic chain IDs must not be queried as ordinary quests')
print('ok   synthetic chain IDs remain unknown')
snapshot.quests[5]=nil
active={{questID=1,isComplete=false,isHidden=true},{questID=2,isComplete=true,isHeader=false}}
local hidden = assert(ns.CharacterState.Read(snapshot))
assert(hidden.quest[1]=='unknown', 'hidden log entries must not be interpreted as ordinary available or active quests')
print('ok   hidden log entries do not become false pickups')

active={{questID=1,isComplete=false}}
snapshot.quests[1].objectiveGoals={{itemID=301,count=3},{itemID=302,count=4}}
C_Item={GetItemCount=function(id) if id==301 then return 3 else return 1 end end}
local items=assert(ns.CharacterState.Read(snapshot))
assert(items.itemCounts and items.itemCounts[301]==3 and items.itemCounts[302]==1,
    'live state must read each objective item count')
C_Item.GetItemCount=function(id) if id==301 then return nil end return 1 end
local missing=assert(ns.CharacterState.Read(snapshot))
assert(missing.itemCounts[301]==nil, 'unreadable counts must remain unknown, not zero')
print('ok   objective item counts are read without guessing')

-- QUEST_DONE_BY alternatives are queried even when absent from the snapshot.
snapshot = { quests = { [8419] = { id = 8419, doneBy = { 8420 } } } }
local calls = {}
done = { [8420] = true }
active = {}
C_QuestLog = {
    GetNumQuestLogEntries = function() return #active end,
    GetInfo = function(i) return active[i] end,
    IsQuestFlaggedCompleted = function(id)
        calls[id] = (calls[id] or 0) + 1
        return done[id] or false
    end,
}
local absentAlt = assert(ns.CharacterState.Read(snapshot))
assert(absentAlt.quest[8419] == 'done',
    'a completed alternative absent from the snapshot must still satisfy QUEST_DONE_BY')
assert(calls[8420] == 1, 'an absent doneBy alternative must actually be queried')
assert(absentAlt.doneBy[8419] == 8420, 'the doneBy provenance must be exposed')
assert(snapshot.quests[8419].doneBy[1] == 8420, 'reading must not mutate doneBy metadata')
print('ok   absent QUEST_DONE_BY alternatives are queried and satisfy the quest')

-- QUEST_DONE_BY_LOG is not completion: an alternative in the log only skips.
snapshot = { quests = { [9003] = { id = 9003, doneByLog = { 9004 } },
    [9004] = { id = 9004 } } }
done = {}
active = { { questID = 9004, isComplete = false, isHeader = false } }
local loggedAlt = assert(ns.CharacterState.Read(snapshot))
assert(loggedAlt.quest[9003] == 'unknown' and loggedAlt.skipped[9003] == 9004,
    'an in-log alternative makes the breadcrumb unavailable, not completed')
assert(loggedAlt.quest[9004] == 'active', 'the in-log alternative keeps its own live state')
print('ok   QUEST_DONE_BY_LOG skips without claiming completion')

-- Exercise the actual CharacterState -> ChainPlanner boundary, not separate
-- handcrafted live-state fixtures.
assert(loadfile('DungeonPreflight/ChainPlanner.lua'))('DungeonPreflight', ns)
snapshot.quests[9003].name = 'Breadcrumb'
snapshot.quests[9003].faction = 'Both'
snapshot.quests[9003].optional = true
snapshot.quests[9003].take = {kind='outside', z=1, x=20, y=20, npc='Lead'}
snapshot.quests[9004].name = 'Follower'
snapshot.quests[9004].faction = 'Both'
snapshot.quests[9004].objective = {kind='outside', z=1, x=30, y=30, npc='Objective'}
snapshot.candidates = {9003, 9004}
local routed = assert(ns.ChainPlanner.Actions(snapshot, 'before', loggedAlt))
assert(#routed.skipped == 1 and routed.skipped[1].id == 9003,
    'CharacterState skipped breadcrumb must remain skipped in planner output')
for _, blocked in ipairs(routed.blocked) do
    assert(blocked.id ~= 9003, 'a known-skipped breadcrumb is not an unknown state blocker')
end
print('ok   skipped state survives the real character-to-planner boundary')

-- Item pseudo ids are never queried as quests.
snapshot = { quests = { [9101] = { id = 9101, pseudo = true } } }
active = {}
C_QuestLog = {
    GetNumQuestLogEntries = function() return 0 end,
    GetInfo = function() return nil end,
    IsQuestFlaggedCompleted = function() error('phantom item quest was queried') end,
}
local pseudo = assert(ns.CharacterState.Read(snapshot))
assert(pseudo.quest[9101] == 'unknown',
    'an item pseudo-id must remain unknown without touching the quest API')
print('ok   item pseudo ids never reach the quest-completion API')

-- ItemStep prerequisite counts are read for quests not yet taken.
snapshot = { quests = {
    [9201] = { id = 9201, pseudo = true, item = { id = 777, name = 'Token' } },
    [9202] = { id = 9202, preGroups = { { mode = 'item', id = 9201,
        item = { id = 777, name = 'Token' } } } },
} }
calls = {}
active = {}
C_QuestLog = {
    GetNumQuestLogEntries = function() return 0 end,
    GetInfo = function() return nil end,
    IsQuestFlaggedCompleted = function(id)
        calls[id] = (calls[id] or 0) + 1
        return false
    end,
}
C_Item = { GetItemCount = function(id)
    calls['item' .. id] = (calls['item' .. id] or 0) + 1
    return id == 777 and 2 or 0
end }
local preItem = assert(ns.CharacterState.Read(snapshot))
assert(preItem.itemCounts[777] == 2,
    'item-step prerequisite count must be read before the quest is taken')
assert(calls.item777 == 1, 'the item-step count must be queried exactly once')
assert(calls[9201] == nil, 'the item pseudo id must not be queried as a quest')
C_Item.GetItemCount = function() return nil end
local unreadableItem = assert(ns.CharacterState.Read(snapshot))
assert(unreadableItem.itemCounts[777] == nil,
    'an unreadable item-step count remains unknown, not zero')
print('ok   item-step prerequisite counts are read without guessing')
