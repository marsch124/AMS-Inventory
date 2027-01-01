import Foundation

// "How it works" as data, so a test can check it (one short sentence per line, 2–6 lines a part).
// The screens only draw it. A line describes only what is on a screen in this version.

public enum Guide {
    public struct Circle: Sendable, Equatable {
        public let number: Int
        public let x: Double
        public let y: Double
        public init(_ number: Int, x: Double, y: Double) { self.number = number; self.x = x; self.y = y }
    }
    public struct Line: Sendable, Equatable {
        public let number: Int?
        public let text: String
        public init(_ text: String, number: Int? = nil) { self.number = number; self.text = text }
    }
    public struct Sign: Sendable, Equatable, Identifiable {
        public let id: String, symbol: String, hex: String, name: String, meaning: String
    }
    public struct Part: Sendable, Equatable, Identifiable {
        public let id: String, title: String, symbol: String, hex: String
        public let picture: String?
        public let lines: [Line]
        public let circles: [Circle]
        public let signs: [Sign]
    }
    private static func part(_ id: String, _ title: String, _ symbol: String, _ hex: String, picture: String? = nil,
                             circles: [Circle] = [], signs: [Sign] = [], _ lines: [Line]) -> Part {
        Part(id: id, title: title, symbol: symbol, hex: hex, picture: picture, lines: lines, circles: circles, signs: signs)
    }
    private static func sign(_ id: String, _ symbol: String, _ hex: String, _ name: String, _ meaning: String) -> Sign {
        Sign(id: id, symbol: symbol, hex: hex, name: name, meaning: meaning)
    }

    public static let signs: [Sign] = [
        sign("violet", "list.bullet.rectangle.fill", "534AB7", "Violet", "Inventory: every thing in one list."),
        sign("blue", "house.fill", "185FA5", "Blue", "Rooms: your rooms and things."),
        sign("amber", "wrench.and.screwdriver.fill", "BA7517", "Amber", "Look after: care, warranty, parts and the Papers page; also the \"need a look\" button on Inventory."),
        sign("coral", "camera.viewfinder", "D85A30", "Coral", "Scan and the room walk: the camera."),
        sign("green-money", "banknote", "2E8B57", "Green figure", "What a thing is worth today, in kronor."),
        sign("red", "exclamationmark.circle.fill", "C62F2F", "Red", "Overdue, or the time has ended."),
        sign("lent", "person.2.fill", "7A5C3E", "Brown", "Lent out: the two-people mark on a thing and the \"lent out\" button on Inventory."),
        sign("packing", "suitcase", "5F5E5A", "Suitcase, grey", "Seen in Packing: the packing lists and kits a thing is on."),
        sign("gone", "archivebox", "6F6480", "Grey-purple word", "Gone: sold, given away, broken, lost or stolen."),
        sign("ring", "circle.dashed", "3C3489", "Indigo ring", "Claim-ready: how many things have photo, receipt and serial."),
        sign("yellow", "clock.fill", "C9A100", "Yellow", "Due within 30 days."),
        sign("magenta", "exclamationmark.triangle.fill", "B5307A", "Magenta message", "Something did not work; the message says why."),
        sign("suggested", "text.badge.checkmark", "534AB7", "Word \"Suggested\"", "On Give kinds: the kind we guess from the thing's name, shown first."),
        sign("badge", "number.circle.fill", "C62F2F", "Number on Look after", "How many things need you today."),
    ]

    public static let parts: [Part] = [
        part("inventory", "Inventory", "list.bullet.rectangle.fill", "534AB7", picture: "guide-inventory", [
            Line("A slim line on top shows how many things you have and what they are worth."),
            Line("Type in \"Where is…?\" to see the matching things at once."),
            Line("Amber \"need a look\" opens Look after; brown \"lent out\" opens what you lent."),
            Line("Rooms are large cards; tap one to open the room."),
            Line("On iPad and Mac the room cards wrap into rows; on iPhone you swipe sideways."),
            Line("Kinds are a list with counts; tap one to see its things."),
            Line("\"Give kinds to N things\" shows one thing at a time: tap its kind and the next one comes."),
            Line("The kind marked \"Suggested\" comes first: our guess from the thing's name."),
            Line("Skip leaves a thing without a kind; Back undoes the last one."),
            Line("\"Give all suggested kinds\" gives every guess at once; Undo takes them all back."),
            Line("\"+ New kind\" adds a kind of your own and gives it to the thing on screen."),
            Line("Many rooms or kinds: type in the search box to find one."),
            Line("\"All things A–Z\" at the bottom opens the full list."),
            Line("+ Add: Scan a thing, Room walk or Type it in."),
        ]),
        part("rooms", "Rooms", "house.fill", "185FA5", picture: "guide-rooms", circles: [Circle(1, x: 0.44, y: 0.212), Circle(2, x: 0.5, y: 0.38)], [
            Line("The top line counts your things and what they are worth today.", number: 1),
            Line("Each room is a tile with its photo, name and how many things.", number: 2),
            Line("Tap a room to see its things by spot."),
            Line("+ Room adds a room; touch and hold a tile to change it."),
            Line("Search at the top finds a thing by name, brand, serial or spot."),
        ]),
        part("scan", "Scan a thing (+ Add)", "camera.viewfinder", "D85A30", picture: "guide-scan", [
            Line("Take a photo; the iPhone guesses the name and kind on its own."),
            Line("It also reads a serial number, a model or a barcode on a label."),
            Line("A photo of a receipt fills in the shop, the day and the price."),
            Line("Use this opens the new thing; pick its room, then Save."),
        ]),
        part("walk", "Room walk (+ Add)", "video", "D85A30", [
            Line("Pick the room, then film it slowly for up to a minute."),
            Line("The app shows what it saw, one card at a time."),
            Line("Keep adds the thing to the room at once; Skip leaves it out."),
        ]),
        part("thing", "A thing's page", "shippingbox", "185FA5", picture: "guide-thing", [
            Line("Photos at the top; the first one shows in lists."),
            Line("Seen in Packing names the packing lists and kits the thing is on."),
            Line("Clean photo cuts the thing out of its background."),
            Line("Details: brand, model, serial, bought on, shop, price and warranty."),
            Line("Value today goes down 15 % a year, never under 10 %; type your own to change it."),
            Line("Cancel leaves it as it was; Save keeps your changes."),
            Line("Save writes only what you changed; the rest of Packing's data stays as it was."),
            Line("A thing on a Packing list cannot be removed here; remove it in Packing."),
        ]),
        part("papers-thing", "Papers on a thing", "doc.text", "534AB7", [
            Line("Add a receipt, delivery note, warranty card, manual or invoice."),
            Line("A paper is a photo or a PDF."),
            Line("Find the manual searches the web for brand, model and manual."),
        ]),
        part("care", "Care and spare parts", "wrench.and.screwdriver", "BA7517", [
            Line("Care: what to do and how often, such as Descale every 2 months."),
            Line("Done today starts the time again."),
            Line("Spare parts: Put on To buy adds it to the To buy list."),
        ]),
        part("more", "More on a thing", "ellipsis.circle", "185FA5", [
            Line("Gone: sold, given away, broken, lost or stolen, with the day."),
            Line("Lent out: to whom and since when; a reminder every 3 weeks."),
            Line("Sell ad writes a Blocket ad with a fair price."),
            Line("Claim letter writes a Swedish reklamation to the shop."),
            Line("QR label prints a label that opens the thing."),
            Line("Look-alikes finds a thing entered twice and makes one of them."),
        ]),
        part("lookafter", "Look after", "wrench.and.screwdriver.fill", "BA7517", picture: "guide-lookafter", [
            Line("Everything that needs you in the next 30 days, soonest first."),
            Line("Care, warranty ends, 3-year complaint right ends, parts, lent out and the quarterly check."),
            Line("Claim-ready shows which things miss a photo, receipt or serial number."),
            Line("A reminder comes at 9:00 on the day."),
            Line("The top row, Papers and insurance, opens the Papers page."),
        ]),
        part("papers", "Papers and insurance", "doc.text.fill", "BA7517", picture: "guide-papers", [
            Line("Open it from the top row of Look after."),
            Line("Insurance PDF lists every room with photos, prices and value today."),
            Line("A yearly snapshot is saved on 1 January as proof of what you owned."),
            Line("To buy holds your spare parts; tick one when bought."),
            Line("All papers shows every receipt and manual of every thing."),
        ]),
        part("settings", "Settings", "gearshape.fill", "5F5E5A", picture: "guide-settings", [
            Line("It shows that your things are kept in AMS Packing's iCloud database, and how many."),
            Line("A thing made or changed here shows in Packing, and the other way round."),
            Line("Packing's place is the room plus a spot: Hallway closet 1 is Hallway, spot Closet 1."),
            Line("Rooms and Kinds change your lists; drag to arrange."),
            Line("Save a backup and Safety copies keep your things safe."),
            Line("The version number is at the bottom."),
        ]),
        part("orderjourney", "From AMS Order Journey", "shippingbox.and.arrow.backward", "185FA5", [
            Line("A thing that came in Order Journey can be sent here."),
            Line("It arrives with shop, price, day, warranty, serial, photo and receipt."),
            Line("Pick its room, then Save."),
            Line("It is saved straight into the shared database."),
        ]),
        part("signs", "Signs in this app", "info.circle", "5F5E5A", signs: signs, [
            Line("Every colour and mark means one thing in the whole app."),
        ]),
    ]
}
