# Dungeon Preflight — handoff (was Quest Route until 0.8.61-dev)

> **0.8.96-dev — 2026-12-28: fixed item-objective quests being blocked as unknown gates (`requiredItem`).**
> - Player reported Razorfen Downs not routing **The Coldbringer's Eye** (Alliance #96773, Archmage Lan'dalock, Alterac Mountains 15.4, 73.8; Horde copy #97196, Sutara Plainstalker, Mulgore 34.4, 22.8). Offline against real DungeonJournal 4.0.3 (`~/.hermes/profiles/van-cleef/cache/scratch/dj403/`) the quest read fine (`take`/`hand` outside at 1416 15.4,73.8) but `ChainPlanner.Actions` returned it as `blocked / gate_unknown / pickup blocked: requirements unverified (requiredItem)`.
> - Root cause: `JournalData.lua` treated the singular `requiredItem` field as an unverified qualification gate. In DungeonJournal data that field is the **"Required Items" display — the collect-for-the-objective item** (`{ 276916, "The Coldbringer's Eye", 1, 1, "From Amnennar the Coldbringer, the last boss of Razorfen Downs" }`, same shape for Zum'rah's Head, Blackmaw Pouches, etc.), never an accept-the-quest prerequisite. `ChainPlanner.gateOf` checks `gateUnknown` before level/faction, so the quest could never become a stop. The plural `requiredItems` (chain detail steps) was already exempt and has a test; singular was only ever added to the gate list by mistake.
> - Change: dropped `"requiredItem"` from the unknown-gate key list in `DungeonPreflight/JournalData.lua` (one line). New regression checks in `dev/tests/journal_data.lua` assert neither a quest-level nor a detail-level singular `requiredItem` sets `gateUnknown` (extended the existing `requiredItems` block; verified RED against the unfixed adapter, then GREEN).
> - Scope measured offline (real DJ 4.0.3, all 38 dungeons, 956 quests): **61 quests across 17 dungeons** were blocked solely by this rule (RFD 96773/97196, Zul'Farrak 96770/96775 + classics 2768/2770/2846/2865/2991/3042, Krol'dok, Alcaz, Blackmaw Hold, Shaper's Terrace, The Drowned City, Uldaman, SM Library, SFK 1013, Gnomeregan 2841, BRD 4024, Dire Maul, Blackfathom 6921, Dalaran, Maraudon 93404, Stratholme 5122). All 61 carry a structured take (outside/item/inside) — none unknown — so unblocking cannot invent a stop. After the fix, a level-45 Alliance character's Razorfen Downs before-plan gains stop 3 = Archmage Lan'dalock, the Horde copy reports `faction_mismatch`, and the after-plan routes the turn-in back to Lan'dalock.
> - Gate (`bash dev/tools/release.sh`): 23 Lua suites green (`journal_data` 142 checks, `chain_planner` 220), `luac5.1 -p` clean, shell texture check OK, `foreverrules: OK`, wowlua PASS=23 FAIL=0 SKIPPED=10 (no client CASC on gateway). Offline/emulator results only.
> - Candidate zip: `DungeonPreflight-0.8.96-dev.zip`, 1009158 bytes, SHA-256 `3021872e7a24e6c8ac29abe398ee702b607106f67dbf69f55fc18aa7ee39e7a1`. Committed on `master` as `63468c4` and pushed; tag `v0.8.96-dev` pushed and the GitHub Actions run 52397694893 finished green (all 8 build/release steps, including "Upload to CurseForge", concluded `success`). GitHub Release asset matches the local zip (same size and SHA-256); CurseForge file "Dungeon Preflight 0.8.96-dev" (beta, 1.60.1) appears in the project's Files tab as **Under Review** (normal moderation queue, as with earlier -dev builds). No Windows install write. Public gallery verified at 5 images with the refreshed captions (main panel, movable HUD, compact HUD, both empty states) — screenshots done.
> - **Player probe owed:** install with a backup, `/reload`, confirm title/`/dp probe` addon reads `0.8.96-dev`; select Razorfen Downs in the journal and press `Plan pickups` on the level-40 Alliance hunter (the earlier probe was taken with no dungeon selected, so its `DungeonJournal=` line printed the "No dungeon selected" guidance and still does not show your DJ version — `/dp probe` **after** selecting the dungeon will print `DungeonJournal=4.0.x candidates=…`). Expect Archmage Lan'dalock (Alterac Mountains 15.4, 73.8) among the pickup stops and no "requirements unverified" note on The Coldbringer's Eye; also check a Zul'Farrak Lan'dalock quest if you have one. Paste `/dp probe` and BugSack.

> **2026-12-28 (session close): 0.8.91–0.8.95-dev merged to master and released; CurseForge project icon, gallery and description brought up to date. No code change this entry — publishing/marketing only.**
> - `feat/ui-refresh-proposal` fast-forward merged into `master` (gate re-run clean in the merged tree) and pushed. Tags `v0.8.94-dev` and `v0.8.95-dev` both released: GitHub Actions ran the full 23-suite gate inside CI too (not just locally), published the GitHub Release, and the CurseForge "Upload to CurseForge" step reported `success` for both — confirmed via the Actions jobs API, not just a local zip match.
> - CurseForge project icon (**#1898590**) was clipped on the 64×64 avatar thumbnail (gold mark touched the raw canvas edge with no margin) — fixed with a padded CurseForge-only copy (General tab → Upload image), never touching the in-game `Media/Logo.tga`. Verified against the live CDN thumbnail URL, not the General tab's own preview (which doesn't reveal the crop).
> - Gallery replaced the three original screenshots and my own first-round HTML-mockup renders with **real client-texture goldens** pulled straight from `dev/wowlua/tests/__screenshots__/*/screenshot_-*.png` (PC-blessed, real game textures) instead of `docs/ui-refresh/` CSS mockups — truer picture of the live addon. The full-panel golden had leaked test-harness chrome (mock Player unit frame, a debug "Issue Reporter" button, solid-black canvas below the real UI) and needed a crop (1170×947 → 1170×690) before upload; the two empty-state goldens and the HUD golden were already clean. Skipped the map-only mode per player instruction ("the minimized (map-only) frame has been removed, so don't add it again") — read as a screenshots-only instruction since the code (`U.state.minimized` throughout `SunkenUI.lua`) is unchanged; flagged to the player in case they meant removing the feature itself, no answer yet.
> - Added a "Quick start" section to the main Description with a screenshot of the DungeonJournal entry tile + first-time tutorial bubble (`screenshot_-DJ-entry-tile-_-tutorial-bubble-dj-entry-tile.png`, also a real PC-blessed golden). The CurseForge description editor's `type` action replaces the WHOLE field and is prone to mid-stream truncation from shared-browser bridge flakiness regardless of text length (a ~9000-char reconstruction and later even a ~300-char insert both got cut short on different attempts) — recovered cleanly via `Undo` every time (never `Discard changes`, which Conduit gates behind a confirmation card), verified empty via `read` before touching it again. After three truncated attempts, typing a short "Quick start" block at the document start (where `type`/Insert-image both default) finally landed; the player pasted the DJ-screenshot line themselves when automation kept dropping, which is now the documented fallback for this field in `references/curseforge-publishing.md`.
> - **Known loose end:** the live gallery shows 5 images, not 4 — one leftover first-round mockup HUD caption ("The movable HUD showing the current step, ETA and inline map.") survived the player's cleanup alongside the 4 new real-texture ones. Cosmetic duplicate, not blocking; delete it next time the Media tab is open.
> - `work_propose`/`id` consistently returned `no_such_proposal` for P16/P17/P18 across this whole session even though the conversation's own Needs-you list showed them as open — recorded the player's answers in prose instead each time. Not something fixed from here; flag it if it keeps happening.
> - Nothing in `DungeonPreflight/` or `dev/` changed in this entry — zip stays `DungeonPreflight-0.8.95-dev.zip` (SHA-256 `8f8d710ef0d545d4a7a27afe78626bbaaa2746497a48286a822c149395452cf1`, 1,009,162 bytes), already the one handed to the player.

> **0.8.94-dev — 2026-12-28: fixed "Auto-replan stopped: ownership lost: another journey replaced ours" false-positive on 0.8.93-dev, player-reported on build 71619, found by static analysis (no live repro available — player had completed all quests).**
> - Player probe on 0.8.93-dev confirmed P13 (`watch=false` after reload, no auto-dispatch) and P14 (old saved data gone, no crash) both hold, BugSack clean, but reported: advancing/accepting a quest while a journey was running sometimes cancelled it with the exact chat line `Auto-replan stopped: ownership lost: another journey replaced ours`.
> - Root cause (confirmed by a new failing-then-passing test, not by live repro): `Nav.lua`'s `advancePathlab()`, when advancing to the *next* (non-final) stop after an arrival or quest acceptance, collapsed **every** `sendGoal` failure reason into either `"replaced"` (if `why=="ownership"`) or `"arrived"` (anything else) — so an unreadable PathLab read, an empty observed goal, or our own owner tag on an id we don't recognise were all reported identically to a confirmed foreign takeover, and other real errors were mislabeled as a silent success. `policyAllowed`'s `"replan"` branch never distinguished "we definitively observed a different owner" from "we simply lost track of our own state."
> - Fix: `policyAllowed` now returns a specific `"foreign"` reason only when a *confirmed different, non-nil* owner is observed; every other advance failure (unreadable, empty, ownerless, or a same-owner id mismatch) is `"lost"`. `advancePathlab` only labels the journey `"replaced"` for `"foreign"`; everything else is `"lost"`, which `AutoReplan.lua` now reports as "lost track of its own goal; start Dungeon Preflight again to resume" instead of accusing a hijack — and no longer lets `AutoReplan.CanSend()` treat a real failure as a safe-to-resume `"arrived"` state.
> - New regression coverage in `dev/tests/pathlab_nav.lua`: an unreadable second PathLab read, an empty observed goal, and an ownerless goal during an automatic advance all assert `"lost"` (not `"replaced"`); a confirmed different owner still correctly asserts `"replaced"`. Verified RED against the pre-fix code (reverted the one-line fix, confirmed the new test fails with the old mislabeling, then restored it) before shipping.
> - Gate: all 23 Lua suites green, `luac5.1 -p` clean, `foreverrules.sh` OK, `dev/wowlua/run.sh` PASS=23 FAIL=0 SKIPPED=10 (expected texture skips, no client CASC on this gateway).
> - Candidate zip: `DungeonPreflight-0.8.94-dev.zip`, 1009131 bytes, SHA-256 `77a19a65cdb25f5207a2aa4dc36fac786e1cf65abfec63299aaeb3cafe6029a4`; integrity and file count (44 files) verified. Uncommitted on `feat/ui-refresh-proposal`, worktree `/home/pyrho/projects/questroute-wt-uirefresh`. No git commit/push, no Windows install write.
> - **Honest caveat:** the exact real-world trigger for a transient/ambiguous PathLab read during an automatic advance is unconfirmed — the player could no longer reproduce it (all quests completed), so this fix is grounded in static analysis and a constructed test, not a live repro. It demonstrably corrects a real mislabeling bug either way (confirmed by the RED/GREEN check above), but player confirmation that the hijack message no longer appears during normal play is still owed next time this comes up naturally.

> **0.8.93-dev — 2026-12-28: preview-only redesign (P13/P14) + stutter fix finalized after a 9-round review chain; test candidate, no in-game verification yet.**
> - Two player decisions this redesign implements: **P13** — automatic journey auto-resume after `/reload`/relog is removed entirely; a restored plan now always shows as a safe preview, and the player presses `Go pickups` once to resume travel. **P14** — the old per-character saved-journey data is never read, displayed or touched: the preview store moved to a brand-new SavedVariables key (`previewsByCharacterV2`, was `savedStatesByCharacter`) that no earlier build ever wrote, so anything from before this redesign is left byte-for-byte untouched rather than imported or silently overwritten.
> - Root cause behind the redesign: the old single-slot `DungeonPreflightDB.savedState` design lost data across character logins/relogs and could enter an unbounded ~200s retry loop; four independent review rounds each found new ownership/identity/storage races before the player approved dropping automatic resume in favor of this fail-closed, preview-only design.
> - Stutter fix (separate workstream, player-confirmed via DP-on/DP-off A/B test): `Sunken.WithReadPass`/`Sunken.InvalidateReadCache` memoizes `JournalData.Read` + `QuestieSupplement.Apply` for one synchronous call stack so a quest event does not pay the ~91 ms `JournalData.Read` cost twice; new `dev/tests/quest_event_freshness.lua` (38 checks) covers missing/partial QuestieDB, transient getter errors and same-pass correctness.
> - **Two real defects found by the final independent review, fixed directly:** (1) the version check on reading one's own saved slot accepted `v == nil`, so a record from any earlier in-session build could be displayed or overwritten depending on its shape — tightened to strict version equality, and the key rename above makes this moot for any existing data. (2) `Cancel()` could re-hydrate a just-cleared plan from storage in an identity-timing race — fixed by resolving the session before clearing, not after. A third, unrelated vacuous test assertion (`check(... or true, "info")`) was replaced with two real assertions; in the process, an older "identity flip + cancel" test turned out to only pass by an accidental content round-trip, not because it proved the claimed safety property — rewritten to assert what actually matters (Cancel never imports another character's plan).
> - Gate on this tree: all **23** Lua suites (`preview_store` 131 checks, `quest_event_freshness` 38 checks), `luac5.1 -p` clean on every addon/test file, `foreverrules.sh` OK, shell texture check OK, `dev/wowlua/run.sh` **PASS=23 FAIL=0 SKIPPED=10** (10 expected screenshot skips — no client CASC textures on this gateway). `preview_store.lua` and `quest_event_freshness.lua` are wired into both `dev/tools/release.sh` and `.github/workflows/release.yml`.
> - Candidate zip: `DungeonPreflight-0.8.93-dev.zip`, 1008787 bytes, SHA-256 `e2519fff6739234ac440cfa55a29d1820341856a7f6ba8b0340ba77de9eca273`; archive integrity (`unzip -t`), single top-level `DungeonPreflight/` folder and file count (44 files) verified. Uncommitted on `feat/ui-refresh-proposal`, worktree `/home/pyrho/projects/questroute-wt-uirefresh`. No git commit/push, no Windows install write.
> - **Player probe owed (this is offline/emulator-only so far — nothing here has run in the real client):** install manually with a backup, `/reload`, confirm title/`/dp probe` build reads `0.8.93-dev`. Then specifically for this redesign: `/run local A=DungeonPreflight.AutoReplan; print("watch",A and A.IsWatching())` right after login/`/reload` must print `false` (no automatic dispatch); plan a dungeon, press `Plan pickups`, `/reload`, confirm the panel shows a preview (not already travelling) and press `Go pickups` once to resume; if you have an OLD saved plan from before this build, confirm it is simply gone/ignored (not shown, not crashed) rather than silently overwritten — paste `/dp probe` either way. Also sanity-check the original pickup-acceptance gate still holds (a stop only advances on accepting its quest, not on mere arrival) and that quest-kill stutter is gone or clearly reduced. BugSack after all of the above.

> **0.8.92-dev — 2026-12-27: UI fixes, test candidate; live and texture-backed visual checks owed.**
> - Uncommitted on `feat/ui-refresh-proposal` at `1a37b8e`: bounded list scrolling, visible clipped map routes, vertically centered map group, separated map badges and hover objectives, correctly transparent shell corners, loaded version in title, no minimize control, HUD panel button toggles the full panel. Full-panel map overflow, tooltip ownership and drag release were also addressed. PathLab planning performance was reported separately and is not changed here.
> - Gateway `bash dev/tools/release.sh` passed: 21 Lua suites, shell texture check, `foreverrules`; wowlua **19 pass, 0 fail, 5 screenshot skips** because no client CASC textures. `make_textures.py --check` passes. These are offline/emulator results, not live verification. Prior 0.8.91 PC goldens are stale for this candidate; no fresh real-texture screenshot review has been completed.
> - Candidate zip: `DungeonPreflight-0.8.92-dev.zip`, 990819 bytes, SHA-256 `2f5dff7237d7f1e525ac63dc8bb2d7f0f3c4facdcd1632f88c74ca133feeac24`; archive integrity, folder structure and bytes against source verified. No git commit/push or Windows install write.
> - **Player probe owed:** install manually with a backup and `/reload`, verify title `0.8.92-dev` and `/dp probe` build. Test scroll to both ends; zoom/pan routes with an endpoint offscreen; hover overlapping steps for objectives; map centering/corners; HUD panel toggle; no minimize button; BugSack. Co-located 64-stop stress fixture still has visually overlapping badges (all were hoverable in host probe). PC real-texture render and in-game result are still outstanding.

> **0.8.91-dev — 2026-12-27: reviewed Nightglass detail pass; in-client probe owed.**
> - UI-refresh branch `feat/ui-refresh-proposal` builds on `1a37b8e`; this work is uncommitted and unpushed. Spacious 90px header, left-aligned single-line dungeon title, 16px scroll gutter, and a continuous NEXT-step rail through the medallion gutter, clear of text. Hero guidance now accurately distinguishes the DungeonJournal logo button from Plan pickups.
> - Map: lightweight walking-line casing, collision-aware YOU label and transport icons, stable live player updates, no shifted geographic stop/player coordinates. Legend swatches are vertically centered with measured gaps, wrapping at narrow map-only widths. The tooltip pointer has an outline and flat/missing-texture fallback. HUD rail follows rounded corners, Star icon uses the client's 4×4 sheet, and HUD colour follows live EllesmereUI.
> - Journal tile only marks its tutorial seen after a successful panel open. Route/parent visibility hooks preserve existing scripts; names and player positions are guarded before operations on possible secret values. Strict tests cover failures, map redraw/tick/edge cases, title wrapping, rail/text geometry, legend wrap, square fallbacks, and title/legend pixels in wowlua.
> - Final independent visual review: SHIP on five 2026-12-27 game-PC wowlua screenshots using client textures and mock data; later journal-tile change independently reviewed SHIP. Five fresh, SHA-verified PNGs copied to their tracked paths. PC `BLESS=1`: PASS=17 FAIL=0 SKIPPED=0 on the same addon source before the TOC-only version bump. Gateway release gate: 21 Lua suites, syntax and `foreverrules` pass; Linux wowlua PASS=12 FAIL=0 SKIPPED=5 (no CASC).
> - Artifact: `DungeonPreflight-0.8.91-dev.zip`, 976106 bytes, SHA-256 `c20b210aea2e153f3eaf5901cf44628be7d92d9a208307ee091858b18cab06b0`. This is a dev build, not a released tag.
> - **Player probe owed; not game-verified:** install manually, `/reload`, open DJ's Quests panel, select a dungeon and inspect/click the logo tile and TRACK; confirm bubble, close and persistence across reload; choose a dungeon with no trackable quests and check tile visibility. Plan pickups and inspect header, text-safe rail, scroll thumb drag/wheel, map labels/legend at full and narrow map-only widths, HUD accent/star/map, then check BugSack. Co-located stop badges can still overlap; map/player positions remain truthful. The EUI skin fixture and synthetic DJ panel are not proof of actual live EUI/DJ behavior. Record `/dump (GetBuildInfo())` with the probe.

> **0.8.90-dev — 2026-12-26: DungeonJournal entry point replaced + one-time tutorial bubble.**
> Decision (player): keep DungeonJournal as the data source as is; replace DJ 4.0.x's own **route button** (`questRouteButton`, 29x29 arrow in the Quests panel with the shine/jiggle tutorial) with **our** Dungeon Preflight button, and add a small onscreen helper tooltip teaching new users.
> - **Our button:** 29x29 Nightglass tile — `Logo.tga` drawn full-tile (it is already a rounded #1a2027 badge with the gold mark at ~72% width, so the mark reads at ~21px), fill matched to the baked plate colour .102/.125/.153, accent 1px ring .58 on OVERLAY (above the logo so it frames it; hover .98), accent glow .26→.44, logo alpha .92→1 on hover, press offset 1,-1. DJ's TRACK button stays anchored right of it. Entry-point code in `SunkenUI.lua` (`buildDJIconButton`, `adoptRouteButton`, `syncDJEntry`, `hookFDJ`). Golden `screenshot_-DJ-entry-tile-_-tutorial-bubble-dj-entry-tile.png` (PC blessed, looked at). Note: wowlua BLESS leaves a golden untouched when the diff is under screenshot tolerance — delete it on the PC before blessing when the UI changed.
> - **Replacing DJ's button:** we keep DJ's `questRouteButton` frame *shown* (so DJ's TRACK anchoring and visibility logic keep working) but strip its scripts (OnClick/OnEnter/OnLeave/OnUpdate/OnMouseDown/OnMouseUp), disable mouse, hide icon/shine/sparkles, clear highlight and zero its backdrop colours; our tile is parented to it at TOPLEFT 0,0. Post-hooks on `FDJ.UpdateRouteButton` / `FDJ.UpdateQuestTrackButton` / `FDJ.CreateQuestTrackButton` (`hooksecurefunc` when present, wrapper otherwise) re-neutralise after every DJ update and mirror show/hide (DJ hides its route button for dungeons with no trackable quests → our tile hides too). DJ's own route toggle is therefore unreachable from the UI; the long-standing `FDJ.IsRouteOn` read-only warning stays for players who already have a route running.
> - **Fallback (DJ 3.x / before the Quests panel exists):** same 29x29 tile in the header beside `dungeonRouteButton` / right of `questTrackButton`; hidden as soon as the route slot is adopted.
> - **Tutorial bubble:** one-time coachmark `DungeonPreflightDJTutorial` (288x100, DIALOG 90, rounded dark card .070/.086/.118 .97, accent ring .55, glow .20, 45° diamond pointer at the tile, title "Dungeon Preflight" + copy "Plan this dungeon's quests, travel order and Hearthstone savings — click the logo to open Preflight." + `×` close button; click anywhere or click our tile dismisses; persisted in `DungeonPreflightDB.djTipSeen`). Anchored TOPLEFT at tile BOTTOMLEFT (-14, -9); shown only when the journal frame and our tile are shown and the flag is unset.
> - **Hover tooltip on the tile:** "Dungeon Preflight" + "Plan this dungeon's quests, travel order and Hearthstone savings." + "Click to open Dungeon Preflight."
> - **Tests:** strict suite's DJ injection block rewritten (fallback tile, DJ4 route slot adoption, script/colour stripping, post-hook re-neutralise, tutorial copy/position/rotation/dismiss/persist, hide-with-route, title fallback) and wowlua gained `DJ entry tile replaces DJ4's route button and shows the new-user tutorial` + screenshot golden `dj-entry-tile`. **Why font templates matter:** in wowlua `CreateFontString(nil, "OVERLAY")` without the third `GameFontHighlightSmall` argument returns nil in the real API path and aborts the builder silently inside `pcall` (the named frame exists, fields are nil, and `IsShown()` looks true because it was never hidden) — always pass a template.
> - **Gate/zip:** wowlua Linux PASS=8 FAIL=0 SKIPPED=5; gate green. **Probe owed (game PC):** open DJ → Quests panel: DJ's golden arrow button is replaced by our Nightglass logo tile, TRACK sits right of it, hover tooltip reads as above; first open shows the tutorial bubble under the tile; `×` or clicking the tile opens Dungeon Preflight and the bubble never returns after `/reload`; pick a dungeon with no quests → tile hidden (TRACK alone); DJ's own route button is gone (no jiggle/sparkles).

> **0.8.89-dev — 2026-12-26: empty-state hero checked against the mockup artboards (s03/s04) and matched.**
> The 0.8.88-dev release had no golden for the two hero states; wowlua tests now cover both (`empty state: no dungeon selected`, `empty state: dungeon selected with no plan yet`) plus screenshots `panel-hero-no-dungeon` / `panel-hero-no-plan` blessed on the game PC (goldens: `screenshot_-empty-state-__no-dungeon-selected-panel-hero-no-dungeon.png`, `screenshot_-empty-state-__dungeon-selected_-no-plan-yet-panel-hero-no-plan.png`). The first golden showed the hero was ~6px too high, had no route motif, a brighter hairline and wrong body wrapping; all fixed against `docs/ui-refresh/mockup.html` `.hero` (flex-centred stack: crest 64 at y=196 + mb16, kick 10/700 +2.2 at 277, h1 26/700 at 300, p 12.5 line-height 1.62 at 342, CTA h36 at 401):
> - **Route motif:** new baked **`Media/df-motif-a.tga` / `df-motif-b.tga`** (960×486, pure-Python rasterised 2px dashed cubic route, dash 2 gap 9 round caps, 3 node discs, CSS .5 opacity baked; a = no dungeon, b = no plan) drawn at frame (0,74), accent tinted, ARTWORK sublevel 0.
> - **Hero stack shifted +6..+9 px:** glow 398,144; heromotif ring 440,188; halo ring 448,196; crest 450,198; logo 456,204; kicker 277; h1 300; body 342; CTA 401. Tests updated (`-291` → `-300`, `-397` → `-401`).
> - **Hero body:** custom line spacing `SetSpacing = 12.5*0.44` (CSS 1.62 on top of the ~1.18 base) and max-width **574** (emulator widths: nodun L1 566.97 / +"in" 581.74, noplan 554.67 / +"print" 587.49) so both bodies wrap on the mockup's exact words (`…Dungeon Preflight button` / `in its header…`; `…full notes still` / `print in chat.`).
> - **Hairline:** opacity .3 in hero states (`mockup .hair style="opacity:.3"`) — samples now match (34,52,61 vs 34,53,64; 29,40,50 vs 29,42,52).
> - **Verified pixel rows (mock vs golden):** kicker 278..283 vs 278..284, title 302..319 vs 302..321, body 342..353 vs 343..353 / 362..369, CTA box 401..437 vs 401..436, noplan CTA width 138 vs 140. Remaining 1–3px are Inter-vs-Liberation metrics.
> - **Gate:** wowlua PASS=7 FAIL=0 SKIPPED=4 on the gateway (screenshots skip without client textures); PC `BLESS=1` PASS=*** FAIL=0. Zip `DungeonPreflight-0.8.89-dev.zip` (size/SHA in the delivery message). `make_textures.py --check` now covers df-motif-a/b (15 textures).
> - **Probe owed (game PC):** 0.8.88-dev's probe still stands (gradients/ring outlines/tip/SAVES/legend/map cover+shadow/halo/YOU/scroll thumb); add: both empty states (no dungeon selected / dungeon selected with no plan) show the dotted route motif, centred stack and plain CTA, and the hairline looks faint like the mockup.

> **0.8.88-dev (final, T0 SHIP) — 2026-12-26: Nightglass mockup pixel-parity pass 2 — gradients, ring outlines, tracking, scroll thumb.**
> Seventh T0 design-review pass returned **SHIP** on the emulator golden (byte-identical to v24–v27; mean |diff| vs mockup 56.5; header 28.0, chips 64.5, list 68.4, map 78.2, legend 18.4, footer 31.8 — residuals are fixture plan data + real client map art + Inter/Liberation font metrics).
> - **Real gradients, real outlines:** every "ring" is now a baked **`Media/df-ring.tga`** (64×64 rounded-rect outline, radius 16 / stroke 2px, 4×4 AA) drawn 9-sliced ABOVE the fill via new `Round.RectTex(texPath, ...)` + `U.ring(...)`. The old trick (a solid ring-coloured plate behind a translucent fill) doubled every button/card interior (footer button sample mock (15,25,30) vs v16 (58,113,126) → now (15,25,32)). `U.surfaceGrad` bottom slices now carry the bottom stop (no bright band at card/tip bottoms). Gradient-only textures get a white base (`U.gradTex`). New baked **`Media/df-halo.tga`** (annulus radius 31.5 → full 40px halo ring) for the live badge `.pbadge.cur .halo` (was a filled disc). New **`Media/df-flame.tga`** (outline of the mockup hearth SVG flame + baseline, 11px heading / 14px tip tile — replaces dot/blobs). New **`Media/df-dot.tga`** (AA disc; map-pill dot is now the U+25CF glyph at 6px + 16px glow so it stays round at 5px). `df-shell.tga` radial radii corrected to the CSS 900×380 (shell glow sample mock (25,32,42) vs (26,32,42)). Map card drop shadow (frame glow 398,88,560,364 black .78); zoombar bg .76 and 4px narrower; map pill bg .72 padding 5/9; logo tile dark base + ring .28/glow .22; legend swatches walk 1.5px / flight 3px / vehicle 2.5px / portal five 2.5px dots / locked 2px.
> - **Map art:** `contain` → `cover` fit so the 536×338 card has no dark side gutters (projection uses `curArtW/H` + pan, unchanged logic).
> - **List fade** moved from a ScrollFrame texture (which drew UNDER the scroll child) to its own overlay Frame (`U.listFadeFrame`, frame level +5), 60px transparent→rgba(10,12,18,.92).
> - **Tracking without letter-spacing:** WoW `FontString:SetSpacing` is LINE spacing, not tracking. CSS tracking is emulated with hair spaces (U+200A) in `U.tracked(text, spacing)` (one hair for .7–1.99, three for ≥2), while `U.paintText` now sets `SetSpacing = size * 0.27` so wrapped paragraphs render at CSS line-height ~1.45 (tip rhythm fixed). Kicker extent mock x63..189 vs golden 63..187. Tests strip hair spaces (`plain()`).
> - **Typography:** `SAVES` is an unstyled span in the mockup markup → plain 15px regular white right-aligned (glyph height 10 vs mock 11, right edge 387 vs 388). Tip ladder t1 12/700 white, t2 11 muted mt3, t3 10 dim mt5, 10px padding. Legend advance calibrated ×0.82 to Inter metrics so swatch starts land 412/475/540/631/699 (±1px); row up 1px.
> - **Map overlays:** YOU label moved below-left of the dot per `.you-label` translate(-50%,-100%) at (65%,77.5%), bg .78 + accent .45 ring; player dot keeps its 2px dark rim (`_qrRing` no longer hidden); map pill text measured with no slack.
> - **Scroll thumb (functional):** `ScrollFrame:GetVerticalScrollRange` (not the non-existent `GetScrollRange`) drives the range → the 3px accent thumb now appears on overflowing lists, capped at the mockup's 120px `.list-thumb` height (proportional below, min 24), top inset 6, travel = viewH − 6 − thumbH (bottom lands on the list bottom, no overshoot). Drag is pointer-delta based: cursor divided by effective scale, delta applied to the **live** `GetVerticalScroll()` value each update (a render during the hold resets scroll to 0; no cached-base jump), clamp + thumb recentre. Strict-stub tests cover range 440/10000, scale 1 & 0.8, stationary re-grab at fractional v=120 keeps 120, off-centre grab, both endpoints, refresh-during-drag (1px → 24.39).
> - **Goldens:** re-blessed on the game PC each round; final golden v27 (1170×928) folded into `dev/wowlua/tests/__screenshots__/panel.test.wowlua/`. Comparison sheets in `scratch/goldens/` (`v27-vs-mock.png`, `v27-hs.png`, `v27-map.png`, `v24-scroll.png`, `v24-legend.png`).
> - **Gate:** 21 Lua suites + luac5.1 (render() 60 upvalues) + foreverrules + wowlua PASS exit 0; PC `BLESS=1` wowlua PASS=*** FAIL=0. Zip `DungeonPreflight-0.8.88-dev.zip` (size/SHA in the delivery message). `make_textures.py --check` covers df-ring/df-halo/df-flame/df-dot/df-mapvig/df-you/df-shell.
> - **Probe owed (game PC, blocks the next tag):** install 0.8.88-dev, `/dp`: card/tip/button gradients + ring outlines (no double-bright fills), tip line-height, tracked kicker/section labels/map pill, SAVES plain white text, map art cover fill + shadow, live badge halo ring, YOU below-left, scrollbar thumb visible & draggable on an overflowing list (wheel still works), legend alignment, zoom bar; then hero/no-dungeon states and HUD unchanged.
> - **Known emulator caveats:** wowlua golden is not a live-client test; rounded masks for thumb/portal dots are a nice-to-have; Inter vs Liberation metrics account for the remaining text deltas.

> **0.8.88-dev — 2026-12-26: real gradients + panel is fully self-styled (EUI only styles the HUD).**
> The player's report: "surfaces are flat" and "drop the EUI constraint and only style the HUD using EUI". Both answered:
> - **EUI dropped for the main panel.** `SunkenUI.lua` no longer reads EUI colours/fonts or registers with `EllesmereUI.RegisterSkin`: `accent()` is the fixed Nightglass token **#6FDCF0** (111,220,240), `panelColor()` is the mockup panel dark, `skinFont` is a no-op, `flatButton`/`iconButton` draw their own regions (no `skin.Button` keep list), the DJ injection button uses its own tooltip. Only `Hud.lua` keeps its EUI quest-tracker styling. `Skin()` now returns nil. Tests updated: `skinCalls` must stay empty; primary button asserted by gradient stops.
> - **Gradients everywhere the mockup CSS has them** (all vertical = CSS `linear-gradient(180deg, top, bottom)`; `U.gradient` contract is stop1=TOP/LEFT, stop2=BOTTOM/RIGHT and swaps for VERTICAL because the engine puts the minimum colour at the bottom):
>   - **Cards** `U.surfaceGrad` (9-slice, middle-row slices white-vertex + `SetGradient`): `.card` rgba(36,41,56,.86)→rgba(20,23,32,.90), `.card.cur` rgba(58,82,92,.66)→rgba(18,24,32,.93), `.card.muted` rgba(26,29,40,.62)→rgba(16,18,26,.70); dropped-shadow `df-glow` black .40 under normal cards, accent glow .18 + rail glow .60 on the live card; hover `tint(+0.045)` re-gradients both stops.
>   - **Tip** rgba(46,60,72,.62)→rgba(18,24,32,.86); tile fill accent .12 + ring .35. **Inset.warn** rgba(60,44,18,.32)→rgba(24,18,10,.40); slate inset flat rgba(6,8,12,.55).
>   - **Buttons**: primary fill gradient accent .30→.16 (hover .42→.24, disabled ×.38) + ring accent .62 + 20px accent glow; outline accent .07/ring .45; quiet white .06/.09; danger (232,121,108) .10/.42.
>   - **Medallion (.card.cur .med)** and **map badge (.pbadge.cur)** gradient discs `#9cebf7→#5ccbde` / `#9cebf7→#57c7db` (`U.discGrad`); dim badge `#0e1118` + white .14 ring.
>   - **Map vignette**: new baked **`Media/df-mapvig.tga`** (268×169 → stretched 536×338): radial rgba(3,5,9,.58) from 52% + top rgba(4,6,10,.55) to 20% + bottom .60 from 76% (replaces the 4 flat strips).
>   - **Player dot**: new baked **`Media/df-you.tga`** (64×64 radial: white 0–34%, accent 36–58%, accent .25 60–100%) drawn 18px + 34px glow.
>   - Header logo tile accent .16→.04; hero crest accent .20→.05; chip-dot and NOW-pill accent glows.
> - **Why it looked flat before:** the panel was still EUI-skinned (whose look override won), most "gradients" were single flat `SetColorTexture` washes, the 4 vignette strips were flat because VERTICAL `SetGradient` was passed top-first, and `U.paintText`/`skinFont` routed through EUI's font primitive.
> - **Goldens:** re-blessed v13 on the game PC (PASS=7 FAIL=0) — card interior now reads 43,61,73 → 24,35,43 top→bottom, map top edge 148,90,13 → 73,46,11 while the centre is unchanged (vignette). `scratch/goldens/v13-vs-mock.png`.
> - **Gate:** 21 Lua suites, luac5.1 (render() still exactly 60 upvalues), foreverrules, wowlua PASS=5 FAIL=0 SKIPPED=2. Zip `DungeonPreflight-0.8.88-dev.zip` (size/SHA in the delivery message). `dev/tools/make_textures.py --check` covers df-mapvig/df-you.
> - **Probe owed (game PC):** install 0.8.88-dev, `/dp`: card/tip/inset/button gradients smooth (not banded), primary button glow not blown out, map vignette, medallion/badge gradients, YOU dot; HUD unchanged and still EUI-accented.

> **0.8.87-dev — 2026-12-26: mockup pixel-parity rebuild (960×560 shell baked from the CSS, CSS geometry everywhere).**
> Rebuilt the Nightglass layout from `docs/ui-refresh/mockup.html` CSS values (1 CSS px = 1 UI px at the 960×560 frame):
> - **Shell:** new baked **`Media/df-shell.tga`** (960×560, TGA byte order BGA! — the first bake had R/B swapped and the cyan accent line came out gold): rounded rect r12 AA, gradient #181c25→#11141c(46%)→#0a0c12, radial accent tint (900×380 at 82% 8%, α .07→0 at 60%), 1px inset white .07 ring, 2px top line accent .9→.55@22%→0@72%. `render()` draws that one texture (flat fallback when SetTexture fails; square switch still via `ui.round`).
> - **Header 74px:** logo-wrap 36×36 r9 at (16,13) (ring accent .35, glow, blended fill), logo 28 at (20,17), kicker (62,10) 9.5 semibold +1.5, title (62,21) 21 semibold, chips (16,49) h22 r11 gap 6 with 6px dots (accent & good kinds + neutral "N stops" accent dot), ring+blended-fill plates, text 10.5 semibold +.3; winbtns 26×26 r7 at -12/-43,-12; hairline y=73 accent .55→.12@60%→0 (.35 while a journey runs) as two gradient stops.
> - **Body:** list scroll (16,74) **374×440**, map scroll (412,76) **536×438**, divider x=397 y 80..510 gradient accent .22→white .04; made-up column wash/edges removed; mockup `.rail` 2×330 at (22,96) behind medallions; `.list-fade` 60px overlay; 3px scrollbar thumb (right 2, top 6, accent gradient), inner width = full width.
> - **List:** line heights from font size (1.45×); headings 16px rows + 7 gap: 11px icon slot (drawn disc for "dot", Inter ✓ / → glyphs), label 10 semibold +1.35, count pill r8 white .06 ring (text centred by box-left anchor), fading rule accent .32→0, trail = SAVES pill (accent .14/.40) or chevron `›`/`⌄` (DONE = good colour + `✓` icon). Cards 374 wide: pad 9/12/10/11 r8 gap 8, washes {0.105,0.12,0.17} / cur {0.125,0.17,0.21} / muted {0.085,0.093,0.13}; 1px inset ring accent .45 live / white .065; live glow .18; rail 3px top+7 h-14; title 13.5 semibold line 16; meta 10.5 + 8px pin ring at +13; medallion 24 (ring/outer-ring/glow per .med/.cur); rows +6, mode tile 16 r5, glyph 9, leg text 11 at x=67; dur pill 14 tall 9.5 semibold; objective +4: 6px accent dot + glow, 12px text; substeps grey; NOW pill measured. Insets: r8 pad 8/11, slate rgba(6,8,12,.55) or amber + warn ring, **no left tick**; DONE rows are an inset with 6px good dots.
> - **Hearth tip:** r8, accent .24 ring, 26px tile (ring+fill, drawn flame disc), t1 12 semibold white, t2 11 muted, t3 10 dim, gap 3/5; margin-bottom 12.
> - **Map card:** plot = full 536×338 (no inset), CSS vignette (top 68px .55, bottom 81px .60, sides 40px .45), rounded corners r10 via 20px df-corner cut-outs tinted with `U.shellTint(y)`, accent .22 ring spanning the straight edges; pill at (10,10) 21 tall r6 + ring + 5px dot at (21.5,20.5) + text at x=30 9.5 semibold +1.25; zoombar one pill (r7, ring .10) right 10 bottom 10 with 26×24 buttons at 0/27/54 (buttons created before the % fontstring so it's not occluded) and centred pct box; badges: live 26 accent + 28 white .5 ring + 40 halo, other 24 dark + 26 white .22 ring + 32 dark ring, numerals 11 semibold (#06222a / #f0eef7); player marker is the `.you` dot (24 dark ring, 18 accent, 13 accent, 7 white, 34 glow) + YOU pill above; legend at canvas+11 (x=0, gap 14, swatch 22, label 10.5), hint at +22 in C.faint.
> - **Footer band:** y 520 h40 (gradient .15→.72, 1px white .06 line), buttons h30 at bottom 5, x=16 then +8 gaps, width = measured text + 28 (Play ▶ prefix on the primary = flatButton label, qrText kept plain "Go pickups"), 1px ring + blended fill per `.btn.*`; Cancel right -16.
> - **Hero:** crest 64 r16 at y=190 (+8px accent .05 halo, 48 logo), kick 270, h1 291, body 333 (w 520), CTA h36 top 397 with ▶ prefix, measured width.
> - **Fixes found on the way:** TGA BGR order; `U.gradient` now uses CreateColor for retail `SetGradient(dir,min,max)`; **anchor accumulation on pooled FontStrings** — new `U.place()` (ClearAllPoints+SetPoint) for every pooled fs (map pill text was overlapping its dot); pill text boxes anchor at pill-left; tracking slack on measured pill widths (wowlua/GetStringWidth under-reports tracked Inter); zoom % parented to its bar frame; duration pill text anchored at pill left; section/hearth icons drawn as discs (Inter ◆/●/❖ were tofu in the wowlua renderer; ✓ → › ⌄ render fine); stub EUI accent now answers **#6FDCF0** (the accent the mockup was sampled from).
> - **Goldens re-blessed on the game PC** (PASS=7 FAIL=0): panel-plan v12 1170×919, hud-plan 354×112. Golden → 960×560 comparison sheet: `scratch/goldens/v12-vs-mock.png` (mean |diff| 64.8; header 32, legend 22, footer 39 — the residuals are fixture data + the client map art, not layout).
> - **Gate:** 21 Lua suites, luac5.1, foreverrules OK, wowlua PASS=5 FAIL=0 SKIPPED=2 on the gateway. Zip `DungeonPreflight-0.8.87-dev.zip` (size/hash in the delivery message).
> - **Probe owed (game PC):** install 0.8.87-dev, `/dp`: shell gradient + cyan top line, header/chips spacing, SAVES pill, map pill/dot, rounded map corners/ring, badge/you sizes, zoombar `%`, footer band, Inter glyphs in the real client; note if EUI's accent differs from #6FDCF0 (chips/rails/tint follow EUI accent, the baked shell tint/top line are cyan). Also verify hero states (no dungeon / no plan) and journey state visually in game — no golden covers them.
> - **Known emulator caveat:** wowlua's `SetGradient`/`CreateColor` support decides whether gradient strips render smooth or flat in goldens; the map card's mockup vignette is therefore approximated by 4 gradient strips and may look flat in the emulator while smooth in the client (check on probe).

> **0.8.86-dev — 2026-12-26: mockup parity + Polestar-grade polish (Inter type, glows, rings, footer band, map card).**
> - **Type:** shipped **Inter** (Regular / Medium / SemiBold, OFL; copied from the installed Polestar's
>   `Media/Fonts` + `Inter-OFL.txt`) in `DungeonPreflight/Media/Fonts/`, applied through `U.face(fs, weight,
>   size, spacing, shadow)` in `U.paintText` (colour still comes from EUI skinning). Ladder: title 21
>   semibold, brand kicker 9.5 semibold +1.5 tracking, headings 10 semibold +1.3, chips/count pills 10.5/9.5
>   semibold, card title 13.5 semibold, meta/body regular 10.5–12.5, soft 1,-1 drop shadows. HUD uses the same
>   faces (`HUD_FONTS` in `Hud.lua`) with EUI font path as fallback.  Inter glyphs verified present: ✓ → › ⌄ ● ◆.
> - **New baked textures** (`dev/tools/make_textures.py`, `--check` covers them): `Media/df-glow.tga` (64×64
>   radial) and `Media/df-corner.tga` (24×24 inverted rounded corner, radius 12).
> - **Glows (`U.glow`):** hero crest, map live badge halo, live card, live medallion, hearth tip icon tile,
>   header logo tile.
> - **Cards:** 1px edge ring (`cardedge` 9-slice: accent 42% on the live card, white 6.5%, white 4% muted),
>   medallion dark outer ring (`CHIP/2 + 2`), meta line gets a pin ring + 11 px indent, chip dots before the
>   chip label (text left-aligned at chipX+20, min width 42 = tw + 28).
> - **Headings:** `✓ DONE` / `→ NEXT` labels with a right-aligned chevron (`›` collapsed, `⌄` expanded)
>   passed via the new `heading(..., trail)` argument; HEARTHSTONE trail shows `SAVES <time>` when
>   `lastHearth.saving > 0`.
> - **Hearth tip:** accent icon tile (24 px, 9-slice) + glow + disc at the card's left; lines indented 44.
> - **Map card:** rounded corners via four `df-corner` cut-outs tinted with `U.panelColor()*0.94` at
>   ARTWORK 6; faint accent ring lines (α 0.16) at ARTWORK 5; title pill is now uppercase tracked
>   `● <ZONE> · ROUTE OVERVIEW` (radius 6, 22 px tall at 10,8, text at 29,-13); zoom bar is one 128×24
>   rounded container `[-][fit][+] 100%` (buttons at 0/26/52, pct centred at right -6); legend labels 10.5,
>   hint uses new `C.faint` (6e6980).
> - **Footer:** floating dock replaced with the mockup's full-width footer band (44 px, gradient up from
>   transparent to dark 80%, 1 px white 6% hairline at y=544); buttons 32 px tall at bottom 6: Plan 16/116,
>   Go pickups 140/120, Go hand-ins 268/120, Cancel -16/140.
> - **Polestar study (read-only, from `AddOns/Polestar*` on the game PC):** theme tokens + Inter weight ladder +
>   `SetSpacing` kickers + soft shadows + radial glow/shadow textures is the whole "clean" recipe; copied the
>   fonts (OFL) and those techniques, not their code.
> - **Goldens re-blessed on the game PC** (PASS=7 FAIL=0 SKIPPED=0): `panel-plan` 1170×1050 (PNG bbox grows
>   with visible content — it now includes emulator chrome below the panel), `hud-plan` 354×112 (Inter title
>   wraps to two lines at 290 px; in-game HUD title will wrap the same way).
> - **Gate:** 21 Lua suites, luac5.1, foreverrules OK, wowlua PASS=5 FAIL=0 SKIPPED=2 on the gateway. Zip
>   `DungeonPreflight-0.8.86-dev.zip` 920,049 bytes, SHA-256
>   `d172b3802bf4ecae92e147b9d33c3a8e251a3d53f590d60b8d791f5e1e7c14af`.
> - **Probe owed:** install 0.8.86-dev, `/dp`: fonts render (Inter everywhere, no tofu boxes for ✓ → › ⌄),
>   card rings/glow, medallion rings, chip dots, map rounded corners/ring, zoom bar `- fit + 100%` inside
>   one pill, footer band, HEARTHSTONE SAVES chip, HUD faces; note if HUD title wrapping hurts.
> - **Known caveat:** `SetSpacing` and TTF loading from the addon folder are guarded via pcall/first-return;
>   if the client rejects TTF files in AddOns it falls back to EUI/game fonts (verify on probe).

> **0.8.85-dev — 2026-12-26: roomier header/footer + anti-aliased round glyphs (player feedback on the 0.8.84 build).**
> - **Panel is now 960×588** (was 560) with a **92 px header**: 42 px logo tile at (18,12), overline at
>   (66,-13), 20 px title at (66,-25), chips at y=62 (24 px tall, 8 px gaps, 34 px min width, 20 px text pad);
>   hairline at y=91; both scroll panes and the divider start at -92 (list/map 430 tall → bottom 522).
>   **Footer dock** 932×42 at (14, 534); buttons are 32 px tall on a 17 px bottom offset (centered in the
>   dock, 12 px side padding): Plan pickups x=28 w=116, Go pickups x=152 w=120, Go hand-ins x=280 w=120,
>   Cancel journey right -28 w=140 (8 px gaps). Window buttons nudged to close (-12,-14) / minimize (-42,-14);
>   `setMinimized(false)` restores (396,-92) 552×430 (the old -60/454 differed from the open layout).
>   Logo texture anchored at -19 (a typo put it +19 above the panel; the v4 golden caught it).
> - **No more masked discs:** new `DungeonPreflight/Media/df-disc.tga` (64×64 white circle, radius 30,
>   8×8 supersampled anti-aliased alpha; baked by `dev/tools/make_textures.py`, checked by `--check`).
>   `U.plotDisc`, the list `disc()` helper and the player-marker shadow now draw `df-disc` tinted with
>   `SetVertexColor`; the old `TempPortraitAlphaMask` path stays only as the fallback when `SetTexture`
>   fails. Mask count in a normal render is now 0 (test updated; the fallback block forces
>   `failTileTextureID` = df-disc to keep exercising strips/mask fallback).
> - **Goldens re-blessed on the game PC** (PASS=7 FAIL=0 SKIPPED=0): `panel-plan` 1170×998, `hud-plan`
>   354×92 unchanged since 0.8.84. Golden pixel size follows the rendered content bbox (panel height
>   + stray-logo regression made it 1021 in the interim).
> - **Gate:** 21 Lua suites, luac5.1, foreverrules OK, wowlua PASS=5 FAIL=0 SKIPPED=2 on the gateway. Zip
>   `DungeonPreflight-0.8.85-dev.zip` 312,526 bytes, SHA-256
>   `00bf7921cd4f08e9e4d633cab75e2bac7f715b0301ebb7ebd4a1ee4ba2d2ff61`.
> - **Probe owed:** install 0.8.85-dev, `/dp`: header spacing (logo tile + title + chips), footer dock
>   buttons, badge/chip circles smooth (badge 1 numeral crisp), legend + hint inside the map column,
>   journey `NOW` pill, HUD unchanged. Re-bless only on the game PC after layout tweaks.

> **0.8.84-dev — 2026-12-26: Nightglass polish from the first blessed game-PC golden + goldens committed.**
> First real-pixel bless happened on the game PC (wowlua 0.13.17 + the Forever install's CASC); the two
> screenshot goldens now live in `dev/wowlua/tests/__screenshots__/` (a second bless on the same machine
> must match them pixel-for-pixel).
> - **wowlua harness fixes (needed to bless at all on this install):** `dev/wowlua/textures.sh` now accepts
>   the Forever launcher's CASC layout — `Data/indices/*.index` (hash-named) plus a few `Data/data/*.idx`
>   beside `Data/data/data.*` (wowlua reads both; previously only `Data/indices/*.idx` counted, so the PC
>   looked textureless). `panel.test.wowlua`'s screenshot test restores the emulated client's real `C_Map`
>   for the picture (deterministic stubs stay for the assertion tests), so the golden shows the real Azeroth
>   world map / zone rects instead of mock tiles. `dev/tools/make_textures.py` also bakes two 32×32 glyphs
>   (`dev/wowlua/stub/EllesmereUI/media/micromenu/menu-{map,quests}.png`) for the EUI stub so the HUD golden
>   no longer paints missing-texture placeholders on the two header icon buttons.
> - **Fixes driven by the golden (each one visible in the first blessed render):** map legend + wheel hint
>   were clipped below the map scroll viewport (430 px when opened) — `plotH` is now capped to leave 46 px
>   and the map-only (minimized) window grows by the same legend strip; the zoom toolbar's reset button
>   drew as an empty box (`□`) → now four corner brackets (fit-to-view); the `YOU` pill text sat off-centre
>   and under its own plate (font-string sublevel) → centred at −43 on `OVERLAY` 5; leg mode icons (taxi pin,
>   ferry boat) covered the stop numerals → moved to `OVERLAY` 4 (under badge discs) and pushed 22 px off
>   any plotted stop; the player arrow got a soft dark disc behind it; walk footpaths no longer get the
>   heavy dark casing (only rides/portals do; walk α 0.62); the HUD mark button now sets its Star texcoord
>   explicitly (the wowlua stub only records the index, so the sheet painted whole).
> - **Goldens:** `panel-plan` 1170×976, `hud-plan` 354×92 (wowlua 2560×1440 / UI scale 0.65). Golden text
>   uses the emulator's default face on the PC (Expressway.TTF is not present in that install's
>   EllesmereUI folder; the stub still reports the Expressway face). Re-bless only on the game PC:
>   `BLESS=1 bash dev/wowlua/run.sh` from the repo root with the branch checked out.
> - **Gate:** 21 Lua suites, luac5.1, foreverrules OK, wowlua PASS=5 FAIL=0 SKIPPED=2 (screenshot compares
>   skip on the gateway; they ran green on the PC during bless). Zip `DungeonPreflight-0.8.84-dev.zip`
>   311,587 bytes, SHA-256 `4859a498a822898452492ad758e2c53af14df57039a61cec6ea9d053bb43e24a`.
> - **Probe owed:** install 0.8.84-dev (or 0.8.83-dev + this zip), `/reload`, `/dp`: map title pill, full
>   legend + hint visible under the map, zoom buttons − / brackets / + and the % readout, badge 1 with "1"
>   + boat tag beside it, YOU pill readable next to badge 2, player arrow with shadow; start a journey →
>   NOW pill + pulsing halo; HUD → icon tiles (pin/exclamation) + ETA pill + progress line; then
>   `/run DungeonPreflightDB.ui.round=false` + `/reload` for the square fallback.

> **0.8.83-dev — 2026-12-26: Nightglass UI refresh (approved proposal, branch `feat/ui-refresh-proposal`).**
> Player approved the Nightglass mockups with all four decisions: rounded glass shell **with an easy square
> fallback**, split location meta line kept, map zoom toolbar + swatch legend in scope, HUD progress bar yes.
> - **New `DungeonPreflight/Round.lua`** (`ns.Round.Rect`): one 9-slice rounded plate built from
>   `Media/df-round.tga` (64×64 white TGA, 16 px corner, baked deterministically by the new
>   `dev/tools/make_textures.py`), pooled through each caller's texture getter; flat `SetColorTexture`
>   fallback when the TGA is missing OR `ns.Round.enabled == false`. Added to the toc after `Core.lua`;
>   `dev/tests/round.lua` (138 checks, in the local gate + CI) covers geometry, fallback and toc order;
>   direct-loadfile suites (`sunken_ui.lua`, `hud.lua`, `sunken_flow.lua`) load `Round.lua` first.
> - **Style switch:** `DungeonPreflightDB.ui.round = false` (default true) flips the panel + HUD back to the
>   flat square look (backdrop 0.90/border restored, single-plate cards/buttons); `render()` syncs it every
>   draw, so `/run DungeonPreflightDB.ui.round=false` + `/reload` (or just `/reload`) is the whole switch.
>   Covered by a new `sunken_ui.lua` block (rounded default ↔ square fallback ↔ rounded again).
> - **`SunkenUI.lua`**: rounded glass shell (edge + fill plates, accent top line, gradient hairline), header
>   logo tile + 9.5 px `DUNGEON PREFLIGHT` overline + 20 px white title, **status chips** replacing the
>   dot-joined subtitle (accent ETA/current, neutral counts, green done, faint unavailable; cleared when
>   hidden), floating action dock + 30 px rounded buttons (primary keeps the dark accent-wash + white label
>   and the full EUI keep-list of its 9 plate slices), crest hero (halo + tile + 34 px logo, white 26 px
>   title, same copy/CTA), rounded cards with 1 px top highlight + 3 px accent rail on the live card only,
>   split title/meta line (`Zone · x,y`), mode-tile travel legs with right-aligned duration pills, section
>   headings with rounded count pills + fading rules (count text no longer carries ` · `), rounded inset
>   panels, hearthstone tip card, journey `NOW` pill, map vignette strips + frosted rounded title pill, dark
>   under-stroke under every route leg, redrawn 30/24 px badges with the live stop carrying a pulsing halo
>   (existing 0.5 s ticker) + `YOU` pill as a child of the player marker, swatch legend chips + wheel hint,
>   and an on-map **zoom toolbar** (`zoom:in` / `zoom:reset` / `zoom:out` buttons + % readout) driving the
>   same zoom/reset helpers as the wheel. `ns.SunkenUI.Stats()` exposes per-render structural facts for tests.
>   `render()` stayed within Lua 5.1's 60-upvalue limit (new helpers live on `U`; `U.panelColor`, `U.logoPath`).
> - **`Hud.lua`**: rounded glass card via `ns.Round.Rect` (pooled slices follow every height change), 3 px
>   accent rail, 12 px accent header + pill-style ETA chip, 2 px step-progress track/fill (STEP i/n, NEXT 1/n,
>   0 while planning), rounded icon tiles, rounded map inset with goal halo pulse + player dot glow, step
>   change flash; all header strings/ETA formats/`- ` objectives, EUI Unlock/Edit Mode hooks, drag/save
>   geometry and the secure mark macro are unchanged (hud.lua tests extended: flat fill, progress fill,
>   rounded/fallback).
> - **Tests/gate:** 21 Lua suites (new `round.lua`), `luac5.1` parse of every addon/test file, foreverrules OK,
>   wowlua PASS=5 FAIL=0 SKIPPED=2 (compile+click layer green; the 2 SKIPs are the screenshot goldens, which
>   need client textures on the game PC). Zip `DungeonPreflight-0.8.83-dev.zip` 310,839 bytes, SHA-256
>   `145d25b5380cf2b20a6dacccd63c9e79954cd0b76f565aadf0a0e00647c83535`.
> - **Not merged / not pushed:** lives on `feat/ui-refresh-proposal` (worktree
>   `/home/pyrho/projects/questroute-wt-uirefresh`); the proposal itself is commit `4c115f1` in
>   `docs/ui-refresh/`. Merge + re-bless goldens once the player has seen it in game.
> **Probe owed:** install `0.8.83-dev` (deployer zip), restart if the folder is new, `/reload`, open the panel
> with `/dp`: rounded glass panel + logo tile + chips (`estimate …`, `N stops`, `DONE`/`LOCKED` pills), cards
> with title + `Zone · x,y` meta line, duration pills on legs, zoom toolbar `− reset + 100%` bottom-right of
> the map (click `+` → zooms, readout changes; `reset` → 100%), swatch legend + `Wheel to zoom …` line, map
> title pill, `YOU` pill on the player marker, `Go pickups` plate still dark-accent with white label after a
> loot/calendar update (EUI restrip). Then `/run DungeonPreflightDB.ui.round=false` + `/reload`: square flat
> shell/cards/buttons (legacy look), set it back to `true` + `/reload`. Hover a stop card → map hop highlight.
> Start a journey (`Go pickups`): current card shows `NOW` pill, its map badge pulses, HUD shows the 2 px
> progress bar (i/n) + ETA chip; expand the HUD map (rounded inset, goal halo). Re-bless the `panel-plan` and
> `hud` wowlua screenshot goldens on the game PC (`BLESS=1 bash dev/wowlua/run.sh`) and look at them.

> **0.8.82-dev — 2026-12-26: HUD reload bug — HUD snapped to the top edge after every `/reload`.**
> Cause: since 0.8.58 the HUD is anchored `TOP`/`TOP` to UIParent, but every save path (`EUI savePos`,
> Edit Mode drag, legacy `CENTER` migration) computed the offset from **centre** coordinates as
> `(cy - uy) + h/2` and forgot to subtract half of UIParent's height (`UH/2`). A `TOP`/`TOP` offset is
> measured from UIParent's TOP edge, so the stored y was half a screen too high (positive); on reload
> `place()` applied it and `SetClampedToScreen` pinned the HUD to the top edge. Offline tests encoded the
> same wrong formula against a stub UIParent that never lays out real geometry, so they stayed green.
> - `DungeonPreflight/Hud.lua`: new `parentHalfHeight()` (`UIParent:GetHeight()/2`); `topAnchorFromCenter`,
>   `frameTopFromLive` and the Edit Mode `OnDragStop` save now use `(cy - uy) + h/2 - UH/2`. `place()` also
>   repairs an already-corrupted saved anchor: a `TOP`/`TOP` `hudPos[4] > 0` (impossible for an on-screen
>   HUD) gets `UH/2` subtracted and is persisted, so existing installs land back where they were placed
>   (clamped to 0 if still positive).
> - Tests (`dev/tests/hud.lua`): savePos / live-geometry savePos / Edit Mode drag / legacy CENTER migration
>   use the corrected formula; new 8c asserts a saved TOP anchor is re-applied verbatim off the top edge
>   after reload, 8d asserts a corrupt positive offset is repaired on load (and y=0 left alone).
> Gate on the tree: 20 Lua suites, Lua 5.1 parse, foreverrules OK, wowlua PASS=5 FAIL=0 SKIPPED=2.
> Zip `DungeonPreflight-0.8.82-dev.zip` 300,367 bytes, SHA-256
> `873997103b93d2e34e368fa126199ab4f980fbab090f1e6b59729e11e38cb070`.
> **Probe owed:** install 0.8.82-dev, `/reload`: the HUD is back at the spot it was placed (not the top
> edge; a pre-fix saved spot is repaired once on load). Drag it somewhere mid/lower screen in EUI Unlock
> Mode (or Edit Mode), save, `/reload` twice — it stays put; toggle the map icon — the header stays put.

> **0.8.81-dev — 2026-12-26: merge `ui-improvements` into master (UI review items + DJ 4.0.x support in one build).**
> The seven UI-review items from 2026-12-25 existed only as uncommitted edits in the `ui-improvements` worktree
> (its own 0.8.79-dev zip, 299,096 bytes, `b96c0282…`) and collided with the DJ 4.0.x 0.8.79-dev build from
> master; master's 0.8.79/0.8.80 builds did not carry them. Committed the worktree as `b76a310`, merged into
> master (`--no-ff`, conflict resolved: toc 0.8.81-dev, HANDOFF keeps both sections), removed the worktree and
> branch. The zip now carries both sets: DJ 4.x support + `addon=` probe line + `djRoute` notice, and the UI
> items (status `Current: Stop N — <npc>` + owned-PathLab ETA, accent current card, map legend line, LOCKED
> sublines, HUD first objective white). Gate on the merged tree: 20 Lua suites, Lua 5.1 parse, foreverrules OK,
> wowlua PASS=5 FAIL=0 SKIPPED=2. Zip `DungeonPreflight-0.8.81-dev.zip` 299,864 bytes, SHA-256
> `5d778f82da665a5eec75da2ced5f4a6023eb05aacb29cc3395dbbf1fdca71838`.
> **Probe owed:** install 0.8.81-dev over DJ 4.0.1, `/reload`, `/dp probe` first line must read `addon=0.8.81-dev`,
> the DungeonJournal line `DungeonJournal=4.0.1 …`, and a `djRoute=` line. UI: `Plan pickups` then Go pickups —
> status shows `Current: Stop N — <npc>` + ETA, current card accent-highlighted, legend line under the map,
> LOCKED sublines, HUD first objective white. Re-bless the `hud-plan` wowlua screenshot golden on the game PC.

> **0.8.80-dev — 2026-12-26: `/dp probe` now states the loaded addon version.** First probe line is
> `QR PROBE addon=<version> build=<client>/<build> ...` (read from `C_AddOns.GetAddOnMetadata(addonName,"Version")`,
> `GetAddOnMetadata` fallback). Reason: after 0.8.79-dev was handed over, a probe paste still printed the OLD
> refusal text (`JournalData: DungeonJournal 4.0.1 is not supported (requires 3.x; tested 3.0.14)`) and no
> `djRoute=` line — an older install was still loaded in the client, and the probe had no way to say which build
> answered. Now `addon=` makes that immediate. `journal_flow.lua` asserts both the `djRoute` probe line and
> `QR PROBE addon=<version>`.
> Gate: 20 suites + foreverrules OK, wowlua PASS=5 FAIL=0 SKIPPED=2. Zip `DungeonPreflight-0.8.80-dev.zip`
> 298,529 bytes, SHA-256 `d3a7e967807cbe1f69595e13b54e87a2e2adeb2bbf7d40400d6d5e27642d6d2c`.
> **Probe owed:** install over DJ 4.0.1, `/reload`, `/dp probe` first line must read `addon=0.8.80-dev` and the
> DungeonJournal line `DungeonJournal=4.0.1 candidates=...`; if `addon=` shows an older number the client is still
> loading the previous folder (check `_forever_\Interface\AddOns\` for a leftover `QuestRoute` folder and that
> `DungeonPreflight\DungeonPreflight.toc` says `## Version: 0.8.80-dev`).

> **DungeonJournal 4.0.x compatibility — 2026-12-26 (0.8.79-dev; checked against real DJ 4.0.1 data):**
> Cause: DungeonJournal updated to 4.0.1 (Forever zip `DungeonJournal4.0.1-forever.zip`, mirror release
> 2026.12.26.00.56). `JournalData` refused any major other than 3 (`SUPPORTED_MAJOR = 3`), so every Read failed
> with "DungeonJournal 4.0.1 is not supported (requires 3.x)".
> - `JournalData.lua`: accepts majors 3 and 4 (`SUPPORTED_MAJORS`), error text "requires 3.x or 4.x; tested
>   3.0.15 and 4.0.1", `capabilities.layout` = `DungeonJournal 4.0.x` on 4.x. Offline sweep of all 38 dungeons
>   with the real 3.0.15 and 4.0.1 zips: the tables the adapter reads (DB, QUEST_PREREQ_CHAINS,
>   QUEST_PREREQ_DETAILS, QUEST_START_MAPS, QUEST_BREADCRUMBS, MAP_QUEST_PINS, QUEST_DONE_BY*) are unchanged in
>   shape — 955 quest rows / 404 dungeon candidates on both, identical stop kinds and quests; 4.0.1 only brings
>   improved pins (47 previously unknown objectives now have outside maps, 16 pinned positions moved; e.g.
>   Deadmines 142 Defias Messenger Westfall 45.1,69.3 and 92744 Longshore murlocs 25.5,48.4).
> - DJ 4.0.x now ships its own quest route (`questRouteButton` in the Quests panel, `FDJ.IsRouteOn(name)`):
>   `SunkenTemple.Send` warns ONCE per dungeon on a manual Go while DJ's route is on (its arrow and PathLab's
>   goal would both show), and `/dp probe` prints `QR PROBE djRoute=true|false`. Read-only — this addon never
>   starts or stops DJ's route; automatic replans stay silent.
> - Tests: `journal_data.lua` 140 checks (2.x refused, 4.0.1 accepted with its layout label, 5.0.0 refused);
>   `journal_flow.lua` adds the DJ-route Go note and probe line. Gate: 20 Lua suites, Lua 5.1 parse,
>   foreverrules OK, wowlua PASS=5 FAIL=0 SKIPPED=2. Zip `DungeonPreflight-0.8.79-dev.zip` 298,414 bytes,
>   SHA-256 `abc7a96acd3f560cfbaa61167f79a85bef5a7950fd1ea96f61020d3ba0bff271`.
> **Probe owed:** install 0.8.79-dev over DJ 4.0.1, `/reload`, `/dp probe` must print `DungeonJournal=4.0.1`
> and a `djRoute=false` line while DJ's route is off. In the journal Quests panel for Deadmines confirm the
> Dungeon Preflight button still sits right of Track and does not overlap DJ's new route-arrow button.
> `Plan pickups` on Deadmines: an in-progress Defias Brotherhood (142) should now route to the Defias Messenger
> at Westfall 45,69 (DJ 4.0.1 pins it; 3.x left the objective unknown). Optional: turn DJ's route on, press
> `Go pickups`, expect the one-line note about two arrows.
> Cross-session: the `ui-improvements` worktree draft also used 0.8.79-dev; merged into master for 0.8.81-dev
> (see top section).

> **Probes dismissed, 2026-12-26:** the player dismissed the owed in-game probes for 0.8.75 / 0.8.76 / 0.8.77 /
> 0.8.78-dev. Treat them as closed (not verified in game) — do not re-ask for them; a future build needs its own
> probe against that build only.

> **UI improvements, 2026-12-25 (0.8.79-dev; branch `ui-improvements` off master 3e0f650; not merged/pushed):**
> All seven suggestions from the UI review implemented. Two already existed and were
> verified, not duplicated: DONE is already collapsible by default and travel legs
> already show durations. New: panel status shows `Current: Stop N — <npc>` from
> `ns.API().CurrentStop` (secret-safe; missing/secret index = no current step) and
> the current card gets the accent wash/bar while others stay neutral; panel status
> shows owned-PathLab-goal ETA (`Planning…` / `ETA …` / `ETA <time>` / `Arrived`,
> never `ETA -` for foreign goals); one muted map legend line under the canvas
> (`— walk · flight — — boat / tram ··· teleport`); LOCKED sublines
> (`Unlocks after prerequisite quests` when chain depth > 1 — depth is chain depth,
> not a stop number — else `Not taken yet` for takes); HUD first objective is its
> own white FontString, later objectives stay dim, total still capped at 2 lines.
> `render()` stays at 60 upvalues. Tests: new blocks in `dev/tests/sunken_ui.lua`
> (current step/ETA/legend/locked reasons) and `dev/tests/hud.lua` (first-line
> white vs rest dim). Release gate: all 20 Lua suites, Lua 5.1 parse,
> foreverrules OK, wowlua PASS=5 FAIL=0 SKIPPED=2 (screenshot goldens need the
> game PC). Zip 299,096 bytes, SHA-256
> `b96c02823c8133ffe4d55940547d92df8b173c54a92a3dd4574812a909fce26f`.
> **Probe owed:** Install, `/reload`, `/dump (GetBuildInfo())`. Plan pickups then
> Go pickups: status line should name the current stop and show ETA; current card
> highlighted; legend under map; LOCKED sublines present; HUD first objective
> white. Re-bless the `hud-plan` wowlua screenshot golden on the game PC (first
> line is now white). Existing 0.8.77/0.8.78 probes still owed.

> **Performance improvements, 2026-12-24 (0.8.78-dev; merged optimistically; partially tested in game):**
> Player reports Forever 1.60.1, map zooming is much smoother, and Go pickups works.
> Exact client build number and remaining probes below are unverified.
> Based on master 7d7c392. JournalData builds per-read NPC, pin and boss-drop indexes so it
> still sees in-place DungeonJournal changes. Lua 5.1 with real DJ 3.0.14: Deadmines Read
> averaged 75.03 ms before vs 11.58 ms after on the gateway (not an in-client timing).
> Exact LiveRoute search uses bounded timer slices and supports cancellation/replacement;
> the synthetic 12-stop case had a 1.8 ms maximum callback vs ~95 ms baseline on the gateway.
> The panel reuses render objects and masks; repeated identical/zoom/empty renders plateau in
> the fake-frame test. HearthHint scores tours asynchronously, caching directed legs per run;
> advice arrives after the route and is cancelled with it. Tests preserve tour scoring.
> Release gate: 20 Lua suites, Lua 5.1 parse, foreverrules OK. Zip 297,664 bytes, SHA-256
> `f50be78f8c33415d5d959df7df6ed3715961dfaac9ecd5a8eb9700604df4d454`.
> **Probe owed:** Install this branch build, `/reload`, paste `/dump (GetBuildInfo())`.
> Select Deadmines and Plan pickups; pan/zoom and reopen the panel, check route lines, text,
> buttons and hearth advice. Go pickups, accept/turn in a planned quest and confirm PathLab
> advances with `/dp probe` showing `watch=true`; cancel during planning and check BugSack.
> Compare the actual client profiler before/after; gateway numbers do not establish FPS.
> Existing 0.8.77 PathLab goal-swap probe is still owed.

> **Latest update, 2026-12-24 01:20 CET (0.8.77-dev: PathLab goal swap no longer treated as a foreign replace — replans update the goal and keep AutoReplan armed):**
> Player: "Setting the goal on pathlab does not seem to be working after the plan updates."
> Cause (`DungeonPreflight/Nav.lua`): PathLab 3.0.x documents `Subscribe(event, id)` with `"arrived"`,
> `"replaced"`, `"cleared"`, `"route"` and `SetGoal`/`ClearGoal`; its `"replaced"` event is emitted
> synchronously from inside `SetGoal` for the previous goal id (also tested with `nil` id). Our handler ran
> during our own goal swap while `journey.goalID` was still the old goal:
> - on arrival-advance, `OnPathLabEvent` saw `GetGoal().id ~= journey.goalID`, nil'ed `journey`, notified
>   `ended`, then crashed at `journey.index = ...` (nil) — the next-stop goal was sent but the journey state
>   died;
> - on a plan-update re-send (`NavigateRoute` while the journey is live), the sync `"replaced"` echo made Nav
>   notify `changes.ended` with reason `"replaced"`; `AutoReplan.onSpfChange` treated it as "another journey
>   replaced ours", suspended the watch, and `onSuspended` ran `Sunken.Cancel(true)` (plan cleared). Reproduced
>   with a host simulation of the documented API (`scratch/dp_smoke/resend_sim.lua`, `pathlab_sim.lua`):
>   master emits 1 ended change during the re-send and errors on arrival; fixed code emits 0 and advances.
> - `Nav.lua`: new `updatingGoal` guard wraps every `SetGoal`/`ClearGoal` call (`withGoalUpdate`) so their own
>   sync echoes are ignored; `OnPathLabEvent` returns while it is set; arrival advance holds `active = journey`
>   and re-checks after `sendGoal`; id filter treats an unknown goal id (`true`) as wildcard; `cleared`/`replaced`
>   accepts any goal owned by us when our id is `true`; `sendGoal` recovers the id from `GetGoal()` when
>   `SetGoal` answers only `true`.
> - Tests (`dev/tests/pathlab_nav.lua` section 7): sync PathLab fixture emitting `"replaced"` for the previous
>   goal id inside `SetGoal` — arrival advance does not error and reaches stop 2; re-send while live updates
>   the goal, restarts at the new stop 1, emits no ended change, `Ended` stays `none`, `Active` true; the
>   only-`true` SetGoal variant recovers the id from `GetGoal` and advances on arrival. 19 suites + foreverrules OK.
> - Zip `DungeonPreflight-0.8.77-dev.zip` 294,805 bytes, SHA-256
>   `5d9deec13b048059f3fb89848bc8273a52003da38cb5330aaf38f031b85e564f`.
> **Probe owed**: install 0.8.77-dev over 0.8.76-dev + PathLab 3.0.x, `/reload`, Deadmines, `Go pickups`:
> PathLab goal/arrow shows stop 1. Accept/turn in the quest at stop 1 and let the plan update (~1-2s): the chat
> should print `Sent N stops to PathLab.` without `Auto-replan stopped: ownership lost...`, `/dp probe` should
> still show `watch=true everOwned=true suspended=nil`, the panel keeps its new plan, and PathLab's goal moves to
> the new stop 1. Walk to the goal and confirm arrival advances the goal to stop 2 (no Lua error in BugSack).
> If the goal still does not move, paste `/dp probe` plus the last 5 chat lines after the update.

> **Latest update, 2026-12-24 00:53 CET (0.8.76-dev: QuestieDB supplement wired in — free-text objectives/pickups/hand-ins become stops):**
> Player (second log, 23:42): same "No routeable quest steps right now" while 5 Deadmines quests were active
> (142 The Defias Brotherhood, 167 Oh Brother..., 168 Collecting Memories, 2040 Underground Assault,
> 92745 The State of the Mines; state reconstructed from the log: 65/132/135/141 + 92742/92744 completed).
> Cause: DJ only has free-text `objective` for those quests (`no structured objective location`), and the
> reviewed-but-unwired `QuestieSupplement.lua` was never in the TOC or called.
> - `DungeonPreflight.toc`: `QuestieSupplement.lua` added after `JournalData.lua`.
> - `SunkenTemple.lua`: `Sunken.Read()` runs `ns.QuestieSupplement.Apply(snapshot)` in a pcall after
>   `JournalData.Read` (fills take/hand/objective only where DJ is unknown/inside-free; absent QuestieDB
>   leaves the snapshot unchanged). `/dp probe` prints a `QuestieDB supplement=... version=... take= hand= obj=
>   unresolved= reason=` line.
> - `QuestieSupplement.lua`: when no outside objective point exists, the QuestieDB reason is written onto the
>   unknown objective so the plan note says why (e.g. 2040 "QuestieDB only has instance-area presence").
> - `ChainPlanner.lua`: `normalizeQuest` carries `objectivePoints`; `planObjective` routes every usable outside
>   point (label names the target) when the journal objective has no usable stop; inside points alone become
>   an inside note. Covers multi-target objectives (92745 = Kobold Digger + Riverpaw Miner).
> - `dev/tools/release.sh`: `questie_supplement.lua` added to the gate (110 checks).
> - Verification: host smoke with real DJ 3.0.14 data + a facade built from the real QuestieDB 1.1.15 Forever
>   baked metadata (`scratch/dp_smoke/supplement_smoke.lua`, `qdb_facade.lua`): the player's state now yields
>   5 stops — Oh Brother... Foreman Thistlenettle Westfall 42.2,82.6; Collecting Memories Undead Excavator
>   40.6,80.9; The Defias Brotherhood Defias Messenger 45.1,69.3; The State of the Mines Kobold Digger
>   44.6,20.0 + Riverpaw Miner 28.9,48.7. Underground Assault stays unknown with the instance-area reason
>   (it is inside the Deadmines). All 37 DJ dungeons with the facade: 0 failures, take +19, hand +32,
>   objective +119, unresolved 205, conflicts 97.
> - Tests: `chain_planner.lua` 209 checks (section 25 multi-point objectives); `journal_flow.lua` adds the
>   supplement on/off scenario; `journal_data.lua` 119; `questie_supplement.lua` 110; 19 suites + foreverrules OK (rebased on 0.8.75-dev hearthstone work).
> - Zip `DungeonPreflight-0.8.76-dev.zip` 294,295 bytes, SHA-256
>   `7a64469d9885e60fcd56a0b23e783bae6f0489521194a4e117d05991ae78d656`.
> **Probe owed**: install 0.8.76-dev over 0.8.75-dev, `/reload`, `/dp probe` should show
> `QuestieDB supplement=true version=... obj=N` (if it says `false` paste the reason — QuestieDB addon not
> loaded or contract refused). Select The Deadmines, `Plan pickups`: stops for Oh Brother... (Foreman
> Thistlenettle, Westfall 42,82), Collecting Memories (tunnel undead ~41,81), The Defias Brotherhood
> (Defias Messenger, Westfall 45,69), The State of the Mines (Kobold Digger 45,20 and Riverpaw Miner 29,49);
> Underground Assault still notes "objective location unknown (QuestieDB only has instance-area presence)".
> Full client restart not needed. If QuestieDB is not installed the plan keeps the old unknown objectives.

> **Latest update, 2026-12-24 00:50 CET (0.8.75-dev: hearthstone hint prices the real post-run tour — the old "saved" number was inflated):**
> Player: "The heartstone binding recommendations are looking mighty sus." Audit (offline, real DJ 3.0.15
> data + real Travel engine, all flight nodes, Alliance lvl 45, `/run print(GetBindLocation())` = `Lakeshire`)
> found `HearthHint.Compute` summed `max(0, Estimate(entrance->hand) - Estimate(inn->hand))` per outside
> hand-in: every hand-in was priced as its own fresh trip from the dungeon, losing hand-ins were clipped to
> zero, the pickup-route detour to the inn was ignored ("binding there costs nothing"), and the current bind
> was never a baseline. Real vs claimed: Sunken Temple claimed 16m26s saved, real gain of a Gadgetzan bind
> over keeping Stormwind 45s (plus 84s detour); Zul'Farrak claimed 15m23s, binding at Theramore was 6m13s
> WORSE than not hearthstoning; Wailing Caverns 4m31s claimed, 33s worse; Uldaman 9m14s claimed, 3s.
> - `HearthHint.Compute` now prices three options: no hearthstone (entrance -> NN tour over outside hand-ins,
>   legs priced with `noHearth`), keep the current bind (15s cast+load + tour from the resolved bind inn),
>   and bind at candidate inn X (pickup-route detour + 15s + tour from X). Baseline = better of no-hearth /
>   keep-bind; `action="bind"` only when X beats the baseline by `MIN_SAVING` (150s). Signed saving (a
>   losing bind is negative, no clipping). `hint.saving/detour/bindCost/noHearth/keepBind/baseline/
>   baselineLabel/keepInn` carried for the UI/lines; wording now "about XmYYs saved vs <keeping your
>   current bind | no hearthstone> (trip to the inn counted)" and keep lines say "saves about X - under the
>   2m30s bar" or "would cost about X".
> - Bind resolution (`Travel.BindInn`, `Travel/Engine.lua`): `GetBindLocation()` returns a PLACE name
>   ("Lakeshire"), not the innkeeper, so the old `innByName` never matched and `bound_there` never fired.
>   `BindInn` matches innkeeper name, then the subzone name the client reports at each inn's coordinates
>   (`C_Map.GetMapPosFromWorldPos` + `GetMapInfoAtPosition`, localized client strings on both sides), then
>   the zone name. `Travel.ResetBindNames()` test seam. `Engine.Context` still uses the old name-only match
>   on purpose: its start-bind edge would otherwise be priced on EVERY stop-to-stop leg; leaving the engine
>   bind off keeps pair estimates honest until that is gated to player-origin queries.
>   `/dp probe` now prints `Bind: <name> -> <inn> (<zone>)` or `no inn matched`.
> - `Nav.estimate(..., options)` / `Nav.TravelSeconds(from, to, options)` take `{ noHearth = true }`
>   (clones the travel context with `hearthstoneReady=false, bind=nil`).
> - After-run plans no longer show the pre-run hint: `SunkenTemple.Begin` clears `lastHearth` when
>   `phase == "after"` (+ `RestoreSaved` skips a saved hint whose plan phase is `after`).
> - Tests: `dev/tests/hearth_hint.lua` rewritten (tour scoring numbers, keep-bind baseline, detour counted,
>   losing-bind regression where the old clipped sum said 950s and the tour says 35s, negative saving
>   wording, unpriced fallback, Horde faction, Travel.BindInn resolution); `dev/tests/travel_context.lua`
>   adds `Lakeshire -> Innkeeper Brianna` via the client subzone name + innkeeper/zone/unknown cases.
>   18 suites + foreverrules OK. Zip `DungeonPreflight-0.8.75-dev.zip` 280,673 bytes, SHA-256
>   `0f7390a244ef9dd8d46626fc21c874a246baaee09734088bd2871eb5ffee1e20`.
> **Probe owed**: install `DungeonPreflight-0.8.75-dev.zip` into `_forever_\Interface\AddOns\DungeonPreflight`,
> `/reload`; run `/dp probe` and read the `Bind:` line — it must say `Lakeshire -> Innkeeper Brianna (Redridge
> Mountains)`; if it says `no inn matched`, paste that line (the client may not expose a subzone map for
> Lakeshire and we need a town-name table instead). Then `Plan pickups` on a dungeon with outside hand-ins:
> the HEARTHSTONE block either says `Keep your bind: ...` or quotes a saving with `vs keeping your current
> bind` / `vs no hearthstone` and `(trip to the inn counted)`; `/dp back` (hand-in plan) shows no
> HEARTHSTONE block.

> **Latest update, 2026-12-24 00:22 CET (0.8.74-dev: chain hand-ins resolve from DungeonJournal maps again — the Defias Brotherhood / Westfall chain works):**
> Player bug: "I have many sub chain-quests hand ins ready but the addon fails to include them in a plan."
> Pasted plan (Deadmines, lvl 15 Alliance, DJ 3.0.14, matching state: 65 completed, 132 ready to hand in,
> 167/168/2040/92745 in progress, 92742/92744 completed): `No actionable stops ... (18 blocked, 3 unavailable,
> 4 in progress)` with `The Defias Brotherhood — hand-in location unknown; no stop planned (no structured
> turn-in location)` — reproduced to the line against real DJ 3.0.14/3.0.15 data in a host smoke
> (`scratch/dp_smoke/deadmines.lua`).
> - Cause, `DungeonPreflight/JournalData.lua`:
>   1. `knownJournalHand` treated tiny rounded-coordinate differences between maps of the SAME NPC as a
>      conflict (`Gryan Stoutmantle` is recorded as 56.2,47.6 / 56.3,47.5 / 56.4,47.5 across DJ maps) and
>      returned nil -> "no structured turn-in location" for 132/141/155/166.
>   2. `stopFromMap` only derived an NPC name from `targetName` or a `Label — Zone` prefix, so plain-name
>      labels (`QUEST_START_MAPS[166] label = "Gryan Stoutmantle"`, `[167]/[168] "Wilder Thistlenettle"`,
>      `[214] "Scout Riell"` on DJ 3.0.14) had `npc = nil` and were skipped by the NPC matcher.
>   3. The same-NPC pickup/turn-in shortcut compared whole strings (`"Gryan Stoutmantle, Sentinel Hill tower,
>      Westfall (56.4, 47.5)"` vs `"Gryan Stoutmantle, Sentinel Hill, Westfall"`) instead of the leading NPC
>      name, so Q166's hand-in never reused its own Gryan pickup stop.
> - Fix (all in `JournalData.lua`): `stopFromMap` uses a plain label (no em-dash) as the NPC name; `knownJournalHand`
>   collects all exact/titled NPC map matches and accepts them when same mapID and within 2.0 percentage points
>   (same tolerance as QuestieSupplement's `CLOSE_PLACE`), picking a deterministic representative; genuinely
>   different places (the existing .4 vs .8 conflict test) still stay unknown; the same-npc shortcut now compares
>   `firstSegment` (leading NPC name) and emits `source = "same-npc"`.
> - Real-data effect (DJ 3.0.14 and 3.0.15, all dungeons): hand-ins resolved 620 -> 656, hand unknown 120 -> 84,
>   take unknown 51 -> 50, objective unknown 552 -> 549. Deadmines now leaves only 92750 (turn-in text
>   "Stormwind Intelligence, Stormwind" — DJ has no map for that NPC anywhere; still reported unknown).
>   Player's state now plans `hand in The Defias Brotherhood — Gryan Stoutmantle Westfall 56.2,47.6`; if
>   167/168/2040/92745 are ready in the log they resolve too (Wilder Thistlenettle 70.3,40.8 x2, Shoni
>   63.0,34.0, Alba Fairmoon 52.4,53.0).
> - Tests (`dev/tests/journal_data.lua`): plain-label map locates a turn-in; rounded duplicates resolve while a
>   genuine disagreement stays unknown; same leading NPC name reuses the pickup stop while a different NPC does
>   not. Journal data suite 119 checks; 18 suites + foreverrules OK.
> - Zip `DungeonPreflight-0.8.74-dev.zip` 278,360 bytes, SHA-256
>   `864fd260cac00cdb60542ced9a4ec0df2387d7e3646e2333044c607c9f819730`.
> **Probe owed**: install 0.8.74-dev, `/reload`, select The Deadmines, press `Plan pickups`: the note
> "The Defias Brotherhood — hand-in location unknown" is gone and the plan lists `hand in The Defias
> Brotherhood — Gryan Stoutmantle` (Westfall ~56,47); any other Completed chain quest in the log now shows a
> hand-in stop instead of "hand-in location unknown". Still-unresolved hand-ins only remain where DJ has no
> coordinates at all (e.g. 92750 "Stormwind Intelligence").

> **Latest update, 2026-12-24 00:10 CET (0.8.73-dev: GitHub release workflow can upload to CurseForge automatically):**
> Player: asked whether the GitHub workflow can publish to CurseForge too.
> - `.github/workflows/release.yml`: new step `Upload to CurseForge` after `Publish GitHub release`.
>   Reads the project id from the toc (`## X-Curse-Project-ID:` = 1898590), resolves the WoW Forever
>   1.60.1 game-version id from `GET https://wow.curseforge.com/api/game/versions` (type 88568, name
>   1.60.1), builds `cf-metadata.json` (display name `Dungeon Preflight <ver>`, markdown changelog =
>   the GitHub release notes, `relations` → DungeonJournal 1707971 requiredDependency) and POSTs
>   multipart `metadata` + `file` to `https://wow.curseforge.com/api/projects/<id>/upload-file` with
>   `X-Api-Token`. Release type: `-dev`/`-beta` → beta, `-alpha` → alpha, otherwise release; override
>   with repository variable `CF_RELEASE_TYPE`. Fails the job if the API returns no file id.
> - No secret in the repo yet: the step logs "skipped" and exits 0 unless the Actions secret
>   `CURSEFORGE_TOKEN` exists (generate at authors.curseforge.com/#/settings/api-tokens). Actions on
>   this repo are currently blocked anyway ("job was not started because your account is locked due
>   to a billing issue" on the v0.8.64-dev run) — fix GitHub billing before relying on any workflow run.
> - README Development section documents the CurseForge upload step and both settings.
> - Second tag run (`fa7d541`): build + GitHub release OK (release `v0.8.73-dev` now exists with the
>   277,838-byte zip); `Upload to CurseForge` got HTTP 400 from `upload-file` (response body swallowed).
>   CurseForge step now prints HTTP code + response body + metadata on failure; release step made
>   idempotent. Third tag run (`e89b2da`) returned the body: `Invalid type. Expected Integer but got
>   String. Path 'relations.projects[0].projectID'` — `projectID` is now the integer 1707971.
> - Tests: unchanged (workflow only); 18 suites + foreverrules OK; zip rebuilt 25 files.
> - Zip `DungeonPreflight-0.8.73-dev.zip` 277,838 bytes, SHA-256
>   `83c504ed16fb0bfa0d0565d1a6ae8b63555724136e2d9e124fdf89a2602a86e7`.
> - Final tag run (#5, `80ec1c9`): all steps green. GitHub release `v0.8.73-dev` is live (asset
>   277,838 B, sha256 matches); GitHub Actions runs again (billing fixed) and `CURSEFORGE_TOKEN`
>   secret is configured. CurseForge upload succeeded: HTTP 200 `{"id":10562256}` for project
>   1898590 — file **10562256**, releaseType `beta`, gameVersion `1.60.1` (id 17053), required
>   dependency DungeonJournal attached; auto-publishes once moderation approves. Note: moving a tag
>   that already has a release leaves the release as a draft (`releases/edit/untagged-...`); it was
>   published by hand from the GitHub UI after the last tag move.
> - Fix after the first tag run (Actions: billing fixed, `v0.8.73-dev` run 51456944188): `Build addon zip`
>   failed because the Media loop variable `name` shadowed the zip filename (`getsize('LogoMinimap.tga')`).
>   Loop variable renamed to `entry` (workflow + release.sh); tag `v0.8.73-dev` moved to the fixed commit.

> **Latest update, 2026-12-23 23:50 CET (0.8.72-dev: addon logo in the panel header + minimap icon; CurseForge project ID in the toc):**
> Player: reuse the CurseForge avatar artwork inside the addon too, including the minimap icon; and add
> `## X-Curse-Project-ID: 1898590` for the next release (the project was created 2026-12-23 as Unlisted,
> file `Dungeon Preflight 0.8.70-dev` submitted and Under Review).
> - `DungeonPreflight/Media/Logo.tga` (128x128 RGBA, rounded square, transparent corners) and
>   `DungeonPreflight/Media/LogoMinimap.tga` (64x64 RGBA, circular mask) built from the 1024px avatar
>   artwork (box-downsampled; TGA top-left origin, 32-bit). Texture paths are built at runtime as
>   `Interface\AddOns\<loaded addon folder>\Media\Logo[Minimap]` so any install folder resolves them.
> - `DungeonPreflight/SunkenUI.lua`: the panel header draws the 24px logo at TOPLEFT (12,-9); the brand
>   caption and dungeon title shift from x=12 to x=44; the logo hides in minimized mode; the minimap
>   button texture is now `Media\LogoMinimap` (old flat accent square kept only as SetTexture fallback).
> - `dev/tools/release.sh` + `.github/workflows/release.yml`: the zip now also bundles `DungeonPreflight/Media/*`
>   (the toc only lists Lua files, so textures are added by walking `Media/`; 25 files total).
> - `DungeonPreflight/DungeonPreflight.toc`: `## Version: 0.8.72-dev` + `## X-Curse-Project-ID: 1898590`.
> - Tests (`dev/tests/sunken_ui.lua`): asserts the header logo texture (24px) and the minimap button's
>   `Media\LogoMinimap` texture. 18 suites + foreverrules OK.
> - Zip `DungeonPreflight-0.8.72-dev.zip` 277,838 bytes, SHA-256
>   `8e024681882e0136543fed9f417496fd386128afc57ee3feb71148e6a1a2dce2`.
> **Probe owed**: install 0.8.72-dev (keep `DungeonPreflight\Media\` beside the toc), `/reload`: the panel
> header shows the gold-on-dark logo left of "Dungeon Preflight"/dungeon title; minimize hides it; the
> minimap button shows the round logo (tooltip unchanged) and clicking it toggles the panel. If a texture
> is blank, confirm the install folder holds `Media\Logo.tga` + `Media\LogoMinimap.tga` and run `/dp probe`.

> **Latest update, 2026-12-23 23:18 CET (0.8.71-dev: DJ 3.x breadcrumb table (`QUEST_BREADCRUMBS`) is honoured):**
> Player: after 0.8.70 "Speak with Shoni" was still in the plan (non complete). Cause: DungeonJournal 3.0.14/15
> does not put standard breadcrumbs in `QUEST_PREREQ_CHAINS` as `breadcrumb = true` steps (that only happens
> for a few inline ones). It keeps `FDJ.QUEST_BREADCRUMBS` keyed by follower quest (`[2040] = {{ id = 2041,
> name = "Speak with Shoni" }}`) and appends the crumb to the dungeon's quest list with `hideFromMainList = true,
> dungeonStep = false` (verified in the 3.0.14 and 3.0.15 Forever zips: `Data/Breadcrumbs.lua`). So 2041 arrived
> in DP's snapshot as an ordinary candidate with no `optional`/`breadcrumb` flag, and the 0.8.70 planner skip
> never saw it.
> - `DungeonPreflight/JournalData.lua`: after the existing inline-chain breadcrumb pass, fold in
>   `fdj.QUEST_BREADCRUMBS` (each crumb id gets `breadcrumb/optional = true`, `suppressedBy` includes the
>   follower and the follower's first non-breadcrumb chain step like `FDJ.CrumbLost`), plus
>   `fdj.IsBreadcrumbQuest(id)` when the function exists, plus a raw/detail `breadcrumb`/`isBreadcrumb` flag.
> - Tests (`dev/tests/journal_data.lua`): QUEST_BREADCRUMBS fixture where the crumb is a hidden dungeon
>   candidate and not a chain step → optional/breadcrumb flags, suppressedBy, no prerequisite derivation.
>   18 suites + foreverrules OK.
> - Zip `DungeonPreflight-0.8.71-dev.zip` 263,596 bytes, SHA-256
>   `83074f2ba84c167515408e21bad517c52c87decd6a1ba73e2ead56f9c47818a8`.
> **Probe owed**: install 0.8.71-dev over 0.8.70-dev, `/reload`, select Deadmines, press `Plan pickups`:
> "Speak with Shoni" is gone from NEXT / LOCKED / the route (no Gnoarn stop in Ironforge); Underground
> Assault is still there. Also open Gnomeregan (crumbs 2923/2925/2931) and confirm none of them appear as steps.

> **Latest update, 2026-12-23 23:25 CET (0.8.70-dev: breadcrumb quests are never routed):**
> Player: DP was suggesting breadcrumb pickups (e.g. "Speak with Shoni", Deadmines breadcrumb to
> "Underground Assault"). A DungeonJournal `breadcrumb` step is an optional lead-in, so the plan must not
> send the player to it.
> - `DungeonPreflight/ChainPlanner.lua`: in `Actions`, any non-completed `quest.optional` (DJ breadcrumb)
>   is recorded in `result.skipped` (`{ optional = true, breadcrumb = true, by = ... }`) instead of being
>   planned — no pickup, objective or hand-in stop, no blocked/unknown entry, and an active breadcrumb in
>   the log is skipped the same way. Completed breadcrumbs still show in `completed`. `Forecast` no longer
>   adds optional quests to the locked future steps. Completion counting already excluded optional.
> - Tests (`dev/tests/chain_planner.lua` section 22): unsuppressed breadcrumb has no action/stop and is an
>   optional skip, Forecast omits it, active breadcrumb is skipped, follower pickup still available without
>   the breadcrumb, completed follower still completes the plan. 18 suites + foreverrules OK.
> - Zip `DungeonPreflight-0.8.70-dev.zip` 263,119 bytes, SHA-256
>   `6b57e106e2eafcae74cf16240f86d98c9d9bf1888d7eae0764e5005b018aa401`.
> **Probe owed**: install 0.8.70-dev over 0.8.69-dev, `/reload`, select Deadmines (or any dungeon with a
> breadcrumb), press `Plan pickups` / `Go pickups`: "Speak with Shoni" is no longer in the steps (Deadmines
> plan starts with Underground Assault / the other quests), DONE/LOCKED show no breadcrumb entry, and the
> route no longer stops at Gnoarn in Ironforge for it. Check one other dungeon whose DJ chain has a
> breadcrumb and confirm the plan still lists its follower pickup.
> **Latest update, 2026-12-23 23:20 CET (0.8.69-dev: fix blank Mark button icon on the HUD):**
> Player screenshot: the third HUD header button showed an empty plate. `SetRaidTargetIconTexture(icon, 1)` only
> picks the symbol's texcoord cell; it does not assign the texture, so calling it on an untextured region left the
> icon blank (the fallback branch that set the sheet was skipped because the pcall succeeded).
> - `DungeonPreflight/Hud.lua` `createMarkButton`: assigns `Interface\TargetingFrame\UI-RaidTargetingIcons`
>   first, then calls `SetRaidTargetIconTexture(icon, 1)` for the cell (fallback `SetTexCoord(0, 0.125, 0, 1)`).
> - Tests (`dev/tests/hud.lua`): fake `SetRaidTargetIconTexture` now mirrors the client (cell only, no texture);
>   asserts the button sets the sheet path and the Star cell. 18 suites + foreverrules OK.
> - Zip `DungeonPreflight-0.8.69-dev.zip` 263,026 bytes, SHA-256
>   `22697509a5d634bfddb95d5ad0710ab9e1025a4f3cddc1f87d111aa26bdf23c5`.
> **Probe owed**: install 0.8.69-dev, `/reload`: the Star icon is visible on the left HUD button; clicking it still
> runs the `/tm` marker macro as in 0.8.68-dev.

> **Latest update, 2026-12-24 00:05 CET (0.8.68-dev: HUD target-marker button tags the current step's quest NPC):**
> Player: add a HUD button to tag the quest NPC with a target marker (to test before cutting a release).
> - `DungeonPreflight/Hud.lua`: new third header icon button `Mark` (20px EUI Quickdraw plate, Star raid-target
>   icon via `SetRaidTargetIconTexture(icon, 1)` with sheet fallback `Interface\TargetingFrame\UI-RaidTargetingIcons`
>   + texcoord cell 0..0.125). It is a `BackdropTemplate,SecureActionButtonTemplate` macro button
>   (`RegisterForClicks("AnyDown")`, `useOnKeyDown=true`, `type="macro"`) running the localized target-marker
>   slash command (`SLASH_TARGET_MARKER1`, fallback `/tm`): left click `[@"..unit..",exists] !1 [@target,exists] !1`,
>   right click `0` clear. Unit resolution per refresh (`markButtonTarget`): current `target` or `mouseover` if their
>   `UnitName` matches the step NPC, else the first `C_NamePlate.GetNamePlates()` entry whose unit name matches;
>   no match falls back to `[@target,exists]`. Macrotext attributes only updated when changed and never in
>   combat (secure attribute lockout); tooltip names the NPC and states right-click clears. Plate accent-lights
>   when `GetRaidTargetIndex(unit) == 1`. Button shown only when the model has an NPC name; `etaFs` now anchors
>   left of the Mark button.
> - README HUD bullet updated (three header icon buttons).
> - Tests (`dev/tests/hud.lua`): fake gains `RegisterForClicks`/`SetAttribute`/`GetAttribute` and substring
>   BackdropTemplate match; target-marker stubs; new section asserts secure macro button, Star icon, target
>   fallback without a nameplate, nameplate-by-unit match (`@nameplate5` + target fallback), right-click clear,
>   tooltip naming, target-matches-NPC case and accent-lit active plate. 18 suites + foreverrules OK.
> - Zip `DungeonPreflight-0.8.68-dev.zip` 262,928 bytes, SHA-256
>   `7aba8cca5072a479d2dfad7af55f33b5044a41d44490d622209c17ed8dd31770`.
> **Probe owed**: install 0.8.68-dev, `/reload`, have a plan/HUD step on an NPC stop (e.g. Shoni the Shilent).
> A third Star icon appears left of the map icon. Stand near the NPC without targeting: click Star -> marker lands
> on the NPC (`[@nameplateN]` path; if no nameplate is visible, target the NPC first -> falls back to `@target`).
> Right-click clears it. Verify secure macro accepted the `@nameplateN` token in this client; if not, tell me and
> I will switch to a target-only / pre-target macro (`/target <npc>` + `/tm !1`).

> **Latest update, 2026-12-23 23:35 CET (0.8.67-dev: auto-resume a running journey after /reload or relog):**
> Player: "should I re-plan after a reload? can't this be automated? users will get confused". A running journey
> (STEP n/n, PathLab goal or pins + AutoReplan watch) lives in memory only and was dropped to a NEXT preview on
> /reload, requiring a manual Go pickups.
> - `DungeonPreflight/SunkenTemple.lua`: savedState gains `journeyActive = true` when `Send` succeeds (persisted,
>   cleared in `Cancel`); `RestoreSaved` restores the flag. A lazy `ns.API().Subscribe` listener clears the flag
>   and persists when Nav reports `changes.ended` (arrived / cancelled / replaced / cleared), so a finished
>   journey never auto-resumes later. New `Sunken.AutoResume()` (called by Core on PLAYER_LOGIN /
>   PLAYER_ENTERING_WORLD, not ADDON_LOADED): if savedState.journeyActive and a restored plan exist and no watch
>   is running, sets `resumePending` (which makes `previewEligible()` return nil so the preview catch-up cannot
>   race it) and 1.5s later `resumeTry()`: defers while pricing / position unavailable / in combat / snapshot
>   or actions unavailable (2s retries, max 15), then calls `Sunken.Begin(phase, true, {silent=true})` - the
>   same path as Go pickups: re-prices from the current position, sends the route, re-arms AutoReplan. A
>   preview-only plan has no marker and is never auto-sent.
> - `DungeonPreflight/Core.lua`: login handler calls `AutoResume` then `PreviewWatch` on PLAYER_LOGIN /
>   PLAYER_ENTERING_WORLD.
> - Tests (`dev/tests/auto_flow.lua`): preview saved without marker / AutoResume ignores previews; Send sets
>   journeyActive; simulated reload (watch + in-memory journey + plan cleared, savedState kept, RestoreSaved)
>   -> AutoResume re-sends the route, re-arms AutoReplan, keeps the marker; `changes.ended` clears the marker.
>   18 suites + foreverrules OK.
> - Zip `DungeonPreflight-0.8.67-dev.zip` 261,453 bytes, SHA-256
>   `e96095a369f8814b93ac113ee57efaa85c2387da11b25beceb5ff52e008eccfd`.
> **Probe owed**: install 0.8.67-dev, study a dungeon with a plan, press Go pickups (HUD STEP 1/n), then `/reload`:
> ~2s after login the journey should re-send itself (chat: "Sent N stops to PathLab." / "Sent N stops: native map
> pin per stop..."), HUD shows STEP 1/n again and /dp probe shows watch=true. A preview plan (NEXT n/n, no Go
> pressed) reloads as a preview and is NOT auto-sent. Cancelling journey or finishing the route, then reloading,
> must stay a preview (no auto-resend).

> **Latest update, 2026-12-23 23:10 CET (0.8.66-dev: fix HUD-only preview not advancing after accepting an objective with the panel closed):**
> Player report: accepted step 1 of a The Deadmines plan while following the HUD with the main panel closed; the plan
> stayed on step 1. Later accepting step 2 with a running journey worked (probe: watch=true everOwned=true
> suspended=nil). Root cause: `previewEligible()` in `DungeonPreflight/SunkenTemple.lua` required
> `ns.SunkenUI.IsOpen()`, so the quest-progress preview watcher (no journey running, HUD shows NEXT n/n) only
> fired while the panel was open. A HUD-only preview never replanned on QUEST_ACCEPTED / quest progress.
> - `DungeonPreflight/SunkenTemple.lua`: `previewEligible()` now only needs an existing preview
>   (`Sunken.lastPlan` or `Sunken.lastActions`) with a before/after/both phase, no AutoReplan watch and not
>   pricing - panel open or closed. Added `Sunken.PreviewWatch()` (ensures the preview frame and runs one
>   catch-up pass) and `Begin` always arms the preview frame (non-automatic runs). Preview tick still never
>   sends a PathLab goal and stays silent.
> - `DungeonPreflight/Core.lua`: calls `Sunken.PreviewWatch()` after `RestoreSaved` on PLAYER_LOGIN /
>   PLAYER_ENTERING_WORLD (not ADDON_LOADED) so a saved plan restored at login follows quest progress on the HUD.
> - `DungeonPreflight/SunkenUI.lua`: `Refresh` only re-renders the panel while it is open (`frame and isOpen`);
>   the HUD-only preview watch would otherwise redraw a hidden panel (allocating pooled frames) on every quest
>   event. HUD refresh still runs always.
> - Tests (`dev/tests/auto_flow.lua`): new HUD-only preview case with `IsOpen=false` (quest/bag progress
>   re-prices the preview and refreshes while panel closed, never navigates) plus PreviewWatch restored-plan
>   catch-up. 18 suites + foreverrules OK.
> - Zip `DungeonPreflight-0.8.66-dev.zip` 260,721 bytes, SHA-256
>   `c75eeba34716e35b301cc266943af08a4da49faaf5235d14c8fabf89f3f9041a`.
> **Probe owed**: install 0.8.66-dev, `/reload`, price a plan (HUD shows NEXT 1/n), close the panel, accept the
> quest for step 1 -> after ~1s the HUD refreshes to the next actionable stop (silent, no PathLab goal while
> preview); with a running journey (STEP n/n) accepting at a stop still auto-replans as before.

> **Latest update, 2026-12-23 22:50 CET (0.8.65-dev docs: GPL-3.0 stated explicitly, README screenshots added, GitHub release workflow; master pushed to github.com/pyrho/DungeonPreflight):**
> - License: `DungeonPreflight.toc` `X-License: GPL-3.0-only` (was GPL-3.0-or-later), README + THIRD_PARTY say
>   GNU GPL v3.0 (vendored SPF travel data stays GPL-3.0-or-later, used under GPLv3). `LICENSE` file unchanged
>   (already the full GPLv3 text). Version bumped to 0.8.65-dev so the next zip is not a silent variant of the
>   published 0.8.64-dev asset. Local zip `DungeonPreflight-0.8.65-dev.zip` 260,376 bytes, SHA-256
>   `b7962cd79bda081ac747eda20c01818e525ac62f50ca670acfbaf39d770310e9`.
> - Remote: `origin ssh://git@github-dungeonpreflight/pyrho/DungeonPreflight.git` (new deploy key
>   `~/.ssh/dungeonpreflight_deploy_ed25519`, alias `github-dungeonpreflight`, write access). Repo's
>   GitHub-generated MIT initial commit was merged with `--allow-unrelated-histories`, keeping GPLv3 LICENSE.
>   Release v0.8.64-dev published with asset `DungeonPreflight-0.8.64-dev.zip` (260,379 bytes,
>   sha256 dc5921bd...bfe2a2) via browser; `.github/workflows/release.yml` publishes on `v*` tags, but GitHub
>   Actions is BLOCKED on the account ("account is locked due to a billing issue") until billing is fixed.
> - README: rewritten for a public repo (features, requirements, generic install, usage/buttons/commands/map
>   controls, estimate model, data/credits, development, disclaimer) + Screenshots section with
>   `docs/screenshots/main-panel.png`, `hud.png`, `hud-map.png` (player screenshots, 0.8.64-dev in game).

> **Latest update, 2026-12-23 21:35 CET (0.8.64-dev: hero empty states (no dungeon / no plan yet) hide the map panel and action bar; primary button restyled dark-teal + white label; branch `fix/ui-feedback`):**
> Player: for BOTH empty states do not show the right world map panel - use centred hero text with a single CTA.
> And the Go pickups button (primary style) still looked like a bright accent slab with black outlined text.
> - `DungeonPreflight/SunkenUI.lua`:
>   - `heroMode` in render: full panel (not map-only), `Sunken.pricing == nil`, and either no dungeon selected or
>     dungeon selected with neither `lastActions` nor `lastPlan`. In heroMode the list scroll, map scroll/holder
>     and divider are hidden, the four bottom action buttons are hidden, the status subtitle is left empty, and
>     the render returns before the list-column and map layout code. One centred block is drawn on `frame`:
>     48x2 accent rule at y=234, 22px accent title at y=248, 12px centred muted body at y=292 (width 560),
>     and a single 200x30 primary CTA at (380,-346) with `qrText = "hero:<label>"` for tests.
>     - No dungeon: title "Pick a dungeon", body "Open the Dungeon Journal, choose a dungeon, then press the gold
>       Dungeon Preflight button in its header to plan and preview its route here.", CTA "Open Dungeon Journal".
>     - Dungeon selected, no plan: title "No plan yet", body "Press Plan pickups to route this dungeon's quests and
>       price the travel order; full notes still print in chat.", CTA "Plan pickups".
>     - Leaving heroMode re-shows listScroll/mapScroll/mapHolder/divider; `setMinimized` explicitly shows
>       mapScroll/mapHolder so map-only mode still works from an empty state. Panes exposed on `U.listScroll`,
>       `U.mapScroll`, `U.mapHolder`, `U.dividerTex` (render is at the 60-upvalue limit).
>   - Primary button style (`flatButton`): dark plate washed with the live accent at 24% (36% hover, 10% dimmed):
>     (0.085 + r*k, 0.09 + g*k, 0.105 + b*k) at 0.96 alpha, label white (0.96, 0.96, 0.97). No more bright accent
>     fill with dark outlined text. Outline/quiet/danger unchanged; hero CTA and Go pickups both use it.
> - Tests (`dev/tests/sunken_ui.lua`): primary plate wash values + not-raw-accent + white label; empty-state block
>   rewritten for the hero (title font 22px accent at y=-248, body copy, no map title/placeholder, no "0 stops",
>   hero:Open Dungeon Journal CTA position/style/white label, bottom bar hidden, CTA click still opens journal);
>   no-plan state asserts hero "No plan yet" + body + hero:Plan pickups CTA + hidden bottom bar. 18 suites +
>   foreverrules OK.
> - Zip `DungeonPreflight-0.8.64-dev.zip` 260,379 bytes, SHA-256
>   `dc5921bde2612ea829c3dff9135bd63f70f6e5491a67bc2c2c733136c6bfe2a2`.
> **Probe owed**: install, `/reload`, open with no dungeon -> whole panel is one centred hero (accent rule,
> "Pick a dungeon", body, one accent-washed white-text "Open Dungeon Journal" button), no right map, no bottom
> bar; pick a dungeon without a plan -> hero "No plan yet" + single "Plan pickups" CTA, no map panel; press it ->
> normal two-column layout returns with map; on a planned dungeon "Go pickups" is a dark accent-tinted button
> with white text.

> **Latest update, 2026-12-23 21:20 CET (0.8.63-dev: empty state redesign - no duplicated status, centred pick-a-dungeon card with outlined CTA, clean map placeholder; branch `fix/ui-feedback`):**
> Player screenshot of the 0.8.62 empty state: header title "No dungeon selected" repeated in the status line and
> again in the list column ("No dungeon selected."), a bright accent slab CTA with dark outlined text, an
> empty map column carrying two floating labels ("World map - route overview" / "No dungeon selected - open
> Dungeon Journal"), and the left column box stopping short of the column height.
> - `DungeonPreflight/SunkenUI.lua`:
>   - Status line: when no dungeon is selected the subtitle is left empty (the 15px title carries the status
>     once; the minimized strip still reads "Dungeon Preflight - no dungeon selected").
>   - List column empty state: compact centred card (338x164 at y=139, neutral card wash 0.13/0.14/0.165 @0.80
>     with a 1px accent top rule): accent 14px heading "Pick a dungeon", two centred 12px muted lines
>     ("Open the Dungeon Journal and choose a dungeon." / "Then press the gold Dungeon Preflight button in
>     its header."), and the "Open Dungeon Journal" CTA centred at 190x28 in the `outline` style (dark plate,
>     accent label) instead of the bright primary slab. The column frame now fills the 454px scroll viewport
>     when empty.
>   - Map column: title, caption and their scrims are skipped when no dungeon; one centred dim hint
>     ("Route map appears once a dungeon is selected") sits in the middle of the plot area.
> - Tests (`dev/tests/sunken_ui.lua`): empty state asserts exactly one "No dungeon selected" status text,
>   the new heading/two guidance lines and map placeholder, no floating title/caption, CTA style `outline`
>   with an accent label (not black text). 18 suites + foreverrules OK.
> - Zip `DungeonPreflight-0.8.63-dev.zip` 259,915 bytes, SHA-256
>   `2b8320adf3fac904f70dd125f8724345889e143d62eeed0c249e5e053e701017`.
> **Probe owed**: install, `/reload`, open the panel with no dungeon selected (fresh install / clear the
> saved dungeon): header reads brand + "No dungeon selected" with no second line; left column shows the
> centred "Pick a dungeon" card with two lines and the outlined "Open Dungeon Journal" button (accent text on
> dark, not cyan slab); right map area is empty except one dim centred "Route map appears once a dungeon is
> selected"; clicking the button still opens the Dungeon Journal and hides the panel.

> **Latest update, 2026-12-23 21:02 CET (0.8.62-dev: fix two 0.8.60 PoC defects seen in game - black Go pickups / empty-state CTA, black stop-1 badge; branch `fix/ui-feedback` off `rename/dungeon-preflight`):**
> Player screenshot (0.8.60 PoC in game): "Go pickups" black label on the skin's dark fill, the empty-state
> "Open Dungeon Journal" CTA black text with black outline, and the stop-1 badge a black disc with a white
> numeral. Both had one cause each:
> - `DungeonPreflight/SunkenUI.lua` `flatButton`: EUI's restrip (`WSkin.Restrip` -> `FadeRegions`, fired on
>   loot / mail / calendar updates) alpha-fades every direct texture on a skinned button it was not told to
>   keep; our accent/outline/danger plate was a plain texture on the button, so it vanished in game (static
>   tests could not see it). The plate is now created BEFORE `skin.Button` and passed as a kept region:
>   `b.qrPlate = bg; skin.Button(b, { "qrPlate" })`, and `applySkinToFrame` passes the same key list (panel
>   built before the skin callback). Plate stays at BACKGROUND sublevel 2, above EUI's fill/below its border
>   and the OVERLAY label.
> - `chip()`: the Blizzard minimap backdrop texture (`UI-Minimap-Background`) is dark, so stop 1's
>   vertex-coloured accent multiplied to black, and the `MiniMap-TrackingBorder` ring left a stray arc.
>   Chips are now drawn with the same masked `disc()` helper as the leg dots: stop 1 = solid accent disc
>   with dark numeral (`0e0f13`), later stops = near-black disc (0.055, 0.060, 0.075, 0.95) with white
>   numerals; 18px, centre x=23 in the card's left gutter, vertically centred on the 22px title line.
> - Tests (`dev/tests/sunken_ui.lua`): fake skin `Button(b, keepKeys)` now records skinned buttons and
>   `euiRestrip()` simulates EUI's texture fade; asserts every action plate is a kept region and the
>   primary accent fill survives. Chip assertions rewritten (accent vs near-black masked discs, dark stop-1
>   numeral vs white later numerals, no minimap backdrop/tracking textures); mask delta 11 -> 13. 18 suites
>   + foreverrules OK.
> - Zip `DungeonPreflight-0.8.62-dev.zip` 259,568 bytes, SHA-256
>   `032f3272577c599f7f28d659aca413c0a73c086d8f13943eda08d9c1c74cc56f`.
> - Branch `fix/ui-feedback` is one commit on `rename/dungeon-preflight` (0.8.61-dev + 0.8.60 PoC); not
>   merged, `master` untouched.
> **Probe owed**: install, `/reload`, open the panel on a dungeon with stops: "Go pickups" shows a bright
> accent fill with dark text; the empty state (no dungeon selected) shows the accent "Open Dungeon
> Journal" button with dark text, no black-on-black; stop 1 badge is a clean accent circle with a dark
> numeral, badges 2+ dark circles with white numerals, no stray ring arc.

> **Latest update, 2026-12-23 19:40 CET (0.8.61-dev: renamed QuestRoute -> Dungeon Preflight, branch `rename/dungeon-preflight`):**
> Player: "QuestRoute" is already taken (CurseForge: QuestRouteForever, QuestRoute Atlas, orwick12/QuestRoute,
> QuestieRoute, QuestRunner). Picked **Dungeon Preflight**; CurseForge slug `dungeon-preflight` returned 404
> (free) on 2026-12-23. "Runbook" (Gchris) and "Dungeon Errands" (rexxa) were checked and are taken.
> - Renamed everywhere: `QuestRoute/` -> `DungeonPreflight/`, `QuestRoute.toc` -> `DungeonPreflight.toc`
>   (`## Title: Dungeon Preflight`, `## SavedVariables: DungeonPreflightDB`), addon name `DungeonPreflight`,
>   frame globals (`DungeonPreflightHudFrame`, `DungeonPreflightSunkenFrame`, `DungeonPreflightMinimapButton`,
>   `DungeonPreflightFrame`), EUI unlock key `DungeonPreflightHud` label "Dungeon Preflight HUD" group
>   `DungeonPreflight`, PathLab owner `DungeonPreflight` (Nav/AutoReplan/Planner/Hud/SunkenTemple), skin key,
>   QuestieDB addon name, chat prefix/brand caption/minimap tooltip "Dungeon Preflight", DJ header button text
>   "Dungeon Preflight" (width 118 -> 140), README, THIRD_PARTY, dev/tests, dev/tools/release.sh.
> - Slash (`DungeonPreflight/Core.lua`): `/dp` + `/dungeonpreflight` primary; `/qr` and `/questroute` stay as
>   legacy aliases; help prints `/dp` commands and notes the alias.
> - Legacy save: `ns.BindDB()` in Core.lua copies missing keys from a `QuestRouteDB` global (present only if the
>   player copies `WTF\Account\<acct>\SavedVariables\QuestRoute.lua` to `DungeonPreflight.lua`) into
>   `DungeonPreflightDB`, then clears it; called from the ADDON_LOADED / PLAYER_LOGIN event handler.
> - Tests: `journal_flow.lua` adds legacy DB migration + slash alias assertions; `sunken_ui.lua` and
>   `auto_replan.lua` strings updated for the spaced display name. 18 suites + foreverrules OK.
> - Zip `DungeonPreflight-0.8.61-dev.zip` 259,601 bytes, SHA-256
>   `dfc67bf052e58e9369adccbd00ed656a525771245e9df98c5cc8bf4ee1b28dae`.
> - Branch `rename/dungeon-preflight` is based on `feat/ui-polish` (0.8.60-dev PoC included), NOT merged to
>   master (still 0.8.59-dev).
> **Probe owed**: move `...\AddOns\QuestRoute\` out of AddOns, unzip `DungeonPreflight-0.8.61-dev.zip` so the
> folder is `AddOns\DungeonPreflight\`, restart the client. Optional: copy
> `WTF\Account\112735769#1\SavedVariables\QuestRoute.lua` to `DungeonPreflight.lua` to keep selection + HUD pos.
> Check: `/dp` opens the panel, `/qr` still works; DJ header button reads "Dungeon Preflight"; EUI Unlock Mode
> lists "Dungeon Preflight HUD" (group DungeonPreflight); panel brand caption reads "Dungeon Preflight";
> chat prefix "[Dungeon Preflight]".

> **Latest update, 2026-12-23 02:58 CET (0.8.60-dev: UI polish PoC on branch `feat/ui-polish` - header, action bar, cards, map labels, empty state):**
> Branch only (off master 0.8.59-dev), NOT merged: cherry-pick 0.8.60-dev or pick parts of it.
> Player asked for a UI review of the open panel; all 15 suggestions were implemented as a PoC:
> - `QuestRoute/SunkenUI.lua`:
>   - Header: brand caption "QuestRoute" (10px accent) over a 15px dungeon title (no "QuestRoute - "
>     prefix; the minimized strip keeps it); subtitle stats joined with " · " (estimate / stops /
>     locked / done / unavailable) and zero counts skipped (`done`/`unavailable` only when > 0, singular
>     "1 stop"); window controls are three matching 24px drawn-glyph icon buttons (minimize `minimize`,
>     maximize `maximize`, close `close`) with the 0.05/0.65 plate + accent-lit hover from the HUD header;
>     bottom-bar "Close" removed (the X is the only close).
>   - Action bar: left cluster aligned to the list column (x=12, 110px wide buttons, 8px gaps):
>     `Plan pickups` outline, `Go pickups` accent-filled primary (dark label), `Go hand-ins` quiet;
>     `Cancel journey` alone at the right edge (`BOTTOMRIGHT` -12) in a red danger tint. All four
>     actions lock (dim + click ignored) while `Sunken.pricing` runs; Cancel stays live.
>   - Cards: stop 1 ground is accent-tinted (wash + accent*0.11), later stops neutral darker wash,
>     stop 1 bar alpha 0.95 vs 0.50; stop 1 number badge full accent, later badges vertex-dimmed x0.55;
>     body text 12px (was 11) with 21px line pitch; travel legs muted `C.dim` so white objective lines
>     stay the loudest text.
>   - Section headers shortened: `NEXT`, `LOCKED` (was FUTURE (LOCKED)), `IN PROGRESS` (was IN PROGRESS
>     (NO STOP)); count sits in its own dim fontstring (" · N") and the underline is capped to the
>     measured label+count width at 0.28 alpha.
>   - Map labels: dark borderless scrims (ARTWORK sublevel 3, 0.62 black) behind the map title and the
>     caption; map tooltip on hover (Wheel zoom / Drag pan / Double-click reset, + Ctrl+wheel resize
>     hint in minimized mode).
>   - Empty state (no dungeon): centered accent "Open Dungeon Journal" CTA inside the list column under
>     the guidance text (U.openJournal), bottom bar no longer hosts it; "No dungeon selected." at 13px.
>   - Pricing: fading copy fixed ("Planning routes...", the stale "Shortest Path Forever" line is gone);
>     2px accent progress bar under the hairline filled by done/total.
>   - DONE collapse state persists in `QuestRouteDB.ui.doneCollapsed` and is re-read on Open.
> - `QuestRoute/Core.lua`: `/qr go` help line no longer mentions Shortest Path Forever (legacy branch).
> - Tests: `dev/tests/sunken_ui.lua` updated + extended (icon buttons, button styles/positions, primary
>   plate accent, heading fonts + dim count, accent-tinted stop 1 ground, dimmed later badges, muted
>   legs, subtitle middle-dot format + singular/zero-skip, pricing progress bar + locked buttons, DONE
>   persistence, map scrims + canvas tooltip). 18 suites + foreverrules OK.
> - Zip `QuestRoute-0.8.60-dev.zip` 258,893 bytes, SHA-256
>   `7e3400525868a7be90dfc4e5aa940a99ceaa5eb457c59c6b887df7cc4e9984f5`.
> **Probe owed** (if this branch is ever merged): install, `/reload`, open the panel with a dungeon and
> a plan: header shows accent "QuestRoute" caption + dungeon name + three icon buttons; Go pickups is
> accent-filled, Cancel is red-tinted at the right; stop 1 card is tinted, later cards neutral; travel
> legs grey vs white objectives; headings read NEXT / LOCKED / IN PROGRESS with the count dimmed; map
> title/caption sit on dark strips; Toggle map-only shows the `maximize` icon; empty state has the
> centered accent button; DONE toggle survives `/reload`.

> **Latest update, 2026-12-23 02:34 CET (0.8.59-dev: no default dungeon - panel empty state offers Open Dungeon Journal):**
> Player: the panel defaulted to Sunken Temple; if no dungeon has been selected yet it should say so and offer
> a button to open Dungeon Journal first.
> - `QuestRoute/SunkenTemple.lua`: `currentDungeon` now starts `nil`. `Read()` returns nil + a "No dungeon
>   selected" error; `Begin()`/`Send()` refuse with the same chat guidance (`no_dungeon`); `DungeonName()` returns
>   the selection or nil; `SetDungeon` persists `QuestRouteDB.dungeon`; `persistState` stores `savedState.dungeon`
>   and `RestoreSaved` restores the selection and only its own plan (a plan saved for another dungeon, or a
>   legacy save with no dungeon recorded, is dropped instead of drawn under the wrong/empty selection).
> - `QuestRoute/SunkenUI.lua`: title/subtitle/minimized label read `QuestRoute - no dungeon selected`; the list
>   says "No dungeon selected." with the path (Open Dungeon Journal -> pick a dungeon -> QuestRoute header
>   button) and the map caption says so too. With no selection the four journey buttons are hidden and a single
>   `Open Dungeon Journal` button sits in their place; it opens ExehnTV DungeonJournal via
>   `ForeverDungeonJournal_NS.ToggleJournal()` (only when closed), falling back to
>   `ForeverDungeonJournal_Toggle` / `ForeverDungeonJournalFrame:Show()`, then hides our panel; failure prints
>   the `/dj` fallback. Once a dungeon is selected the journey buttons return and the journal button hides.
> - `QuestRoute/Core.lua`: `/qr st` still works on a fresh install - it selects Sunken Temple only when nothing
>   is selected yet; an explicit journal selection keeps winning.
> - Tests: `journal_flow.lua` (default nil, Read/Begin refuse, reload restores selection + matching plan only,
>   legacy plan dropped), `auto_flow.lua` (no-dungeon Go fails closed, then selects Sunken Temple),
>   `sunken_ui.lua` (empty-state text, hidden journey buttons, Open Dungeon Journal calls ToggleJournal and
>   hides the panel, buttons return after selection). 18 suites + foreverrules OK.
> - Zip `QuestRoute-0.8.59-dev.zip` 256,891 bytes, SHA-256
>   `02e61124a7f3c7f508d91babdd59c37f66a7212ae52da5fb1058ceb84fa56159`.
> **Probe owed**: install, `/reload`, open the panel with no dungeon selected (fresh install, or `/console`
> none needed: existing saves without `QuestRouteDB.dungeon` start empty): title reads "QuestRoute - no dungeon
> selected", the list says "No dungeon selected.", the four journey buttons are gone and "Open Dungeon Journal"
> is in the bottom-left; click it -> DungeonJournal opens, QuestRoute panel hides. Pick a dungeon, click the
> gold QuestRoute button in the journal header -> panel reopens titled with that dungeon and the journey
> buttons are back. `/reload` keeps that dungeon selected; `/qr st` on a fresh install still plans Sunken
> Temple.

> **Latest update, 2026-12-23 01:48 CET (0.8.58-dev: HUD anchored by its top edge, map toggle grows downwards):**
> Player: make the HUD grow downwards when toggling the map. It was anchored CENTER/CENTER (EUI Unlock saves
> center coords; Edit Mode drag stored center too), so expanding pushed the top edge up and the bottom down.
> - `QuestRoute/Hud.lua`: position is now always a TOP anchor (`{"TOP","TOP",x,y}`) relative to UIParent:
>   - EUI `savePos(point, relPoint, x, y)`: when handed CENTER/CENTER (EUI's SaveBarPosition conversion), stores
>     the TOP anchor derived from the live frame (`frameTopFromLive`: center offset + height/2) or from the
>     passed center + current height (`topAnchorFromCenter`) when live geometry is unavailable.
>   - Edit Mode drag (OnDragStop) stores `TOP/TOP` with `(cy - py) + h/2` instead of CENTER/CENTER.
>   - `place()` migrates an older saved CENTER/CENTER spot once to a TOP anchor (persisted back to
>     `QuestRouteDB.hudPos`), so existing installs keep their top edge and grow downwards from there.
>   - Height changes in `layout()` only call `SetSize`; the TOP/TOP point is unchanged, so expanding the map adds
>     height below the header and collapsing removes it from the bottom (top edge pinned).
> - Tests: `dev/tests/hud.lua`: top-edge case while expanding + collapsing (`_point` TOP anchor unchanged),
>   EUI savePos/loadPos TOP-anchor round-trip, Edit Mode drag TOP-anchor offset, legacy CENTER/CENTER migration
>   through `applyPos`. 18 suites + foreverrules OK.
> - Zip `QuestRoute-0.8.58-dev.zip` 255,909 bytes, SHA-256
>   `0a0a9070386697498bcff0d4fbc32ef6686d088fa4369265d8b017882648b5a2`. Branch `feat/hud-growth`,
>   fast-forward merged to master.
> **Probe owed**: install, `/reload`. With the HUD visible, click the map icon: the header row stays put and the
> map appears below it (top edge does not move up); click again -> the HUD shrinks back to the header, top edge
> unchanged. Re-place once in EUI Unlock Mode or Edit Mode: after saving and toggling the map, the top edge stays
> where you dropped it. (A spot saved by 0.8.57 migrates on first placement, keeping its top edge.)

> **Latest update, 2026-12-23 01:30 CET (0.8.57-dev: HUD map icon expands the HUD with a zoomed route map; panel icon opens the panel):**
> Player: replace the "MAP" text button with a map icon fitting EUI's feel; the map button must expand the HUD
> to show the world map zoomed so player position and next goal are in view (not open the main panel); add a
> second button next to it that opens the main panel.
> - `QuestRoute/Hud.lua`:
>   - Header buttons are now 20px icon buttons in EUI Quickdraw's style (idle plate 0.05/0.05/0.06 at 0.65 with
>     a 1px near-black border; hover/active accent-lit plate r*0.22.. at 0.9 + 1px accent border; white 14px
>     icon; text fallback if the texture is missing; tooltips). Icons are EUI's own micromenu files
>     `Interface\AddOns\EllesmereUI\media\micromenu\menu-map.png` (map toggle) and `menu-quests.png` (panel).
>   - **Map** icon toggles `mapExpanded` on the HUD itself: frame grows by 4 + 170px with an inline 274x170 map
>     area below the objective lines. `drawHudMap` projects player (`ns.PlayerSpot`) and goal (`model.map/x/y`)
>     onto the top-level map (same `C_Map` rect/compose projection as SunkenUI), fits zoom so both points stay in
>     view (span clamped to >= 0.18 of the map, zoom 1..6, 0.70 view margin; goal-only: 2.4x) and clamps pan to the
>     art; tiles are pooled textures with texcoord cropping (no clip frame). Markers: dark-rim accent goal dot
>     (15/11px) and white player dot (13/9px) via the portrait circle mask. View recomputes only when the goal key
>     or top map changes, or the player dot leaves the inner view (no per-tick panning); markers update every
>     refresh. No art layer -> markers plot on the raw fractions. 1s ticker also runs while the map is expanded
>     in preview so the player dot follows.
>   - **Panel** icon calls `ns.SunkenTemple.Open()` (main panel). `SunkenUI.ToggleMapOnly/MapOnlyOpen` are left
>     exported/tested but no longer called by the HUD.
> - Tests: `dev/tests/hud.lua` section 6 rewritten: both icons use the EUI micromenu paths, idle plate colour,
>   Map click grows the HUD (>+150), 274x170 map area shown, art tiles drawn, accent goal dot + white player dot
>   both inside the view, active button accent border, second click collapses + hides the map, Panel click calls
>   `SunkenTemple.Open`. 18 suites + foreverrules OK.
> - Zip `QuestRoute-0.8.57-dev.zip` 255,376 bytes, SHA-256
>   `5baf3e473a0ad3f81f36d56d44ff3255268193098e4d03043b0493811b9c6198`. Branch `feat/hud-map` on top of
>   `fe641c0` (0.8.56 world-map journey modes; version bumped to 0.8.57 because master used 0.8.56),
>   fast-forward merged to master.
> **Probe owed**: install, `/reload`, plan pickups: header shows two small icon buttons (map + quests) in EUI
> icon style; hover lights the plate in accent with a tooltip. Click the map icon -> HUD grows downward with the
> world map art zoomed, white dot at your spot and accent dot on the next goal both visible; walking updates the
> player dot; click again -> map collapses. Click the quests icon -> main QuestRoute panel opens (full panel,
> not map-only). EUI Unlock Mode shows the same HUD element with the map expanded height; placement unchanged.

> **Latest update, 2026-12-23 (0.8.56-dev: every journey mode drawn on the world map, Deeprun Tram materialized):**
> Player report: on the world map the Deeprun Tram passage vanished — the route card listed
> Passage to Deeprun Tram (Ironforge) -> Take the Deeprun Tram -> Passage to Stormwind, but the
> map showed only the flight to Ironforge and the Stormwind stop.
> - Cause: tram/passage legs touch the interior map 369 (Deeprun Tram), which projects to no zone
>   map. `Travel.ZonePoint` returns nil for it, `Nav.planRoute` dropped those endpoints,
>   `LiveRoute.normPlace` dropped the rest, and `SunkenUI` drew every leg as the same faint
>   connector (vehicle/portal legs indistinguishable, none of them collapsed across interiors).
> - `Nav.planRoute` + `LiveRoute.normPlace`: an endpoint `Travel.ZonePoint` cannot project keeps
>   `{ z = mapID, interior = true }` instead of vanishing (LiveRoute passes the marker through).
> - `SunkenUI.lua`: per-mode map treatment in `U.ModeStyle` (walk = faint 2px accent; flight =
>   solid 4px accent arc; boat blue / zeppelin grey / tram amber / lift green dashed; teleport,
>   portal, passage, hearthstone dotted violet), drawn through `U.drawCurve(..., dash, gap)` which
>   now walks the bowed bezier by arc length. Mode icons at both ends for rides and
>   portals/passages, destination only for a hearthstone. Interior legs collapse into one run
>   between the surface place that enters the interior and the one that leaves it; the transit
>   leg inside names the mode drawn across the span (tram = Ironforge passage -> Stormwind
>   passage, amber dashed + tram icons both ends; passage legs add no extra icon). `U.ModeStyle`
>   and `U.TransitModes` sit on `U` to keep `render()` inside Lua 5.1's 60-upvalue limit.
> - Tests: `dev/tests/sunken_ui.lua` new block (all modes + 369 interior collapse, colour/dash
>   piece counts, exact map icon counts; fails on 0.8.55 with `pieces 0`), `live_route.lua`
>   interior marker retention, `travel_engine.lua` Nav interior marker over the IF->SW tram
>   route (`QuestRouteDB = { flightNodes = {} }` to force it). 18 suites + foreverrules OK.
> - Zip `QuestRoute-0.8.56-dev.zip` 250,985 bytes, SHA-256
>   `d5bfa10ffb3604ab0859ea0363d7c97156b763c85955dd93bfb4f87a88d05903`.
> **Probe owed**: install the zip, `/reload`, Plan pickups on a route whose card lists the Deeprun
> Tram (Sunken Temple with flights unknown, or any route crossing Ironforge <-> Stormwind by
> tram): the map draws a dashed amber tram span between the Ironforge and Stormwind passages
> with tram icons at both ends, plus a solid accent arc for flights, dashed blue for ships,
> dashed grey for zeppelins, dashed green for lifts, dotted violet for portals; hovering a card
> still shows the accent highlight and the numbered stop ring.

> **Latest update, 2026-12-23 01:15 CET (0.8.55-dev: HUD restyled after EUI's quest tracker):**
> Player asked to style the HUD like his EllesmereUI quest tracker (screenshot of `EUI_CustomQuestTracker`
> with "Quests / 20/40 -", accent zone headers, gold quest titles, white "- " objective lines).
> - `QuestRoute/Hud.lua` visual pass only (same data/states/placement/Map button):
>   - Fill: flat near-black translucent texture (0.035, 0.035, 0.035 at 0.60, sampled from the screenshot
>     and EUI tracker `bgR/G/B .035` + `bgAlpha` without gradient), no BackdropTemplate / no border.
>   - 1px accent line under the header row (tracker's "Below Header" header line; header band 28px =
>     HEADER_H 24 + 4, content starts 2px under the line).
>   - Header text `STEP i/n` / `NEXT 1/n` in live EUI accent 13px; ETA right-aligned 11px white at
>     0.5 alpha (dim, tracker `header.count`) / 0.85 while live; `Map` toggle is bare accent text 13px
>     right-aligned like the tracker's `+/-` sign (no box; hover turns white; white while map-only open).
>   - Step title gold `#FFE878` (tracker `titleR/G/B = 1.0, 0.910, 0.471`) 13px; actions rendered as
>     objective lines: each action its own line `- <Action>` in `OBJECTIVE_TRACKER_COLOR.Normal`
>     (0.8, 0.8, 0.8) 11px, indented 10px, capped at 2 display lines; detail text no longer anchored to
>     the gold title style. Placeholder in Edit/Unlock mode: gold `QuestRoute HUD` + `- Drag to place`.
>   - Fonts use EUI's `questTracker` key: `EllesmereUI.GetFontPath("questTracker")`,
>     `GetFontOutlineFlag("questTracker")`, `PrimeFontShadow` with `GetFontUseShadow("questTracker")`
>     (global `GetFontPath()` fallback); width 290px.
> - Tests: `dev/tests/hud.lua` updated (objective lines, 290px) and adds style assertions: no backdrop
>   template/backdrop colour, accent header colour, gold title #FFE878, 1px accent header line on BORDER,
>   flat 0.035/0.60 background fill. 18 suites + foreverrules OK.
> - Zip `QuestRoute-0.8.55-dev.zip` 249,061 bytes, SHA-256
>   `9b82f0338971b0f9c25994527d2a6e4dd1f9940ec3838b336ac17e65fd704910`. Branch `feat/hud-style`,
>   fast-forward merged to master.
> **Probe owed**: install, `/reload`, Plan pickups: HUD reads as a small tracker block — flat dark
> translucent fill, no border, 1px accent line under a `STEP/NEXT` header with a dim ETA and a bare
> accent `Map` toggle, gold step title, white indented `- <action>` lines. Check it over bright world
> background (opacity 0.60) and that the accent matches the tracker's cyan/bronze after a theme change;
> hover `Map` turns it white; Unlock Mode / Edit Mode placement unchanged.

> **Latest update, 2026-12-23 00:59 CET (0.8.54-dev: HUD with current step, PathLab ETA and a map button — `feat/hud` merged):**
> Player asked for a QuestRoute HUD placeable via EUI's unlock mode (fallback: Blizzard Edit mode) showing the
> current step and the ETA from PathLab to the current goal, with a button toggling the world map with the steps.
> Merged into master on top of `7b29aa6` (0.8.53-dev); version bumped to 0.8.54-dev because master already
> carried 0.8.53.
> - New `QuestRoute/Hud.lua` (toc after `SunkenUI.lua`), frame `QuestRouteHudFrame` (300px wide, dynamic height,
>   solid 90% panel fill + 1px accent border, EUI accent/panel colour + font via the panel's skin getters/globals).
>   States: active journey -> `STEP i/n` from `ns.API().CurrentStop("QuestRoute")` (title/npc/zone/coords from the
>   priced plan stop when the index matches, else the facade stop's title/map/coords); preview plan -> `NEXT 1/n`
>   from `SunkenTemple.lastPlan.stops[1]`; `Sunken.pricing` -> `Planning route...`; otherwise hidden unless in a
>   placement mode. Step line = `NPC - Zone x,y`; detail = the stop's actions, clamped to 2 wrapped lines.
> - ETA = `PathlabAPI.GetGoal()` (v3 `Way.lua` exposes `Pathlab.eta()` as `seconds`) and only while
>   `goal.owner == "QuestRoute"`: `planning` -> `ETA ...`, `noway` -> `no route`, `arrived` -> `arrived`, numeric
>   seconds -> `ETA 2m 10s` (ceil), no PathLab / no goal / foreign owner -> `ETA -`. A 1 s `C_Timer.NewTicker`
>   refreshes the countdown while an active journey is shown; cancelled on hide / when ETA is not live.
> - `Map` button -> `ns.SunkenUI.ToggleMapOnly()` (new in `SunkenUI.lua`): closed -> opens the panel in map-only
>   mode (the panel's world-map overview with the numbered steps), full panel -> map-only, map-only -> closes.
>   `SunkenUI.MapOnlyOpen()` highlights the button; `SunkenUI.Skin()` exposes the panel's EUI skin table;
>   `SunkenUI.Refresh` also calls `ns.Hud.Refresh()`; Hud subscribes to `ns.API().Subscribe` for started/advanced/
>   ended events.
> - Placement: EUI Unlock Mode via `EllesmereUI:RegisterUnlockElements(EllesmereUI.MakeUnlockElement{...})`,
>   key `QuestRouteHud` (label `QuestRoute HUD`, group `QuestRoute`, ownsPosition/noSpecLayout/noResize,
>   savePos/loadPos/clearPos/applyPos into `QuestRouteDB.hudPos = {point, relPoint, x, y}`) plus
>   `RegisterUnlockModeListener` (discard restores the pre-session anchor). Fallback without the EUI unlock API:
>   `EditMode.Enter`/`EditMode.Exit` via `EventRegistry` turns the HUD into a drag handle (placeholder
>   `QuestRoute HUD`, blue wash; drag saves a CENTER/CENTER offset; default anchor TOP/TOP 0,-100).
>   Same element contract as PathLab `Mover.lua`/`Status.lua` (checked against cached pathlab 2.17.0 source and
>   EUI 10.2.3 `EllesmereUI.lua` MakeUnlockElement whitelist / `EUI_UnlockMode*.lua`).
> - Tests: new `dev/tests/hud.lua` (preview/active/pricing states, ETA states incl. foreign owner, ticker refresh
>   + cancel, Map button, EUI element position round-trip and discard restore, Edit Mode drag, facade subscribe);
>   `sunken_ui.lua` adds `ToggleMapOnly` open/close/reopen/maximize checks; `release.sh` runs `hud.lua`.
>   All 18 suites + foreverrules OK.
> - Zip `QuestRoute-0.8.54-dev.zip` 248,244 bytes, SHA-256
>   `31cc94029b34fee1c414994bc66ec12f6a52e0fa82700794f427ce397f46ff22`.
> **Probe owed**: install the zip, `/reload`. With no plan the HUD is hidden; Plan pickups -> HUD shows
> `NEXT 1/n`, step title + actions, `ETA -`; Go pickups -> `STEP 1/n`, ETA counts down from PathLab
> (`ETA 4m 30s` style) every second; advancing the step moves STEP i/n. Click `Map` -> panel opens map-only
> (world map with numbered steps); click again -> closes; open the full panel then `Map` -> map-only.
> EUI: Unlock Mode shows a `QuestRoute HUD` mover under QuestRoute; drag + save persists; discard restores.
> Without EUI unlock: Blizzard Edit Mode shows the placeholder HUD and dragging moves it.

> **Latest update, 2026-12-23 01:20 CET (0.8.53-dev: zone labels + flight-node import/scan fix):**
> Player report: route said "Walk to the dock in Thousand Needles" (really Theramore, Dustwallow
> Marsh) and "Take the ship to Wetlands" while PathLab flew Gadgetzan->Theramore first.
> Root causes: (a) vendored zone rects overlap; the old "smallest rect" pick put Theramore
> dock in Thousand Needles; (b) the live session had no learned flight nodes, so the engine
> priced walks+boats only (22m09s) and skipped the Gadgetzan->Theramore flight + onward flights
> (PathLab 12m51s).
> - Zone lookup: `Travel` now asks the client first (`C_Map.GetMapPosFromWorldPos` +
>   `GetMapInfoAtPosition`), falls back to the nearest-centre containing rect; zone names fall
>   back to `C_Map.GetMapInfo(id).name` (covers Forever's new zones). `ZonePoint` rect fallback
>   fixed to real axes (u against world y, v against world x) - round-trips Auberdine/Tanaris.
> - Flight nodes: scan accepts `C_TaxiMap.GetAllTaxiNodes` `node.state` (Enum.FlightPathState
>   Current/Reachable) as well as `TaxiNodeGetType`; Context imports saved node ids from
>   `PathlabSaved.nodes`, `ShortestPathForeverCharDB.taxi` and `RXPCData.flightPaths` when
>   QuestRouteDB.flightNodes is empty, so existing PathLab users get their network immediately.
> - `/qr probe` in Sunken mode now prints `QR PROBE travel side=.. class=.. taxis=N teleports=N
>   bind=bool stoneReady=bool`.
> - Tests: travel_engine zone label/ZonePoint checks (Theramore -> Dustwallow, no Thousand
>   Needles), travel_context state scan + PathLab import. 17 suites + foreverrules OK.
> - Zip `QuestRoute-0.8.53-dev.zip` 242,077 bytes, SHA-256
>   `341062cb03eaa22c19e6e6f60d7e93cc50192966e5422dcfe1d6f6b894e61979`.
> **Probe owed**: install, `/reload`, `/qr probe`: `travel ... taxis=N` should be > 0 without
> opening a flight master (PathLab import) - re-plan from Tanaris: first legs should show
> Walk to Gadgetzan / Fly to Theramore / Walk to the dock in Dustwallow Marsh / Take the ship
> to Wetlands; no "Thousand Needles" label. Note: boat wait still uses period/2, so ETAs can
> be ~1-2 min above PathLab's live countdown.

> **Latest update, 2026-12-23 01:05 CET (0.8.51-dev: step cards drop their outline):**
> Player UI fix: keep the left vertical accent line and the ground behind each step, remove the
> 1px accent border around the card.
> - `SunkenUI.cardFrame/finishCard`: removed the four 1px ARTWORK border textures
>   (`_qrBorder`); the soft ground (`_qrBg`, BACKGROUND) and the 2px left accent bar
>   (`_qrBar`, live cards only) stay. Locked cards stay ground-only.
> - `dev/tests/sunken_ui.lua`: border assertions replaced by "no `_qrBorder`, accent bar
>   spans card height, no 1px accent outlines". 17 suites + foreverrules OK.
> - Zip `QuestRoute-0.8.51-dev.zip` 240,910 bytes, SHA-256
>   `d6d3cc2d1b3c31401da5b3e9217d9dd877e3882305f29470f9cefa709303965c`.
> **Probe owed**: install, `/reload`, open the panel with a priced plan: NEXT cards show the
> dark ground + cyan left bar with no outline box.

> **Latest update, 2026-12-23 00:55 CET (0.8.50-dev: travel engine feature-complete — client context wired + multi-leg paths):**
> Player asked for the own cost matrix to be feature complete (no SPF, PathLab optional).
> - `Travel/Engine.lua` context (`Travel.Context()`): faction, class, race; known teleports from
>   `C_SpellBook.IsSpellKnown` / `C_Item.GetItemCount` + `requiresEquip` via `C_Item.IsEquippedItem`,
>   skipped while on cooldown (`C_Item.GetItemCooldown` / `C_Spell.GetSpellCooldown`, 1.5 s GCD
>   filter, `GetItemCooldown` fallback); hearthstone bind resolved by `GetBindLocation()` name ->
>   `ns.Inns` -> `Travel.WorldPoint` world yards, stone ready by item count + cooldown. Cached;
>   invalidated by SPELLS_CHANGED, BAG_UPDATE_DELAYED, PLAYER_EQUIPMENT_CHANGED,
>   PLAYER_ENTERING_WORLD, PLAYER_LEVEL_UP, SPELL_UPDATE_COOLDOWN, BAG_UPDATE_COOLDOWN and the taxi
>   scan; `Travel.InvalidateContext()` seam.
> - Known flight nodes: flight master window scan (TAXIMAP_OPENED / TAXI_NODE_STATUS_CHANGED while
>   open / TAXIMAP_CLOSED): slots 1..NumTaxiNodes with TaxiNodeGetType CURRENT or REACHABLE ->
>   `QuestRouteDB.flightNodes[nodeID]`. Learning starts empty (same rule as SPF): open a flight
>   master once after install to teach the character's nodes; class flight masters stay auto-known.
> - Multi-leg paths: `Travel.PlanWorld/Plan` return the winning legs (walk / flight / boat /
>   zeppelin / tram / lift / portal-teleport / teleport / hearthstone) with titles and world
>   endpoints; `Travel.ZonePoint` projects endpoints back to zone 0-100 percent (C_Map
>   GetMapPosFromWorldPos, vendored zone-rect fallback). `Nav.planRoute` emits those legs via the
>   v2 facade (cards + map lines/icons); a nil projection falls back to the single synthetic leg.
> - Deeprun Tram now priced: synthetic map 369 places for portal endpoints (ns.Portals) and tram
>   docks (ns.Docks); Ironforge->Stormwind 261 s by tram when no flight is known.
> - `Planner.ns.BindInfo` cooldown uses `C_Item.GetItemCooldown` first (`GetItemCooldown` is absent
>   on 16001 per probe); `/qr probe` prints C_Item cooldown presence + a
>   `Travel context: side=.. class=.. taxis=N teleports=N bind=bool stoneReady=bool` line.
> - Tests: new `travel_context.lua` (identity, bind coords, hearthstone/teleport cooldowns, taxi
>   scan gating + engine effect); `travel_engine.lua` multi-leg checks (boat path sum,
>   flight/tram/teleport/hearthstone titles, percent endpoints). 17 suites + foreverrules OK.
> - Zip `QuestRoute-0.8.50-dev.zip` 241,085 bytes, SHA-256
>   `b155ab536a6c267e98d689cef7415b4fdbf09e89e98ec5c2d42b4563d8fca469`.
> **Probe owed**: install, `/reload`, open a flight master once (so taxis is non-zero), `/qr probe`:
> expect engine=true PathLab=3, `Travel context: ... taxis=N` > 0 after the flight master,
> teleports=N for a mage, bind=true with a bind, stoneReady reflects the stone cooldown. Plan
> pickups should show multi-leg travel lines (Walk to ... / Fly to ... / Take the ship to ...
> / Teleport: ...) and map endpoints; Go pickups runs PathLab (or native pins without PathLab).

> **Latest update, 2026-12-23 00:45 CET (0.8.49-dev: SPF dependency dropped, own travel engine, PathLab optional):**
> Frozen note: this branch rebased onto master 0.8.48-dev (7ec7fdd). The migration moves QuestRoute off
> Shortest Path Forever and off the hard PathLab dependency.
> - Vendored travel data: `QuestRoute/Travel/{Routes,Transports,Taxi,Portals,Teleports,Zones,Walks,TravelSpeeds}.lua`
>   copied from Shortest Path Forever commit 830175a (GPL-3.0-or-later; `LICENSE`, `THIRD_PARTY.md`; generated
>   from wago.tools DB2 build 1.60.1.71427, CMaNGOS classic-db, InFlight MIT). 67 taxi nodes, 288 paths,
>   57 docks, 29 routes, 4121 baked walk pairs.
> - `Travel/Engine.lua`: own cost oracle (Dijkstra over places; flights gated by faction/class/knownTaxis;
>   routes wait period/2 + RideTime; portals 5 s; class teleports/hearth bind when ctx supplies spells/bind;
>   baked walks with water-cost interpolation, straight-line same landmass otherwise). `Nav.TravelSeconds`
>   is the seam; zone heuristic stays as last resort. `Nav.TravelReady()` for probes.
> - SPF removed: `Nav.Spf()`, SPF Estimate/PlanRoute branches, `ShortestPathForever` in OptionalDeps, the
>   SPF zeppelin texture path, SPF wording in probe/chat/loader; README rewritten. `NEXT (TRAVEL ORDER)`.
> - PathLab optional: with PathLab v3 present the journey is unchanged (SetGoal per stop, hold, arrived
>   events). Without PathLab `NavigateRoute` sets a native `C_Map.SetUserWaypoint` pin per stop and a 1 s
>   ticker advances when the player is within 40 yd (2% zone fallback); cancel/finish clears the pin.
>   Probe on 16001: C_Map.Set/Get/ClearUserWaypoint + GetWorldPosFromMapPos all present; raw
>   SetUserWaypoint returns true; PathLab reacts (pin source requires super-tracked pin, so PathLab still
>   wins when installed). TomTom not installed. `GetItemCooldown` is absent on 16001 (BndInfo cooldown nil).
> - Tests: new `travel_data.lua`, `travel_engine.lua`; `spf_contract.lua` -> `travel_contract.lua`;
>   `pathlab_nav.lua` covers own engine seam + pin-mode journey. All 16 suites + foreverrules OK.
> - Zip `QuestRoute-0.8.49-dev.zip` 235,945 bytes, SHA-256
>   `3d7293764ee0130525ea870191196e251f382091f025b980c95bf4f9578ca554`.
> **Probe owed**: install `QuestRoute-0.8.49-dev.zip`, `/reload`; `/qr probe` should print `engine=true
> PathLab=3`; Plan pickups / Go pickups prices with own engine (no SPF installed: disable SPF to test), journey
> works via PathLab. Then disable PathLab: Go pickups places a map pin on stop 1, walking near it (<=40 yd)
> advances the pin to stop 2, final stop ends the journey and clears the pin; Cancel mid-journey clears
> the pin; AutoReplan keeps watching (no "guidance disabled" suspend).

> **Latest update, 2026-12-23 00:45 CET (0.8.48-dev: DONE section collapsible, collapsed by default):**
> Player: make DONE collapsible and collapsed by default.
> - `SunkenUI.render`: when `act.completed` is non-empty the heading reads `+ DONE · N` while
>   collapsed and `- DONE · N` when expanded; a transparent 340x18 Button over the header row
>   (`qrText = "DONE"`) toggles `U.state.doneCollapsed` and re-renders. Completed rows (green
>   check-dot + dim name) render only when expanded. State lives in `U.state.doneCollapsed`
>   (default `true`), session-scoped like `minimized`.
> - `sunken_ui` tests: default render asserts `+ DONE · 2` header and no completed rows / no
>   green dots (mask delta 13 -> 11 while collapsed); a new toggle test clicks the header twice,
>   checking expanded rows + 2 green dots and re-collapse. `sunken_ui` passes; 15 suites +
>   foreverrules OK. zip `QuestRoute-0.8.48-dev.zip` 87,855 bytes, SHA-256
>   `afde84e37d42c9ef156a2e3222c502ee2e9c36847764759f8ccd9258c1b6c308`. Built on master
>   c31d5cd in a separate worktree (travel-engine branch lives in questroute-migration).
> **Probe owed**: install, `/reload`, open panel: DONE shows `+ DONE · N` with rows hidden;
> click it -> rows appear, marker `- DONE · N`; click again -> collapsed.

> **Latest update, 2026-12-23 00:10 CET (0.8.47-dev: current step keeps finished substeps greyed):**
> Player: in the current step (always step 1) grey out substeps that are already completed.
> - `ChainPlanner.buildStops` now emits `stop.substeps` = `{ {id, kind, label, phase}, ... }`
>   (same order as `stop.actions`; existing `actions`/`questIDs`/`handins` untouched).
> - `SunkenTemple.Begin` captures `previousPlan` before `Cancel()` clears it and, when the new
>   priced plan arrives, `carryCompletedSubsteps` matches the new stop 1 to the previous plan's
>   same stop (z/x/y/npcID): every substep no longer active in stop 1 is checked against the
>   fresh `CharacterState` (`take` done when active/complete/done, `handin` when done,
>   `objective` when active/complete/done — or already marked done before) and kept on
>   `stop.doneSubsteps`. Applies to preview refreshes and automatic replans alike; persisted in
>   savedState with the plan.
> - `SunkenUI.render` draws `stop.doneSubsteps` on step 1 only, under the active substep lines,
>   in `C.dim` (`a49db3`) with a dim 4px disc, no check label.
> Tests: `auto_flow` fixture with two quests at one NPC — accepting one leaves `take Beta` active
> and keeps `take Alpha` as `doneSubsteps`; `sunken_ui` renders a fixture doneSubsteps label in
> C.dim and mask delta 12 -> 13 (grey disc). 16 suites incl. travel + foreverrules OK. zip
> `QuestRoute-0.8.47-dev.zip` 235,069 bytes, SHA-256
> `6d32b2514fa157ebb692f4bb869ebc93e3599c9d29632df59f41672140bb58f7`. (Zip also carries the
> concurrent Travel engine commits on HEAD.)
> **Probe owed**: install, `/reload`, panel with a multi-substep step 1 (e.g. two quests at one
> NPC / hand-in + take): accept or finish one substep -> it stays on the card in grey under the
> remaining white line; when the whole stop is done the card moves on as before.

> **Latest update, 2026-12-22 23:50 CET (0.8.46-dev: follow-up recheck catches a chain unlock that settles after the event):**
> Player: after a turn-in the newly unlocked chain quest was missing until a manual Plan.
> Both watchers made one read 0.5s after the quest event and, if the stop set had not changed
> yet (completion flag / next quest availability not visible that early), never looked again.
> - `AutoReplan.schedule`: after the debounce timer's `fire(w)` schedules one extra `fire(w)`
>   1.5s later (gen/token checked, fire's own busy/combat handling applies). `plan()` still
>   compares the signature, so an unchanged state costs one snapshot read and sends nothing.
> - `SunkenTemple.previewChanged`: after `previewTick()` schedules one extra `previewTick()`
>   1.5s later; unchanged stops only redraw, changed stops re-price silently as before.
> - `dev/tools/release.sh` zip step normalises TOC backslashes to `/` (the concurrent travel-data
>   vendoring commit 5fc1409 added `Travel\*.lua` entries; note that commit also swept the
>   AutoReplan/SunkenTemple 1.5s hunks above into itself while they were uncommitted).
> Tests (`auto_flow.lua`): delayed-flag turn-in (flag and log clear 0.8s after QUEST_TURNED_IN,
> no second event) — running journey sends the new chain pickup (map 105) and preview silently
> re-plans to it with no goal sent. `auto_flow` passes; 15 suites incl. travel_data +
> foreverrules OK. Zip now also bundles the Travel/*.lua vendored data (228,828 bytes, SHA-256
> `b6d312ea135655f4873e0b5a4afa7087588c82e8c457d00e0923fe8f47d258c7`).
> **Probe owed**: install `QuestRoute-0.8.46-dev.zip`, `/reload`, turn in a chain quest: within
> ~2s the next unlocked quest appears as the new next stop without pressing Plan pickups.

> **Latest update, 2026-12-22 23:35 CET (0.8.45-dev: panel preview follows quest progress without a running journey):**
> Player: after the "In Search of the Temple" turn-in he was not sure a PathLab journey was even
> running — likely the panel was showing a preview plan only. Preview (`Plan pickups`, no Go) had
> no watcher at all: AutoReplan only runs for an owned journey, so the panel stayed frozen.
> New preview watch in `SunkenTemple.lua`:
> - A lazily created event frame (QUEST_ACCEPTED/TURNED_IN/REMOVED/LOG_UPDATE, BAG_UPDATE_DELAYED,
>   PLAYER_LEVEL_UP, PLAYER_REGEN_ENABLED) debounces 0.5s and runs only when the panel is open
>   (`SunkenUI.IsOpen()`), no AutoReplan watch is armed (the journey watch owns updates then),
>   no pricing is in flight, and a before/after/both plan phase is on screen.
> - Unchanged stop set (same `actionKey` as `lastPlan`): updates `lastActions`, `lastForecast`,
>   persists and redraws — no SPF re-pricing, so DONE / IN PROGRESS / locked lists move live.
> - Changed stop set: calls `Begin(phase, false, { silent = true })`; `silent` suppresses every
>   `ns.Print` in Begin (new local `say()`), accepts the live player position as origin like an
>   automatic replan, and never calls `Send`/`NavigateRoute` — PathLab ownership is untouched.
> - Combat defers the refresh to `PLAYER_REGEN_ENABLED`.
> Tests (`auto_flow.lua`): preview without a journey moves a turned-in hand-in from NEXT to DONE
> with no goal sent, redraws the open panel and no chat spam; bag progress re-prices 2 stops -> 1
> silently with no PathLab goal. `auto_flow` passes; 14 suites + foreverrules OK. zip
> `QuestRoute-0.8.45-dev.zip` 86,604 bytes, SHA-256
> `23af13f217112bfa444a2727a2cef8a0fcac65cc94d90797355575d519118fdb`.
> **Probe owed**: install `QuestRoute-0.8.45-dev.zip`, `/reload`, open the panel and press only
> `Plan pickups` (no Go), then accept/turn in/progress a quest (or loot an item goal): DONE/NEXT
> update within ~1s, chat stays quiet, no PathLab route appears. With a running Go pickups
> journey the 0.8.43/0.8.44 behavior still applies; `/qr probe` shows `watch=true`.

> **Latest update, 2026-12-22 23:05 CET (0.8.44-dev: emptied frontier drops the stale priced plan):**
> Player retest: turned in "In Search of the Temple" in Stormwind and expected the old step 1 to
> move to DONE; the panel did not update.
> - `SunkenTemple.Begin` `#actions.stops == 0` branch now clears `Sunken.lastPlan` and
>   `Sunken.lastHearth` and persists before refreshing. `SunkenUI.render` prefers
>   `plan.stops` over `act.stops`, so whenever a turn-in emptied the frontier the panel kept
>   drawing the old NEXT card (step 1) next to the freshly updated DONE list, even though
>   `AutoReplan.ClearEmpty()` had already cancelled the PathLab goal. Now the card is gone and
>   the quest appears only under DONE.
> - New test in `auto_flow.lua` ("emptied frontier drops the stale plan and lists the turn-in as
>   DONE"): a ready hand-in is planned/sent, turning it in with nothing left to route clears
>   `lastPlan`, cancels the journey, keeps the watch armed and lists the quest in `completed`.
>   `auto_flow` passes; 14 suites + foreverrules OK. zip `QuestRoute-0.8.44-dev.zip` 85,712 bytes
>   SHA-256 `02f8141859d1ea45784cd56f9f078fc2e58b40a615f101ab36520c43d6a32815`.
> **Still unverified in game**: whether the 0.8.43 watch was actually armed/suspended during the
> turn-in. `/qr probe` now prints `watch=... suspended=...` (0.8.43+); ask the player for that
> line if the panel still stays stale after 0.8.44. If the probe has no `watch=` line, the
> installed build is older than 0.8.43.
> **Probe owed**: install `QuestRoute-0.8.44-dev.zip`, `/reload`, Go pickups, turn in a route
> hand-in: the turned-in quest leaves NEXT and appears under DONE (if other stops remain the list
> re-plans to them); `/qr probe` line `QR PROBE watch=true ... suspended=nil`.

> **Latest update, 2026-12-22 22:39 CET (0.8.43-dev: automatic replan survives movement during pricing):**
> Player: the planned route did not seem to update when quest objectives were completed.
> Cause found in `SunkenTemple.Begin`'s pricing completion: it required the player's map position
> to equal the `origin` read at Begin() with exact float equality, and an automatic replan fires
> while the player is moving/fighting; the first mismatch printed "Position changed while pricing"
> and returned `position_changed`, AutoReplan retried 4x (`probeDelay` 0.5s), then cancelled the
> PathLab goal and suspended the watch — and `Sunken.Cancel(true)` cleared the data but never
> refreshed the panel, so the old stop cards stayed on screen untouched.
> - `SunkenTemple.Begin`: when `opts.automatic` and `ns.PlayerSpot()` is readable after pricing,
>   carry the current spot as the new `origin` (`origin = { z, x, y }`) instead of failing; the
>   stop list is already settled and PathLab re-routes from the player's live position anyway.
>   Manual pricing (Plan / Go pickups without movement) still asks the player to stand still.
> - `SunkenTemple.Cancel`: calls `ns.SunkenUI.Refresh()` after clearing state, so a cancelled or
>   suspended journey never leaves the old plan rendered.
> - `SunkenTemple.Probe`: new line `QR PROBE watch=... phase=... busy=... dirty=... probes=...
>   everOwned=... suspended=...` from `AutoReplan.Status()` / `LastSuspension()` for in-game checks.
> Tests (`auto_flow.lua`): movement during automatic pricing now asserts the fresh route is sent
> and the watch/cancel never fires; continuous movement keeps updated own guidance; the old
> "movement retries exhaust and clear guidance" assertions were replaced. Scratch run with the
> real Nav facade + fake PathLab (batched events) confirmed each objective/item/turn-in event
> re-sets the PathLab goal to the new stop 1 while the player is walking. 14 suites +
> foreverrules OK. zip `QuestRoute-0.8.43-dev.zip` 85,622 bytes, SHA-256
> `c8561afdf364b8e4b0d058b948da87dd324a583339902d2ad7cb2748457faa`.
> **Probe owed**: install `QuestRoute-0.8.43-dev.zip`, `/reload`, Go pickups, complete an objective
> while running: within ~1s the PathLab goal switches to the updated stop (hand-in / remaining
> objective) and the panel NEXT cards change; chat must NOT say "Position changed while pricing"
> or "Auto-replan stopped". `/qr probe` should read `watch=true ... suspended=nil`. If the route
> still does not update, paste `/qr probe` plus any "Auto-replan" / "Position changed" chat lines.

> **Latest update, 2026-12-22 05:06 CET (0.8.42-dev: step number badge is a round client texture, title bigger and aligned):**
> Player: the step-number circle was aliased and not aligned with the title; title needs emphasis.
> - `chip()` no longer builds a masked colour square (`disc` + TempPortraitAlphaMask, jagged at 18px).
>   It draws two client textures vertex-coloured: face `Interface\\Minimap\\UI-Minimap-Background`
>   18px tinted accent, ring `Interface\\Minimap\\MiniMap-TrackingBorder` 22px tinted near-black
>   (ARTWORK sublevel 0/1, below the number fontstring).
> - New `titleRow(text, number)`: creates the title fontstring (size 13 vs 11px body, pure white,
>   line box 22px) and the chip anchored `CENTER … LEFT` to that fontstring, so the badge centre is
>   exactly the title's text middle at any font size; the badge number is anchored `CENTER` to the
>   face texture. NEXT cards call `titleRow(...)` instead of `chip(...)` + `line(..., 12)`.
> - Future cards still show "N · name" dim at 12px (unchanged).
> Tests: sunken_ui mask delta 14 -> 12 (chips no longer masked); asserts 2 chip faces with
> `_texturePath` UI-Minimap-Background (18px, accent vertex colour, anchored CENTER to the title's
> LEFT), 2 TrackingBorder rings, and the number anchored to the face centre. 14 suites +
> foreverrules OK. zip `QuestRoute-0.8.42-dev.zip` SHA-256
> `9b095a55c218dd98c3da31efbfac82d706ca02ff4dfbc975e36de288a9d18345`.
> **Probe owed**: install `QuestRoute-0.8.42-dev.zip`, `/reload`, open the panel: the numbered
> badge is a smooth round disc with a dark ring, its centre level with the title text, title
> reads larger than the step lines. If the ring tint looks too heavy, say so — sizes are in
> `chip()` (CHIP 18, ring CHIP+4).

> **Latest update, 2026-12-22 04:56 CET (0.8.41-dev: HearthHint names a real innkeeper, never an inn-less zone):**
> Player: HEARTHSTONE told him to bind in Western Plaguelands, which has no inn. Zones are not
> bindable: only an innkeeper is. New `QuestRoute/Inns.lua` (toc before HearthHint): 42 innkeepers
> in 35 zones generated from QuestieDB Forever 1.1.15 `foreverNpcDB` (NPCs named "Innkeeper …",
> first two spawn points each, areaID -> uiMapID via the QuestieDB Forever `areaIdToUiMapId`
> table): `{ name, z, x, y, wire }` where wire is QuestieDB friendly-to ("A"/"H"/"AH"/nil).
> `HearthHint.Compute`: candidate binds are now INNS whose zone the route stands in (origin zone
> or a stop zone), filtered by `UnitFactionGroup` against `wire`; a zone without an innkeeper in
> the data is never proposed. Scoring unchanged (saving over outside hand-ins; same-zone tie).
> New reason `no_inn` when no friendly inn exists in any visited zone -> "Keep your bind: no
> innkeeper in the zones this route visits." Hint carries `inn = {name,z,x,y}`; Lines say e.g.
> "Bind your hearthstone at stop 2 (Brohann Caskbelly) at Innkeeper Shyria (31.0, 43.5) in
> Stormwind City." / "Set your hearthstone in Stormwind City now, before you leave: Innkeeper
> Farley (…)…", plus the last-stop-before-dungeon wording.
> Tests: hearth_hint.lua adds ns.Inns fixture (Alliance + Horde inns in Stormwind, Horde-only in
> Hinterlands, none in Tanaris), faction filter, innkeeper name+coords in the line, no_inn case
> and Horde-side selection; sunken_ui fixture carries inn. 14 suites + foreverrules OK. zip
> `QuestRoute-0.8.41-dev.zip` SHA-256
> `186acc7eac881dea86f78d7f19b22810e556c0f95d916ae02f201a64e008dd8f`.
> **Probe owed**: install `QuestRoute-0.8.41-dev.zip`, `/reload`, Plan pickups on Sunken Temple:
> the HEARTHSTONE section names an innkeeper + zone + coords (no inn-less zone); binding there
> at the named stop; if no visited zone has a friendly inn it says "no innkeeper in the zones
> this route visits".

> **Latest update, 2026-12-22 03:20 CET (0.8.40-dev: Maximize button clickable — drag strip no longer covers it):**
> Player: the Maximize button in minimized mode does nothing. Cause: the 24px mouse-enabled
> drag strip (`minBar`, `EnableMouse(true)` + drag) spanned the whole map width from x=8 and
> overlapped the Maximize button (TOP anchored -8,-3, 84x22) at the right end; both are children
> of `frame` at its default +1 frame level, so the strip swallowed the click.
> Fix: in minimized render the strip is now `math.max(80, viewW - 92)` wide (stops before the
> button); `maximizeBtn` is raised to `frame:GetFrameLevel() + 5` when the API exists so it is
> above the strip regardless of draw order.
> Tests: `sunken_ui.lua` fake gains GetFrameLevel/SetFrameLevel; asserts the button's frame
> level is above the strip's and the strip width is <= viewW-92+1 while minimized. 14 suites +
> foreverrules OK. zip `QuestRoute-0.8.40-dev.zip` SHA-256
> `b901c7125cf5169dd087713222fce78f7173465365d782bed709d258e13247ae`.
> **Probe owed**: install `QuestRoute-0.8.40-dev.zip`, `/reload`, minimize with `-`, then click
> Maximize: the full 960x560 panel returns; clicking/dragging the strip left of the button still
> moves the window.

> **Latest update, 2026-12-22 03:00 CET (0.8.39-dev: Hybrid routing backend — PathLab navigates, SPF is the hidden estimate oracle):**
> Player chose the hybrid after reviewing PathLab's addon API: SPF's Estimate matrix stays the
> cost oracle (exact tour ordering + ETAs, PlanRoute preview legs) but QuestRoute never calls
> SPF's NavigateRoute; PathLab (PathlabAPI v3) drives the journey goal by goal.
> New `QuestRoute/Nav.lua` (toc: after Core, before Planner) owns `ns.API()` — the same v2.x
> facade every module already reads — `ns.API` is still replaceable by tests.
> * Estimate: delegates to `ShortestPathForever.API.Estimate` (pcall, 0-1 contract checked
>   first; "invalid"/"combat"/"loading" passed through). Without SPF it falls back to a zone
>   heuristic: same zone = percent distance x 240s, cross zone = 300s (600s across continents
>   when C_Map mapType says so). Player origin falls back to ns.PlayerSpot.
> * PlanRoute: delegates to SPF's PlanRoute when present; otherwise synthesises one heuristic
>   leg (walk same zone / flight cross zone, percent from/to endpoints) so cards still read.
> * NavigateRoute(owner, stops): stores the stop list and calls PathLab `SetGoal(map, x, y,
>   title, {owner="QuestRoute", hold=true})` for stop 1; a single PathLab.Subscribe callback
>   (Nav.OnPathLabEvent) advances to the next stop on "arrived", ignores the stale
>   "replaced"/"cleared" echo of a superseded goal (checks GetGoal), ends with "arrived" and
>   ClearGoal after the last stop, and reports external "cleared"/"replaced" as those reasons.
>   Returns nil,"pathlab_unavailable" when PathlabAPI v3 is missing.
> * SPF-compat surface for AutoReplan/SunkenTemple: CurrentStop (nil,"loading" without
>   PathLab; stop table with index/total/title), Active (our journey or a foreign owner's
>   PathLab goal; player goals do not count), Ended ("arrived"/"cancelled"/"cleared"/
>   "replaced" + GetTime stamp, nil,"none" before any end, nil,"loading" without PathLab),
>   Guidance (nil,"disabled" without PathLab), Journey, Subscribe (notified started /
>   advanced / ended), Cancel (clears the goal, ended="cancelled", returns true when PathLab
>   present). Nav.Reset() for tests.
> Planner.lua: local API() now forwards to ns.API() (its SPF-reading ns.API export is gone);
> probe/clear texts updated. SunkenTemple: planning/Sent/refused/ownership messages now name
> PathLab; `/qr probe` prints routing facade version, SPF=bool, PathLab version, and warns
> "PathLab (PathlabAPI v3+) not detected" when absent. AutoReplan/HeartHint/LiveRoute message
> wording updated (routing API / travel estimate). README updated (requirements: PathLab v3
> required to Go, SPF optional estimator).
> Tests: new dev/tests/pathlab_nav.lua (heuristic fractions/same-vs-cross zone/player origin;
> fallback legs; refusal without PathLab; SPF delegation for Estimate+PlanRoute and SPF
> NavigateRoute never called; full goal chain with stale replaced echo, final ClearGoal,
> Ended="arrived", subscribers; Cancel, foreign owner, player goal, external cleared).
> Existing suites keep their SPF fixtures by overriding ns.API with the fixture after loading
> (auto_flow, journal_flow, sunken_flow, run, ui); spf_contract loads Nav.lua and exercises the
> real facade's SPF delegation; auto_replan/hearth_hint string asserts updated. release.sh now
> runs 14 suites + foreverrules: OK. zip `QuestRoute-0.8.39-dev.zip` SHA-256
> `125e7d149cf4de73c65beab2673a8ff5a563f0bacb9d7c7b02e7722d5022fd3a`.
> **Probe owed**: install `QuestRoute-0.8.39-dev.zip` + PathLab enabled, `/reload`, `/qr probe`
> (expect SPF=true, PathLab=3+ or higher, routing=2.18), Plan pickups on Sunken Temple (order
> identical to before, SPF estimate in subtitle), Go pickups: PathLab's arrow/route appears to
> stop 1 only; on arriving at stop 1 PathLab switches its goal to stop 2 automatically; Cancel
> journey clears PathLab's goal; `/qr go` honours an already-running PathLab goal from another
> addon as "another journey active". Optional: disable SPF to see the heuristic fallback
> (Warning: rough ordering, PathLab still navigates).

> **Latest update, 2026-12-22 02:32 CET (0.8.38-dev: QuestRoute's DJ button moved beside DJ's Tracking button):**
> Player: the injected QuestRoute button sat over the tab strip (it was anchored to DJ's
> dungeonRouteButton/lfgButton/dungeonLocationButton in the header panel). DJ's own quests-panel
> button is `ForeverDungeonJournalFrame.questTrackButton` (label "Track"/"Tracking", parent
> `questLeftPanel`, created by FDJ.CreateQuestTrackButton during journal build and positioned by
> FDJ.UpdateQuestTrackButton — it re-points itself relative to `journal.questRouteButton` when DJ
> has one, so anchoring to the button follows it).
> `tryInjectDJButton` now: prefers `djFrame.questTrackButton` — parents our button to its parent
> and anchors `LEFT <track> RIGHT +6`; when questTrackButton is absent falls back to the old
> anchors; when already injected, re-anchors (SetParent + ClearAllPoints + SetPoint) as soon as
> questTrackButton exists (runs on PLAYER_LOGIN/PLAYER_ENTERING_WORLD and on every panel open).
> Frame level taken from the new parent when available. Button stays skinned/text/OnClick as
> before.
> Tests: `sunken_ui.lua` fake gains GetParent/SetParent/ClearAllPoints; asserts injection still
> works before questTrackButton exists (fallback parent header), then after adding
> questTrackButton the button reparents to questLeft and is anchored LEFT track RIGHT +6, still a
> single button. 13 suites + foreverrules OK. zip `QuestRoute-0.8.38-dev.zip` SHA-256
> `531c4684559c65daf65d122ccb63a72ac9523f0a49782755e0a67207b30d097c`.
> **Probe owed**: install `QuestRoute-0.8.38-dev.zip`, `/reload`, open DungeonJournal on a dungeon
> with quests (Quests tab): the QuestRoute button sits immediately right of the Track/Tracking
> button; clicking it selects that dungeon and opens the panel; it is no longer over the Map tab.

> **Latest update, 2026-12-22 02:28 CET (0.8.37-dev: hand-in state read from C_QuestLog.IsComplete — quests ready to turn in no longer routed back to their objective):**
> Player report: panel step 1 said "Objective: The Stone Circle" (The Barrens 62.5,38.5) while
> DungeonJournal's own tracker showed The Stone Circle 1/1 (objectives done, ready for turn-in).
> Root cause: CharacterState.Read decided active-vs-ready from `C_QuestLog.GetInfo(i).isComplete`,
> which on this client stays false for a quest whose objectives are already done; DungeonJournal
> (Core/Journal.lua) and EllesmereUI both use `C_QuestLog.IsComplete(questID)` for that answer.
> Fixes:
> - `CharacterState.Read`: for each log entry also calls `C_QuestLog.IsComplete(questID)` (pcall,
>   secret-guarded, kept only when it returns boolean true); failed (-1) and hidden still win; the
>   ready-to-turn-in state is now `isComplete==true/1 OR IsComplete==true`. Missing API falls back
>   to GetInfo.isComplete as before.
> - `AutoReplan.defaultSignature`: includes `C_QuestLog.IsComplete(id)` in the per-quest signature
>   so an objective flipping to complete still triggers the debounced replan.
> - `SunkenTemple.LegacyActions`: same ready check for the legacy action list.
> Tests: `character_state.lua` asserts IsComplete=true -> 'complete', IsComplete=false -> 'active',
> missing IsComplete falls back to GetInfo; 13 suites + foreverrules OK. zip
> `QuestRoute-0.8.37-dev.zip` SHA-256
> `76ffe1fa3d5ad1cd28fe4fa2da81dd258a98421b135e2991bed6a79911820e00`.
> **Probe owed**: install `QuestRoute-0.8.37-dev.zip`, `/reload`, Plan pickups on Sunken Temple:
> The Stone Circle now appears as a hand-in step ("Hand in: The Stone Circle") at Marvon's
> location in Tanaris instead of "Objective: The Stone Circle" in the Barrens; quests with
> unfinished objectives still show Objective steps.

> **Latest update, 2026-12-22 02:17 CET (0.8.35-dev: left column polish — counted headers, stop chips, card borders, green done dots, inset groups, column frame):**
> Player approved design option A (six items) for the left column; nothing else touched (map column,
> buttons, minimap button, minimized mode, hearth hint and all planning code unchanged).
> (1) **Counted headers.** `heading(label, count)` (nested in `render`) now appends the UTF-8 middle dot
> and the count — `DONE · 2`, `NEXT (SPF ORDER) · 2 STOPS`, `FUTURE (LOCKED) · 2`,
> `IN PROGRESS (NO STOP) · 1`, `INSIDE SUNKEN TEMPLE · 1`, `ITEM STEPS · 1`, `WARNINGS · 1` — in the
> live accent at 12px (the client font has no bold face; accent + size + rule stand in) over a 1px
> accent underline 340px wide at x=6 (`ARTWORK`, alpha 0.32). HEARTHSTONE stays count-free.
> (2) **Route number chips.** New `chip(cx, top, n)`: an 18px accent disc (`disc(..., plain)` keeps it
> on ARTWORK so it draws UNDER the text) with the white number centred (`U.paintText`, 12px, CENTER
> anchor). The NEXT title is now `"<npc> - <Zone> x,y"` — the `N · ` text prefix is gone — and the
> chip number is the same `i` that `U.plotBadge` stamps on the map pin.
> (3) **Card finish.** 1px accent border (alpha 0.32) on live cards only: four 1px bars created in
> `cardFrame` on `listHolder` ARTWORK (`SetDrawLayer ARTWORK,1`), positioned/sized in `finishCard`
> from the finished height, stored as `card._qrBorder`. Layering rule kept: ground `BACKGROUND -1`,
> 2px accent bar and border on the holder's ARTWORK — never on the card Button. Padding tightened to
> CARD_PADX 8 / CARD_PADT 6 / CARD_PADB 7, CARD_GAP 6; hover lift + map hop highlight scripts untouched.
> (4) **DONE rows** use a green check-dot (`U.hexRGB(C.done)` = 7fb069, 8px disc) instead of the grey bullet.
> (5) **Inset groups.** `insetStart(amber)`/`insetEnd(group)` draw a dark wash (`BACKGROUND -1`) plus a
> 3px left tick on ARTWORK, amber e0a458 for IN PROGRESS / ITEM STEPS / WARNINGS, muted slate for
> INSIDE; rows indent 12px, panel pads 5px top/bottom, and `listHolder` height still takes all of it.
> (6) **Column frame.** Black 0.18 wash at x=0, 350 wide (inner width from `makeScroll`) on
> `BACKGROUND -3` plus a 1px accent edge at alpha 0.10 on `-2`, both sized to the final content height;
> `listHolder` content now starts at y=4 for the top edge; scrollbar track alpha 07 -> 05.
> Tests (`dev/tests/sunken_ui.lua`): fake now records `_rgba`/`_layer`/`_sublevel`; new assertions for
> the counted headers, the two 18px chips with white centred numbers (route order 1,2), no `N · `
> prefix, four 1px accent border bars on the two live cards and none on the locked ones, two green
> done dots, 3 amber + 1 slate inset panels each with a 3px tick, the column fill/edge and the 5%
> track; mask delta 12 -> 14 (chips). Mutation-checked: removing the chip, the border, the green dot,
> the amber tick, the count suffix, the fill sublevel or the 5% track each fails the suite.
> `release.sh` passed (13 suites, luac5.1 syntax, foreverrules OK); zip `QuestRoute-0.8.35-dev.zip`
> SHA-256 `a12afd615477a9cd5d964284114f54c63323feeacb187ffd5835743b503423f1`.
> **Probe owed**: install `QuestRoute-0.8.35-dev.zip`, `/reload`, Plan pickups: headers read
> `DONE · N` / `NEXT (SPF ORDER) · N STOPS` / `FUTURE (LOCKED) · N` in the accent with a thin rule
> under each; each NEXT card opens with a round accent chip carrying 1, 2 ... matching the map pins,
> the title beside it in white with no `N · ` prefix; live cards show a faint 1px accent outline and
> the locked ones none; done rows have a green dot; IN PROGRESS / INSIDE / ITEM STEPS / WARNINGS sit
> in tinted insets with a 3px left tick (amber for warnings); the column has a slightly darker fill
> with a hairline edge and a fainter scrollbar track; hover still lifts a card and highlights its
> bowed route leg on the map.

> **Latest update, 2026-12-22 01:54 CET (0.8.34-dev: minimized "map only" mode, Ctrl+wheel resize):**
> Player asked for (1) a more visually appealing left section — PROPOSAL ONLY, awaiting green light,
> not implemented — and (2) a minimized mode showing only the map + a Maximize button, resizable
> with Ctrl+wheel.
> Minimized mode: `U.state = { minimized = false, minW = 538 }` on the existing `U` table (no new
> render upvalues — Lua 5.1 cap). `setMinimized(on)` hides title/subtitle/hairline/listScroll/
> divider/close/minimize/action buttons and shows `minBar` (24px drag strip, "QuestRoute - <dungeon>"
> label, drags the frame, saves position) + `maximizeBtn`; re-anchors `mapScroll` to TOPLEFT 8,-30
> and, when maximizing, restores 396,-60 / 552x454 and the 960x560 frame. `render()` now takes
> `viewW = U.state.minimized and U.state.minW or CANVAS_W`, sizes mapCanvas to viewW, and in
> minimized mode sets frame = viewW+16 x 30+canvasH+8, mapScroll/mapHolder/minBar width = viewW.
> The loader is suppressed while minimized (render checks `not U.state.minimized`). Wheel handler:
> in minimized mode with `IsControlKeyDown()` the wheel changes `minW` by +-40 clamped 320..820,
> persists `QuestRouteDB.ui.minW` (read back on first Open) and refreshes; without Ctrl it still
> zooms. New buttons via flatButton: `-` (24x24, TOPRIGHT -38,-10) to minimize; `Maximize`
> (84x22, TOPRIGHT -8,-3). `ns.SunkenUI.Minimized()` / `ToggleMinimized()` exported for tests.
> Test (`sunken_ui.lua`): minimize click -> frame 554 wide, chrome hidden, Maximize shown;
> Ctrl+wheel grows/shrinks 40px without zooming; Maximize restores 960x560 and full chrome.
> `release.sh` passed (13 suites, foreverrules OK); zip `QuestRoute-0.8.34-dev.zip` SHA-256
> `f52181b72690495c006d639302a9bac97d73d77f871b0fc1f5ace70bd7a7da49`.
> **Probe owed**: install `QuestRoute-0.8.34-dev.zip`, `/reload`: click `-` near the close X ->
> panel collapses to the map with a Maximize button and a thin drag strip; Ctrl+wheel over the
> map grows/shrinks it; plain wheel still zooms the map; Maximize restores the full panel; drag
> the strip moves the window.

> **Latest update, 2026-12-22 01:48 CET (0.8.33-dev: player arrow points along the player's facing):**
> Player: the "you" marker moved correctly but the arrow always pointed north.
> `U.facing()` reads `GetPlayerFacing()` (client doc in the wowlua index: radians COUNTER-CLOCKWISE
> from north, no event), pcall-guarded, returns nil on non-number or `issecretvalue` (EUI notes
> GetPlayerFacing is restricted in instanced content) — nothing does arithmetic on it.
> `U.aimArrow(tex)` sets `SetRotation(facing)` directly: the MinimapArrow art points north at
> rotation 0 and WoW rotation is counter-clockwise in y-up frame space, so facing is the angle.
> `U.plotPlayerMarker` aims the arrow at creation and stores `marker._qrArrow` / `marker._qrAim`;
> the 0.5s live ticker re-aims `liveDot._qrArrow` on every tick (no new upvalues in Open/render).
> Test: `sunken_ui.lua` fake gets `GetPlayerFacing` returning pi/2 for the priced render and
> asserts the arrow texture `_rot` == pi/2; secret (issecretvalue true) and nil facing render an
> unrotated arrow. `release.sh` passed (13 suites, foreverrules OK); zip `QuestRoute-0.8.33-dev.zip`
> SHA-256 `c0ee328677055580ca067f287fcad2d45a1bd1820221f1106c5c89c0ab0897ed`.
> **Probe owed**: install `QuestRoute-0.8.33-dev.zip`, `/reload`, open the panel and turn the
> character — the map arrow swings to match the facing (west -> pointing left); standing still it
> keeps its heading; in an instance where facing is restricted it stays pointing north.

> **Latest update, 2026-12-22 01:44 CET (0.8.32-dev: hearthstone hint — where and when; cursor-anchored map zoom):**
> Player asked for a hearthstone suggestion (best place + when to set it) and, mid-task, that the
> map wheel zoom centre on the cursor.
> (1) **HearthHint module** (`QuestRoute/HearthHint.lua`, loaded after ChainPlanner in the toc):
> the pickups route ends at the dungeon (the last leg is into the instance), so the bind is judged
> by the OUTSIDE hand-ins of the quests this plan picks up (`snapshot.quests[id].hand`, kind
> `outside`, deduped points). `HearthHint.Compute(snapshot, plan)`:
> - candidates = zones the route already stands in (origin first -> `stopIndex 0`, then each stop,
>   one candidate per zone) — binding there is free;
> - if `snapshot.entrance` is present and SPF `Estimate` answers, saving(cand) = sum over outside
>   hand-ins of max(0, Estimate(entrance -> hand) - Estimate(cand -> hand)); else fallback score =
>   count of hand-ins in the candidate's zone;
> - `action = "bind"` when priced saving >= 150s (or unpriced with a same-zone hand-in match),
>   else `"keep"` (`bound_there` when `GetBindLocation` name loosely contains the zone name,
>   `small_saving`, `unpriced`); `"none"` when there is nothing to hand in outside;
> - `when`: `"now"` (player already in the bind zone), `"stop"` (index N), `"last_stop"` (the final
>   pickup — the next leg is the dungeon).
> `HearthHint.Lines(hint)` builds panel/chat lines, reading live `ns.BindInfo()` so the
> hearthstone cooldown ("ready in Xm") counts down between renders; the saving is quoted when
> priced, else the line says no SPF estimate is available.
> Wiring: `SunkenTemple.Begin` computes it when pricing completes for phase ~= "after", stores it
> in `Sunken.lastHearth`, persists it in `SavedVariables.savedState.hearth` (RestoreSaved/Cancel
> handle it), prints "Hearthstone: <line>" + indented rest to chat after the stops list, and
> `SunkenUI.render` draws a HEARTHSTONE section (accent heading, hint lines) above the step list.
> (2) **Cursor-anchored wheel zoom** (`SunkenUI` OnMouseWheel): reads the cursor in canvas pixels
> (`GetCursorPosition / GetEffectiveScale - GetLeft/GetTop`), turns it into a fraction of the art
> at the current pan/zoom, then solves the pan for the new zoom so that same art fraction stays
> under the cursor; `clampMapPan` now clamps against `curBaseArtW * mapZoom` (base art dims
> stored per render) so the clamp is right before the next paint. Falls back to centre zoom when
> frame/cursor geometry is unavailable (offline fake).
> Tests: new `dev/tests/hearth_hint.lua` (bind-at-stop, bind-now, last-stop-before-dungeon,
> keep-already-bound, keep-small-saving, none-without-outside-handins, unpriced fallback, lines
> incl. cooldown); `sunken_ui.lua` loads HearthHint and asserts the HEARTHSTONE section above DONE
> and the cursor-anchored zoom numbers (zoom 1.25 at canvas 200,150 -> pan 0.473359/0.497297);
> `release.sh` runs 13 suites, foreverrules OK. zip `QuestRoute-0.8.32-dev.zip` SHA-256
> `8d39970c59da469f997b8378671320ee4696f94b104cb5bfa6722e1403cb3588`.
> **Probe owed**: install `QuestRoute-0.8.32-dev.zip`, `/reload`, Plan pickups: HEARTHSTONE section
> appears above DONE with a bind suggestion, zone, stop number or "now", saving and current
> bind/cooldown; wheel-zooming over a spot on the world map keeps that spot under the cursor;
> zooming out returns to the fitted view; double-click still resets.

> **Latest update, 2026-12-22 01:34 CET (0.8.31-dev: card text greyed by the card ground painting OVER it — fixed):**
> Player screenshot of 0.8.30 (curves/badges/arrow all good, card text still dim grey). Real root cause:
> the card ground texture (`card:CreateTexture`) lived on the card Button, a CHILD frame of `listHolder`
> at frame level +1 — child-frame regions always draw above the parent frame's regions, so the
> 0.16,0.17,0.20 @0.85 wash painted OVER every fontstring and glyph inside the card, dimming white to
> slate no matter what colour the text carried (so the 0.8.26 vertex-colour theory and the 0.8.29/30
> numeric SetTextColor work could not help; they stay — numeric colour is still correct). Fix:
> `cardFrame` creates bg (BACKGROUND, sublevel -1) and accent bar (ARTWORK) textures on `listHolder`
> itself at CARD_X/-y, sized in `finishCard` (338 x card height; bar 2 x height); the Button child is
> now a pure hover target (scripts only). Hover lift + hop highlight scripts unchanged, still act on
> `card._qrBg`.
> Test: `sunken_ui.lua` fake records `_owner` on created textures; asserts every card ground/bar is
> owned by the holder (not the Button), ground is 338 wide and taller than 1, >=4 grounds and >=2
> accent bars exist. `release.sh` passed (12 suites, foreverrules OK); zip `QuestRoute-0.8.31-dev.zip`
> SHA-256 `13b7584d8e01e324aae6378b9aaf4056fe9778e6c829fa77054ae267379042ae`.
> **Probe owed**: install `QuestRoute-0.8.31-dev.zip`, `/reload`, open the panel: NEXT card titles,
> travel legs and action lines render crisp white on the slate card ground; done/locked stay dim by
> design; hover still lifts the card and highlights the bowed curve on the map.

> **Latest update, 2026-12-22 01:08 CET (0.8.30-dev: bowed bezier restored, drawn solid; hover follows it):**
> Player probe of 0.8.29: the straight-line `U.drawLine` straightened the route — the bowed bezier
> shape is what the curves were, so straight chords "broke" both the route lines and the hover
> highlight. Fix: `U.drawCurve` restores the exact quadratic bezier geometry of the old drawCurve
> (control point off the midpoint by `min(48, 16% of distance)`, same perpendicular side) and samples
> it every ~8px into short `solidSeg` stretched rotated textures (length+1.5 overlap so joints close);
> route connectors 2px, hover highlight 4px through the same `U.drawCurve` (identical path per leg
> piece: prev->leg.from and leg.from->leg.to, shown/hidden by the card OnEnter/OnLeave). Rotation sign
> confirmed from Polestar's own nav tests (W target -> +pi/2, E -> -pi/2 on an up-pointing arrow):
> CCW-positive, so `atan2(-dy_down, dx)` is correct. Offline fake fallback (no SetRotation) draws
> overlapping squares along each piece. `U.drawLine` removed (no callers).
> Text stays white from 0.8.29 (`U.paintText` numeric SetTextColor after S.Font; no inline |cff) —
> unchanged by this build.
> Test: `sunken_ui.lua` now also asserts >=8 rotated curve segments, no rotated segment longer than
> 18px (short pieces, not one chord), and highlight rotations vary (>0.02 rad spread = bowed, not
> straight). `release.sh` passed (12 suites, foreverrules OK); zip `QuestRoute-0.8.30-dev.zip`
> SHA-256 `bf368061b22ff3edafb64eedfe406392ef650afed22caa9ff71e712ef93f1d26`.
> **Probe owed**: install `QuestRoute-0.8.30-dev.zip`, `/reload`: route lines bow exactly like before
> but solid (no dots); hovering a step thickens the same bowed curve; white NEXT text, round stop
> badges and the minimap-arrow player marker from 0.8.29 still in place.

> **Latest update, 2026-12-22 00:46 CET (0.8.29-dev: white NEXT card text, solid map lines, round pins, classic player arrow):**
> From the player's screenshot (0.8.25-era install: grey NEXT cards, dotted route chains, square stop pins):
> (1) **White text.** Card sub-lines and all other FontStrings no longer rely on inline `|cff` codes
> (which multiply by the FontString vertex colour and come out grey). New `U.paintText` /
> `U.hexRGB` helper parses the palette hex to numeric r,g,b, passes it to EUI's `S.Font(fs, r, g, b)`
> AND calls `SetTextColor` (else `SetVertexColor`) right after. Inline codes removed from subtitle,
> section headings, `line()`, map title/caption, off-map line, badge numbers and the "you" label;
> NEXT card travel legs and action lines switched from `C.muted` to pure white `C.text`. Done/Future
> stay dim by design.
> (2) **Solid map lines.** `drawCurve` (bezier sampled as 2px squares every 3px = dotted chain)
> replaced by `U.drawLine`: one stretched, rotated colour texture per segment via
> `Texture:SetRotation(math.atan2(-dy, dx))` (WoW rotation is CCW-positive in y-up frame space;
> confirmed against Polestar Nav/edge pointer: edge.tga apex points up and Polestar rotates it by
> `atan2(y,x) - pi/2`). Route connectors 2px @0.5-0.65 alpha, hover highlight 4px @0.95; straight
> segments, no bow. Offline fakes without `SetRotation` fall back to overlapping squares.
> (3) **Map glyphs.** Stop squares -> `U.plotBadge`: 23px dark rim disc + 17px accent disc (both
> portrait-masked circles, square fallback) + white 12px route number on OVERLAY sublevel 8. Locked
> future dots -> 11px dark rim + 7px dim accent disc; mode-icon fallback dot now a masked disc too.
> Player marker -> `U.plotPlayerMarker`: 20px `Interface\Minimap\MinimapArrow` (the classic minimap
> arrow), white vertex tint, "you" label at +10px; live 0.5s ticker anchors the marker CENTER.
> (4) **Lua 5.1 upvalue ceiling.** First compile failed: `render()` line 663 "more than 60
> upvalues". New shared helpers were grouped onto one module table `U` (render references only `U`),
> removing plotDot (dead after badges) to stay at the cap — do not add new top-level module locals
> referenced by render without checking `luac5.1 -p`.
> Harness: `dev/tests/sunken_ui.lua` fake gains `SetRotation`/`SetVertexColor` (recorded) and
> `SetTextColor` records `_color`; `SetTexture` records `_texturePath`; mask delta 4 -> 12
> (4 list glyphs + 2 badges x 2 discs + 2 future markers x 2 discs); hover highlight counted via
> `qrHighlight` flag instead of a 4x4 size probe; new asserts: NEXT heading accent colour numerically,
> badge numbers / card title / travel leg / action line pure white with no `|cff`, >=3 rotated solid
> line segments, MinimapArrow texture present, exactly 2 round badge discs.
> `release.sh` passed (12 suites, foreverrules OK, WARN 10 expected); zip `QuestRoute-0.8.29-dev.zip`
> SHA-256 `b82bfd9eb6cf9c876365128875dacbc0af4d25e8543af2f5daa5ceada3615fd3`.
> **Probe owed**: install `QuestRoute-0.8.29-dev.zip` (backup folder outside AddOns first), `/reload`,
> open the panel: NEXT card titles and sub-lines render bright white on the slate card ground;
> route lines on the world map are continuous solid lines (no dots), hover fattens the same line;
> each stop is a round accent badge with dark rim and white number; the player is the classic
> arrow pointing up with the "you" label beside it.

> **Latest update, 2026-12-21 ~23:59 CET (0.8.28-dev: minimap button):**
> Player asked for a minimap icon opening the panel directly. Added a self-contained
> draggable minimap button (no LibDBIcon dependency): 31x31 button parented to Minimap at
> frame level +2, map item icon (INV_Misc_Map_01, accent-colour fallback if the texture
> fails), tooltip "QuestRoute - Click to open or close the panel", click toggles via new
> ns.SunkenUI.Toggle() (also sets isOpen=false explicitly before Hide; real-client OnHide
> syncs the same flag). Dragging around the rim works like classic minimap buttons:
> angle from cursor vs minimap centre, radius from minimap width, persisted angle in
> QuestRouteDB.minimapAngle, restored on placement. Created at file load when Minimap
> exists and re-checked on PLAYER_LOGIN/ENTERING_WORLD (idempotent). Tests: fake Minimap
> stub; asserts button exists, click closes/reopens panel, scripted drag due east persists
> angle 0. `release.sh` passed (zip SHA in release message).
> **Probe owed**: minimap rim shows the map icon bottom-left by default; click toggles the
> panel; drag it around the rim and /reload - it stays where left.
>
> **Latest update, 2026-12-21 ~23:59 CET (0.8.27-dev: plan persists across reloads, live player marker):**
> Player: an active Go journey should remain checkable by reopening the window later, and
> the player icon on the world map should update live once the route has started.
> (1) Persistence: SunkenTemple now mirrors lastPlan/lastActions/lastForecast into
> QuestRouteDB.savedState on every store (Begin actions/forecast, pricing completion) and
> clears it in Cancel; Core's ADDON_LOADED handler calls RestoreSaved() (fills only empty
> fields). SPF resumes its own journey across reloads independently; the restored panel
> state lets the window show progress again, and Go-reuse guards (nearOrigin, actionKey,
> GetTime expiry) still protect dispatch after a reload. (2) Live player marker: the "you"
> dot now prefers the live PlayerSpot over the pricing origin, and a 0.5s ticker created
> once at Open repositions dot+label through the last render's projector while the panel
> is open (hides when the spot cannot be plotted). Tests: auto_flow persistence scenario
> (Begin persists, manual clear + RestoreSaved brings the identical plan back).
> `release.sh` passed (zip SHA in release message).
> **Probe owed**: Go a journey, close panel, /reload, reopen via DJ button - plan/cards
> restored without repricing and SPF journey still active; while following the route with
> the panel open, the "you" marker moves with you (and vanishes appropriately in other zones).
>
> **Latest update, 2026-12-21 ~23:59 CET (0.8.26-dev: Next text white, not greyed):**
> Player: Next steps still look greyed out; keep the card ground colour, make the text
> white in the foreground. Root cause: EUI's Font primitive (skinFont -> S.Font) sets the
> fontstring vertex colour, and WoW multiplies inline |cff codes by it - near-white hex x
> slate vertex rendered as slate grey (saturated accent headers survived, which masked it).
> Fix: line() and heading() reset vertex colour to white (1,1,1,1) immediately after
> skinFont so inline hex renders true; C.text is now pure ffffff and C.muted f5f5f7, atlas
> glyph tint removed (1,1,1). Card wash/background unchanged per player instruction; Done
> and Future intentionally stay dim (C.dim). `release.sh` passed (zip SHA in message).
> **Probe owed**: screenshot - Next card titles and travel/action lines render bright white
> on the unchanged slate card ground; Done/Future still visibly dimmer by design.
>
> **Latest update, 2026-12-21 ~23:59 CET (0.8.25-dev: scrollbar fixes - none on map, distinct thumb on list):**
> Player screenshot of 0.8.24: both custom scrollbars render as full-height solid accent
> bars fused with the divider/panel edge (track and thumb same accent family, thumb sized
> full-height when range read 0, sitting 2px from the edge), and the map column should have
> no scrollbar at all. Fixes: makeScroll gains showBar=false for the map column (stock bar
> still hidden, wheel scrolling retained, no track/thumb created); list column gets a faint
> white 7% track inset 6px from the edge with a distinct 5px accent thumb (95% alpha) that
> hides entirely when content fits (range 0), sizes/positions from scroll range, and is
> refreshed after every render via scrollThumbUpdaters in addition to scroll events.
> Dragging still supported. `release.sh` passed (zip SHA in release message).
> **Probe owed**: screenshot - no scrollbar anywhere on the map column; left column shows a
> faint track with a distinct proportional thumb (hidden when the list fits), inset from the
> divider, thumb moves on wheel/drag.
>
> **Latest update, 2026-12-21 ~23:59 CET (0.8.24-dev: glyph centring, custom scrollbar, contrast, verb casing):**
> Fixes from the 0.8.22 probe diagnosis: (1) Glyph/bullet centres moved from lineTop+9 to
> lineTop+7 (travel glyphs, action discs, done bullets) to sit on the text optical centre
> instead of hanging below the baseline. (2) Stock ScrollFrameTemplate scrollbar replaced
> with a custom slim accent scrollbar on both columns: template bar hidden, 4px track +
> draggable thumb driven by OnVerticalScroll/OnScrollRangeChanged and cursor drag with
> full method/numeric guards (fake-safe). (3) Muted tier brightened again (muted d8d3e6,
> dim a49db3) for card-ground contrast. (4) Panel action lines capitalise their verbs
> (Take/Objective/...) at display time to match SPF travel-line casing; chat/planner
> strings unchanged. Tests: sunken_ui action assert updated to capitalised form.
> `release.sh` passed (zip SHA in release message).
> **Probe owed**: screenshot - glyphs centred on their lines, slim accent scrollbars with
> draggable thumbs (both columns), brighter readable sub-steps, capitalised action verbs.
>
> **Latest update, 2026-12-21 ~23:59 CET (0.8.23-dev: Go pickups reuses an existing plan):**
> Player: Go pickups should not recompute when a plan already exists and the player is
> roughly at its origin. ReplanAndGo now, before Begin, checks: lastPlan with phase
> "before", no pricing in flight, player within 3 zone-units of plan.origin on the same
> map (nearOrigin helper), and quest state recheck matching plan.actionKey - then Sends
> with reuse=true instead of repricing. Send's reuse mode relaxes only its own guards:
> expiry 30s -> 1800s, exact-position -> nearOrigin; quest-state recheck and all other
> guards unchanged. Any failed reuse condition (moved away, state changed, send refused,
> already-active journey) falls through to the previous Begin recompute. Chat confirms
> "Starting journey from the existing plan; no recomputation."
> Test: auto_flow scenario counts Estimate calls across preview -> Go (unchanged: reuse)
> and after moving the stubbed player position far away (recomputes, fresh submission).
> `release.sh` passed (zip SHA in release message).
> **Probe owed**: Plan pickups, walk a few steps, Go pickups - journey starts immediately
> with the no-recomputation message and no loader; walk far away and Go again - full
> pricing with loader as before.
>
> **Latest update, 2026-12-21 ~23:59 CET (0.8.22-dev: card hierarchy + contrast + scrollbars):**
> From player screenshot of 0.8.21 cards: (1) sub-step text (C.muted 9c98ad) washes out on
> the card ground - muted brightened to c4bed4, dim to 8d869c. (2) Travel legs sat ABOVE the
> card title (inverted hierarchy vs Polestar tab-first cards) - card order is now title tab,
> then its travel legs, then actions; hover still whole-card. (3) Glyph colours inconsistent
> (yellow ferry vs dull flight/walk atlases) - atlas glyphs now vertex-tinted uniform
> (0.85,0.87,0.90); hearthstone file icon keeps its colour. (4) No visible scrollbar on either
> column (ScrollFrames created without template) - makeScroll now uses ScrollFrameTemplate.
> (5) Line budget loosened 18->19px (11px) / 19->20px (12px). Card 3 "clipping" in the shot is
> normal scroll behaviour, now discoverable via the scrollbar. Tests: travel-text order asserts
> updated for title-first cards. `release.sh` passed (zip SHA in release message).
> **Probe owed**: screenshot - readable sub-step text, title first in each card with travel
> legs under it, uniform glyph tint, visible scrollbars on both columns.
>
> **Latest update, 2026-12-21 ~23:59 CET (0.8.21-dev: Polestar-style card timeline):**
> Player asked to emulate Polestar's UI (github.com/Polestar-Guides/polestar), whose
> StepList (addon/Polestar/UI/StepList.lua, studied this session) renders steps as cards:
> soft wash ground, 2px accent bar + lifted ground on the live step, "N · Title" tab,
> 13px verb glyph per goal line at PX+GLYPH+6 text column, measured line heights,
> done steps folded to one muted line, 4px card gaps, PX8/PT6/PB7 padding.
> QuestRoute's list rebuilt on those proportions (adapted, not copied code/assets):
> Done = muted lines with small grey disc bullets (no line, no OK labels); Next = one
> card per stop containing its incoming travel legs (mode glyph icons: flight/boat/
> walk/hearth/teleport client atlases + hearthstone item icon), an "N · NPC - Zone
> coords" title at 12px, then action lines with disc glyphs; Future = muted cards with
> continuing numbers. The card itself is the hover zone (ground lifts on hover, hop
> highlight on map unchanged). Removed: vertical timeline link, gold marker badges,
> ring/pill bullets, timeline()/vlink()/badgeNumber()/discLabel()/makeZone().
> Tests updated: no marker badges (tab numbers), mask count 4 (2 done bullets + 2 action
> discs), atlas glyphs+map icons = 7, hearthstone glyph+icon = 2, hover via card button.
> `release.sh` passed (zip SHA in release message).
> **Probe owed**: screenshot - cards read like Polestar's step list: soft grounds, accent
> bar, N · titles, glyph-aligned sub-lines, muted done lines, no badges/pills/line.
>
> **Latest update, 2026-12-21 ~23:59 CET (0.8.20-dev: ring bullets instead of stretched pills, top link segment):**
> Player screenshot: sub-step pills (14x8 stretched masked circles) looked like squashed
> capsules with harsh edges and read as swellings in the line; also the travel bullets before
> Stop 1 floated with no vertical line behind them (vlinks only ran badge-centre to badge-centre).
> Fixes: (1) subPill is now a two-part ring bullet - 11px masked accent circle with a 5px dark
> masked centre (hollow node look), strip-disc fallback if masking fails, still on the OVERLAY
> layer above the link. (2) timeline() takes an optional linkFromY: NEXT passes the first
> travel lines' top, and a link segment is drawn from there to the first badge centre so the
> pre-Stop-1 travel pills sit on the line like the rest. Tests: mask count updated (2 done
> discs + 6 fixture ring bullets x2 textures = 14). `release.sh` passed (zip SHA in message).
> **Probe owed**: screenshot - small clean ring bullets on every sub-step (including the ones
> above Stop 1, now on the line), no stretched capsules.
>
> **Latest update, 2026-12-21 ~23:59 CET (0.8.19-dev: no steps during pricing, nicer spinner):**
> Player: do not show any steps until loading is done; the rotating-bar spinner is bad.
> (1) While Sunken.pricing is active the panel shows only the loader plus a "Planning route
> via Shortest Path Forever..." placeholder - Done/Next/Future/inside/warning sections are
> suppressed entirely, and the map draws no stop dots, future dots, connectors, travel icons
> or highlights (base art, title and the "you" dot remain). Interim planner-order heading is
> therefore unreachable and inert. (2) Spinner rebuilt as a ring of 8 dots orbiting with a
> fading trail (OnUpdate repositions/recolours them; static ring positions set at creation),
> replacing the single rotating bar. Tests: pricing fixture moved to its own mini-render
> asserting loader text, placeholder, and absence of interim step names while pricing.
> `release.sh` passed (zip SHA in release message).
> **Probe owed**: Plan pickups - header dot-ring spins with counts, list area shows only the
> planning placeholder (no steps anywhere, bare map), then the full final plan appears at once.
>
> **Latest update, 2026-12-21 ~23:59 CET (0.8.18-dev: centred step text, phantom blank lines, sub-step pills):**
> From player screenshot: (1) badge centre was fixed at stepTop+12 regardless of block height,
> so multi-line steps sat off-centre - timeline() now computes each badge centre after drawing
> the step as top + max(9, textHeight/2), vertically centring the badge on its text block.
> (2) "Random blank lines" were phantom wrap budget: line() reserved two-line height (34px)
> for any line over 48 chars even when it fit on one rendered line (e.g. the Grayson title,
> tram walk lines). Line height now uses the real measured width (FontString:GetStringWidth
> vs the line width, wraps clamped 1..4), falling back to the old char heuristic only when
> measurement is unavailable. (3) Sub-steps (travel leg lines and action lines) now carry a
> small pill bullet on the timeline axis - 14x8 masked oval at TL_X, vertically centred on
> its line, drawn above the link like badges (shared applyMask/topLayer helpers; disc()
> refactored onto applyMask). Test asserts updated mask count (2 done discs + 6 fixture pills).
> `release.sh` passed (zip SHA in release message).
> **Probe owed**: screenshot - badges centred on their text blocks, no phantom gaps after
> long one-line titles/legs, pill bullets on every travel/action sub-step line.
>
> **Latest update, 2026-12-21 ~23:59 CET (0.8.17-dev: solid bezier route lines instead of dotted):**
> Player screenshot of 0.8.16: map icons now visible on top (0.8.15 fix confirmed), but route
> lines were straight chains of dotted squares (3px every 12px). Replaced connector rendering
> with drawCurve(): quadratic bezier per segment (control point offset perpendicular to the
> midpoint by min(48, 16% of length)), sampled every 3px with 2px segments so they merge into
> a slim solid line; line alphas raised (travel 0.35->0.5, stop-to-stop 0.55->0.65) so the
> slimmer line still reads. Hover highlight hiSegment now reuses drawCurve (4px every 4px,
> same curve) so hover overlays the normal line exactly. Plot-rect clipping unchanged.
> `release.sh` passed (zip SHA in release message).
> **Probe owed**: screenshot - smooth slim curved lines across the ocean/hops, no dotted
> chains, icons/badges still on top, hover fattens the same curve.
>
> **Latest update, 2026-12-21 ~23:59 CET (0.8.16-dev: step badges sometimes under the timeline link):**
> Player: step numbers sometimes draw beneath the vertical timeline line, flipping between
> loads. Same class as 0.8.15: badges (marker art / masked discs / strip fallback) and the
> vlink connectors were all plain ARTWORK siblings, so stacking relied on creation/hide-show
> order rather than anything explicit. Fix: badge textures get an explicit draw layer via a
> topLayer helper - SetDrawLayer("OVERLAY", 3), pcall-guarded - applied in badgeNumber(),
> disc() and every discStrips() strip. Vlinks stay ARTWORK, so badges are deterministically
> on top in every load. `release.sh` passed (zip SHA in release message).
> **Probe owed**: a few reloads / reopenings - badges consistently above the vertical line
> in Done/Next/Future every time.
>
> **Latest update, 2026-12-21 ~23:59 CET (0.8.15-dev: map icons drawn behind tiles):**
> Player screenshot shows a flight icon peeking out from behind the map canvas edge - leg
> endpoints ARE arriving (0.8.13 suspicion of absent endpoints was wrong; the icons were
> occluded by the map tiles, which are opaque ARTWORK textures created in the same parent).
> Fix: all map overlay textures (route connectors, hover highlight segments, destination
> ring bars, mode icons) now use an overlayTex helper creating them on the OVERLAY layer with
> SetDrawLayer sublevels (lines/highlights/rings 5, mode icons 7), well above the ARTWORK
> tiles; successful mode icons also get an explicit Show(). Tiles stay ARTWORK.
> `release.sh` passed (zip SHA in release message).
> **Probe owed**: priced plan screenshot - flight/boat/hearthstone icons fully visible on
> top of the map at leg ends, route lines visible, hover highlight on top as well.
>
> **Latest update, 2026-12-21 ~23:59 CET (0.8.14-dev: pricing loader, interim results labelled):**
> Player: computation is two-step (planner, then SPF pricing) but the panel showed step-1
> results as if final, with no indication work was ongoing. Fix: `LiveRoute.Start` takes an
> optional progress callback (estimate jobs done/total, loading retries, travel-leg hops);
> `Sunken.Begin` records `Sunken.pricing {phase, stops, mode, done, total}` (set before the
> immediate planner-order render, refreshed on mode change / every 5 jobs / completion,
> cleared on success, failure, position-change, no-stops, too-many-stops and Cancel).
> Panel: spinning loader bar (OnUpdate rotation, active only while pricing) plus right-aligned
> status text "Pricing routes via SPF... N/M" / "Waiting for SPF... N/M" / "Planning travel
> legs... N/M" in the header; interim list heading reads "NEXT (PLANNER ORDER - PRICING...)"
> until a priced plan exists. Tests: live_route progress scenario (one event per estimate job,
> final event complete); sunken_ui pricing fixture asserts loader text "12/25" while computing.
> `release.sh` passed (zip SHA in release message).
> **Probe owed**: Plan pickups - loader spins with live counts, interim heading says planner
> order, then flips to SPF order/estimate with loader gone, no reopening needed. (Icons probe
> from 0.8.13 still owed if still missing: paste the PlanRoute /run output.)
>
> **Latest update, 2026-12-21 ~23:59 CET (0.8.13-dev: hover junk, map border, and missing icons):**
> From player screenshot of 0.8.12: hover showed random translucent squares, travel icons
> gone, map border still present. Diagnoses: (1) Junk = the filled-square halos (30px color
> textures at leg points + 34px at destination) - removed entirely. Highlight is now a denser
> fat polyline (4px segments every 6px) plus a hollow 4-bar ring around the destination stop;
> per hop, lines/highlights are drawn first and mode icons second so icons sit on top.
> (2) Border: clearing border colour did nothing against EUI Panel's framed backdrop - the
> canvas is no longer skinned at all and its backdrop is removed outright (SetBackdrop(nil),
> pcall-guarded) in all cases. (3) Icons: SPF leg from/to are documented fractions 0..1 but
> "absent when this client cannot place it" (Input.Place projects via
> C_Map.GetMapPosFromWorldPos, which may fail on Forever) - the icons seen in the 0.8.10
> screenshot were most likely SPF's own journey pins, not ours. LiveRoute normPlace now also
> accepts percent-format endpoints (1..100) as a robustness measure, and the release message
> carries a /run PlanRoute probe for the player to paste back if icons are still missing, to
> settle the actual leg endpoint format on the client.
> Tests: sunken_ui hover assert now counts shown 4x4 highlight segments; canvas border assert
> expects no backdrop border record; live_route teleport leg endpoint switched to percent
> format (normalisation asserted unchanged). `release.sh` passed (zip SHA in release message).
> **Probe owed**: screenshot - no junk boxes on hover (clean fat line + ring), no map border
> line, icons present at flight/boat/hearth endpoints; if icons still absent, paste the
> PlanRoute probe output from the release message.
>
> **Latest update, 2026-12-21 ~23:59 CET (0.8.12-dev: marker badges, hover highlight, thinner hairline, map border/legend/chips removed):**
> From player screenshot + follow-ups: font-number badges still rendered as stretched pills
> with off-centre numbers; header cramped against its hairline; redundant clutter on map.
> (1) **Badges**: numbered Next/Future badges now use ForeverCore's own marker art
> (`ForeverCore.Art.Marker(n)`, the gold numbered rings SPF draws for its stops; future
> tinted grey via SetVertexColor), falling back to masked disc + font number when the art
> is unavailable or returns nil (>25). Done keeps masked grey disc + OK (size re-asserted
> after masking). (2) **Header**: title y-18, subtitle y-42, hairline 1px at y-57, columns
> start y-60 (scrolls/divider adjusted, bottoms unchanged). (3) **Hover highlight**: invisible
> Button zones over each Next step block and its travel-leg lines toggle pre-built highlight
> textures (fat accent polyline segments + halos at leg icons and the destination stop) for
> that hop on the map - no re-render on hover, so no enter/leave loops; zones are pooled and
> rebuilt each render, highlights live in mapPool. (4) **Removals (player request)**: map
> canvas border gone (skin.Panel border cleared to alpha 0; no-skin fallback now borderless
> transparent backdrop), in-canvas legend caption removed (only no-stops/art-unavailable
> states keep a caption), route-order chips and the >12 "Route: 1 -> 2" fallback deleted
> along with routeChips(). Off-this-map list remains.
> Tests: sunken_ui fake gains ForeverCore.Marker stub + marker counting; asserts 4 marker
> badges, 2 masked done discs, 1px hairline, title y-18, legend/chips text absent, canvas
> border alpha 0, and scripted zone hover showing/hiding halos. `release.sh` passed (zip
> SHA in release message).
> **Probe owed**: screenshot - gold marker badges round/centred?, hairline thinner with air
> below header?, no map border/legend/chips, hover a step (title and its travel lines) and
> confirm that hop lights up on the map and unlights on mouse-out.
>
> **Latest update, 2026-12-21 ~23:59 CET (0.8.11-dev: first Plan from DJ button showed nothing until reopen):**
> Player: DJ > dungeon > QuestRoute > Plan pickups never shows the plan; closing/reopening
> the panel reveals it. Root causes found in code + SPF source: (1) SPF `Estimate` refusal
> vocabulary is combat/invalid/unreachable/loading/unavailable (types/API.lua), and
> `LiveRoute.tick` aborted ALL pricing on any non-unreachable refusal - first pricing of a
> session can answer "loading" while SPF builds its data, killing the plan at job 1.
> (2) `Sunken.Begin` stored lastActions/lastForecast synchronously but only refreshed the
> panel on success (or the no-stops path); failure/position-changed paths never refreshed,
> so the panel stayed at its pre-Plan render and only a reopen (Open renders stored
> actions/forecast, planner order, no SPF estimate) appeared to "fix" it.
> Fix: tick retries loading/combat/nil-reason estimates every 0.25s up to 40 times per job
> (~10s) before failing; Begin refreshes the panel immediately after storing
> actions/forecast (planner order instantly, SPF order+estimate+travel on completion) and
> also refreshes on pricing-failure and position-changed paths.
> Tests: live_route loading scenario (first 3 estimates refuse "loading", route still
> returns seconds==4); journal/auto flows unaffected (SunkenUI nil-guarded there).
> `release.sh` passed (zip SHA in release message).
> **Probe owed**: fresh login -> DJ button -> Plan pickups: panel fills immediately with
> planner-order steps, then updates to SPF order/estimate without reopening; chat should
> no longer show "Could not plan: loading" on first use.
>
> **Latest update, 2026-12-21 ~23:59 CET (0.8.10-dev: travel mode icons on the map):**
> Player asked for Flight Master / Boat / Hearthstone icons on the panel map where the
> route legs use them. SPF leg vocabulary confirmed from its source: modes flight, boat,
> zeppelin, lift, tram, teleport, walk; `JourneyLegDetails` from/to are the leg's outer
> LegPoints projected to API places (docks, flight masters, teleport destinations).
> Changes: (1) `LiveRoute.collectTravel` now retains normalised leg endpoints
> (`{z,x*100,y*100}`, fractions validated 0..1) alongside mode/text/seconds.
> (2) Panel map draws, per hop, a faint polyline through the legs' real intermediate
> places (replacing the straight stop-to-stop connector for hops that have travel), with
> mode icons at leg ends - flight masters at BOTH flight ends, ferry/zeppelin docks at
> both ends, lift/tram arrows, hearthstone icon (INV_Misc_Rune_01) at a hearthstone
> teleport's destination, TaxiNode atlas for other teleports; walk legs get no icon.
> Icons are deduped per kind+pixel and respect zoom/pan via plotPoint.
> (3) Icon art is SPF's own client-proven choice: atlases taxinode_alliance/horde/neutral
> (by player faction), flightmasterferry, poi-door-arrow-up/down - each checked with
> C_Texture.GetAtlasInfo before SetAtlas; zeppelin uses SPF's bundled media file;
> anything unavailable falls back to a small mode-coloured dot.
> Tests: live_route asserts endpoint retention/normalisation; sunken_ui fixture legs gain
> endpoints + a boat leg, fake gains SetAtlas/C_Texture/string-path counting; asserts 4
> atlas icons (2 flight + 2 boat) and 1 hearthstone icon per render. `release.sh` passed
> (zip SHA in release message).
> **Probe owed**: priced plan screenshot - flight/boat/hearth icons visible at the right
> places (atlas names are SPF-proven on this client, INV_Misc_Rune_01 is the standard
> hearthstone item icon; SetTexture/SetAtlas failures fall back to coloured dots, so a
> dot where an icon was expected names the missing asset), plus still-pending badge
> roundness and zoom/pan checks.
>
> **Latest update, 2026-12-21 ~23:59 CET (0.8.9-dev: HOTFIX 2 - OnEscapePressed on plain Frame):**
> Same class as 0.8.8: first open from the DJ button threw
> `QuestRouteSunkenFrame:SetScript(): Cannot assign script handler for 'onescapepressed'`
> at SunkenUI Open line 1107. Plain Frames reject OnEscapePressed on this client too.
> ESC-close is actually provided by UISpecialFrames registration (already present); the
> handler only synced the `isOpen` flag. Fix: assignment pcall-guarded, and `isOpen` now
> syncs via pcall-guarded OnHide instead. Full SetScript audit done: OnEvent (event
> frames), OnEnter/OnLeave/OnClick (buttons), OnMouseWheel (ScrollFrame + canvas),
> OnDragStart/Stop + OnMouseDown/Up + OnUpdate (main Frame/canvas) are all supported and
> already proven in game; only OnDoubleClick and OnEscapePressed were unsupported. Dead
> `UI.lua:170` has the same pattern but is not in the TOC load list / release zip.
> Test fake now mimics the client: SetScript errors for OnDoubleClick/OnEscapePressed on
> plain Frames; asserts OnHide present and OnEscapePressed absent on the panel; empty-state
> ESC simulation updated to Hide + OnHide. `release.sh` passed (zip SHA in release message).
> Probe owed: first DJ-button open is error-free, ESC still closes, plus pending badge/
> zoom checks from 0.8.7-0.8.8.
>
> **Latest update, 2026-12-21 ~23:59 CET (0.8.8-dev: HOTFIX for 0.8.7's broken panel creation):**
> 0.8.7 errored in game: `Frame:SetScript(): Cannot assign script handler for
> 'ondoubleclick'` at SunkenUI Open. Plain Frames do not support OnDoubleClick (buttons
> only). The error aborted the creation block at the map-handler assignments, so the
> divider and ALL footer buttons were never built; frame local was already set, so later
> opens showed the half-built panel (player screenshot confirms: hairline/X/header fine,
> footer empty, map blank because Plan could not be pressed). Fix: OnDoubleClick removed;
> double-click reset now detected manually in OnMouseDown (two Left presses <0.35s apart
> via GetTime); OnMouseWheel/OnMouseDown/OnMouseUp assignments pcall-guarded so an
> unsupported handler can never abort creation again. Test updated: fake GetTime, rapid-
> pair reset asserted, OnDoubleClick script asserted absent. **0.8.7 zip is broken - do
> not use; 0.8.8 supersedes it.** Probe owed: panel builds with buttons, zoom/pan/reset
> work, badges round (still unverified - player's screenshots so far had no priced plan).
>
> **Latest update, 2026-12-21 ~23:59 CET (0.8.7-dev: map zoom/pan, real masked circles, drawn X, hairline, spacing):**
> From player screenshot of 0.8.6-era panel: badges rendered as SQUARES (the 0.8.5
> `tex:SetMask` shortcut silently fails on Forever), X missing/doubled, check glyphs as "?",
> header cramped, map letterboxed. Changes:
> (1) **Badges**: proper MaskTexture API - `listHolder:CreateMaskTexture()` +
> `SetAllPoints(badge)` + `SetTexture(TempPortraitAlphaMask, CLAMPTOBLACKADDITIVE x2)` +
> `tex:AddMaskTexture(mask)`, pcall-guarded; `SetMask` shortcut as second try; square-disc
> pixel strips as final fallback. Number label nudged 1px down for optical centring.
> (2) **Close X**: drawn from two rotated bar textures (SetRotation ±45°) on a dark bg with
> accent hover - no font glyph, no skin CloseButton (both failed in game: glyph missing,
> text label off-centre/doubled). Skin CloseButton no longer called.
> (3) **Hairline**: 936x2 accent texture at y=-50 under the subtitle, recoloured from live
> accent every render.
> (4) **Map zoom/pan**: canvas mouse-enabled + SetClipChildren (pcall-guarded). Wheel zooms
> 1.25x/notch around view centre (1x..8x); left-drag pans with art following cursor
> (GetCursorPosition deltas / effective scale, clamped so art covers plot); double-click
> resets. View resets on dungeon change. Tiles now cropped to the plot rect with adjusted
> texcoords; dots/connectors outside the view are skipped (not counted as off-map -
> plotPoint returns "view" vs "top"). Pan refreshes throttled to 50ms and preserve both
> scroll columns. Wheel over the map zooms instead of scrolling that column.
> (5) **Spacing**: title y-16, subtitle y-38, 5px extra before section headings (except
> first), line heights 18/34, timeline min step height 28, action lines indented 30 vs
> title 26.
> Tests: sunken_ui fake gains CreateMaskTexture/AddMaskTexture + GetCursorPosition; asserts
> hairline texture, CloseButton never called, and scripted wheel-zoom/drag-pan/double-click
> via the real canvas scripts. `release.sh` passed (see release message for zip SHA).
> **Probe owed (0.8.7 screenshot)**: badges actually round now?, X single+centred?, hairline
> accent line visible?, wheel zoom/drag pan behave + no leak outside canvas border,
> spacing, plus still-owed DJ button/world-map checks from 0.8.2-0.8.6.
>
> **Latest update, 2026-12-21 ~23:55 CET (0.8.6-dev: exact tour ordering):**
> Player reported the Tanaris stop placed last although closest. Root cause candidate:
> `LiveRoute` ordered stops with greedy nearest-neighbour seeded from each first stop only
> (n candidate tours), which can miss the optimum even when the optimal tour starts at the
> closest stop (greedy second choice is a trap; proven with a directed-matrix
> counterexample: NN 79 vs exact 73, both starting at the closest stop). Fix: exact
> Held-Karp DP over the directed SPF estimate matrix for n<=12 (runs after NN, replaces it
> only on a strictly cheaper tour, so tie behaviour and all existing flow tests are
> unchanged; also rescues cases where every greedy seed dead-ends). >12 stops keep NN.
> Regression test in `live_route.lua` encodes the counterexample matrix. Note SPF costs are
> travel times over the known flight/boat network, not geographic distance, and later
> fixed-origin legs exclude hearthstone/teleports, so an exact optimum can still end at a
> geographically close stop if returning from it is expensive - the travel legs now shown
> in the timeline make that visible. `release.sh` passed; `QuestRoute-0.8.6-dev.zip`
> SHA-256 in the release message. Supersedes 0.8.5-dev (itself unprobed in game; one 0.8.6
> screenshot now covers DJ button, world map, header/90%, timeline badges, travel legs,
> and whether Tanaris ordering changed).
>
> **Latest update, 2026-12-21 ~23:50 CET (0.8.5-dev: map-maximised layout, masked badges, travel legs, black border, X fix):**
> Player screenshot of 0.8.4 showed: strip-built timeline discs jagged with off-centre
> numbers, done checks rendering as "?" in the EUI font, cyan 1px border, X glyph doubled
> and off-centre, world map letterboxed tiny in a near-square canvas. All fixed here (these
> badge/border/X/travel changes were implemented after the 0.8.4 screenshot but never
> released - 0.8.5 is the first zip containing them):
> (1) **Layout maximises the map**: panel 960x560 (clamped to screen), timeline column 364px,
> map column 552px, canvas 538px wide with height computed per render from the world art
> layer's own aspect ratio (`plotH = plotW * layerHeight/layerWidth`, clamped 170..420;
> canvas resized only when the computed height changes). No more letterboxed square.
> (2) **Badges**: strip discs replaced by one colour texture per disc clipped with the
> client's built-in circular alpha mask (`SetMask("Interface\\CharacterFrame\\TempPortraitAlphaMask")`,
> pcall-guarded, square fallback); done label is now "OK" not a check glyph.
> (3) **Border black** (0,0,0,1) on main frame and map canvas fallback.
> (4) **Close X**: dedicated button - EUI `S.CloseButton` glyph alone when skinning is on
> (no competing "x" label; label hidden if skin arrives later), plain centred x otherwise.
> (5) **Travel steps**: `LiveRoute` now collects SPF `PlanRoute` legs sequentially per hop
> after ordering (player->stop1->...->finish if any), stored as `plan.travel[destIndex]`
> {mode,text,seconds}; NEXT timeline renders player legs above step 1 and hop legs between
> stops, each as SPF's own leg text plus duration. Absent/failing PlanRoute = no travel lines.
> Tests: live_route travel scenario (sequential calls, chained places, failed hop tolerated),
> sunken_ui asserts (960 panel, 538x309 aspect-sized canvas in fixture, 6 masks, black
> border recorded, no "x" label, travel text positions/durations). `release.sh` passed;
> `QuestRoute-0.8.5-dev.zip` 61,613 bytes, SHA-256
> `69adba2ddb8f874badc59d814fb959139e0a986beab096f7b52de5da60ce7b65`. Supersedes 0.8.4-dev.
> **Probe owed (one screenshot of 0.8.5 covers all)**: masked badge roundness/number
> centring, black border, X glyph single and centred, travel legs present between stops,
> map fills canvas width without letterbox, both continents' art present (world-layer
> caveat from 0.8.3 still applies), DJ header button from 0.8.2.
>
> **Latest update, 2026-12-21 ~23:35 CET (0.8.4-dev: Done/Next/Future timeline steps):**
> Left panel route steps are now a graphic timeline, fully in-code (no image assets):
> filled discs built from 2px horizontal texture strips. Sections: DONE (completed quests,
> grey discs with check label, solid grey connector), NEXT (SPF-order stops, accent-filled
> numbered discs in the live EUI accent, solid accent connector, dark number text), FUTURE
> (locked steps continuing the numbering, dim discs, dashed grey connector). Connectors are
> drawn before discs so lines pass behind them. The old COMPLETED text section is gone
> (merged into DONE); IN PROGRESS/INSIDE/ITEM STEPS/WARNINGS remain as compact lists below.
> DONE only renders when completed quests exist. Watch for: the check glyph rendering in
> the EUI font (tofu = swap labelText to "OK"), disc strip edges at small size.
> Tests: circle labels 1/2/3/check asserted, >=40 disc/connector textures in the fixture
> render, headings DONE/NEXT. `release.sh` passed; `QuestRoute-0.8.4-dev.zip` 60,433 bytes,
> SHA-256 `24e84b1a18119cd6ac7db22c8feb7cc50b90b8154d915232ef272cedf879c256`. Supersedes
> 0.8.3-dev. Still owed: in-game probes for 0.8.2 DJ button, 0.8.3 world map/header/90%,
> and now the timeline rendering - one screenshot of 0.8.4 covers all three.
>
> **Latest update, 2026-12-21 ~23:20 CET (0.8.3-dev: world map both continents, header padding, solid 90%):**
> Player screenshot of 0.8.1 in game confirmed: Marvon stop #1 present (started-chain fix
> works), EK pins correctly placed, but Tanaris off-map, title clipped to top border,
> duplicated map title/caption, border thick/dark. 0.8.3 changes: (1) map is now the single
> top-level **world** map (e.g. Azeroth) so both continents show; stops plot via direct
> `GetMapRectOnMap(zone, world)`, falling back to composed zone->continent->world rects,
> schematic only as last resort (caption says so); tile cap raised 64->128 for world art.
> Caption is now a legend, not a repeated title. (2) Header padding: title -14, subtitle
> -35, close X 24px at -9 (centred on the title row). (3) Main frame backdrop is explicit:
> solid panel colour at **0.90 alpha, 1px accent border** - `S.Shell` no longer called on
> the main frame (buttons/fonts still EUI-skinned). Tests cover: no Shell call, backdrop
> alpha/edge recorded by the fake, title point -14, Azeroth title, Tanaris plotted via
> composed rect (direct world rect deliberately absent in fixture), legend caption.
> `release.sh` passed; `QuestRoute-0.8.3-dev.zip` 59,538 bytes, SHA-256
> `304c9e3aaca0002d3542c20de3524a90ab4e83f0d43eebe6019c3bad9a7a44d0`. Supersedes 0.8.2-dev.
> **Probe owed**: install 0.8.3, screenshot panel - verify both continents render on the
> world art (world layer may be continent-assembled; if only one continent's art appears,
> fall back to tiling each continent into its world rect), Tanaris pin #1 on land, header
> spacing and 90%/1px border look right. Also still owed from 0.8.2: DJ header button probe.
>
> **Latest update, 2026-12-21 ~23:05 CET (0.8.2-dev: DungeonJournal header button replaces panel picker):**
> The panel dungeon picker is removed. QuestRoute now injects a "QuestRoute" button into
> DungeonJournal's own dungeon header at runtime (no DJ files modified): parented to
> `ForeverDungeonJournalFrame.headerPanel`, anchored LEFT of `dungeonRouteButton` RIGHT
> (+6px, falling back to lfg/location buttons), UIPanelButtonTemplate + `FDJ.OwnFonts` +
> DJ gold label, skinned via EUI `S.Button` when available. Source-derived from DJ 3.0.14
> (`Core/Journal.lua`: named main frame created in its PLAYER_LOGIN handler, headerPanel
> inside the content panel that hides on the home view, `FDJ.GetSelectedDungeon()` public
> getter at line 16705). Injection runs on PLAYER_LOGIN/PLAYER_ENTERING_WORLD with bounded
> C_Timer retries (20 x 1s) and again on panel Open; idempotent (one button). Click reads
> `GetSelectedDungeon()` (fallback: stripped dungeonTitle text), calls `SetDungeon(name)`
> then `Open()`. `/qr` still opens the panel for the last selected dungeon (default Sunken
> Temple). Tests: `sunken_ui.lua` now asserts no picker button and covers injection
> (parent, OwnFonts, select+open, idempotence, title fallback); journal_flow/auto_flow
> still pass with the event-frame registration. `release.sh` passed;
> `QuestRoute-0.8.2-dev.zip` 59,260 bytes, SHA-256
> `9e11fd061be4ec14f583929a8056d14953ab8a0903970291fd2d327a10897f32`. Supersedes 0.8.1-dev
> (which itself is unprobed in game). **Probe owed**: install 0.8.2, open any dungeon in
> DungeonJournal, confirm the QuestRoute header button appears right of Route, click it,
> confirm panel opens for that dungeon; screenshot welcome. If the button is missing,
> paste `/qr probe` output (DJ version/frame creation order may differ in the installed build).
>
> **Latest update, 2026-12-21 ~22:50 CET (0.8.1-dev: EUI skinning, single continent map, started-chain fix):**
> Player screenshots of 0.8.0 showed the panel renders in game but looked stock Blizzard
> (template buttons, Blizzard fonts, purple palette) with empty per-zone pseudo-maps.
> 0.8.1 fixes all three complaints plus a chain bug found from the same session:
> (1) **EUI Skinning API**: panel registers `EllesmereUI.RegisterSkin("QuestRoute", ...)`
> (apiVersion 4, github.com/EllesmereGaming/EllesmereUI SKINNING_API.md) and paints via
> `S.Shell/S.Panel/S.Button/S.CloseButton/S.Font`; headings, dots and chips use the live
> accent (`S.GetAccentColor()`, re-read every render, `OnLooksChanged` re-renders);
> fallback without EUI/skin is flat dark buttons + Forever-default bronze accent #DCA77F
> and EUI global font path when available. TOC OptionalDeps now includes EllesmereUI.
> (2) **Single continent map** replaces per-zone boxes: continent chosen by stop majority,
> art tiled via `C_Map.GetMapArtLayers/GetMapArtLayerTextures` (same contract as Blizzard's
> map canvas; cf. dungeon-questie's Artwork.lua on the same client family), stops plotted
> through `C_Map.GetMapRectOnMap(zone, continent)`, route line in SPF order, dim future
> dots, white "you" dot; other-continent stops listed as "Off this map", never plotted at
> invented positions; schematic fallback with caption if art/rects unavailable.
> (3) **Started-chain objectives**: quest 3445 (The Sunken Temple, "Find Marvon Rivetseeker
> in Tanaris.") produced no stop because `JournalData.buildObjective`'s talk-to fallback
> only accepted speak/talk prefixes. It now also accepts find/report to/return to/go to/
> seek/meet (+ hand-in NPC name immediately after, so collect/delivery text still refuses).
> Verified against real DJ 3.0.14 scratch data (`dj/repro_3445.lua`): objective resolves to
> Marvon, Tanaris 1446 52.6,45.8 and the planner emits the stop. journal_data now 111 checks.
> `release.sh` passed; `QuestRoute-0.8.1-dev.zip` 58,688 bytes, SHA-256
> `634dcf6c6e517ac3ee2e2db7262a163acea13b672c5efca5b74d23324c1bd285`. Supersedes 0.8.0-dev.
> **Probe owed for 0.8.1**: install manually, screenshot panel (style + continent map dots -
> check for Y-flip), Plan Sunken Temple and confirm Marvon Broken Pillar stop appears.
> Residual: Jammal'an/Haze of Evil objectives remain unstructured in DJ (inside-dungeon
> steps, shown as in-progress/no-stop, not routed outside).
>
> **Latest update, 2026-12-21 ~22:40 CET (panel UI + all dungeons, 0.8.0-dev):**
> `SunkenUI.lua` is now a full panel in the 0.5 EllesmereUI-style palette (theme borrowed via
> `EllesmereUI.GetThemeColor` when present): left column lists the route in SPF order, future
> locked steps, in-progress quests with no routable stop, inside-only steps, item steps,
> completed quests and journal warnings; right column is a per-zone map (numbered stop dots
> in route order with same-zone connectors, dim dots for locked future takes, white "you"
> dot at the priced origin, route-order chips). Zones are plotted in separate boxes because
> coordinates are per-zone. Position persists in `QuestRouteDB.ui`. `SunkenTemple` now stores
> `lastActions`/`lastForecast` and refreshes the panel when pricing completes.
> Dungeon selection: `JournalData.Dungeons()` returns sorted canonical DJ dungeon names with
> quest lists; `Sunken.currentDungeon` (default Sunken Temple) drives `Read()`/prints, and
> `SetDungeon()` cancels the watch/journey and clears stored plans. The picker button
> (top-right) lists all such dungeons. Chat prints use the selected dungeon name. The module
> name `SunkenTemple` is now historical only.
> Tests: `sunken_ui.lua` rewritten with a capable fake (buttons, picker selection, drag save,
> SPF-order rendering incl. completed section, map dots, empty state); `journal_data.lua` 108
> checks (Dungeons); `journal_flow.lua` gains a switch-to-Deadmines-and-back flow.
> `bash dev/tools/release.sh` passed (journal_data 108, chain_planner 200, auto_replan 96,
> foreverrules OK) and built `QuestRoute-0.8.0-dev.zip` (55,716 bytes, SHA-256
> `ac9af065d1e7818164c96469cb38a57f8e9c89631f37749cc5dcbc5ba488170f`).
> **Not in-game verified:** panel rendering, picker, and any non-Sunken-Temple dungeon need a
> player probe of 0.8.0-dev (install manually, `/qr probe`, open panel, Plan for Sunken Temple
> and one other dungeon, paste output). The 0.7.0-dev zip from the item-step fix is superseded.
>
> **Latest update, 2026-12-21 ~22:04 CET (pickup after previous agent stopped in flight):**
> Item-step satisfaction is implemented and the full release gate passes. `CharacterState.Read`
> now reads bag counts for `item`-mode `preGroups`/`chainGroups` (and pseudo item records)
> regardless of the dependent quest's active state, each item queried once per read; an
> unreadable count stays absent, never zero. `ChainPlanner`'s view builder now carries
> `state.itemCounts` (it was silently dropped by the field whitelist — `planObjective` read
> counts from `state`, but prerequisite grouping only sees the view), `normalizeGroups`
> preserves an explicit item `count`, and an item group is satisfied by possession
> (`have >= required`, default 1; journal `quality` is never treated as a quantity).
> Tests: `chain_planner.lua` 200 checks (5 new), `character_state.lua` new item-step section,
> `auto_flow.lua`'s final scenario ("item acquisition unlocks a journal prerequisite") passes.
> `bash dev/tools/release.sh` passed end to end (all suites, `luac5.1 -p` on every lua file,
> `foreverrules: OK`) and rebuilt `QuestRoute-0.7.0-dev.zip` (50,402 bytes, SHA-256
> `2eca82daed9c08d8f1c899e9b4545763fc2100ca078a4a77ed5f8becae58c68f`, TOC files only).
> Player's in-game probe of this build (2026-12-21, client 1.60.1/71542, interface 16001):
> SPF 2.18 with Estimate/NavigateRoute present and no "player origin unsupported" line;
> DungeonJournal 3.0.14 resolved with candidates=25, expanded=62, missing=0, warnings=1
> (count only — warning text prints on Plan); level 50 Alliance, position 1444 45.144,25.366.
> This verifies the probe path only, not any journey. Next: player's Plan pickups output.
> Plan pickups output (player-reported, same session, standing at 1444 45.144,25.366):
> SPF priced 4 frontier stops live in 27m02s — Lord Grayson Shadowbreaker, Stormwind City
> 48.4,50.2 (take Chillwind Point); Brohann Caskbelly, Stormwind City 69.5,40.4 (take
> In Search of The Temple); Commander Ashlam Valorfist, Western Plaguelands 42.8,84.0
> (take Dispelling Evil); Ancient Egg, The Hinterlands 57.6,86.8 (objective). The single
> warning is quest 3447: turn-in text "Altar of Hakkar, Sunken Temple" differs from inside
> pin "Idol of Hakkar" (inside hand-in; no outside stop affected). Forecast lists 12 locked
> future takes in coherent chains (Brohann 6-deep to Into The Temple of Atal'Hakkar; Marvon
> Tanaris Stone Circle chain; Ashlam WPL chain; Yeh'kinya's The God Hakkar behind Ancient
> Egg). Wrong-faction (2) and wrong-class (14) notes filter correctly for a level-50
> Alliance Hunter. Three in-progress quests get no objective stop because DJ structured
> data has no objective location — Jammal'an the Prophet, The Sunken Temple, Haze of Evil —
> correctly not invented, but the tour does not guide those objectives. The Essence of
> Eranikus item take is inside, also no outside stop. Muigin and Larion appears nowhere:
> consistent with already completed (completed quests print nothing), unconfirmed — if it
> is still in the player's log, that is a coverage gap. Journey dispatch (Go) not yet
> player-confirmed.
> Still **not in-game verified** beyond the probe and Plan pricing and no independent second-agent review of this fix: next step
> is the player's manual install + `/qr probe` + Plan inspection. `QuestieSupplement` remains
> unintegrated (110 checks, not in TOC/release zip); the whole-chain pre-dungeon itinerary is
> still not built (forecast only). The sections below predate this fix; where they say
> `chain_planner` was incomplete at 155 checks or the 20:07 zip was current, this block wins.
>
> **Latest update, 2026-12-21 ~20:00 CET:** The QuestieDB supplement remains **unintegrated**:
> it is not in the TOC, release gate, or planner. Its reviewer/implementer corrected objective
> tuple interpretation, reputation and kill-credit entries, item starts, instance/sentinel handling,
> and QuestieDB-vs-client objective indices. Parent added a regression and a conservative guard:
> multiple different starter/finisher NPCs or objects are not arbitrarily selected without faction
> or player-choice knowledge; they are retained as alternatives. `lua5.1 dev/tests/questie_supplement.lua`
> passed **105 checks**. Real QuestieDB 1.1.15 emulator smoke passed with 12 fixture quests, 1066
> areas, 11 pickups, 8 hand-ins, 3 objective applications, 3 points and 1 conflict. Run it from
> `~/.hermes/profiles/van-cleef/cache/scratch/qdb-v1.1.15` with `lua5.1 ../dj/smoke_supplement.lua`;
> its relative emulator paths fail from the QuestRoute repository. The smoke uses fabricated blank
> quest snapshots and does not validate client behavior or journal/planner integration. Item starts,
> multiple alternatives, extra objectives, progress matching and QuestieDB map provenance still
> require end-to-end decisions. Do not present this as shipped or fully safe.
>
> The DungeonJournal chain changes were left incomplete at one worker's iteration cap: OR-group,
> breadcrumb, item-step and done-by modeling changed, but new tests were missing and the old
> `journal_data.lua` fixture failed. A continuation was dispatched as `deleg_fafa0d02` to complete
> these and test them. Recheck the live worker status and files before editing its assigned modules;
> if it did not finish, continue from the diff rather than assuming success. No release gate has
> passed since its changes. The old 0.7.0-dev zip is stale and must not be used.
>
> **Additional WIP, 2026-12-21 (after 19:40 section below):** Independent reviews found real DJ
> `choice` groups mis-modeled as AND, breadcrumb/item pseudo-step issues, `QUEST_DONE_BY` ignored,
> QuestieDB supplement's objective tuple/index/item-start interpretation errors, and other genuine
> coverage gaps. At that time two workers were fixing `JournalData`/`ChainPlanner`/
> `CharacterState` and `QuestieSupplement` respectively. **Do not ship or use the old zip.**
> The earlier 19:40 summary is historical while those files are being edited.
>
> Parent improved `AutoReplan`/`SunkenTemple`: genuine async completion instead of polling an old
> SPF stop; held-stop pause distinguished via `Journey().guided`; combat and loading retries;
> a foreign journey takeover stops the watch; coalesced ownership races and stale/empty signatures
> covered; permanent errors clear QuestRoute's stale route; duplicate Go does not rewind; preview
> refuses while a journey is watched rather than silently disabling it. `PLAYER_ENTERING_WORLD` and
> `PLAYER_CONTROL_GAINED` retry work after missing positions. `Core.PlayerSpot` rejects `(0,0)` and
> nonnumeric/secret/out-of-range coordinates. 2026-12-21 host commands `lua5.1 dev/tests/auto_flow.lua`,
> `auto_replan.lua` (96 checks), `live_route.lua`, `spf_contract.lua` passed; `git diff --check` passed.
> A review report suggested arithmetic on false in `LiveRoute`: explicit unreachable-first and
> unreachable-final regression tests pass on the existing implementation; no crash was reproduced.
> All event/ownership tests use a fake SPF/client; in-game behavior is still unverified.
>
> **Current WIP, 2026-12-21 ~19:40 CET — NOT SHIPPABLE / NOT IN-GAME VERIFIED.** The player
> rejected manual replanning and asked for DungeonJournal information to be used fully; do not
> present 0.7.0-dev as satisfying that request. He also explicitly requested this handoff. Branch
> `master`, base `88df287`, working tree dirty with many untracked modules/tests: run `git status`
> before touching anything. `QuestRoute-0.7.0-dev.zip` is OLD; do not deploy, claim it contains the
> new changes, or overwrite the user's Windows install. Product direction below still applies.
>
> **Integrated since 0.7.0-dev:** `AutoReplan.lua` is in the TOC. A manually started Sunken route
> watches quest/log, level and bag events, replans with debounce, retries combat/loading/state/motion,
> checks SPF ownership immediately before dispatch and does not replace paused/foreign guidance.
> Empty-frontier route is cancelled by QuestRoute but its watch remains active. Synthetic
> `dev/tests/auto_flow.lua` exercises these cases; `auto_replan.lua` checks state handling. Player
> has not tested this in-game and known caveats remain below.
>
> `JournalData.lua` now resolves pickup/hand-ins across DJ `QUEST_PREREQ_DETAILS`,
> `QUEST_START_MAPS`, and `TURNIN_SPOTS`, rejecting contradictory names/locations; reads structured
> `routeGoals` for multiple outside objective areas; uses instance evidence; stops treating routing
> hint `routeAsk` and objective `requiredItems` as universal pickup gates. `CharacterState.lua` reads
> goal item counts, and `ChainPlanner.lua` routes each remaining goal and limits prerequisite work
> to eligible candidate closures. `Forecast` exposes some locked pickups in chat, **not an optimised
> whole-chain tour**. It is not sufficient to satisfy the player's whole-chain routing request.
>
> **Offline proof:** on 2026-12-21 `journal_data.lua` 91 checks; `chain_planner.lua` 155 checks;
> `auto_replan.lua` 91 checks; `auto_flow.lua` passes; `character_state.lua` and `journal_flow.lua`
> pass. The scratch `dj/smoke_integrated.lua` loaded published DJ 3.0.14 and, with a **synthetic**
> level-50 Alliance Hunter and 3 assumed active quest IDs, found 4 current stops (previously 3),
> including the journal's `routeGoals` for Muigin and Larion; SPF was a stub, not the live client.
> Last comprehensive release run predates these edits. A release must run all current tests,
> static Forever rules and packaged-zip tests; no new candidate artifact is endorsed yet.
>
> **Not wired:** `QuestieSupplement.lua` + `dev/tests/questie_supplement.lua` (70 synthetic
> checks) are exploratory: not in TOC or release. Review its assumptions before integrating,
> especially item-start drop locations vs actual pickup actions, faction-specific trainer choice,
> inside/outside disambiguation, multi-objective alternatives, and QuestieDB's partial objective
> progress. A real QDB 1.1.15 emulator smoke exists in profile scratch `dj/smoke_supplement.lua`;
> its 12 records are synthetic blank snapshot fields, not the real DJ snapshot. Runtime data is
> read from addons; do not copy DungeonJournal's All Rights Reserved source/data into this repo.
>
> **Immediate work:** (1) integrate a safe QuestieDB supplement or equivalent and cover every DJ
> chain objective/pickup/hand-in, including multi-target goals and alternatives, missing gates,
> item-start mechanics, prior visits/choice chains and conflicts. `Data/QuestUpdates.lua` around
> 9008–9194 contains useful `routeGoals` currently missed by the old version. `QUEST_DONE_BY`
> and `choice` semantics require explicit handling: current chain adjacency assumes AND. (2) Build
> a true pre-dungeon whole-chain itinerary using live, directional SPF estimates, precedence and
> predicted future steps; current forecast only prints later pickups, not all objectives/hand-ins,
> and SPF receives only actionable frontier. Avoid claiming global optimality. (3) Resolve remaining
> auto-replan failure/retry cases and static review issues; `AutoReplan` still has a legacy default
> polling job not used by Sunken integration, and event/combat/arrival semantics need live checks.
> (4) Generalize dungeon selection after Sunken validation, as originally requested.
>
> **Live probe owed:** user reported DJ 3.0.14, Forever client `1.60.1/71542` (Dec 16 2026), SPF
> API 2.18 and QuestieDB 1.1.15 contract 6. These are player-reported/probe results for the *old*
> build, not proof this WIP works in-game. After code, tests, independent review and new package,
> ask player to install manually (backup folder outside `AddOns`), run `/qr probe`, use Plan and
> inspect output before Go; obtain actual quest state and route observations. Do not invent it.
>
> **0.7.0-dev prototype, 2026-12-21:** Player explicitly asked to build the DungeonJournal companion.
> `JournalData.lua`, `CharacterState.lua`, `ChainPlanner.lua` and `LiveRoute.lua` are wired into the TOC
> and Sunken Temple UI. They read the installed journal, evaluate the player's live quest state, and send
> currently actionable outside frontiers to SPF. Unknowns block unsafe assumptions; no entrance is sent.
> Host fixtures and a scratch smoke against published DungeonJournal 3.0.14 passed; no new client test yet.
> Integration is not a full quest tour: no automatic replan, no general dungeon picker, incomplete objective
> and gate/hand-in support. The first client check is `/qr probe` then `/qr` → Plan pickups, before Go.
> Candidate artifact `QuestRoute-0.7.0-dev.zip` SHA-256
> `60ecd63610f1896c21d61316830f70f89285bc71d345c9444e0b500ad63f953a`; extracted-zip adapter, state,
> chain planner, journal flow, route and UI tests passed, plus Forever static checks (WARN 10 remains).
> Offline DJ 3.0.14 smoke under a synthetic level-50 Alliance Hunter with the three reported active quest
> IDs produced three pickup stops and an SPF-stub submission; this is not the player's complete log or a
> real SPF journey. Release scripts do not run the obsolete `sunken_flow.lua` (superseded by journal flow).
> Source edits remain uncommitted; save any new user files before changes; never deploy to Windows remotely.
>
> **Product direction, clarified by the player:** QuestRoute is a companion to Exehn's DungeonJournal,
> not a replacement journal or an independent curated dungeon guide. Its job is to navigate **all applicable
> quests for the selected dungeon**, including prerequisite work before entry and hand-ins afterward. Read
> the installed journal's dungeon quests, chain information, locations and notes without copying/bundling
> its protected content; use the live quest log, completion, level, faction/class and location, then SPF's
> live travel estimates to produce practical journeys. Account for unfinished chain objectives, ordering,
> item/inside starts and separate dungeon visits; show unknown gates/locations or conflicts instead of
> claiming completeness. Re-plan when character or quest state changes; do not promise a global optimum.
> Keep DungeonJournal as the guide/UI of record and QuestieDB as an optional gap-filler if necessary.
> This is the intended design, not an implemented or live-tested integration. Start by validating it on
> Sunken Temple, then generalize across journal dungeons; see the probe and unresolved issues below.
>
> **Latest: 0.6.1-dev Sunken Temple prototype, 2026-12-21.** The 0.4/0.5 sections below are historical,
> not evidence of live functionality. The build is uncommitted. See README.
> On Forever build 1.60.1/71542, the 0.6.0-dev probe confirmed SPF 2.18 answered, but QuestieDB 1.1.15
> refused contract 7. That was our error: the stable release supports contracts 1–6. The new prototype
> requests contract 6. The real 1.1.15 Forever release was loaded with QuestieDB's offline client emulator;
> it rejected 7, accepted 6 and returned a QuestRoute snapshot. Player's live 0.6.1-dev probe on
> 1.60.1/71542 reports `contract6 provider=6 candidates=14 expanded=39 missing=0`; SPF 2.18 returned
> a player-origin estimate. This confirms the probe path only, not quest eligibility or a valid journey.
> It uses installed QuestieDB contract 6, reads composed quest/entity data at runtime, follows prerequisite
> IDs, flags unsupported gates, and uses SPF v2.13+ for one directional live estimate per timer tick.
> Start `/qr` for the prototype buttons or `/qr probe` for diagnostics. SPF player-origin estimates include
> known flights and a hearth only if SPF learned it; later fixed-origin legs cannot price future teleports.
> Candidate IDs are incomplete. Two sources disagree on the ST entrance: ForeverDB's previously stored
> Swamp of Sorrows 77.3,35.9 versus QuestieDB support 69.9,53.5; neither was measured in this client's build.
> Linux did not modify Windows files. Player's live Plan pickups on 1.60.1/71542 produced no pickup stops,
> only the unverified entrance. QuestRoute marked Jammal'an the Prophet, The Sunken Temple, and Muigin and
> Larion in progress; In Search of The Temple and The God Hakkar requirements unverified; several subsequent
> quests prerequisite not turned in, Essence of Eranikus item-started, and Eranikus Tyrant of the Dream as
> level 60. Do not treat the entrance-only itinerary as a completed quest plan; investigate missing gates,
> chain objectives, and source coverage before asking the player to send a journey. SPF journey dispatch
> and locations remain unverified in-game.
> Investigation against official QuestieDB 1.1.15 Forever release and its offline emulator (not the player's
> actual complete quest log): `specialFlags=2` on quest 1448 trips the blanket unknown-gate check;
> quest 3528's `requiredSourceItems={10663}` does the same, and the early return prevents its prereqs from
> being visited at all. The release's metadata and Questie describe the flag as event/exploration-related;
> confirm exact eligibility semantics rather than treating every nonzero flag as a gate. Quest 3528's item
> requirement semantics also need verification—do not claim it blocks acceptance just from that field.
> DungeonJournal 3.0.14 `QuestChains.lua` explicitly lists both chains; build regression fixtures against
> the installed journal integration, including objective/turn-in steps, not just QuestieDB's candidate IDs.
> Player confirmed he uses Exehn's DungeonJournal (`ForeverDungeonJournal`), including its curated quest
> chains and notes, and asked whether QuestRoute can use it in place of QuestieDB. Examined public Forever
> release 3.0.14, matching the player's reported installed version: `SOURCES.txt` credits QuestieDB and Polestar data,
> community reports and in-game checking; `Core/Bootstrap.lua` exposes `ForeverDungeonJournal_NS` and
> `Data/Dungeons.lua`, `QuestChains.lua`, `QuestMaps.lua`, `QuestUpdates.lua` hold relevant quest/chain data.
> This is an undocumented internal interface, not live-integrated. Journal is listed All Rights Reserved;
> don't bundle its code/notes without permission. Investigate a read-only adapter for the user's installed
> addon, preserve journal notes in their original UI, and cross-check missing structured fields using QuestieDB
> where needed. Do not promise complete replacement; the actual installed files and runtime shape have not
> been directly inspected despite the reported matching version.

Read this first. It is the state of the work, not a plan.

## What this is

`QuestRoute` is a **WoW: Forever** addon (client 1.60.1, `## Interface: 16001`) that plans the order to
take and hand in one dungeon's quests — pickups before the door, hand-ins after the run, plus where to
bind the hearthstone — and hands the stops to **Shortest Path Forever** (`ShortestPathForever.API`).

It exists because Dungeon Journal (either one) tells you *which* quests a dungeon has, and SPF can walk
a route, but nothing scheduled the order.

Repo: `/home/pyrho/projects/questroute` (this folder). Install target on the game PC:
`C:\Program Files (x86)\Battle.net\World of Warcraft\_forever_\Interface\AddOns\QuestRoute\`.
Nothing here is ever deployed automatically — the player installs the zip by hand.

## Layout

```
QuestRoute/                 the addon itself (this is what ships)
  QuestRoute.toc            Interface 16001, loads Core, Planner, Data
  Core.lua                  namespace, slash command, aliases, quest-log titles, map helpers
  Planner.lua               stop building, cost matrix, ordering, hearth advice, /qr go|back
  Data.lua                  GENERATED — do not hand-edit (see "Data pipeline")
dev/
  tests/run.lua             19 offline checks, fake client + fake SPF (lua5.1)
  tests/show.lua            prints real plans for BFD + Deadmines (fake SPF metric)
  tests/show_st.lua         prints the Sunken Temple plan
  tests/dbg.lua             scratch debug for one dungeon's records
  tools/build_data.py       foreverdb pages + qdb.json -> Data.lua
  tools/questiedb_extract.lua  QuestieDB Forever files -> qdb.json
  questiedb/                NOT in git: the two upstream QuestieDB data files
```

## Commands that must pass before any release

```sh
cd /home/pyrho/projects/questroute
lua5.1 dev/tests/run.lua                                    # 21 checks, 0 failures
bash /home/pyrho/projects/facteur/tools/harness/foreverrules.sh QuestRoute   # "foreverrules: OK"
```

`foreverrules.sh` is the Facteur repo's static checklist (16001, no Lua 5.2 tokens, no removed globals,
no CLEU, no taint). One WARN is expected: "no InCombatLockdown check" — the addon touches no protected
frame, it only prints and calls SPF.

## Current state (0.4.0)

Working, verified offline only:

- 33 dungeons and raids (ForeverDB's whole index), **526 quest records**, 455 of them carrying a
  QuestieDB quest id.
- Per dungeon: side filter (A/H/both), level filter (required level and quest level ≤ player + 4),
  class-only quests filtered by `UnitClass`, quests already in the log skipped as pickups, quests already
  **finished** skipped entirely via `C_QuestLog.IsQuestFlaggedCompleted(id)`.
- Chain pre-quests: one level deep, resolved from QuestieDB, added as real pickup stops and marked
  `chain=true`, so e.g. Sunken Temple now routes *The Stone Circle* at Marvon before *Into the Depths*,
  and says so when the pre-quest is taken at the same stop and must be finished first.
- Two phases: pickups (entrance always last) then the hand-ins that are not at the same NPC.
- Ordering: nearest-neighbour from several seeds, chain precedence respected, priced with SPF's
  `Estimate` when the API answers, otherwise a crude in-zone fallback that the plan labels as rough.
- The **first leg** is asked as `Estimate("player", nil, nil, …)`, so SPF counts the hearthstone, Astral
  Recall and class teleports in the opening number (a fixed-coordinate origin never does).
- The plan prints the **current hearthstone bind** (`GetBindLocation`, name only) and its cooldown
  (`GetItemCooldown(6948)`), and only recommends a bind at a hand-in hub whose zone the pickup phase
  already visits — i.e. only when binding costs nothing.
- `/qr go` and `/qr back` send `ShortestPathForever.API.NavigateRoute("QuestRoute", stops)`.

**Not verified in the client yet.** Everything above is proven by the offline harness, not by a run in
WoW. First in-game check: `/qr probe` (paste it back), then `/qr bfd`, then `/qr go` and confirm the SPF
tracker literally reads "Stop 1 of N".

## Data pipeline (the part with all the traps)

`Data.lua` is a join of two sources:

1. **ForeverDB dungeon pages** — `https://foreverdb.net/dungeon/<areaid>-<slug>` — client-extracted
   Forever data: quest list per dungeon, giver NPC + zone + coordinates, hand-in NPC, required level,
   class-only flags, entrance point with a `/maps/<uiMapID>` link.
   The site **walls bot fetches** ("Please allow ads" interstitial) — `curl` gets a stub and
   `web_extract` gets the same. A real browser gets through: `browser_exec` with `new_tab` /
   `goto_url` + `document.body.innerText`, and a second pass collecting
   `Array.from(document.querySelectorAll('a[href*="/maps/"]')).map(a => [a.closest('p,li,div').innerText, a.href])`
   which is where the zone-name → **Forever uiMapID** (`14xx`) mapping comes from.
   Inputs live outside the repo at `…/cache/scratch/fdb/` (`<areaid>.txt`, `map_links.json`,
   `all_dungeons.json`, `qdb.json`).
2. **QuestieDB Forever tables** — `https://github.com/Questie/QuestieDB`, `data/Forever/foreverQuestDB.lua`
   and `foreverNpcDB.lua`. Fetch with `dev/tools/fetch_questiedb.sh`.
   **Trap:** `QuestieDB.questData` is *not* serialized binary — it is a Lua source string,
   `assert(loadstring(QDB.questData))()` returns the table. Quest fields are the `questKeys` indices:
   1 name, 2 startedBy `{ {npcIds}, {objectIds}, {itemIds} }`, 3 finishedBy, 4 requiredLevel,
   5 questLevel, 13 preQuestSingle, 17 zoneOrSort. NPC fields: 1 name, 7 spawns `{[areaID]={{x,y},…}}`,
   9 zoneID. 4,244 quests, 10,119 NPCs.

The join:

- `questiedb_extract.lua` → `qdb.json` (quest id → name/level/required/giver NPC/giver zone+coords/pre-names;
  NPC id → name/zone/coords).
- `build_data.py` attaches a quest **id** to each foreverdb record by name (tie-break: level, then giver
  coordinates) and builds an **areaID → uiMapID** map empirically: for a record whose giver is known on
  both sides, `AREA2MAP[qdb zone] = foreverdb mapID`. That is how Tanaris `440 → 1446`,
  Hinterlands `47 → 1425` etc. are learned, without hardcoding Classic area ids.
- Then, for any record whose `p` (prerequisite name) is not in the dungeon's own list, one record is added
  from QuestieDB (`chain=true`) with its giver stop.
- Rebuild: `python3 dev/tools/build_data.py <pages-dir> > QuestRoute/Data.lua` (the pages dir must hold
  the `<areaid>.txt` files, `map_links.json`, `all_dungeons.json` and `qdb.json`).

`Data.lua` schema, per record:
`n` name, `l` quest level, `s` side (A/H/B), `r` required level, `c` class-only, `i` quest id,
`p` prerequisite quest name, `t` take stop `{z=uiMapID,x,y,n=npc}`, `h` hand-in `"same"|"inside"|{z,x,y,n}`,
`chain=true` for a pre-quest added from a chain. Stops and coordinates are 0–100 per zone.

## SPF API facts the code relies on (verified from docs/api.md, v2 minor 18)

- `Estimate(fromMap, fromX, fromY, toMap, toX, toY)` → seconds, or `nil, reason`
  (`combat`/`loading`/`invalid`/`unreachable`). Synchronous, 5 s cache.
  **Only a literal `"player"` origin counts the Hearthstone / Astral Recall / class teleports.**
  `Estimate` called with fixed coordinates never includes them.
- `NavigateRoute(owner, stops, options)` — 1–64 stops `{map,x,y,title,tooltip,z}`; options must be real
  booleans (`tourLine=true`, never `1`) or it answers `nil,"invalid"` with no chat message. Returns
  `false` in combat. Also accepts `questID`, `questIDs`, `handins` (array of quest ids, hides the game's
  own pins), `npc`, `kind`, `hold`, `radius`, `shapes`.
- `EstimateWalks(owner, from, targets, callback, opts)` — many walking costs in one search, same walking
  map only. `PlanRoute(owner, from, to, callback)` — full route with legs, async.
- `Cancel(owner)`, `CurrentStop(owner)`, `ObserveStops(owner, cb)` (arrival callbacks), `JourneyState()`.

## Open work, in order

1. **Window**: the plan is chat-only. A simple scrollable frame with the same rows, a Go button and a
   Back button. Remember: no protected frames, no automation of clicks in combat.
2. Hand-in NPC when ForeverDB does not state one is assumed to be the giver (`h="same"`). Fix by using
   QuestieDB's `finishedBy` (field 3) in the join.
3. Pre-quest chains deeper than one level (`Rhapsody's Kaloo…` style pre-pre-quests) are only named in
   notes. Second-level records are already available from QuestieDB, just not emitted.
4. 71 records have no QuestieDB id (mostly "Quest NNNN" placeholders); they cannot be skipped when done.
5. Custom Forever dungeons with no quest data (Hyjal Summit, Barrow Deeps) sit in the list with empty
   quest tables — harmless, but `/qr hyjal` prints "nothing to route".
6. `GetBindLocation` returns an inn/subzone name, not coordinates, so the bind cannot be priced; the
   addon only compares it loosely against the recommended hub's zone name.
7. **Check: do the plan's steps account for the currently bound hearthstone?** (player, 2026-12-22)
   SPF's `Estimate("player", ...)` does count the bound hearthstone in its opening number, but the
   panel's steps/travel legs come from `PlanRoute` between fixed stop coordinates, which never
   include a hearthstone leg. So the SPF estimate may be cheaper than the sum of the shown legs,
   and the step list never tells the player to hearth. Verify: probe Plan pickups with a hearth
   bind that shortens a leg to a hand-in hub (e.g. bound to Stormwind, hand-ins in Stormwind);
   compare the panel's SPF estimate with the sum of the card legs for hop 1 and look for a missing
   "Use Hearthstone" line. If confirmed, make the travel lines (LiveRoute / plan.travel) include
   the hearth leg — e.g. price hop 1 from "player" in PlanRoute or synthesise a hearth leg from
   `GetBindLocation` + cooldown — and tell the player when the bind helps (ties into HearthHint).

## Pitfalls

- Lua 5.1 only: no `goto`, no `//`, no `_ENV`. Every file starts `local addonName, ns = ...`.
- Never `os`/`io`/`loadfile` inside `QuestRoute/` — the static harness fails on it (that is why the
  harness and the tests live in `dev/`).
- The client's `uiMapID`s are Forever's `14xx`, not Wowhead's Classic zone ids. Only four zone frames
  transform coordinates (Mulgore 215/1412, Eastern Plaguelands 139/1423, Redridge 44/1433,
  Stormwind 1519/1453) per QuestieDB's `EraToForever`; the rest pass through.
- A quest that is a *pre-quest* can be taken at the same stop as the quests it gates; the plan prints that
  as a note because the player must finish it (usually inside the dungeon) before the gated ones unlock.
- `/way` and `NavigateRoute` both fail silently in some states — always check the tracker text rather
  than trusting the return value in a report.

---

## 0.5.0 — the panel (2026-12-21)

- `QuestRoute/UI.lua` (loaded by the toc after Core): a single frame, 440x330, movable, saved in
  `QuestRouteDB.ui.x/.y`. Title = dungeon + level range, then `BEFORE THE DOOR` / `AFTER THE RUN`
  rows, then a grey `Not shown: …` line. Buttons: `Go pickups`, `Go hand-ins`, `Close`; Esc closes.
  `/qr <dungeon>` prints the chat plan *and* opens the panel; `/qr help` lists the panel line.
- Self-contained: it never reads/writes EllesmereUI's settings. If `EllesmereUI.GetThemeColor` exists
  it borrows that colour; otherwise it uses its own quiet palette (bg 0.086/0.094/0.118, border
  0.32/0.29/0.42). Do not add an EllesmereUI dependency without checking that API name on 16001.
- Rows are FontStrings, not buttons — clicking a row does nothing yet (no waypoint without the
  player's consent); `Go pickups` / `Go hand-ins` still call `ns.Go()` / `ns.Back()`.
- Harness: `dev/tests/ui.lua` (fake frame API, 8 checks). `dev/tools/release.sh` runs
  `run.lua` (24) then `ui.lua` (8) then the static rules on the *addon folder*
  (`foreverrules.sh "$ROOT/QuestRoute"`).
- Gotcha hit: the static rules scan every .lua under the folder you pass, so harnesses that use
  `loadfile`/`os.exit` fail rule 02. Keep `dev/tests/` outside the addon folder (it is:
  `dev/tests/`, addon is `QuestRoute/`), and pass the addon folder, not the repo root.
