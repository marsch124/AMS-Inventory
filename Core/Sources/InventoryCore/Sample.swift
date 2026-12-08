import Foundation

// Invented sample data for `-demo` runs, screen tests and the guide's pictures. Never real data.

public enum Sample {
    public static func data(today: String = "2026-12-09") -> InventoryData {
        var d = InventoryData()
        let now = Date.stamp
        d.rooms = StarterRooms.rooms(now: now).prefix(9).map { $0 }
        func room(_ n: String) -> String { d.rooms.first { $0.name == n }?.id ?? "" }
        d.rooms[0].spots = ["Counter", "Top cupboard", "Pantry"]
        d.rooms[1].spots = ["TV wall", "Bookshelf"]
        func add(_ name: String, _ r: String, _ spot: String, kind: String, brand: String = "", model: String = "", serial: String = "",
                 bought: String = "", shop: String = "", price: Double? = nil, currency: String = "", warranty: String = "", count: Int = 1) -> Int {
            var t = Thing(id: "t_sample_\(d.things.count)", name: name, room: room(r), now: now)
            t.spot = spot; t.kind = kind; t.brand = brand; t.model = model; t.serial = serial; t.bought = bought; t.shop = shop
            t.price = price; t.currency = currency; t.warrantyUntil = warranty; t.count = count; t.lookedAt = "2026-11-02"
            d.things.append(t); return d.things.count - 1
        }
        let espresso = add("Espresso machine", "Kitchen", "Counter", kind: "Appliances", brand: "Lumo", model: "Barista 2", serial: "LB2-4471-0912",
                           bought: "2024-03-14", shop: "Kökshuset", price: 549, currency: "EUR", warranty: "2026-12-28")
        d.things[espresso].care = [CareTask(id: "c_s1", what: "Descale", everyDays: 60, last: "2026-10-01")]
        d.things[espresso].parts = [SparePart(id: "s_s1", name: "Water filter", months: 2, last: "2026-10-01")]
        d.things[espresso].papers = [Paper(id: "p_s1", kind: .receipt, file: "f_sample_receipt.jpg", at: "2024-03-14")]
        _ = add("Fridge", "Kitchen", "", kind: "Appliances", brand: "Nordfrost", model: "NF 300", bought: "2022-06-02", shop: "Elbutiken", price: 11_990, warranty: "2027-06-02")
        _ = add("Knife set", "Kitchen", "Top cupboard", kind: "Kitchen", bought: "2021-11-20", price: 1_450)
        let sofa = add("Sofa", "Living room", "", kind: "Furniture", brand: "Mjuk", model: "Holm 3-sits", bought: "2020-09-12", shop: "Möbelhallen", price: 14_900)
        d.things[sofa].papers = [Paper(id: "p_s2", kind: .receipt, file: "f_sample_receipt2.jpg", at: "2020-09-12")]
        _ = add("Television", "Living room", "TV wall", kind: "Electronics", brand: "Visio", model: "55Q", bought: "2023-11-24", shop: "Elbutiken", price: 8_990)
        _ = add("Bookshelf", "Living room", "Bookshelf", kind: "Furniture", bought: "2019-05-01", price: 2_200)
        _ = add("Bed", "Bedroom", "", kind: "Furniture", bought: "2018-02-11", price: 9_500)
        _ = add("Laptop", "Office", "Desk", kind: "Electronics", brand: "Pomme", model: "Air 13", serial: "PA13-8820-551", bought: "2024-08-30", shop: "Datorlagret", price: 15_990, warranty: "2027-08-30")
        let drill = add("Cordless drill", "Garage", "Wall rack", kind: "Tools", brand: "Kraft", model: "KD18", bought: "2025-04-10", shop: "Byggmarknaden", price: 1_995)
        d.things[drill].lent = LentMark(to: "Johan", on: "2026-11-10")
        let vac = add("Robot vacuum", "Hall", "", kind: "Appliances", brand: "Städa", model: "R5", bought: "2023-12-20", shop: "Elbutiken", price: 3_490, warranty: "2026-12-20")
        d.things[vac].parts = [SparePart(id: "s_s2", name: "Dust bags", months: 3, last: "2026-08-20")]
        let lamp = add("Old floor lamp", "Living room", "", kind: "Decor", bought: "2015-03-03", price: 800)
        d.things[lamp].gone = GoneMark(on: "2026-10-05", how: .sold, soldFor: 200)
        for i in d.things.indices { d.things[i].extra["sample"] = .bool(true) }
        d.buy = [BuyLine(id: "b_s1", text: "Water filter for Espresso machine", thing: d.things[espresso].id, part: "s_s1", now: now)]
        _ = today
        return d
    }
}
