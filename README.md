# Custom Tweaks for Ellesmere UI
**Custom Tweaks** is a standalone companion addon for EllesmereUI. It collects personal interface refinements that are either unavailable in the native settings or need more control than the native implementation provides.

All custom runtime code lives inside the `EllesmereUICustomTweaks` directory. The addon builds on EllesmereUI's public libraries, frames, settings widgets, and hooks; it does not distribute modified copies of the native EllesmereUI addons.

## Settings overview

The addon adds a **Custom Tweaks** section to the EllesmereUI side panel. Available pages and controls are shown only when their related addon or client feature is present.

### Windows and options

- Keep or restore the EllesmereUI options window around combat restrictions.
- Show the EllesmereUI entry from the Escape menu when appropriate.
- Make the taxi map movable and remember its position.
- Under **Windows → Professions**, hover over **Working Overtime** to check the applied Legacy rank. The option is on by default with the Blizzard Skins+ profession window. It updates the recipe list and Skill Up panel. A thin bar above the difficulty scale highlights the bonus in blue when it changes the odds. The difficulty thresholds stay in place.
- The estimate follows [SkillUp Forever's crafting data](https://www.curseforge.com/wow/addons/skillup-forever/files/10107557). Each rank adds 4% of the base chance, capped at 100%. Ranks 1–4 are extrapolated. The displayed percentage rounds down after applying the bonus. A 30% base chance shows as 33% at 3/5 and 36% at 5/5.
- Under **Windows → Bank Search**, keep nonmatching items in place at 20% opacity and let inventory searches filter the open bank. Both options are enabled by default and can be changed separately. Bank searches also apply to your bags.

### Chat

- Fade older chat lines after a configurable delay and restore them on interaction.
- Auto-hide chat tabs, including tabs on detached chat windows.
- Add a configurable input-border color, including channel and EllesmereUI accent colors.
- Hide Blizzard chat collapse buttons.
- Restore numbered-channel messages to their original chat windows after a reload. Skip older entries that lack a saved window assignment.
- Use `/tt` to begin a whisper to the current player target.

### Flight timer

- Preserve earlier learned route samples by migrating them into EllesmereUI's native corrective flight timer.
- Show flight-point markers at fixed positions with names available on hover.
- When you request an early landing, move the new destination to the end of the bar and remove later stops.
- Show the early-exit control only when another flight point will be passed.
- Hide the redundant center marker and Blizzard flight-exit button.

### Aura duration bars

- Present selected buffs as horizontal duration bars rather than square aura icons.
- Reuse EllesmereUI's assigned aura filters and extra-spell lists.
- Track player and pet buffs, important buffs, and supported camp or resting progress.
- Control duration limits, sorting, ascending or descending order, width, fonts, colors, icons, stacks, and player-frame-linked visibility.

### Loot Feed, gold, and experience

- Add durable gold and XP session accounting that survives reloads and relogs.
- Track net gold earned from the difference between your current and starting balances. The recent hourly rate counts incoming gold, including vendor sales, mail, and trades. Loading screens and temporary zero balances are filtered out.
- On upgrade from 1.37.1 or earlier, keep XP history and start a fresh gold rate. The old tracker did not save your starting balance. Custom Tweaks infers it from the previous net total, using a starting balance of zero if that total exceeds your wallet.
- Show hourly rates and goal predictions using a recent 30-minute weighted average or character `/played` time.
- Display selectable gold, riding, next-level, and level-milestone goals.
- Skip the level 40 savings target for Paladins and Warlocks, whose class quests grant a free mount and Apprentice Riding.
- Customize the combined widget background and Loot Feed display duration.
- Include the complete Gold/XP widget in the Loot Feed's Unlock Mode footprint so bottom-edge placement does not clip its goal row.
- Optionally fit the live Loot Feed height to its visible entries, down to a zero-entry summary-only footprint, while retaining Max Rows as its cap.
- Keep the Gold/XP widget as the fixed visual edge selected in Unlock Mode while the live Loot Feed expands and contracts away from it.
- When the Loot Feed is anchored below EllesmereUI's custom Quest Tracker, reserve its complete live height beneath the tracker and dynamically reduce the tracker viewport so the quest list remains scrollable above the widgets.

### Experience and reputation bars

- Blend XP fill, completed-quest XP, and incomplete-quest XP through the colors selected in EllesmereUI.
- Customize the reputation bar background color and opacity.
- Blend the reputation bar's native reactive, accent, or custom fill color into its background.

### Unit frames and nameplates

- Reveal the player frame for missing health or mana, eating or drinking, and channeling.
- Color target-of-target power bars by class.
- Add configurable threat bars to nameplates.

### Quest tracker and minimap

- List every ordinary accepted quest in the custom tracker without consuming Blizzard's limited quest-watch slots.
- Make native quest timer bars full width and customize their empty-background color.
- Keep gathering and low-level quest minimap tracking enabled.

### Damage meters and PallyPower

- Give every meter type its own full visibility rules, with a combat-and-group-size gate that collapses inactive Threat meters to their header.
- Fit damage-meter height to its current result bars, including zero-row header-only windows, with minimum-row, maximum-row, and height limits.
- Run PallyPower Auto Assign when assignment tables are empty without replacing existing manual assignments.

## Installation

1. Download or clone this repository.
2. Copy the `EllesmereUICustomTweaks` directory into:
   `World of Warcraft/_forever_/Interface/AddOns/`
3. Keep EllesmereUI and EllesmereUIChat installed.
4. Install any optional EllesmereUI modules used by the features you enable.
5. Restart World of Warcraft or reload the interface.

Open **EllesmereUI → Custom Tweaks** to configure the addon.

The **Show Item Level** tooltip setting moved to [Item Level Compare for Ellesmere](https://github.com/dewmguy/ilvlCompareForEllesmereUI) in version 1.37.3. Install that plugin to keep the extra row on equipment tooltips.

## Dependencies

Required:

- EllesmereUI
- EllesmereUIChat

Optional integrations:

- EllesmereUIBags
- EllesmereUIBlizzardSkin
- EllesmereUIForeverEssentials
- EllesmereUIUnitFrames
- EllesmereUIQuestTracker
- EllesmereUINameplates
- EllesmereUIDamageMeters
- PallyPower

## Version

Current addon version: **1.38.1**
