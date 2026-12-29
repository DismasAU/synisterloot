# Synister Loot

*Fair loot. Rewarded effort. Guild progression.*

A guild EPGP addon for **World of Warcraft: Forever** (interface 16001). The Master Looter puts an item up, every raider gets a private bidding window (Main Spec, Off Spec, Cosmetic or Pass), the addon ranks the bids, and the award updates everyone's standings before the next item.

**Status: 1.4.1.** The logic passes an automated multi-client simulation and the windows and BiS import have been used solo in the live client, but it has not yet run in a real raid or synced between two real clients. Do not rely on it for real guild loot until the test checklist below has been worked through.

A full user manual for raiders and officers is in [Manual/SynisterLoot-User-Manual.pdf](Manual/SynisterLoot-User-Manual.pdf). Its source is `Manual/manual.html`; rebuild it with `python Manual/build.py` (needs PyMuPDF, and fontTools for a searchable PDF).

## Install

1. Put this folder in `World of Warcraft/_forever_/Interface/AddOns/` and make sure it is named `SynisterLoot`.
2. Restart the game (a `/reload` is not enough the first time) and enable **Synister Loot**.
3. Type `/sl`.

Everyone in the raid needs the addon to bid. Raiders without it show up in the Master Looter's window as "without the addon".

## How loot works

1. When an officer becomes Master Looter, the addon asks **Use Synister Loot EPGP for this raid?** On **Yes**, each boss loot window adds the epic and better items to the loot queue and opens the Master Looter window. **No** leaves the addon idle for that raid; `/sl session on|off` changes the answer. The answer survives a `/reload` and is asked again in the next raid. Officers can turn the question off on the Settings tab, which makes the window open every time without asking.
2. They pick an item, check the GP cost, and press **Start bidding**.
3. Every raider's bidding window opens showing the item, its cost, which class/spec BiS lists it is on, and their own EP, GP, PR and CP.
4. Raiders choose a response. Bids are whispered to the Master Looter's addon, so nobody else sees them. A bid can be changed until bidding closes.
5. Bidding closes after 30 seconds, or as soon as everyone has answered.
6. The Master Looter sees every bid, ranked, with a recommended winner, and presses **Award**. Picking anyone else needs a written reason.
7. The item is handed over through master loot. Points are charged only after the game confirms the transfer, then the result is announced in raid chat.

| Priority | Bid | Winner | Cost |
|---|---|---|---|
| 1 | Main Spec | Highest PR | 100% of the item's GP |
| 2 | Off Spec | Highest PR | 50% of the item's GP |
| 3 | Cosmetic | Highest CP bid | The CP that was bid |
| - | Pass | - | Nothing |

Equal PR (or equal CP bids) is settled by a random roll that each bid is given when it arrives. A class that can never equip an item (a Mage and plate, for example) cannot bid Main Spec or Off Spec on it; both the bidder's addon and the Master Looter's addon enforce this.

## Points

- **PR = EP / (Base GP + gear GP)**. Base GP defaults to 1000 and is never decayed.
- **EP** is awarded by officers: to the whole group from the Raid tab or `/sl ep`, and after a raid boss kill the Master Looter is asked whether to award the boss EP.
- **GP** is added when an item is won.
- **CP (Cosmetic Points)** is a separate balance for mounts, pets and appearances. You earn 1 CP for every boss kill while a raid is tracked, and officers can award more. It never affects PR and never decays. Minimum bid 10, in steps of 5, never more than you have.
- Every change is a ledger entry (History tab). Officers can reverse an entry, which adds a new entry rather than deleting the old one.

Default GP prices: armour, rings, necks, cloaks and ranged 100; shields and off-hand items 125; one-handed weapons and trinkets 150; two-handed weapons 200. Change them with `/sl price`, set a fixed price for one item with `/sl itemgp`, or edit the cost in the Master Looter window before starting.

## Who can change points

Guild members at or above the officer rank (`/sl set officerRank`, default 1, where 0 is the guild master). Every client checks the sender of a change against the guild roster and ignores changes from anyone else. Standings are shared over the guild addon channel: when you log in, an online officer sends you whatever you are missing.

Guild rules and prices are shared the same way. When an officer changes one, everyone online receives it, and anyone who logs in later gets it from an online officer. Each setting keeps the time it was changed, so if two officers change the same one, the newer change wins. The officer rank itself is only shared when the guild master sets it. Test mode and the BiS phase filter stay on the computer they were set on.

## Raid tracking

On the Raid tab an officer presses **Start raid**. The group gets the raid-start EP once, and from then on every boss kill awards the boss-kill EP and the boss-kill CP (1 by default) to everyone in the group, with a line in raid chat. Standby gets its share of the EP but no CP. **End raid** stops it. All three amounts are on the Settings tab; set any to 0 to turn it off.

Only the officer who started the raid pays out, so a kill is never awarded twice, and another officer's Start button reports who is already tracking. Wipes are not awarded automatically.

**Standby:** on the same card, type a guild member's name and press **Add or remove** to put them on the standby list (`/sl standby <name>` does the same). People on it who are not in the raid group receive the standby share of the raid-start and boss-kill EP; the share is a percentage on the Settings tab, 100 by default. Guild members can also join by themselves: while a raid is being tracked, whispering `standby` to the officer who started it adds them, and `standby off` takes them off. The officer sees a chat line each time and can remove anyone; the Settings tab has a tick box to turn whispers off. The list is kept on the tracking officer's computer and is cleared when the raid ends.

 With no raid being tracked, the Master Looter is asked after each kill instead, as before. `/sl raid start` and `/sl raid end` do the same from chat.

## Attendance

The Attendance tab lists every tracked raid with its boss kills, raiders and standby count. Click a raid to see who was there: kills present out of the total, kills on standby, whether they were there at the start, and the EP they earned. The top row shows attendance over the last 20 raids as a percentage per person.

Nothing extra is stored for this. It is read back from the raid-start and boss-kill awards, so every guild member sees the same history, alts count as their main, and a reversed award drops out. An attendance CSV is in the export window.

**Export loot for OXM** on the Attendance tab exports who got what in the selected raid (or the latest raid, when the top row is selected). It opens the export window with the text selected: press Ctrl+C and paste it into OXM.gg's **Import Loot Data** box. The text uses RCLootCouncil's CSV layout, one of the formats OXM.gg accepts, with the exact header RCLootCouncil's importer checks. Each line has the winner, date, time, item, bid type, class, the boss killed just before it, the award note and the awarding officer. A raid's loot is everything awarded from 30 minutes before its first award to 3 hours after its last, or until the next raid starts, with reversed awards left out.

## Mains and alts

On the Alts tab an officer types an alt's name and its main's name and presses **Link alt** (`/sl link <alt> > <main>` does the same). From then on the alt uses the main's EP, GP and CP: it bids with the main's priority, EP it earns goes to the main, and an item it wins charges the main. A main and its alt in the same raid are paid once. Whatever the alt held before linking is moved to the main in one recorded adjustment. Links are shared with the whole guild like the guild rules.

**Unlink selected** stops the sharing; everything earned stays with the main and the alt starts from zero. An alt cannot have alts of its own.

## Export and backup

`/sl export`, or **Export and backup** on the Settings tab, opens a window with a text box. Addons cannot write files, so everything is text you copy out with Ctrl+A, Ctrl+C:

- **Standings**, **Loot history** and **All changes** as CSV, for a spreadsheet.
- **Full backup**: every point record, the guild rules and prices, alt links and BiS lists. Keep it in a text file.

An officer can paste a full backup back in and press **Restore from pasted backup**. Restoring merges: records already held are skipped, the newest change to a rule or list still wins, nothing is deleted, and what was restored is then offered to the rest of the guild. A backup only restores into the guild it came from.

The game also keeps all of this in `WTF\Account\<account>\SavedVariables\SynisterLoot.lua`; copying that file while the game is closed is a complete backup too.

## BiS lists (OXM.gg)

Open `/sl bis` and paste an export from the OXM BiS Manager (`OXM:...`). It is checked as soon as you paste it; then choose Guild or Personal and press **Approve and sync**.

- **Guild reference** lists are what the bidding window shows for every item. Only officers can add, replace or remove them. A change reaches everyone online straight away, and anyone who logs in later gets it from an online officer. Removing one removes it for the whole guild. The newest change to a list wins.
- **Personal** lists are yours alone. If an item is on yours, your bidding window says so and the Master Looter sees "BiS: Yes" next to your bid.

BiS is information only. It never changes who wins.

## Commands

| Command | What it does |
|---|---|
| `/sl` | Standings |
| `/sl ml` | Master Looter window |
| `/sl add [item link or ID]` | Add an item to the loot queue by hand |
| `/sl bis`, `/sl bis find [item]` | BiS Manager, or list the BiS lists an item is on |
| `/sl ep <amount> <reason>`, `/sl cp <amount> <reason>` | Award EP or CP to your group |
| `/sl adjust <name> <ep> <gp> <cp> <reason>` | Adjust one character |
| `/sl decay` | Apply decay (10% by default) |
| `/sl set`, `/sl price`, `/sl itemgp` | Settings and prices (rules and slot prices can also be edited in the Settings tab) |
| `/sl test` | Test mode: queue loot and run bidding outside a master-loot raid |
| `/sl sync`, `/sl diag`, `/sl debug` | Sync now, client diagnostics, debug output |

## In-game test checklist

Report anything that fails along with the output of `/sl diag`, and install BugSack/BugGrabber so Lua errors are captured.

**Solo**
1. The addon loads with no Lua error and prints its version.
2. `/sl diag`: your name (with surname) is right, your guild and rank index are shown, and "officer" is true for an officer.
3. `/sl` opens; all four tabs open.
4. Raid tab: award yourself 2400 EP and 100 CP. Standings update. `/reload`, and they are still there.
5. `/sl test`, then `/sl add` with a shift-clicked epic. Start bidding: your bidding window opens. Submit Main Spec. Award: you are asked to confirm a manual hand-over, then GP is charged and the result is printed.
6. History shows the award; reverse it with a reason.
7. BiS Manager: paste the contents of `Tests/arms-oxm-v2.txt` and approve it. `/sl bis find 12640` reports Warrior - Arms, and the tooltip for that item shows it.

**Two guild members (one officer)**
8. The officer's changes appear on the other character within a few seconds.
9. Log the second character out, make a change, log them back in: they catch up.
10. The non-officer cannot change points.

**Party or raid with master loot**
11. Loot a qualifying item (lower the threshold with `/sl set minQuality 2` if needed): the queue fills for the Master Looter only.
12. Start bidding: every member's window opens; a class that cannot use the item has Main Spec and Off Spec greyed out.
13. Bids arrive on the Master Looter's window only. Changing a bid replaces the old one.
14. Award: the item lands in the winner's bags, raid chat announces it, and GP updates for everyone.

## Version check

Press **Version check** on the Raid tab, or type `/sl version` while in a raid or party. After a few seconds chat lists who is on the latest version, who is out of date and who did not reply. Anyone out of date sees a reminder in their own chat to update. Copies from 1.3.0 on answer directly. Older copies can't answer, so their version comes from the guild sync announcement; if an officer ran the check, they are also whispered a reminder. Anyone with no addon, or too old to answer and not seen in guild sync, shows as "no reply".

## Checking your own points by whisper

Whisper `epgp` to any officer or the guild master who is online with the addon and you are whispered back your EP, GP and PR. You do not need the addon yourself. An alt gets its main's figures. Officers can turn this off on the Settings tab.

## Minimap button

A crest button sits on the edge of the minimap. Left-click opens the main window, right-click the Master Looter window, and hovering shows your own EP, GP, PR and CP. Drag it to move it around the rim. `/sl minimap` hides or shows it.

## What members see

Members get the Standings, Loot, Attendance, History, Alts and BiS tabs, read-only. The Raid and Settings tabs and every officer-only control are hidden from them. Without the Settings tab a member uses `/sl sync`, `/sl export`, `/sl test` and `/sl resetwindows`. An officer whose client does not recognise their rank can fix it with `/sl set officerRank <number>`.

## Wiping history

**Wipe history** on the Settings tab (or `/sl wipe keep`) deletes every record in History for the whole guild and keeps current standings as one carried-over record. `/sl wipe all` also resets everyone's EP, GP and CP to zero. Only the guild master can do it. Loot history and attendance are read from the same records, so they are erased too. Every client drops the old records when it next meets an officer who has the wipe, and refuses them afterwards, so a backup taken before a wipe cannot restore them. Take a full backup first if you might want the old records for reference.

## What is not built yet

- Automatic EP for wipes.
- Compacting the record history once it grows large.
- Legendary, recipe and guild-bank allocation rules beyond editing the cost by hand.

## Development

```
Core.lua        namespace, events, name handling
Database.lua    SavedVariables (one section per guild)
EPGP.lua        ledger and balances (no game API calls)
Items.lua       prices and class eligibility
BiS/            OXM export decoder and list index
Group.lua       raid roster and loot authority
Guild.lua       guild ranks and officer check
Comms.lua       addon messages: chunking and a throttled queue
Sync.lua        ledger replication over the guild channel
Loot.lua        loot window, loot queue, master loot hand-over
Session.lua     bidding sessions
UI/             bidding window, Master Looter window, main window
```

Tests simulate several clients on one fake network. They need Lua 5.1:

```sh
lua Tests/run.lua          # with a Lua 5.1 interpreter
python Tests/run.py        # or: pip install lupa
```

## Interface design

The windows follow the design files in `UX Pass/` (plus `BisManager.dc.html`, `canvas.json`, `assets/` and `_runtime/`, which are the design export and are not loaded by the game). The addon ships what it needs in `Media/`:

- `Media/Crest.tga` - the guild crest, converted from `assets/`.
- `Media/Fonts/` - Barlow Semi Condensed and Cinzel, both under the SIL Open Font License (licence texts alongside).

New files in `Media/` are only picked up after a full game restart, not `/reload`. If text is missing or hard to read, `/sl fonts` switches to the game's own font.
