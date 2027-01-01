# AMS Inventory 0.4: specification

The native iPhone, iPad and Mac (iPad edition) app that takes over the Inventory part of AMS Packing. Code: `Core/Sources/InventoryCore` (data and rules, tested with `swift test --package-path Core`) and `App/Sources` (screens). Words for the app: `ChangeLog.swift` (What's new). Decided with Martin on 8 Dec 2026. Version 0.4 (9 Dec 2026): new coral app icon (white line drawing of a shelf with two books, a mug and a round thing; soft gradient, light top to darker bottom; replaces the indigo house with a tag) and the new front page (section 16). Version 0.3 (9 Dec 2026) adds the Inventory tab (section 16). Version 0.2 "One home" (9 Dec 2026): things live in AMS Packing's iCloud database (section 14); sections 2.1 to 2.6 and 2.8 to 2.11 now describe how a thing is shown, section 14 how it is stored.

## 1. Look
1.1 Four tabs, each with its own colour: Inventory violet 534AB7, Rooms blue 185FA5, Look after amber BA7517, Settings grey 5F5E5A. Papers is no longer a tab (0.3): it is a page opened from Look after, in amber. No teal anywhere.
1.2 App icon: indigo 3C3489, a white hand-drawn house with a tag, no transparency. Icons inside the app are SF Symbols.
1.3 The main button is always full colour. Every page where something is changed has Cancel and Save; on the Mac Escape is Cancel.

## 2. Data
2.1 One file `inventory.json` in iCloud Drive and a `Files` folder beside it for photos and PDFs. The file holds only the file names.
2.2 `{ format, things, rooms, buy, kinds, imports, unreadableThings }`. `format` is 1; a file with a higher number is never written by this version.
2.3 Days are text "2026-12-08". Every record has `meta {createdAt, modifiedAt, deletedAt}`; a removed record stays as a tombstone so the removal reaches other devices.
2.4 Devices are merged record by record; the newest change wins. A field this version does not know is kept in `extra` and written back. An entry that cannot be read is kept whole in `unreadableThings`.
2.5 A safety copy is made every day, and one before bringing in and before a restore.
2.6 Thing: `id, name, room, spot, kind, brand, model, serial, barcode, bought, shop, price (for one), currency ("" = kronor), valueNow, warrantyUntil, count (at least 1), note, photos (max 6), cutout, papers, manualLink, care, parts, gone, lent, lookedAt, labelCode, notSame, from ("packing:<id>", "order:<number>", "" = made here)`.
2.7 Room: `id, name, colour (hex, never teal), symbol, photo, rank, spots`. To buy line: `id, text, thing, part, done`. Kinds: the starter kinds, or his own list.
2.8 Paper: `id, kind (receipt, deliveryNote, warrantyCard, manual, invoice, insurance, other), file, name, at`. Receipt, invoice and delivery note count as proof of purchase.
2.9 Care task: `id, what, everyDays (0 = a note only), last, note`. Next due = last + every; with no last, from the day it was set up.
2.10 Spare part: `id, name, months (0 = bought when needed), last, link`. Next due = last + months.
2.11 Gone: `on, how (sold, givenAway, broken, lost, stolen), soldFor`. Lent: `to, on`.

## 3. Rules
3.1 Value today for one: his own `valueNow` if set; otherwise price less 15 % a year since the bought day, never under 10 % of the price. A thing's value is the figure times count. Gone things are not counted.
3.2 Prices in another currency also show in kronor (section 9.9). Totals use kronor.
3.3 Care presets: every week 7, 2 weeks 14, month 30, 2 months 60, 3 months 91, 6 months 182, year 365, 2 years 730 days.
3.4 Warranty chips: 1, 2, 3, 5 years from the bought day.
3.5 The complaint right in Sweden is 3 years from the bought day.
3.6 Reminders at 9:00. At most 56 at once.

## 4. Rooms tab (blue)
4.1 Top line: "212 things · 384 600 kr" (count of things, sum of value today).
4.2 Photo tiles in 2 columns: the room photo (or its colour and symbol), a coloured name strip with the count.
4.3 (0.3: the Scan a thing and Room walk buttons are gone from Rooms; they are in + Add on the Inventory tab, section 16.) Search finds by name, brand, model, serial, spot.
4.4 Tap a room: its things grouped by spot (his order, then the rest). A row: first photo 40 pt, name, brand and model, value.
4.5 A thing can be moved to another room from its page. Rooms and spots are edited in Settings.

## 5. Scan (camera first)
5.1 Take a photo. On the phone itself, the app guesses the name and the kind.
5.2 It reads a serial number or a barcode from a label, or a receipt: shop, day, total. Nothing leaves the phone.
5.3 He picks the room (and spot), checks the fields, then taps Save.
5.4 Room walk on video: he films a room slowly; the app lists what it saw as suggestions; he swipes Keep or Skip on each. Kept ones are saved in that room with a picture from the video.
5.5 Clean photo: the thing is cut out of its background (`cutout`) and used in lists. The original stays.

## 6. A thing's page
6.1 Photos (up to 6, the first leads), name, room and spot, kind.
6.2 Details card: brand, model, serial (with scan), barcode, bought on, shop, price per piece, value today (worked out, or his own), warranty until with chips 1/2/3/5 years, count, note.
6.3 Papers: add a photo or a PDF with one of the seven kinds. "Find the manual" opens a web search for brand + model + manual. A manual link can be kept.
6.4 Care: care tasks with every N days; "Done today" sets last to today.
6.5 Spare parts: name, every N months; one tap puts it on To buy ("Water filter for Fridge").
6.6 More menu, the rarer parts, see section 9.

## 7. Look after tab (amber)
One list of what needs him, in this order:
7.1 Care due (next due today or earlier).
7.2 Warranty or 3-year complaint right ending within 30 days.
7.3 Lent out (since, with the 21-day reminder).
7.4 Spare parts due.
7.5 Quarterly check: look at each thing once a quarter; "Looked at" sets `lookedAt` to today.
7.6 Claim-ready: things missing a photo, a receipt (a proof paper), or a serial number. A serial number is only asked for electronics, appliances and tools.
A group with nothing in it is left out. Reminders at 9:00.
7.7 (0.3) The first row of Look after is "Papers and insurance"; it opens the Papers page (section 8).

## 8. Papers and insurance page (amber; since 0.3 a row at the top of Look after, no longer a tab)
8.1 All receipts and manuals from all things, searchable.
8.2 Insurance PDF: room by room, with photos, prices, value today, the receipts at the end, and a "Gone this year" list.
8.3 Yearly snapshot: on 1 January a dated copy of the list and its PDF are saved in iCloud as proof.
8.4 To buy list: spare parts and typed lines; tick when bought.

## 9. More menu on a thing
9.1 Gone: sold, given away, broken, lost, stolen; the day; sold for. The thing stays but leaves counts, totals and Look after.
9.2 Lent out: to whom, since. A reminder every 21 days.
9.3 Sell ad: a Swedish Blocket text (name, brand, model, age, condition line, price).
9.4 Price in the ad is rounded to 50.
9.5 Claim letter: a Swedish reklamation letter, offered inside 3 years or the warranty.
9.6 QR label: four letters or digits (`labelCode`) printed as a QR label; scanning it opens the thing.
9.7 Look-alikes: two entries that are the same thing; he can merge them (photos, papers, care, parts are joined). "Not the same" is remembered in `notSame`.
9.8 Merge keeps the older bought day and the higher count only if he says so.
9.9 Prices in kronor: a foreign price also shows in kronor, with the day's rate; offline it is tried again later.

## 10. Settings (grey)
10.1 How it works: a picture of each part (day and night, invented values) and a few short lines; Signs in this app.
10.2 What's new, every version, newest first. The version number shows.
10.3 Where things are kept: "In AMS Packing's iCloud database" and how many (section 14). Bring in from AMS Packing was removed in 0.2.
10.4 Rooms and kinds: add, rename, colour, symbol, photo, order by drag, spots.
10.5 Backup and safety copies: list, restore.
10.6 iCloud status: whether the file is in iCloud and when it last synced.

## 11. Order Journey hand-over
A delivered thing in AMS Order Journey can be sent here: name, shop, price, bought day, warranty, serial, order number, photo, receipt. The app opens it filled in so he picks the room, then Save. `from` is "order:<number>". Sending the same order twice opens the thing already here.

## 12. Moving from AMS Packing (0.1 only, replaced in 0.2 by section 14)
12.1 Settings, Bring in from AMS Packing reads a Packing backup file. Nothing is lost; a safety copy is made first.
12.2 Same file twice adds nothing twice: each thing is known by `from = "packing:<id>"`.
12.3 Field mapping:
- name → name
- storage → room, by name (a missing room is created)
- extra.spot → spot
- category → kind
- manufacturer → brand
- model → model; serial → serial
- acquired → bought
- extra.shop → shop
- price, currency → price, currency
- extra.valueNow → valueNow
- warranty → warrantyUntil
- qtyOwned → count
- note → note
- photos (photo records with data: URLs) → files in `Files`, listed in photos
- extra.papers [{id, kind, at, file}] → papers
- extra.manualLink → manualLink
- maintenance → care
- extra.parts → parts
- extra.gone → gone; extra.lent → lent
- extra.lookedAt → lookedAt; extra.labelCode → labelCode; extra.notSame → notSame
12.3a Packing names a place in one go. `PlaceSplit` turns it into a room and a spot when the name starts with a known room (Living room, Shower room/Shower, Bedroom, Hallway, Kitchen, Basement, Toilet, Bathroom, Utility room, Garage), whole word only; the rest, trimmed of " -/–:," and with a capital first letter, is the spot and joins the room's spots. Any other name stays a room of its own. A thing's own Packing spot wins over the split one.

12.4 Travel-only fields (what Packing uses for trips) are kept untouched in the thing's `extra` under "packing".
12.5 The Imports list records when, from where, and how many things, rooms and files came in, and how many were already here.

## 13. Turned down earlier — never offer again
- A receipt photo during the room walk.
- Most valuable first (tap a total).
- A one-thing claim PDF.
- Gone rows per year on the main page.
- An "insured enough" check.
- Move a room.
- Running costs.

## 14. One home (0.2)
14.1 Things are stored in the same iCloud database as AMS Packing: SwiftData model `Record` (table, key, parent, json, blob, updatedAt), CloudKit container `iCloud.com.schabbauer.AMSPacking`, private database, tables "items" and "photos". Inventory keeps no copy of things, photos or papers. Rooms, the To buy list and kinds stay in `inventory.json` in Inventory's own iCloud file.
14.2 Newest `updatedAt` wins; twins are written together. A thing made or changed in one app shows in the other: on the same device after switching apps (a few seconds), between devices as fast as iCloud (seconds to a minute).
14.3 Item record keys: name; manufacturer = brand; model; serial; acquired = bought; price; currency (SEK when none); warranty = warranty until; qtyOwned = count; note; photos = photo record ids; storage = room name; spot; shop; valueNow; papers ({id = photo id, kind, at, file = PDF name}); manualLink; parts; gone; lent; lookedAt; labelCode; notSame.
14.4 Inventory-only keys, kept in the item in fields Packing keeps but does not show: invKind, barcode, invCare, invCutout, invFrom.
14.5 A save writes only the fields that were changed. Everything else Packing knows (packing lists, bags, stats) is left untouched. Checked before release on the whole library: 433 of 433 things read and wrote back unchanged.
14.6 Place: Packing's storage name is the room, plus a spot. A name such as "Hallway closet 1" is shown as room Hallway, spot Closet 1 (`PlaceSplit`, section 12.3a). It is written back as room + spot only when the place is changed.
14.7 Rooms made automatically from place names get the id "r_<name>", so all devices agree. Room photos and cut-outs stay in Inventory's `Files` folder.
14.8 Reminders (itemType "reminder", Packing's to-do prompts) are not things and are skipped.
14.9 A thing that is on a Packing list cannot be removed in Inventory; the app says to remove it in Packing. A thing on no list can be removed.
14.10 Moving from 0.1: things that 0.1 copied from Packing (`from = "packing:<id>"`) are not shown twice; a thing made in Inventory 0.1 itself moves into the shared database once.
14.11 Order Journey hand-overs (section 11) are written straight into the shared database.
14.12 Settings shows "In AMS Packing's iCloud database" and the number of things.
14.13 Test runs (-uiTesting, -demo) use an in-memory store and never touch iCloud. Debug builds use CloudKit's development environment; TestFlight builds use his real data.

## 15. Seen in Packing (0.2.1)
- A saved thing's page shows, under its name with the gone and lent lines, a grey line with an SF Symbol suitcase: "Seen in Packing: <names>" — every AMS Packing template (packing list) that has a membership with `itemId` = the thing's id, plus every kit whose `itemIds` holds it, names sorted, each once. With none: "Seen in Packing: on no packing list". A thing not yet in the database (a new thing before Save) shows no line.
- Read once when the page opens (`Store.packingLists` → `PackingStore.listsHolding`), from the "memberships", "templates" and "kits" records; nothing is written. A membership whose template is missing reads as "a packing list".
- The same lookup stops Remove (section 14).
- AMS Packing 0.135 has no Inventory tab any more; its warranty, care and quarterly reminders are off, so only this app's Look after reminds.

## 16. Inventory tab (0.3, violet 534AB7; front page redone in 0.4)
16.1 Why: there was no page listing all things. It is the first tab and the one the app opens on. In 0.4 it stopped listing hundreds of things on the front page ("only an idiot lists hundreds of items on the front page").
16.2 Front page, top to bottom (0.4): (a) A big search field at the very top, "Where is…?", always shown (0.4.1: a plain text box with a clear cross, not Apple's built-in search, which closed the app on the Mac); typing shows the matching things in place of the page. (b) A slim line "437 things · worth 26 696 kr" (things not gone, counted by pieces; value today in kronor, space as thousands separator). (c) An amber button "N need a look ›" (Theme.lookAfter BA7517; N = Look after items due today or late) that opens the Look after tab; shown only when N > 0. (d) A brown button "N lent out ›" (Theme.lent 7A5C3E) that opens the list of lent things; shown only when N > 0. (e) "Rooms": large coloured cards (0.5: on wide screens, horizontal size class regular = iPad and Mac, the cards sit in rows that wrap as a grid, as many per row as fit, each at least 150 points wide; on iPhone they stay one row that swipes sideways); each shows the room's photo, or without a photo the room's colour with its big sign, plus the name and the number of things; tap opens the room. (f) "Kinds": a two-column list, each kind with its coloured sign and count; tap opens the things of that kind. (0.5: when N > 0 things have no kind, a coloured button "Give kinds to N things ›" sits under Kinds and opens the Give kinds page, section 17.) (g) The last row, "All things A–Z", opens the full list (A to Z, letter headings).
16.3 Search matches name, brand, model, serial, spot, kind, shop, note, label code and room name.
16.4 Removed in 0.4: the three big total tiles (Things, Worth today, Need a look) and the chips All, By room, By kind, Lent out. Their jobs: the slim line (totals), the amber button (Need a look), the brown button (Lent out), Rooms and Kinds (grouping), "All things A-Z" (full list). 0.3 text for reference: the chips were All (A to Z), By room (room colour headings, "No room yet" last), By kind ("No kind yet" last) and Lent out, each heading with its count.
16.5 A row (in the full list, search results and kind lists): first photo, name, room and spot, value today in green, and the lent mark (two people, brown) when lent out. The suitcase line "Seen in Packing" (section 15) is on the thing's page, not in the row.
16.6 "+ Add" menu at the top right: Scan a thing, Room walk, Type it in.
16.7 Tabs: Inventory, Rooms, Look after, Settings. Rooms has no scan buttons any more.
16.8 Papers is no longer a tab: it is the row "Papers and insurance" at the top of Look after (same page: insurance PDF, CSV, yearly snapshots, To buy, all papers), coloured Look after's amber.
16.9 A label link (QR label, section 9.6) or a thing handed over from another app (section 11) opens on the Inventory tab.
16.10 How it works has a new first part "Inventory" (picture name "inventory"); Signs in this app: violet = Inventory (replaces the purple Papers sign) and (0.4) the chips sign is removed; amber also means the "need a look" button, brown the "lent out" button.

## 17. Give kinds page (0.5)
17.1 Why: many things have no kind; setting them one by one on each thing's page is slow. This page goes through them one at a time.
17.2 Entry: under Kinds on the front page (16.2 f), a coloured button "Give kinds to N things ›", N = things without a kind; shown only when N > 0.
17.3 Counter: at the top "12 of 370". The total is the number of things without a kind at the moment the page opens and does not change while the page is open; the first number is the position in that list.
17.4 One thing at a time: its first photo (or a grey box sign when it has none), its name and its room.
17.5 Kind buttons: below the thing, every kind as a large button with its coloured sign and name, 3 columns. Tapping one saves that kind and shows the next thing at once. Saving writes only the kind; no other field of the thing changes.
17.6 Suggestion: a kind is suggested when a word in the thing's name starts with one of that kind's keywords from the word map of Kinds.guess (for example "Drill" suggests Tools). The suggested kind comes first and carries the word "Suggested" (no ring: the ring already means claim-ready). With no match, nothing is suggested.
17.7 Skip: leaves the thing without a kind and goes on to the next; it is in the without-kind list again the next time the page opens.
17.8 Back: goes back to the thing before and clears the kind that was just given to it (a skipped thing is simply shown again).
17.9 Done (top): closes the page. Whatever was given is already saved; nothing to confirm.
17.10 End: when no thing is left, the page says "All things have a kind" with a Done button.
17.11 How it works: the Inventory part gets lines for the wrapping rooms and the Give kinds page, and Signs in this app gets the word "Suggested" = the guessed kind (text in Core/Sources/InventoryCore/Guide.swift).

## 18. Give kinds extras (0.6)
18.1 "Give all suggested kinds (N)": a full-colour violet button at the top of the Give kinds page, shown when 2 or more things from the current one on have no kind and a suggested kind (Kinds.guess(name:)) that is in his kind list. N = that count.
18.2 Tapping it asks once ("Give N things their suggested kind?" — Give N suggested kinds / Cancel). On yes, each gets its suggested kind (only the kind field is written), they leave the page's queue, and "given" grows by N. Back's one-by-one history is cleared.
18.3 After that a violet-washed line "N given their suggested kind." with Undo: Undo clears the kind of each of those things that still has that same kind, puts them back in the queue at the current place, and lowers "given". When the last thing is done, the end screen also offers "Undo the N suggested kinds".
18.4 "+ New kind": the last button in the kind grid (violet wash, plus sign). It opens a box "New kind" with a text field; "Add and give" adds the name to his kinds (same as Settings › Kinds; a name that exists with other capitals is reused) and gives it to the thing on screen, then the next thing comes. Cancel adds nothing. A new kind has the grey box sign and the default colour.


## 19. Reminders made safe (0.6.1)
19.1 `Reminders.plan`: every call that takes away, reads or sets waiting reminders runs on one serial background queue. Waiting `inv-` reminders not wanted any more are removed; wanted ones are added under the same id, which replaces. Plans are numbered: an older one never lands on a newer one. The list of waiting reminders is waited for at most 10 seconds; without it nothing is removed, the wanted ones are still added. A background task (`StayAwake`) is held until a plan is handed over. Planned at start, on coming to the front, on leaving and after saving a thing; never while the things' database is out of reach (`store.packing` nil).
19.2 `ReminderState.problem`: permission refused, or a reminder iOS did not take; a line in Look after (`lookafter-reminders-problem`). "Could not be set" goes when a later plan succeeds.
19.3 `AppDelegate` answers taps in the completion-handler form on the main thread; the tap is kept in `ReminderTap.waiting` until the first screen listens, then Look after opens. With a page open, Look after is behind it and shows when the page is closed.


## 20. Search in long lists (0.6.2)
20.1 `SearchPick.swift` (the list shared by his apps, unchanged) and `Picks.swift`. Search on top, ready to type in; every typed word must be in the name; names that begin with it come first; capitals and accents do not matter. Sheet on iPhone with Cancel, popover on iPad and Mac.
20.2 A thing's page: Room ("No room yet" on top, then the rooms in their order, each with its sign; identifier `thing-room`) and Kind ("No kind" on top, then his kinds in their order; `thing-kind`). The whole row opens the list. A kind the thing has that is no longer among his kinds stays in the list. Saved with Save as before; on the Mac, Escape closes the list first.
20.3 Room walk, keep or skip: Kind opens the same list (`walk-kind`).
20.4 Room walk, "Which room are you in?": with more than 11 rooms a search box stands above the tiles (`walk-room-search`); the tiles scroll.
20.5 Give kinds: with more than 11 kinds a search box stands above the tiles (`kinds-sort-search`); it empties when the next thing comes. "Suggested" is still first while nothing is typed.
