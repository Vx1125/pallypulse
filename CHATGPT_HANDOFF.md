# PallyPulse: review of the `dev/forever-reliability` changes

For: ChatGPT (or anyone continuing this branch)
Branch: `dev/forever-reliability`, based on release 1.4.7 (`bac9fcf`)
Reviewed: ChatGPT's commits `ed62bdf`..`f1faf85` (5 commits, about +1,750 / −430 lines)
Fixes: commit `725b528`, plus this file
Status: not merged and not released. Run the in-game checks in TESTING.md before merging to `main`.

Offline checks: `lua5.1 tests/regression.lua` passes 69 checks (56 original, 13 new). These are mocked and cannot show how Blizzard's secure code behaves.

---

## 1. Project rules you must follow

These rules live in Austin's project notes. Several of the problems below came from not knowing them.

**Workflow**
- Commit and push. Never release without Austin's go-ahead. A release means: update CHANGELOG.md (short one-line items), bump VERSION, then push to main. GitHub Actions tags the release and uploads it to CurseForge.
- Leave VERSION and the tags alone on this branch.

**WoW Forever facts**
- The only blessings are Might, Wisdom and Kings. Light, Salvation and Sanctuary don't exist. Greater Blessings are live and use Symbol of Kings. Blessings last 1 hour.
- Oath of Light is a 1-hour, single-target Holy talent. Each holy paladin puts it on a different tank.
- In combat, addons can't see party buffs or your own buffs. Your own aura is read from the stance bar.
- Protected (secure) code can't use `UnitIsUnit`. Which identity functions the secure snippet can use is probed at load time (`ns.reblessHow`, shown in `/pulse debug`). **Don't assume it has `UnitGUID` or `UnitName`.**
- Battlegrounds can hide auras even outside combat.
- Forever blocks addons from the combat log (removed in `3eb2f76`).

**Style (Austin is strict about this)**
- Text is short and WoW-native. Labels are short, and tooltips only appear when they add a fact.
- Never explain game mechanics in the UI.
- **No chat messages that confirm the player's own actions.**
- Use these words the same way everywhere: Smart Buff, All buffed, Missing, Expired, Single, Scale. Don't invent alternatives such as "Unverified", "Buffs current" or "Coverage unknown".

---

## 2. What works and is kept

- **Test mode sandbox** (`Preview.lua` `SwapPreview`). Test mode copies the settings and works on the copy, so fake data never reaches SavedVariables. Sends, chat replies and PallyPower compat are paused during test mode. This is a real improvement.
- **The secure queue is set up before combat.** `ArmCombatQueue` now runs from `QueueSmart` out of combat. It only rewrites attributes that changed (`put`), and the snippet is gated by `[combat]`.
- **GUID/name checks on queued units.** A reused party token (someone left, someone else joined) is skipped instead of buffing the wrong person.
- **Hidden auras in combat are treated as unknown.** In combat, `MemberRemaining`, `ScanBlessings`, `FindAura` and `ReadyCheck` don't try to read hidden auras. Timers shown in combat are estimates (`~`) or unknown (`?`).
- **Auto Oath tie-break by name.** Two paladins no longer pick the same tank at the same moment.
- **Raid-frame icons.** Clicks always pass through to other addons' frames (needed for click-healing), and icons can sit on the left. There's EllesmereUI support, and icons shrink to fit small frames.
- **Repair duplicates** (`ns.RepairConflicts`). It only swaps unlocked rows, and only when nobody loses a blessing.
- **Raid profiles saved by name**, next to the existing class layouts saved by slot.
- Focus bar mode, skins (Blizzard, Modern, Minimal), the spellbook button, the first-run key binding, the "Needs my buff" filter, the idle Oath option, and the fade after a verified All buffed.
- The mocked test suite, and running it in `check.yml`.

---

## 3. What wouldn't work, and why (now fixed)

### 3.1 Smart Buff did nothing in combat while a friendly was targeted
**Change:** In step 1 of the secure snippet, a friendly target with no assignment match set `type1 = nil` and returned. The fallbacks `rc-<CLASS>` and `rb-one` were also deleted.
**Why it fails:** Healers often have a tank targeted in combat, and then the key did nothing. If Forever's secure environment has no identity function, nothing ever matches, so the key was dead whenever a friendly was targeted.
**Fix:** With no match, the press goes on to the queue. The queue casts on the next queued player, never on the unmatched target, so excluded players still get nothing. The class and one-blessing fallbacks are back, but they're only used when the probe finds no identity function (1.4.7 behavior). `CombatNext` matches this and no longer returns `"blocked"`.

### 3.2 Group sync broke in raids
**Change:** Every change (a single exception click, Auto-assign, Clear, preset load) sent the whole exception list as `XB` + N×`P` + `XE`, with no throttling. Receivers threw out the whole snapshot if any message was missing.
**Why it fails:** The server only lets an addon send a short burst of messages, then about one per second, and drops the rest. In a raid the snapshot loses messages, so every client threw it out and showed "Sync incomplete". Before, a lost message only cost that one line.
**Fix:**
- `Core.lua` `Send` now goes through a queue that respects the rate limit. When the game returns a throttle result it retries after 1 second. A newer snapshot for the same paladin replaces one still waiting (`ns.DropQueued`).
- A single exception click sends one plain `P` again, which both old and new clients apply directly.
- `BroadcastOverrides(pal, force)` skips the send when nothing changed. Only sync replies use `force`.
- PallyPower compat messages are only sent for entries that changed.
- The receiver's snapshot timeout now grows with the number of entries: `15 + 1.5·n` seconds.

### 3.3 Oath timer showed "?" after refreshing Oath in combat
**Change:** Every Oath cast wiped all Oath timers, and only set a new one if the target's name could be read.
**Why it fails:** In combat the game hides the target's name, so refreshing Oath left it showing unknown or "Unverified".
**Fix:** If the name is readable, the timer moves to the actual target (only one Oath can be yours). If no readable name was sent (combat), the assigned target gets the timer, as in 1.4.7. If the cast ID doesn't match the sent cast, nothing changes.

### 3.4 Any Oath cast changed your Oath assignment
**Change:** A successful Oath on anyone called `SetOath`, cleared `oathAutoPick` and sent the change to the group. It also removed `PickOathFromCast`.
**Why it fails:** One misclick, or using Oath on someone else for a moment, reassigned the Oath, turned off Auto Oath for you and spread the change to the raid.
**Fix:** Casts never change assignments. Shift-click on the Oath button and the "Oath of Light (Mouseover)" key choose the target on purpose again, as in 1.4.7.

### 3.5 Greater Blessings could be recast in a loop
**Change:** A Greater cast only counted the player you clicked. The fallback that marked the Smart Buff job as done was also removed.
**Why it fails:** Where auras are hidden (battlegrounds), the rest of the class still looked Missing. The next press cast Greater again and used up Symbols of Kings.
**Fix:** A Greater cast now also counts class members confirmed in range (`InRange == true`). Outside combat in normal zones, a real scan corrects any wrong estimate. The Smart Buff job is marked as cast again.

### 3.6 One exception turned the whole class into Singles
**Change:** `CastNames` returned Single for the whole class if any member had a different assignment.
**Fix:** A member set to None still blocks Greater (an excluded player must get nothing). A member with a different blessing doesn't block it: Greater is used when at least `greaterMin` members share the class blessing, and the exception gets their own Single afterwards.

### 3.7 Leaving a group deleted data
**Change:** `PruneGroup` deleted requests and automatic exceptions for anyone not in the current roster. That included the moment you leave a group, when the roster is just you.
**Fix:** Nothing is pruned when you're solo. Requests stay for 7 days after a player was last seen (`db.seen`). Automatic exceptions for absent players are still pruned, because they get rebuilt.

### 3.8 Messages from players not yet on the roster were dropped
**Change:** `OnAddonMessage`, `Compat` and the `P`/`R`/`A`/`O` handlers ignored senders or targets not on the roster.
**Why it fails:** While a raid zones in, the roster lags behind the messages, so sync replies were lost. 1.4.7 was tuned for exactly this zone-in case.
**Fix:** The roster checks are gone. The leader/assist check (`HasAuthority`) still protects changes to other people's rows.

### 3.9 Smaller items
- **CPU use:** The window rescanned all buffs every 2 seconds while open. The bar already rescans, so the window now only refreshes.
- **Packaging:** `tests/`, `TESTING.md` and this file were missing from `.pkgmeta`'s ignore list and would have shipped in the CurseForge download. They're excluded now.
- **Style fixes:**
  - Removed chat messages: "Resolved N duplicate assignments", the tank list printed to chat (now shown in the Oath tooltip), and "key is already bound" (the binding hint already says so).
  - Shortened the long tooltips and removed the permanent help line on the Players tab.
  - Restored the standard words: Expired, All buffed, In combat, Checking.

---

## 4. Decisions (Austin, 2026-12-16)

- **Blizzard style is the default for everyone.** `DEFAULTS.skin = "Blizzard"` applies to existing users too.
- **Focus is the default bar for everyone.** A one-time switch on load (`db.focusDefault`) sets `barMode = "focus"`. If a player switches back afterwards, their choice sticks.
- **Oath moves between tanks in combat.** Austin swaps his Oath between the main tank and the off-tank many times per fight, so "credit the assigned target" was wrong for him. Added an **Oath swap key** (`PallyPulseOathSwap`, binding "Oath of Light (Swap Tank)", also in Options → Key Bindings):
  - Before combat it stores the tanks: whoever holds your Oath in slot 1, then the other tanks.
  - Each press casts Oath on the next tank.
  - A press within 1.5 s retries the same tank, because a press during the global cooldown fails.
  - The PostClick records which tank the press went to. On cast success, the timer and **the assignment** follow that tank, even when names are hidden in combat. The change is sent to the group.
  - Smart Buff's idle Oath (snippet step 3) reads the swap button through `owner:GetFrameRef("swap")`, so it refreshes the tank that holds Oath now, not the one from the pull.
  - Limitation: if a swap press fails for another reason (out of range, line of sight), the key still counts it as moved. The next press goes back the other way.

## 5. Still unverified (needs Forever)

- **Confirmed in game (2026-12-16): `re-bless target by=one`.** Forever's secure code has none of `UnitIsUnit`, `UnitGUID`, `UnitName` or `UnitClass`. ChatGPT's version would have left the key dead whenever a friendly was targeted in combat. With the fix (3.1), the press re-blesses the target only when you give everyone the same blessing (`rb-one`); otherwise it goes to the queue. The GUID/name checks on queued units and swap slots are skipped in combat, so a party token reused in combat can't be detected. Never write secure code that depends on these functions.
- Which result codes `SendAddonMessage` returns when throttled on this client.
- The spellbook button position, the portrait shell (`PortraitFrameTemplate`) on Forever's client, and the EllesmereUI frame names.
- Everything in the TESTING.md table.
- That `owner:GetFrameRef` works inside the wrapped OnClick on Forever. If it doesn't, Smart Buff's idle Oath falls back to the Oath holder from the pull.

## 6. Guidance for further changes

- Small commits, one topic each. Run `lua5.1 tests/regression.lua` before pushing and add a check for every behavior change.
- Never add a secure-code path that leaves the key doing nothing without a fallback. A dead key in combat is the worst outcome.
- Never change saved assignments or broadcast anything from an event the player didn't start on purpose.
- Any new message type must survive dropped messages and work alongside clients on older versions.
