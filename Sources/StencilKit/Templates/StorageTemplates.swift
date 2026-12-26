import Foundation
import LabelKit

/// Designs for bins, drawers, shelves and trays.
enum StorageTemplates {
    static let all: [LabelTemplate] = [
        binLabel, drawerLabel, shelfEdge, supplyBox, artTrolley, manipulatives, returnsTray, contentsList,
    ]

    static let binLabel = LabelTemplate(
        id: "storage.bin",
        name: "Bin label",
        summary: "A picture over a word, so a child who cannot read yet can still tidy up.",
        category: .storage,
        tags: ["bin", "tub", "tidy", "picture", "early years", "sorting"],
        fields: [
            TemplateField(id: "title", label: "What is in it", placeholder: "Pencils"),
            Fields.icon,
            Fields.style([.rounded, .bold, .plain, .none]),
        ],
        preferredSize: LabelSize(width: 50, height: 40),
        minimumSize: LabelSize(width: 25, height: 20)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Bin label")
        sheet.border(style: context.borderStyle)
        var area = sheet.rest().inset(by: 1.2)

        if let icon = context.iconIdentifier() {
            let side = min(area.height * 0.55, area.width * 0.55)
            sheet.symbol(
                icon, in: LabelRect(x: area.midX - side / 2, y: area.y, width: side, height: side)
            )
            area = LabelRect(
                x: area.x, y: area.y + side + 1.0,
                width: area.width, height: area.height - side - 1.0
            )
        }
        sheet.text(context.valueOrMarker("title"), in: area, bold: true, uppercase: true)
        return sheet.finished()
    }

    static let drawerLabel = LabelTemplate(
        id: "storage.drawer",
        name: "Drawer label",
        summary: "A single line for a narrow drawer front.",
        category: .storage,
        tags: ["drawer", "narrow", "tape", "unit", "batch"],
        fields: [
            TemplateField(id: "title", label: "Contents", placeholder: "Glue sticks"),
            Fields.style([.none, .hairline, .plain]),
        ],
        preferredSize: LabelSize(width: 50, height: 12),
        minimumSize: LabelSize(width: 15, height: 5)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Drawer label", margin: 0.8)
        sheet.border(style: context.borderStyle)
        sheet.text(
            context.valueOrMarker("title"), in: sheet.rest().inset(by: 0.6),
            bold: true, uppercase: true, wraps: false
        )
        return sheet.finished()
    }

    static let shelfEdge = LabelTemplate(
        id: "storage.shelfEdge",
        name: "Shelf edge label",
        summary: "A wide strip with a title and a code, for a shelf or a stockroom bay.",
        category: .storage,
        tags: ["shelf", "edge", "stockroom", "bay", "code", "batch"],
        fields: [
            TemplateField(id: "title", label: "Contents", placeholder: "Exercise books"),
            Fields.subtitle(id: "code", label: "Location code", placeholder: "B-04"),
        ],
        preferredSize: LabelSize(width: 70, height: 15),
        minimumSize: LabelSize(width: 35, height: 8)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Shelf edge label")
        var area = sheet.rest()

        let code = context.values["code"] ?? ""
        if !code.isEmpty {
            let codeWidth = area.width * 0.24
            let codeFrame = LabelRect(
                x: area.maxX - codeWidth, y: area.y, width: codeWidth, height: area.height
            )
            sheet.fill(codeFrame)
            sheet.text(
                code, in: codeFrame.inset(by: 0.4),
                bold: true, inverted: true, sizeFraction: 0.6, wraps: false
            )
            area = LabelRect(
                x: area.x, y: area.y, width: codeFrame.x - area.x - 1.0, height: area.height
            )
        }
        sheet.text(
            context.valueOrMarker("title"), in: area,
            bold: true, uppercase: true, alignment: .leading, wraps: false
        )
        return sheet.finished()
    }

    static let supplyBox = LabelTemplate(
        id: "storage.supplyBox",
        name: "Supply box",
        summary: "Contents, a quantity and where it belongs.",
        category: .storage,
        tags: ["supplies", "box", "quantity", "stock", "inventory"],
        fields: [
            TemplateField(id: "title", label: "Contents", placeholder: "Whiteboard pens"),
            Fields.subtitle(id: "quantity", label: "Quantity", placeholder: "30"),
            Fields.subtitle(id: "location", label: "Belongs in", placeholder: "Cupboard 2"),
        ],
        preferredSize: LabelSize(width: 60, height: 35),
        minimumSize: LabelSize(width: 35, height: 20)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Supply box")
        sheet.border(style: .plain)

        let title = sheet.takeFraction(0.42)
        sheet.text(context.valueOrMarker("title"), in: title.inset(by: 0.8), bold: true)
        sheet.rule(in: sheet.take(0.8))

        let details = sheet.rest().inset(by: 0.8)
        let half = details.width / 2
        let quantity = context.values["quantity"] ?? ""
        let location = context.values["location"] ?? ""

        sheet.text(
            quantity.isEmpty ? "" : "Qty \(quantity)",
            in: LabelRect(x: details.x, y: details.y, width: half, height: details.height),
            alignment: .leading, sizeFraction: 0.5
        )
        sheet.text(
            location,
            in: LabelRect(x: details.x + half, y: details.y, width: half, height: details.height),
            alignment: .trailing, sizeFraction: 0.5
        )
        return sheet.finished()
    }

    static let artTrolley = LabelTemplate(
        id: "storage.artTrolley",
        name: "Art trolley drawer",
        summary: "A bold single word with a picture, sized for a trolley drawer.",
        category: .storage,
        tags: ["art", "trolley", "paint", "craft", "drawer", "picture"],
        fields: [
            TemplateField(id: "title", label: "Contents", placeholder: "Paint"),
            Fields.icon,
        ],
        preferredSize: LabelSize(width: 60, height: 25),
        minimumSize: LabelSize(width: 30, height: 12)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Art trolley drawer")
        sheet.border(style: .bold)
        var area = sheet.rest().inset(by: 1.2)

        if let icon = context.iconIdentifier() {
            let side = min(area.height * 0.85, area.width * 0.22)
            sheet.symbol(
                icon, in: LabelRect(x: area.x, y: area.midY - side / 2, width: side, height: side)
            )
            area = LabelRect(
                x: area.x + side + 1.5, y: area.y,
                width: area.width - side - 1.5, height: area.height
            )
        }
        sheet.text(
            context.valueOrMarker("title"), in: area,
            bold: true, uppercase: true, alignment: .leading, wraps: false
        )
        return sheet.finished()
    }

    static let manipulatives = LabelTemplate(
        id: "storage.manipulatives",
        name: "Maths equipment tub",
        summary: "Equipment name, what it is for, and how many should be in the tub.",
        category: .storage,
        tags: ["maths", "manipulatives", "counters", "equipment", "tub", "count"],
        fields: [
            TemplateField(id: "title", label: "Equipment", placeholder: "Base ten blocks"),
            Fields.subtitle(id: "use", label: "Used for", placeholder: "Place value"),
            Fields.subtitle(id: "count", label: "Should contain", placeholder: "100 pieces"),
        ],
        preferredSize: LabelSize(width: 60, height: 30),
        minimumSize: LabelSize(width: 35, height: 18)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Maths equipment tub")
        sheet.border(style: .rounded)
        var area = sheet.rest().inset(by: 1.2)

        let titleBand = LabelRect(x: area.x, y: area.y, width: area.width, height: area.height * 0.44)
        sheet.text(context.valueOrMarker("title"), in: titleBand, bold: true)

        let use = context.values["use"] ?? ""
        let count = context.values["count"] ?? ""
        let rest = LabelRect(
            x: area.x, y: titleBand.maxY, width: area.width, height: area.maxY - titleBand.maxY
        )
        let halfHeight = rest.height / 2
        sheet.text(
            use, in: LabelRect(x: rest.x, y: rest.y, width: rest.width, height: halfHeight),
            italic: true, sizeFraction: 0.72
        )
        sheet.text(
            count,
            in: LabelRect(x: rest.x, y: rest.y + halfHeight, width: rest.width, height: halfHeight),
            sizeFraction: 0.72
        )
        area = titleBand
        return sheet.finished()
    }

    static let returnsTray = LabelTemplate(
        id: "storage.returnsTray",
        name: "Hand-in tray",
        summary: "A tray label saying what goes in and which class it belongs to.",
        category: .storage,
        tags: ["tray", "hand in", "return", "homework", "marking"],
        fields: [
            TemplateField(id: "title", label: "What goes in", placeholder: "Maths books"),
            Fields.subtitle(id: "class", label: "Class", placeholder: "4B"),
        ],
        preferredSize: LabelSize(width: 60, height: 20),
        minimumSize: LabelSize(width: 30, height: 12)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Hand-in tray")
        var area = sheet.rest()

        let classText = context.values["class"] ?? ""
        if !classText.isEmpty {
            let width = area.width * 0.22
            let frame = LabelRect(x: area.x, y: area.y, width: width, height: area.height)
            sheet.add(
                .shape(ShapeContent(kind: .roundedRectangle, fill: .solid, stroke: .none)),
                in: frame
            )
            sheet.text(
                classText, in: frame.inset(by: 0.5),
                bold: true, inverted: true, sizeFraction: 0.6, wraps: false
            )
            area = LabelRect(
                x: frame.maxX + 1.2, y: area.y,
                width: area.maxX - frame.maxX - 1.2, height: area.height
            )
        }
        sheet.text(
            context.valueOrMarker("title"), in: area,
            bold: true, alignment: .leading, wraps: false
        )
        return sheet.finished()
    }

    static let contentsList = LabelTemplate(
        id: "storage.contents",
        name: "Contents checklist",
        summary: "A heading over a tick list, for checking a kit is complete.",
        category: .storage,
        tags: ["contents", "checklist", "kit", "inventory", "audit"],
        fields: [
            TemplateField(id: "title", label: "Kit", placeholder: "Science tray"),
            TemplateField(
                id: "items", label: "Items, one per line",
                placeholder: "Beaker\nThermometer\nStopwatch",
                kind: .multilineText
            ),
        ],
        preferredSize: LabelSize(width: 50, height: 50),
        minimumSize: LabelSize(width: 30, height: 25),
        supportsBatch: false
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Contents checklist")
        sheet.border(style: .plain)

        let heading = sheet.take(sheet.area.height * 0.2)
        sheet.text(
            context.valueOrMarker("title"), in: heading.inset(by: 0.6),
            bold: true, uppercase: true, sizeFraction: 0.7
        )
        sheet.rule(in: sheet.take(0.6))

        let items = context.value("items", default: "")
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        let body = sheet.rest().inset(by: 1.0)
        let rows = max(1, items.count)
        let rowHeight = body.height / Double(rows)

        for (index, item) in items.enumerated() {
            let row = LabelRect(
                x: body.x, y: body.y + Double(index) * rowHeight,
                width: body.width, height: rowHeight
            )
            let side = min(rowHeight * 0.6, 3.0)
            sheet.checkboxes(
                count: 1,
                in: LabelRect(x: row.x, y: row.midY - side / 2, width: side, height: side)
            )
            sheet.text(
                item,
                in: LabelRect(
                    x: row.x + side + 1.0, y: row.y,
                    width: row.width - side - 1.0, height: row.height
                ),
                alignment: .leading, sizeFraction: 0.6, wraps: false
            )
        }
        return sheet.finished()
    }
}

/// Designs for books, reading and the classroom library.
enum LibraryTemplates {
    static let all: [LabelTemplate] = [
        spineLabel, readingLevel, propertyOf, categoryLabel, bookBox, duePocket,
    ]

    static let spineLabel = LabelTemplate(
        id: "library.spine",
        name: "Book spine label",
        summary: "A tall, narrow label read sideways on a shelf.",
        category: .booksAndLibrary,
        tags: ["spine", "book", "shelf", "dewey", "classification", "batch"],
        fields: [
            TemplateField(id: "code", label: "Code", placeholder: "823 ROW"),
            Fields.subtitle(id: "note", label: "Second line", placeholder: "FICTION"),
        ],
        preferredSize: LabelSize(width: 25, height: 40),
        minimumSize: LabelSize(width: 12, height: 20)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Book spine label", margin: 1.0)
        sheet.border(style: .hairline)
        var area = sheet.rest().inset(by: 0.8)

        let note = context.values["note"] ?? ""
        let codeHeight = note.isEmpty ? area.height : area.height * 0.66
        sheet.text(
            context.valueOrMarker("code"),
            in: LabelRect(x: area.x, y: area.y, width: area.width, height: codeHeight),
            bold: true, uppercase: true
        )
        if !note.isEmpty {
            sheet.text(
                note,
                in: LabelRect(
                    x: area.x, y: area.y + codeHeight,
                    width: area.width, height: area.height - codeHeight
                ),
                uppercase: true, sizeFraction: 0.62
            )
        }
        area = LabelRect(x: area.x, y: area.y, width: area.width, height: codeHeight)
        return sheet.finished()
    }

    static let readingLevel = LabelTemplate(
        id: "library.readingLevel",
        name: "Reading level",
        summary: "A band letter or number in a solid shape, for levelled reading books.",
        category: .booksAndLibrary,
        tags: ["reading", "level", "band", "book", "guided", "batch"],
        fields: [
            TemplateField(id: "level", label: "Level", placeholder: "M"),
            Fields.subtitle(id: "scheme", label: "Scheme", placeholder: "Book Band"),
        ],
        preferredSize: LabelSize(width: 25, height: 25),
        minimumSize: LabelSize(width: 12, height: 12)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Reading level")
        var area = sheet.rest()

        let scheme = context.values["scheme"] ?? ""
        if !scheme.isEmpty {
            let band = LabelRect(x: area.x, y: area.y, width: area.width, height: area.height * 0.22)
            sheet.text(scheme, in: band, uppercase: true, sizeFraction: 0.8)
            area = LabelRect(
                x: area.x, y: band.maxY, width: area.width, height: area.maxY - band.maxY
            )
        }

        let side = min(area.width, area.height)
        let circle = LabelRect(
            x: area.midX - side / 2, y: area.midY - side / 2, width: side, height: side
        )
        sheet.add(.shape(ShapeContent(kind: .ellipse, fill: .solid, stroke: .none)), in: circle)
        sheet.text(
            context.valueOrMarker("level"), in: circle.inset(by: side * 0.16),
            bold: true, inverted: true, sizeFraction: 0.95
        )
        return sheet.finished()
    }

    static let propertyOf = LabelTemplate(
        id: "library.propertyOf",
        name: "Property of",
        summary: "Who a book belongs to, and where to return it.",
        category: .booksAndLibrary,
        tags: ["property", "owner", "return", "book", "lost", "batch"],
        fields: [
            TemplateField(
                id: "heading", label: "Heading", placeholder: "PROPERTY OF",
                defaultValue: "PROPERTY OF", isRequired: false
            ),
            Fields.name(placeholder: "Ms Okafor, Room 12"),
            Fields.subtitle(id: "return", label: "Return to", placeholder: "Class 4B library"),
        ],
        preferredSize: LabelSize(width: 50, height: 25),
        minimumSize: LabelSize(width: 30, height: 14)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Property of")
        sheet.border(style: .plain)
        var area = sheet.rest().inset(by: 1.0)

        let heading = LabelRect(x: area.x, y: area.y, width: area.width, height: area.height * 0.24)
        sheet.text(
            context.value("heading", default: "PROPERTY OF"), in: heading,
            uppercase: true, sizeFraction: 0.8
        )

        let nameBand = LabelRect(
            x: area.x, y: heading.maxY, width: area.width, height: area.height * 0.44
        )
        sheet.text(context.valueOrMarker("name"), in: nameBand, bold: true)

        let returnTo = context.values["return"] ?? ""
        if !returnTo.isEmpty {
            sheet.text(
                returnTo,
                in: LabelRect(
                    x: area.x, y: nameBand.maxY,
                    width: area.width, height: area.maxY - nameBand.maxY
                ),
                italic: true, sizeFraction: 0.7
            )
        }
        area = nameBand
        return sheet.finished()
    }

    static let categoryLabel = LabelTemplate(
        id: "library.category",
        name: "Library category",
        summary: "A genre or topic with a picture, for sorting a classroom library.",
        category: .booksAndLibrary,
        tags: ["genre", "category", "topic", "library", "sorting", "picture"],
        fields: [
            TemplateField(id: "title", label: "Category", placeholder: "Adventure"),
            Fields.icon,
            Fields.style([.rounded, .bold, .plain]),
        ],
        preferredSize: LabelSize(width: 50, height: 30),
        minimumSize: LabelSize(width: 25, height: 16)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Library category")
        sheet.border(style: context.borderStyle)
        var area = sheet.rest().inset(by: 1.2)

        if let icon = context.iconIdentifier() {
            let side = min(area.height * 0.8, area.width * 0.26)
            sheet.symbol(
                icon, in: LabelRect(x: area.x, y: area.midY - side / 2, width: side, height: side)
            )
            area = LabelRect(
                x: area.x + side + 1.4, y: area.y,
                width: area.width - side - 1.4, height: area.height
            )
        }
        sheet.text(
            context.valueOrMarker("title"), in: area, bold: true, uppercase: true, alignment: .leading
        )
        return sheet.finished()
    }

    static let bookBox = LabelTemplate(
        id: "library.bookBox",
        name: "Book box",
        summary: "A box label with a title, a level band and a count of what is inside.",
        category: .booksAndLibrary,
        tags: ["box", "book", "level", "count", "library"],
        fields: [
            TemplateField(id: "title", label: "Box", placeholder: "Non-fiction: Space"),
            Fields.subtitle(id: "level", label: "Level", placeholder: "Band 7"),
            Fields.subtitle(id: "count", label: "How many books", placeholder: "12 books"),
        ],
        preferredSize: LabelSize(width: 60, height: 35),
        minimumSize: LabelSize(width: 35, height: 20)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Book box")
        sheet.border(style: .plain)

        let title = sheet.takeFraction(0.46)
        sheet.text(context.valueOrMarker("title"), in: title.inset(by: 0.8), bold: true)
        sheet.rule(in: sheet.take(0.8))

        let footer = sheet.rest().inset(by: 0.8)
        let half = footer.width / 2
        sheet.text(
            context.value("level", default: ""),
            in: LabelRect(x: footer.x, y: footer.y, width: half, height: footer.height),
            alignment: .leading, sizeFraction: 0.55
        )
        sheet.text(
            context.value("count", default: ""),
            in: LabelRect(x: footer.x + half, y: footer.y, width: half, height: footer.height),
            alignment: .trailing, sizeFraction: 0.55
        )
        return sheet.finished()
    }

    static let duePocket = LabelTemplate(
        id: "library.duePocket",
        name: "Borrowed by",
        summary: "Ruled lines for a name and a return date, for a book pocket.",
        category: .booksAndLibrary,
        tags: ["borrow", "loan", "due", "pocket", "date", "library"],
        fields: [
            TemplateField(
                id: "heading", label: "Heading", placeholder: "BORROWED BY",
                defaultValue: "BORROWED BY", isRequired: false
            ),
            TemplateField(
                id: "lines", label: "Lines", placeholder: "3", defaultValue: "3",
                kind: .number, isRequired: false
            ),
        ],
        preferredSize: LabelSize(width: 50, height: 40),
        minimumSize: LabelSize(width: 30, height: 22),
        supportsBatch: false
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Borrowed by")
        sheet.border(style: .hairline)

        let heading = sheet.take(sheet.area.height * 0.2)
        sheet.text(
            context.value("heading", default: "BORROWED BY"), in: heading.inset(by: 0.5),
            bold: true, uppercase: true, sizeFraction: 0.7
        )
        let lines = min(8, max(1, Int(context.value("lines", default: "3")) ?? 3))
        sheet.writingLines(count: lines, in: sheet.rest().inset(by: 1.0))
        return sheet.finished()
    }
}
