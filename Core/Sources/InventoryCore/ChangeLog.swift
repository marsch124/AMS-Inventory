import Foundation

// "What's new": every version, newest first. All words are plain English.

public struct ChangeEntry: Sendable, Equatable, Identifiable {
    public let version: String
    public let date: String
    public let new: [String]
    public let changed: [String]
    public let fixed: [String]
    public var id: String { version }
}

public enum ChangeLog {
    public static let entries: [ChangeEntry] = [
        ChangeEntry(version: "0.6.2", date: "1 Jan 2027", new: [
            "Give kinds: a search box above the kind tiles (with more than 11 kinds). Type a few letters and only those tiles stay; it empties for the next thing.",
            "Room walk: with more than 11 rooms, a search box above the room tiles, and the tiles scroll.",
        ], changed: [
            "A thing's page: Room and Kind now open a list with a search box on top. Before: a menu you had to scroll. Now: type a few letters and tap.",
            "Room walk, keep or skip: Kind opens the same list with search.",
        ], fixed: []),
        ChangeEntry(version: "0.6.1", date: "26 Dec 2026", new: [], changed: [], fixed: [
            "Reminders: a tap on a reminder while the app was closed could be lost, so the app opened on Inventory. Now it always opens Look after.",
            "Reminders: a tap could stop the app while it was opening. Now it cannot.",
            "Reminders: planning them again first took all of them away and then set them again, so closing the app at that moment could lose them. Now only those no longer needed go; the others stay in place.",
            "Look after: if notifications are not allowed for the app, or a reminder could not be set, a line says so, and it goes when all is well again. Before: nothing told you.",
            "Reminders: they are now also planned when you come back to the app, and leaving the app no longer cuts the planning short. Before: only at the start, on leaving and after saving a thing.",
            "Reminders: if the app could not reach your things, it took their reminders away. Now they stay as they are.",
        ]),
        ChangeEntry(version: "0.6", date: "9 Dec 2026", new: [
            "Give kinds: a violet button on top, \"Give all suggested kinds (N)\", gives every thing whose name points to a kind that kind in one go, after asking once. The page then goes on with the things that had no suggestion.",
            "After that, a line says how many were given, with Undo: it takes all of them back to no kind and puts them back on the page.",
            "Give kinds: a \"+ New kind\" button after the kinds. Type a name, tap \"Add and give\": the kind joins your kinds (as in Settings › Kinds) and goes to the thing on screen.",
        ], changed: [], fixed: []),
        ChangeEntry(version: "0.5", date: "9 Dec 2026", new: [
            "Give kinds: under Kinds on the Inventory page, a violet button \"Give kinds to N things\" shows when things have no kind yet. It opens a page with one thing at a time — its photo, name and room — and every kind as a big coloured button. Tap the kind: it is saved and the next thing comes at once.",
            "On Give kinds, the kind the thing's name points to (for example \"Drill\" → Tools) comes first with the word \"Suggested\". It is only a guess; you tap the kind yourself.",
            "On Give kinds: Skip leaves a thing without a kind and goes on; Back goes to the thing before and takes away the kind you just gave it; a line on top counts, for example \"12 of 370 · 11 given\". Done closes the page; everything given is already saved.",
        ], changed: [
            "On iPad and Mac the room cards on the Inventory page wrap into rows, as many side by side as fit, instead of one row that ran off the right edge. On iPhone they stay one row you swipe sideways.",
            "Signs in this app: new entry for the word \"Suggested\".",
        ], fixed: [
            "On the Mac half the Inventory window stayed empty while rooms were cut off at the right edge. All rooms now show.",
        ]),
        ChangeEntry(version: "0.4.1", date: "9 Dec 2026", new: [], changed: [
            "The search boxes on Inventory (\"Where is…?\") and Rooms are now plain boxes at the top of the page, with a cross to clear them.",
        ], fixed: [
            "On the Mac the app closed as soon as you typed in a search box. It now searches normally.",
        ]),
        ChangeEntry(version: "0.4", date: "9 Dec 2026", new: [
            "A new app icon: a warm coral background (light at the top, a little darker at the bottom) with a white line drawing of a shelf holding two books, a mug and a round thing. It replaces the indigo house with a tag.",
            "The Inventory tab opens calmly: a slim line on top, for example \"437 things · worth 26 696 kr\", instead of a list of hundreds of things.",
            "A big search box, \"Where is…?\": type a few letters and the matching things appear right there.",
            "An amber button \"N need a look ›\" opens Look after. It shows only when something needs a look.",
            "A brown button \"N lent out ›\" opens the list of things you have lent out. It shows only when something is lent out.",
            "Rooms as large coloured cards side by side: the room's photo if it has one, otherwise its colour with its big sign. Each card shows the room's name and how many things are in it; tap it to open the room.",
            "Kinds as a two-column list: each kind with its coloured sign and its count. Tap one to see the things of that kind.",
            "The last row, \"All things A–Z\", opens the full list, the one that used to be the front page.",
        ], changed: [
            "The front page no longer lists all your things. It shows where to look instead: search, rooms and kinds.",
            "Need a look and Lent out are now buttons with a count, in amber and brown, instead of a tile and a chip.",
        ], fixed: [
            "The old front page was too long to be useful: hundreds of rows to scroll through. This is gone.",
            "Removed: the three big total tiles (Things, Worth today, Need a look) and the chips All, By room, By kind and Lent out. The two totals live in the slim line, and the chips' jobs are done by Rooms, Kinds and the lent out button.",
        ]),
        ChangeEntry(version: "0.3", date: "9 Dec 2026", new: [
            "A new first tab, Inventory (violet): every one of your things in one list. Before, the app had no page that listed them all.",
            "Three tiles on top: Things (how many), Worth today (in kronor, green) and Need a look (how many Look after items are due today or late). Tap Need a look to open Look after.",
            "One search box, \"Search 433 things\", finds by name, brand, model, serial number, spot, kind, shop, note, label code and room name.",
            "Four chips: All (A to Z with a letter heading), By room (a heading in each room's colour, \"No room yet\" last), By kind (\"No kind yet\" last) and Lent out.",
            "Every heading shows how many pieces are under it, counted the same way as the Things total on top (3 chairs count as 3).",
            "Friendlier, with fewer boxes: lists sit straight on the page, and every sign is large. A thing without a photo shows its kind's sign, white on the kind's own colour (electronics blue, kitchen coral, furniture brown and so on).",
            "The three totals are large signs with the figure under them, not boxes. Look after and Papers lost their boxes too, and their signs are larger (44 points, were 30-34).",
            "Every row shows the photo, the name, the room and spot, the value today in green and a lent mark when it is lent out.",
            "The + Add menu at the top right holds Scan a thing, Room walk and Type it in.",
            "The row \"Papers and insurance\" at the top of Look after opens the Papers page.",
        ], changed: [
            "The tabs are now Inventory, Rooms, Look after and Settings (four, as before). Papers is no longer a tab.",
            "Papers and insurance is the same page as before: insurance PDF, CSV, yearly snapshots, To buy and all papers. Its colour is now Look after's amber instead of purple. Violet now means Inventory.",
            "Rooms no longer has the Scan a thing and Room walk buttons; they are in + Add on the Inventory tab.",
            "A label link or a thing handed over from another app now opens on the Inventory tab.",
        ], fixed: []),
        ChangeEntry(version: "0.2.1", date: "9 Dec 2026", new: [
            "Seen in Packing: a thing's page has a new grey line with a suitcase under its name, for example \"Seen in Packing: Weekend away, Ski kit\".",
            "It names every AMS Packing list and kit the thing is on, or says \"on no packing list\".",
        ], changed: [
            "AMS Packing 0.135 no longer has an Inventory tab: everything it did is here, on the same things.",
        ], fixed: []),
        ChangeEntry(version: "0.2", date: "9 Dec 2026", new: [
            "One home: your things now live in the same iCloud database that AMS Packing uses.",
            "A thing made or changed here shows in Packing, and the other way round.",
            "On one device it shows after you switch apps, a few seconds. Between devices it takes as long as iCloud takes, seconds to a minute.",
            "Settings shows where things are kept (In AMS Packing's iCloud database) and how many there are.",
            "A thing that is on a Packing list cannot be removed here. The app says so: remove it in Packing. A thing on no list can be removed.",
        ], changed: [
            "Inventory no longer keeps its own copy of your things, photos and papers. Rooms, the To buy list and kinds stay in Inventory's own iCloud file.",
            "Bring in from AMS Packing is gone, because there is nothing left to copy.",
            "Things that Inventory 0.1 had copied from Packing are not shown twice. A thing made in Inventory 0.1 itself moves into the shared database once.",
            "Where things are: Packing's place name is the room, plus a spot. \"Hallway closet 1\" shows as the room Hallway with the spot Closet 1. It is written back as room and spot only when you change the place.",
            "A save writes only the fields you changed. Everything Packing knows that Inventory does not, such as packing lists, bags and stats, stays untouched.",
            "Before this release it was proven on the whole library: 433 of 433 things were read and written back unchanged.",
            "Papers, spare parts, lent out, gone, label code, look-alikes, shop, value today and manual link use the same fields Packing already has, so Packing shows them too.",
            "Kind, barcode, care list, cut-out and where it came from are kept inside the thing, in fields Packing keeps but does not show.",
            "Packing's to-do prompts, such as Water the plants, are not things and are not shown.",
            "AMS Order Journey hand-overs still come in, now straight into the shared database.",
        ], fixed: []),
        ChangeEntry(version: "0.1.1", date: "9 Dec 2026", new: [], changed: [
            "Bring in from AMS Packing now splits Packing's places into a room and a spot. \"Hallway closet 1\" becomes the room Hallway with the spot Closet 1, so a trial with a real Packing list gave 15 rooms instead of 34.",
            "Places that start with no known room, such as Golf bag or Swim Bag, stay rooms of their own.",
        ], fixed: []),
        ChangeEntry(version: "0.1", date: "9 Dec 2026", new: [
            "AMS Inventory is new. It takes over the Inventory part of AMS Packing and works on iPhone, iPad and the Mac (as the iPad app).",
            "Four tabs, each with its own colour: Rooms in blue, Look after in amber, Papers in purple and Settings in grey.",
            "Rooms: your rooms show as photo tiles in two columns, each with a coloured name strip and how many things are in it.",
            "Rooms: the top line adds it up, for example 212 things and 384 600 kr.",
            "Rooms: a full-colour Scan button with a camera adds a new thing. Search finds a thing by name, brand, model or serial number.",
            "Rooms: tap a room to see its things grouped by spot. A row shows the first photo, the name, brand and model, and the value.",
            "Scan: take a photo and the iPhone guesses the name and the kind of thing. This happens on the phone itself.",
            "Scan: it reads a serial number or a barcode from a label, or reads a receipt for the shop, the day and the total.",
            "Scan: you pick the room and tap Save. Nothing is saved before that.",
            "Scan: Room walk on video. Film a room slowly and the app lists what it saw. Swipe to Keep or Skip each suggestion.",
            "Scan: Clean photo cuts the thing out of its background, so the lists look tidy.",
            "A thing: photos, name, room and spot, kind, and a Details card with brand, model, serial number (with scan), barcode, bought on, shop, price per piece, value today, warranty, count and note.",
            "A thing: the value today is worked out at 15 % less each year, never under 10 % of the price. You can type your own value instead.",
            "A thing: warranty until has quick chips for 1, 2, 3 and 5 years.",
            "Papers on a thing: receipt, delivery note, warranty card, manual, invoice, insurance paper or other, as a photo or a PDF. Find the manual searches the web for brand, model and manual, and you can keep the link.",
            "Care: tasks that repeat every so many days. Done today starts the count again.",
            "Spare parts: a name and how often it wears out, in months. One tap puts it on the To buy list.",
            "More menu on a thing: Gone, Lent out, Sell ad, Claim letter, QR label, Look-alikes and Prices in kronor.",
            "Gone: sold, given away, broken, lost or stolen, with the day and what it sold for. The thing stays in the app.",
            "Lent out: to whom and since when. A reminder comes every 21 days.",
            "Sell ad: writes a Swedish Blocket text, with the price rounded to 50.",
            "Claim letter: writes a Swedish reklamation letter, inside the 3-year complaint right or the warranty.",
            "QR label: prints a small label to stick on the thing. Scanning it opens the thing.",
            "Look-alikes: shows two entries that seem to be the same thing, and merges them if you say so.",
            "Prices in kronor: a price in another currency also shows in kronor.",
            "Look after: one list of what needs you. Care that is due, a warranty or 3-year complaint right ending within 30 days, things lent out, spare parts due, and the quarterly check.",
            "Look after: Claim-ready lists things missing a photo, a receipt, or a serial number. A serial number is only asked for electronics, appliances and tools.",
            "Look after: reminders come at 9:00.",
            "Papers: all receipts and manuals from all things in one place.",
            "Papers: Insurance PDF, room by room, with photos, prices, value today, the receipts at the end, and Gone this year.",
            "Papers: Yearly snapshot. On 1 January a dated copy of the list and its PDF are saved in iCloud as proof.",
            "Papers: the To buy list holds your spare parts.",
            "Settings: How it works with pictures and short lines, What's new, and the version number.",
            "Settings: Bring in from AMS Packing reads a Packing backup file with every thing, photo, paper, room, price, care task, part, gone and lent mark. Nothing is lost, and the same file brought in twice adds nothing twice.",
            "Settings: edit your rooms and kinds, see backups and safety copies, and see the iCloud status.",
            "AMS Order Journey can send a delivered thing here, with its name, shop, price, day, warranty, serial number, order number, photo and receipt. The app opens it so you pick the room.",
            "Everything lives in iCloud Drive: one list file and a Files folder for photos and PDFs. Your devices merge their changes, and a safety copy is made every day.",
        ], changed: [], fixed: []),
    ]
    public static var newest: ChangeEntry { entries[0] }
}
