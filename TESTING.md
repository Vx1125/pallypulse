# PallyPulse Forever test branch

This is an unreleased build based on 1.4.7. Keep VERSION unchanged until the release owner approves publishing. Do not tag this branch.

## Install and roll back

1. Exit Forever. Back up the existing PallyPulse folder and the account SavedVariables/PallyPulse.lua file. The test build uses the same saved assignments.
2. Extract the test ZIP into _forever_/Interface/AddOns. Confirm there is one PallyPulse/PallyPulse.toc. Disable automatic updates for this test.
3. Enable Lua errors with /console scriptErrors 1 and /reload. Check the addon list for the test version. To revert, exit the game and restore both backups.

## In-game checks

| Scenario | Expected |
|---|---|
| Open the Paladin spellbook and /pulse | SpellBookFrame clients show a button beneath the book. Check placement at normal and reduced UI scale, close button, tabs, options and key bindings. |
| Save a class layout then load it | No immediate changed label. Automatic exceptions clear. Manual exclusions survive. |
| Save a named raid profile | Matching groups are marked in Presets. Load restores the editable named rows, exceptions, locks, auras and present Oath targets. |
| Test mode then /reload | Live assignments survive. No fake assignments reach another player. |
| Two clients on this build | Set, change and remove an exception. Sync, Clear All and compare both screens. Retry with one PallyPower user. Check for incomplete sync warnings. |
| Right-click a duplicate warning | Only safe unlocked rows change. Click normally to highlight. |
| Two paladins and two marked tanks | Preassigned tanks stay covered. Empty Oath assignments prefer the free tank. |
| Mouseover Oath | The mouseover key and Shift-click pick the Oath target (as in 1.4.7). Any other Oath cast moves the timer, never the assignment. In combat a hidden name credits the assigned target. |
| Pull with two unbuffed players | Enable /pulse debug trace. Target an enemy and press Smart Buff once per GCD. Verify prepared actions, then select an assigned friendly, an excluded friendly and an outsider. An excluded or unmatched friendly target is never cast on; the press goes to the next queued player. |
| Death, rez, Freedom, zoning, range change or raid reorder | Combat timers are estimates. Check that stale targets are skipped where identity is readable. Confirm a fresh scan and recovery after combat. Verify Shift-click and Alt separately. |
| Turn off Refresh Oath when idle | Empty queue does nothing. Right-click still casts assigned Oath. |
| Raid performance | Compare /pulse debug cpu before and after zoning, group sync, repeated window opens and multi-pull combat. Check /pulse debug probe outside combat only. |

Record client build, group size, target, actual spell, trace and the first Lua error. Do not merge until the combat, targeting and sync cases pass in Forever.

## Boundaries

The game controls protected actions. The secure handler can advance on a press even when a cast fails. A short retry window reduces skipped entries. It cannot discover new missing buffs in combat. Target checks depend on the identity functions Forever exposes to secure handlers. Group coordination requires both clients to support snapshot messages for full replacement. Legacy PallyPower has no Oath equivalent. Clearing class assignments does not erase named profiles.

Run the offline checks from the repository root with `lua5.1 tests/regression.lua`. They execute the addon modules and the click snippet with mock APIs. They cannot reproduce Blizzard's secure execution environment or validate rendering.

## Interface pass

- Existing users can choose Focus under Options → Appearance → Display. Fresh profiles use Focus. The drag handle opens assignments. Try a friendly target, an excluded player, an enemy, and an empty queue. Confirm no action is taken by a blocked click.
- The Blessings header shows your missing and expiring players, observed group readiness and assigned tanks. Click the first two to filter or restore the Players list. The Oath count indicates planned targets only.
- Try the shortcut with the spellbook and pet tabs visible. Check for collisions at your normal scale. Confirm the first-run binding control rejects occupied keys.
- Verify estimates during a pull, including combat entry with the window open. Switch all four tracker displays outside combat. Check that the original display is retained after reload.

## Raid frame compatibility

Test once with Blizzard frames and once with each installed replacement. The offline tests cover representative frame shapes, not installed addon releases.

- In Options → Appearance, turn on Show blessing icons. Third-party frames always pass clicks through. Existing profiles may have Blizzard icon clicking enabled. Turn it off when using click healing on Blizzard frames.
- On EllesmereUI try party, self, grouped raid and flat raid. Try small frame sizes, both edges, and changing group layouts. Check that primary heals, mouseover, right-click and modifiers still work underneath the indicator.
- With ElvUI, Cell, Grid2, VuhDo or HealBot, run /pulse debug frames outside combat after joining a group. Check that no pet, preview or target frames are listed.
- Start combat, change groups, finish combat, then check for blocked actions, duplicate icons and stale targets. New overlays and click changes wait for combat to finish.
- Open Blessings with a duplicate. Check that Fix duplicates appears, respects locked choices, and disappears after resolution. Sync acknowledges the request being sent, not peer receipt.

### Window styles

In Options > Appearance > Style, cycle Blizzard, Modern, Minimal and back.
Check title, portrait, tabs, close button, spell borders and Focus bar at your
usual UI scale. Verify assignments and binds stay intact, then reload and
check that the chosen style persists. Repeat with your UI suite enabled.
Check combat entry and exit for blocked actions or unexpected frame changes.

### First use and blessing feedback

- On a fresh profile, try a taken key, then a free key. Open Blessings,
  review Auto-assign, and press the key once per cast. Check after reload.
- Hover and press a blessing slot. Verify one cast per press with your normal
  key-down setting. Check that a failed cast never gives a green flash.
- With Fade when idle enabled, finish your assignments. Expect one green
  flash, a two-second hold, then a fade. Hover or lose coverage to restore.
- Pull with a partial queue. Check that the bar stays visible and that the
  flyout marks estimates with ~ and unknowns with ?. Check again after combat.

## Sync queue

Addon messages now leave through a rate-limited queue (Core.lua `Send`). Test a 20+ player raid: Auto-assign, then check the other client shows no "Sync incomplete" and matches within about 30 seconds. A single exception click sends one message.

## Oath swap

Bind Options → Key Bindings → Oath swap (new binding: restart the game, not /reload). With two marked tanks and Oath on the main tank, pull and press the key: Oath goes to the off-tank, and the bar and window show the off-tank with ~60m. Press again after the GCD: it goes back. Press twice quickly: the second press retries the same tank. Let the Smart Buff queue run out: its idle Oath refreshes whichever tank holds it now.
