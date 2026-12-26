import Foundation
import LabelKit

/// Food, allergens and dates.
enum FoodTemplates {
    static let all: [LabelTemplate] = [allergen, lunchbox, openedOn, fridgeItem]

    static let allergen = LabelTemplate(
        id: "food.allergen",
        name: "Allergen label",
        summary: "A dish with the allergens it contains listed beneath.",
        category: .food,
        tags: ["allergen", "food", "kitchen", "catering", "dietary", "batch"],
        fields: [
            TemplateField(id: "dish", label: "Dish", placeholder: "Vegetable lasagne"),
            TemplateField(id: "allergens", label: "Contains", placeholder: "Milk, wheat, celery"),
        ],
        preferredSize: LabelSize(width: 60, height: 30),
        minimumSize: LabelSize(width: 35, height: 18)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Allergen label")
        sheet.border(style: .plain)

        let dish = sheet.takeFraction(0.44)
        sheet.text(context.valueOrMarker("dish"), in: dish.inset(by: 0.8), bold: true)
        sheet.rule(in: sheet.take(0.6))

        var body = sheet.rest().inset(by: 0.8)
        let heading = LabelRect(x: body.x, y: body.y, width: body.width, height: body.height * 0.34)
        sheet.text(
            "CONTAINS", in: heading, bold: true, uppercase: true, alignment: .leading, sizeFraction: 0.8
        )
        body = LabelRect(
            x: body.x, y: heading.maxY, width: body.width, height: body.maxY - heading.maxY
        )
        sheet.text(
            context.valueOrMarker("allergens"), in: body, alignment: .leading, sizeFraction: 0.62
        )
        return sheet.finished()
    }

    static let lunchbox = LabelTemplate(
        id: "food.lunchbox",
        name: "Lunchbox label",
        summary: "A name and class for a lunchbox, water bottle or snack pot.",
        category: .food,
        tags: ["lunchbox", "bottle", "snack", "name", "lost property", "batch"],
        fields: [
            Fields.name(),
            Fields.subtitle(id: "class", label: "Class", placeholder: "4B"),
            Fields.icon,
        ],
        preferredSize: LabelSize(width: 50, height: 20),
        minimumSize: LabelSize(width: 25, height: 10)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Lunchbox label")
        sheet.border(style: .rounded)
        var area = sheet.rest().inset(by: 0.8)

        if let icon = context.iconIdentifier() {
            let side = min(area.height * 0.85, area.width * 0.2)
            sheet.symbol(
                icon, in: LabelRect(x: area.x, y: area.midY - side / 2, width: side, height: side)
            )
            area = LabelRect(
                x: area.x + side + 1.0, y: area.y,
                width: area.width - side - 1.0, height: area.height
            )
        }

        let classText = context.values["class"] ?? ""
        let nameHeight = classText.isEmpty ? area.height : area.height * 0.64
        sheet.text(
            context.valueOrMarker("name"),
            in: LabelRect(x: area.x, y: area.y, width: area.width, height: nameHeight),
            bold: true, alignment: .leading, wraps: false
        )
        if !classText.isEmpty {
            sheet.text(
                classText,
                in: LabelRect(
                    x: area.x, y: area.y + nameHeight,
                    width: area.width, height: area.height - nameHeight
                ),
                alignment: .leading, sizeFraction: 0.75
            )
        }
        return sheet.finished()
    }

    static let openedOn = LabelTemplate(
        id: "food.openedOn",
        name: "Opened on",
        summary: "What it is and when it was opened, for a kitchen or a science store.",
        category: .food,
        tags: ["opened", "date", "use by", "kitchen", "store", "batch"],
        fields: [
            TemplateField(id: "item", label: "Item", placeholder: "Milk"),
            TemplateField(
                id: "date", label: "Date", placeholder: "{{date}}", defaultValue: "{{date}}"
            ),
            Fields.subtitle(id: "useBy", label: "Use by", placeholder: "3 days"),
        ],
        preferredSize: LabelSize(width: 50, height: 25),
        minimumSize: LabelSize(width: 25, height: 12)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Opened on")
        sheet.border(style: .hairline)
        var area = sheet.rest().inset(by: 0.8)

        let itemBand = LabelRect(x: area.x, y: area.y, width: area.width, height: area.height * 0.44)
        sheet.text(context.valueOrMarker("item"), in: itemBand, bold: true)

        let rest = LabelRect(
            x: area.x, y: itemBand.maxY, width: area.width, height: area.maxY - itemBand.maxY
        )
        let halfHeight = rest.height / 2
        sheet.text(
            "Opened \(context.value("date", default: "{{date}}"))",
            in: LabelRect(x: rest.x, y: rest.y, width: rest.width, height: halfHeight),
            sizeFraction: 0.8
        )
        let useBy = context.values["useBy"] ?? ""
        if !useBy.isEmpty {
            sheet.text(
                "Use within \(useBy)",
                in: LabelRect(
                    x: rest.x, y: rest.y + halfHeight, width: rest.width, height: halfHeight
                ),
                bold: true, sizeFraction: 0.8
            )
        }
        area = itemBand
        return sheet.finished()
    }

    static let fridgeItem = LabelTemplate(
        id: "food.fridge",
        name: "Fridge item",
        summary: "Whose it is and when it goes in the bin.",
        category: .food,
        tags: ["fridge", "staffroom", "name", "date", "bin"],
        fields: [
            Fields.name(placeholder: "Ms Okafor"),
            TemplateField(id: "item", label: "Item", placeholder: "Sandwich"),
            Fields.subtitle(id: "binDate", label: "Bin on", placeholder: "Friday"),
        ],
        preferredSize: LabelSize(width: 50, height: 25),
        minimumSize: LabelSize(width: 25, height: 14)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Fridge item")
        sheet.border(style: .dashed)
        var area = sheet.rest().inset(by: 0.8)

        let itemBand = LabelRect(x: area.x, y: area.y, width: area.width, height: area.height * 0.4)
        sheet.text(context.valueOrMarker("item"), in: itemBand, bold: true)
        let nameBand = LabelRect(
            x: area.x, y: itemBand.maxY, width: area.width, height: area.height * 0.3
        )
        sheet.text(context.valueOrMarker("name"), in: nameBand, sizeFraction: 0.8)
        let binDate = context.values["binDate"] ?? ""
        if !binDate.isEmpty {
            sheet.text(
                "Bin on \(binDate)",
                in: LabelRect(
                    x: area.x, y: nameBand.maxY,
                    width: area.width, height: area.maxY - nameBand.maxY
                ),
                italic: true, sizeFraction: 0.8
            )
        }
        area = itemBand
        return sheet.finished()
    }
}

/// Post, files and admin.
enum OfficeTemplates {
    static let all: [LabelTemplate] = [address, returnAddress, packageLabel, meetingRoom]

    static let address = LabelTemplate(
        id: "office.address",
        name: "Address label",
        summary: "A postal address over several lines.",
        category: .office,
        tags: ["address", "post", "mail", "envelope", "parcel", "batch"],
        fields: [
            TemplateField(
                id: "address", label: "Address",
                placeholder: "Oakfield Primary School\n14 Mill Lane\nBristol BS1 4TR",
                kind: .multilineText
            ),
        ],
        preferredSize: LabelSize(width: 70, height: 40),
        minimumSize: LabelSize(width: 40, height: 20)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Address label")
        sheet.text(
            context.valueOrMarker("address"), in: sheet.rest(),
            alignment: .leading, verticalAlignment: .top, sizeFraction: 0.22
        )
        return sheet.finished()
    }

    static let returnAddress = LabelTemplate(
        id: "office.returnAddress",
        name: "Return address",
        summary: "A small sender address for the back of an envelope.",
        category: .office,
        tags: ["return", "sender", "address", "envelope", "small"],
        fields: [
            TemplateField(
                id: "address", label: "Address",
                placeholder: "Oakfield Primary\nBristol BS1 4TR",
                kind: .multilineText
            ),
        ],
        preferredSize: LabelSize(width: 50, height: 20),
        minimumSize: LabelSize(width: 25, height: 10)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Return address", margin: 0.6)
        sheet.text(
            context.valueOrMarker("address"), in: sheet.rest(),
            alignment: .leading, verticalAlignment: .middle, sizeFraction: 0.26
        )
        return sheet.finished()
    }

    static let packageLabel = LabelTemplate(
        id: "office.package",
        name: "Package label",
        summary: "A recipient, a reference and a scannable tracking code.",
        category: .office,
        tags: ["package", "parcel", "tracking", "barcode", "post", "batch"],
        fields: [
            TemplateField(id: "recipient", label: "To", placeholder: "Room 12 — Ms Okafor"),
            TemplateField(id: "reference", label: "Reference", placeholder: "PKG-00421"),
        ],
        preferredSize: LabelSize(width: 70, height: 40),
        minimumSize: LabelSize(width: 40, height: 25)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Package label")
        sheet.border(style: .hairline)

        let recipient = sheet.takeFraction(0.34)
        sheet.text(
            context.valueOrMarker("recipient"), in: recipient.inset(by: 1.0),
            bold: true, alignment: .leading
        )
        sheet.rule(in: sheet.take(0.6))
        sheet.barcode(context.valueOrMarker("reference"), in: sheet.rest().inset(by: 1.0))
        return sheet.finished()
    }

    static let meetingRoom = LabelTemplate(
        id: "office.meetingRoom",
        name: "Room sign",
        summary: "A room name with its number in reverse.",
        category: .office,
        tags: ["room", "sign", "door", "office", "meeting", "batch"],
        fields: [
            TemplateField(id: "room", label: "Room", placeholder: "Staff room"),
            Fields.subtitle(id: "number", label: "Number", placeholder: "12"),
        ],
        preferredSize: LabelSize(width: 70, height: 25),
        minimumSize: LabelSize(width: 35, height: 12)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Room sign")
        sheet.border(style: .plain)
        var area = sheet.rest().inset(by: 0.8)

        let number = context.values["number"] ?? ""
        if !number.isEmpty {
            let width = min(area.height, area.width * 0.24)
            let frame = LabelRect(x: area.x, y: area.y, width: width, height: area.height)
            sheet.fill(frame)
            sheet.text(
                number, in: frame.inset(by: 0.5),
                bold: true, inverted: true, sizeFraction: 0.75, wraps: false
            )
            area = LabelRect(
                x: frame.maxX + 1.4, y: area.y,
                width: area.maxX - frame.maxX - 1.4, height: area.height
            )
        }
        sheet.text(
            context.valueOrMarker("room"), in: area,
            bold: true, uppercase: true, alignment: .leading, wraps: false
        )
        return sheet.finished()
    }
}

/// Kitchen jars, freezer bags and houseplants.
enum HomeTemplates {
    static let all: [LabelTemplate] = [pantryJar, freezerBag, plantCare, chargerLabel]

    static let pantryJar = LabelTemplate(
        id: "home.pantryJar",
        name: "Pantry jar",
        summary: "A contents name with an optional weight or date.",
        category: .home,
        tags: ["pantry", "jar", "kitchen", "storage", "decanted", "batch"],
        fields: [
            TemplateField(id: "contents", label: "Contents", placeholder: "Plain flour"),
            Fields.subtitle(id: "detail", label: "Detail", placeholder: "1 kg"),
            Fields.style([.none, .hairline, .rounded]),
        ],
        preferredSize: LabelSize(width: 50, height: 25),
        minimumSize: LabelSize(width: 20, height: 10)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Pantry jar")
        sheet.border(style: context.borderStyle)
        var area = sheet.rest().inset(by: 0.8)

        let detail = context.values["detail"] ?? ""
        let mainHeight = detail.isEmpty ? area.height : area.height * 0.66
        sheet.text(
            context.valueOrMarker("contents"),
            in: LabelRect(x: area.x, y: area.y, width: area.width, height: mainHeight),
            bold: true, uppercase: true
        )
        if !detail.isEmpty {
            sheet.text(
                detail,
                in: LabelRect(
                    x: area.x, y: area.y + mainHeight,
                    width: area.width, height: area.height - mainHeight
                ),
                sizeFraction: 0.75
            )
        }
        area = LabelRect(x: area.x, y: area.y, width: area.width, height: mainHeight)
        return sheet.finished()
    }

    static let freezerBag = LabelTemplate(
        id: "home.freezerBag",
        name: "Freezer label",
        summary: "Contents, the date it went in and how many portions.",
        category: .home,
        tags: ["freezer", "batch cooking", "date", "portions", "kitchen"],
        fields: [
            TemplateField(id: "contents", label: "Contents", placeholder: "Bolognese"),
            TemplateField(
                id: "date", label: "Frozen on", placeholder: "{{date}}", defaultValue: "{{date}}"
            ),
            Fields.subtitle(id: "portions", label: "Portions", placeholder: "4"),
        ],
        preferredSize: LabelSize(width: 50, height: 30),
        minimumSize: LabelSize(width: 25, height: 15)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Freezer label")
        sheet.border(style: .plain)

        let contents = sheet.takeFraction(0.46)
        sheet.text(context.valueOrMarker("contents"), in: contents.inset(by: 0.8), bold: true)
        sheet.rule(in: sheet.take(0.5))

        let footer = sheet.rest().inset(by: 0.8)
        let half = footer.width / 2
        sheet.text(
            context.value("date", default: "{{date}}"),
            in: LabelRect(x: footer.x, y: footer.y, width: half, height: footer.height),
            alignment: .leading, sizeFraction: 0.55
        )
        let portions = context.values["portions"] ?? ""
        sheet.text(
            portions.isEmpty ? "" : "\(portions) portions",
            in: LabelRect(x: footer.x + half, y: footer.y, width: half, height: footer.height),
            alignment: .trailing, sizeFraction: 0.55
        )
        return sheet.finished()
    }

    static let plantCare = LabelTemplate(
        id: "home.plantCare",
        name: "Plant label",
        summary: "A plant name with watering and light notes.",
        category: .home,
        tags: ["plant", "garden", "seed", "watering", "care", "science", "batch"],
        fields: [
            TemplateField(id: "plant", label: "Plant", placeholder: "Basil"),
            Fields.subtitle(id: "water", label: "Water", placeholder: "Every 2 days"),
            Fields.subtitle(id: "light", label: "Light", placeholder: "Bright, indirect"),
        ],
        preferredSize: LabelSize(width: 50, height: 30),
        minimumSize: LabelSize(width: 25, height: 15)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Plant label")
        sheet.border(style: .rounded)
        var area = sheet.rest().inset(by: 0.8)

        let nameBand = LabelRect(x: area.x, y: area.y, width: area.width, height: area.height * 0.44)
        sheet.text(context.valueOrMarker("plant"), in: nameBand, bold: true)

        let rest = LabelRect(
            x: area.x, y: nameBand.maxY, width: area.width, height: area.maxY - nameBand.maxY
        )
        let halfHeight = rest.height / 2
        sheet.text(
            context.value("water", default: ""),
            in: LabelRect(x: rest.x, y: rest.y, width: rest.width, height: halfHeight),
            alignment: .leading, sizeFraction: 0.72
        )
        sheet.text(
            context.value("light", default: ""),
            in: LabelRect(x: rest.x, y: rest.y + halfHeight, width: rest.width, height: halfHeight),
            alignment: .leading, sizeFraction: 0.72
        )
        area = nameBand
        return sheet.finished()
    }

    static let chargerLabel = LabelTemplate(
        id: "home.charger",
        name: "Charger label",
        summary: "What a power supply belongs to, on a small wrap-around label.",
        category: .home,
        tags: ["charger", "power", "adapter", "cable", "belongs to", "batch"],
        fields: [TemplateField(id: "device", label: "Belongs to", placeholder: "iPad trolley 2")],
        preferredSize: LabelSize(width: 40, height: 12),
        minimumSize: LabelSize(width: 18, height: 5)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Charger label", margin: 0.6)
        sheet.text(
            context.valueOrMarker("device"), in: sheet.rest(),
            bold: true, uppercase: true, wraps: false
        )
        return sheet.finished()
    }
}

/// Devices, networks and cables.
enum TechTemplates {
    static let all: [LabelTemplate] = [deviceTag, wifiCard, portLabel, chargingBay]

    static let deviceTag = LabelTemplate(
        id: "tech.deviceTag",
        name: "Device tag",
        summary: "A device name, its number and a scannable asset code.",
        category: .tech,
        tags: ["device", "ipad", "laptop", "asset", "barcode", "inventory", "batch"],
        fields: [
            TemplateField(id: "device", label: "Device", placeholder: "iPad 12"),
            TemplateField(id: "code", label: "Asset code", placeholder: "IPAD-0012"),
            Fields.subtitle(id: "owner", label: "Assigned to", placeholder: "Class 4B"),
        ],
        preferredSize: LabelSize(width: 60, height: 30),
        minimumSize: LabelSize(width: 35, height: 18)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Device tag")
        sheet.border(style: .hairline)

        var header = sheet.takeFraction(0.34).inset(by: 0.8)
        let owner = context.values["owner"] ?? ""
        if owner.isEmpty {
            sheet.text(
                context.valueOrMarker("device"), in: header,
                bold: true, alignment: .leading, wraps: false
            )
        } else {
            let half = header.width * 0.6
            sheet.text(
                context.valueOrMarker("device"),
                in: LabelRect(x: header.x, y: header.y, width: half, height: header.height),
                bold: true, alignment: .leading, wraps: false
            )
            sheet.text(
                owner,
                in: LabelRect(
                    x: header.x + half, y: header.y,
                    width: header.width - half, height: header.height
                ),
                alignment: .trailing, sizeFraction: 0.6, wraps: false
            )
            header = LabelRect(x: header.x, y: header.y, width: half, height: header.height)
        }
        sheet.barcode(context.valueOrMarker("code"), in: sheet.rest().inset(by: 0.8))
        return sheet.finished()
    }

    static let wifiCard = LabelTemplate(
        id: "tech.wifi",
        name: "Wi-Fi card",
        summary: "A network name and password with a QR code that joins the network.",
        category: .tech,
        tags: ["wifi", "network", "password", "qr", "guest", "visitor"],
        fields: [
            TemplateField(id: "ssid", label: "Network name", placeholder: "Oakfield-Guest"),
            TemplateField(id: "password", label: "Password", placeholder: "welcome2026"),
            TemplateField(
                id: "security", label: "Security", defaultValue: "WPA",
                kind: .choice(["WPA", "WEP", "None"]), isRequired: false
            ),
        ],
        preferredSize: LabelSize(width: 70, height: 40),
        minimumSize: LabelSize(width: 40, height: 28),
        supportsBatch: false
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Wi-Fi card")
        sheet.border(style: .rounded)
        var area = sheet.rest().inset(by: 1.2)

        let ssid = context.value("ssid", default: "")
        let password = context.value("password", default: "")
        let security = context.value("security", default: "WPA")

        // The standard Wi-Fi QR payload, which iOS and Android both join from
        // directly. Semicolons and colons inside a value have to be escaped or
        // the scanner reads the payload as ending early.
        func escaped(_ value: String) -> String {
            value
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: ";", with: "\\;")
                .replacingOccurrences(of: ",", with: "\\,")
                .replacingOccurrences(of: ":", with: "\\:")
                .replacingOccurrences(of: "\"", with: "\\\"")
        }
        let payload = "WIFI:T:\(security == "None" ? "nopass" : security);"
            + "S:\(escaped(ssid));P:\(escaped(password));;"

        if !ssid.isEmpty {
            let side = min(area.height, area.width * 0.38)
            sheet.qr(
                payload,
                in: LabelRect(x: area.maxX - side, y: area.midY - side / 2, width: side, height: side)
            )
            area = LabelRect(
                x: area.x, y: area.y, width: area.width - side - 1.6, height: area.height
            )
        }

        let heading = LabelRect(x: area.x, y: area.y, width: area.width, height: area.height * 0.2)
        sheet.text(
            "WI-FI", in: heading, bold: true, uppercase: true, alignment: .leading, sizeFraction: 0.8
        )
        let ssidBand = LabelRect(
            x: area.x, y: heading.maxY, width: area.width, height: area.height * 0.34
        )
        sheet.text(ssid, in: ssidBand, bold: true, alignment: .leading, wraps: false)
        sheet.text(
            password,
            in: LabelRect(
                x: area.x, y: ssidBand.maxY, width: area.width, height: area.maxY - ssidBand.maxY
            ),
            alignment: .leading, font: "jetbrains-mono", sizeFraction: 0.4, wraps: false
        )
        return sheet.finished()
    }

    static let portLabel = LabelTemplate(
        id: "tech.port",
        name: "Port label",
        summary: "A patch-panel or wall-port identifier, in fixed-width type.",
        category: .tech,
        tags: ["port", "patch", "network", "ethernet", "panel", "it", "batch"],
        fields: [
            TemplateField(id: "port", label: "Port", placeholder: "A-12"),
            Fields.subtitle(id: "room", label: "Serves", placeholder: "Room 12 AP"),
        ],
        preferredSize: LabelSize(width: 40, height: 12),
        minimumSize: LabelSize(width: 18, height: 5)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Port label", margin: 0.5)
        var area = sheet.rest()
        let room = context.values["room"] ?? ""

        if room.isEmpty {
            sheet.text(
                context.valueOrMarker("port"), in: area,
                bold: true, uppercase: true, font: "jetbrains-mono", wraps: false
            )
        } else {
            let portBand = LabelRect(
                x: area.x, y: area.y, width: area.width, height: area.height * 0.56
            )
            sheet.text(
                context.valueOrMarker("port"), in: portBand,
                bold: true, uppercase: true, alignment: .leading, font: "jetbrains-mono", wraps: false
            )
            sheet.text(
                room,
                in: LabelRect(
                    x: area.x, y: portBand.maxY,
                    width: area.width, height: area.maxY - portBand.maxY
                ),
                alignment: .leading, sizeFraction: 0.8, wraps: false
            )
            area = portBand
        }
        return sheet.finished()
    }

    static let chargingBay = LabelTemplate(
        id: "tech.chargingBay",
        name: "Charging bay number",
        summary: "A large bay number with the device that lives in it.",
        category: .tech,
        tags: ["charging", "trolley", "bay", "number", "ipad", "batch"],
        fields: [
            TemplateField(id: "number", label: "Bay", placeholder: "{{#}}", defaultValue: "{{#}}"),
            Fields.subtitle(id: "device", label: "Device", placeholder: "iPad 12"),
        ],
        preferredSize: LabelSize(width: 30, height: 25),
        minimumSize: LabelSize(width: 15, height: 12)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Charging bay")
        sheet.border(style: .plain)
        var area = sheet.rest().inset(by: 0.8)

        let device = context.values["device"] ?? ""
        let numberHeight = device.isEmpty ? area.height : area.height * 0.68
        sheet.text(
            context.value("number", default: "{{#}}"),
            in: LabelRect(x: area.x, y: area.y, width: area.width, height: numberHeight),
            bold: true, sizeFraction: 0.9
        )
        if !device.isEmpty {
            sheet.text(
                device,
                in: LabelRect(
                    x: area.x, y: area.y + numberHeight,
                    width: area.width, height: area.height - numberHeight
                ),
                sizeFraction: 0.8, wraps: false
            )
        }
        area = LabelRect(x: area.x, y: area.y, width: area.width, height: numberHeight)
        return sheet.finished()
    }
}
