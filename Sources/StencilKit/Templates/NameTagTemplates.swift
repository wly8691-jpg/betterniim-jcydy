import Foundation
import LabelKit

/// Designs that put a person's name on something.
enum NameTagTemplates {
    static let all: [LabelTemplate] = [
        simple, withClass, helloMyNameIs, deskPlate, cubbyTag, visitorBadge,
        withPicture, bilingual, pronounTag,
    ]

    // MARK: -

    static let simple = LabelTemplate(
        id: "name.simple",
        name: "Name",
        summary: "One name, as large as the label allows.",
        category: .nameTags,
        tags: ["name", "tag", "student", "class list", "batch"],
        fields: [Fields.name(), Fields.style()],
        preferredSize: LabelSize(width: 50, height: 30),
        minimumSize: LabelSize(width: 20, height: 8)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Name")
        sheet.border(style: context.borderStyle)
        let area = sheet.rest().inset(by: 1.4)
        sheet.text(context.valueOrMarker("name"), in: area, bold: true)
        return sheet.finished()
    }

    static let withClass = LabelTemplate(
        id: "name.withClass",
        name: "Name and class",
        summary: "A name over a class or group, for a whole class set.",
        category: .nameTags,
        tags: ["name", "class", "group", "student", "batch"],
        fields: [
            Fields.name(),
            Fields.subtitle(id: "class", label: "Class", placeholder: "Class 4B"),
            Fields.style(),
        ],
        preferredSize: LabelSize(width: 50, height: 30)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Name and class")
        sheet.border(style: context.borderStyle)
        var area = sheet.rest().inset(by: 1.4)

        let nameBand = LabelRect(
            x: area.x, y: area.y, width: area.width, height: area.height * 0.62
        )
        let classBand = LabelRect(
            x: area.x, y: area.maxY - area.height * 0.30,
            width: area.width, height: area.height * 0.30
        )
        area = nameBand

        sheet.text(context.valueOrMarker("name"), in: nameBand, bold: true)
        sheet.text(
            context.valueOrMarker("class"),
            in: classBand,
            uppercase: true,
            sizeFraction: 0.62
        )
        return sheet.finished()
    }

    static let helloMyNameIs = LabelTemplate(
        id: "name.hello",
        name: "Hello, my name is",
        summary: "The classic badge: a reversed heading over a large name.",
        category: .nameTags,
        tags: ["hello", "badge", "name", "introduction", "first day", "batch"],
        fields: [
            Fields.name(),
            TemplateField(
                id: "greeting",
                label: "Heading",
                placeholder: "HELLO my name is",
                defaultValue: "HELLO my name is",
                isRequired: false
            ),
        ],
        preferredSize: LabelSize(width: 50, height: 30),
        minimumSize: LabelSize(width: 30, height: 15)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Hello my name is")

        let heading = sheet.take(sheet.area.height * 0.30)
        sheet.fill(heading)
        sheet.text(
            context.value("greeting", default: "HELLO my name is"),
            in: heading.inset(by: 0.4),
            bold: true,
            uppercase: true,
            inverted: true,
            sizeFraction: 0.66
        )

        sheet.gap(0.8)
        let name = sheet.rest()
        sheet.text(context.valueOrMarker("name"), in: name, bold: true)
        return sheet.finished()
    }

    static let deskPlate = LabelTemplate(
        id: "name.deskPlate",
        name: "Desk name plate",
        summary: "A wide plate for the front of a desk, with a rule under the name.",
        category: .nameTags,
        tags: ["desk", "plate", "name", "seat", "table", "batch"],
        fields: [
            Fields.name(),
            Fields.subtitle(id: "note", label: "Under the name", placeholder: "Room 12"),
        ],
        preferredSize: LabelSize(width: 70, height: 20),
        minimumSize: LabelSize(width: 40, height: 10)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Desk plate")
        var area = sheet.rest()

        let note = context.values["note"] ?? ""
        let nameHeight = note.isEmpty ? area.height : area.height * 0.66
        let nameBand = LabelRect(x: area.x, y: area.y, width: area.width, height: nameHeight)
        sheet.text(
            context.valueOrMarker("name"),
            in: nameBand,
            bold: true,
            uppercase: true,
            sizeFraction: 0.72
        )

        if !note.isEmpty {
            let ruleBand = LabelRect(
                x: area.x + area.width * 0.2, y: nameBand.maxY,
                width: area.width * 0.6, height: 0.6
            )
            sheet.rule(in: ruleBand, weight: 0.3)
            let noteBand = LabelRect(
                x: area.x, y: ruleBand.maxY, width: area.width, height: area.maxY - ruleBand.maxY
            )
            sheet.text(note, in: noteBand, sizeFraction: 0.7)
        }
        area = nameBand
        return sheet.finished()
    }

    static let cubbyTag = LabelTemplate(
        id: "name.cubby",
        name: "Cubby or locker tag",
        summary: "A picture beside a name, so pre-readers can find their own.",
        category: .nameTags,
        tags: ["cubby", "locker", "peg", "coat", "tray", "picture", "early years", "batch"],
        fields: [
            Fields.name(),
            Fields.icon,
            Fields.style([.rounded, .plain, .bold, .none]),
        ],
        preferredSize: LabelSize(width: 50, height: 25),
        minimumSize: LabelSize(width: 30, height: 12)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Cubby tag")
        sheet.border(style: context.borderStyle)
        var area = sheet.rest().inset(by: 1.0)

        if let icon = context.iconIdentifier() {
            let side = min(area.height, area.width * 0.28)
            let iconFrame = LabelRect(
                x: area.x, y: area.midY - side / 2, width: side, height: side
            )
            sheet.symbol(icon, in: iconFrame)
            area = LabelRect(
                x: iconFrame.maxX + 1.2,
                y: area.y,
                width: area.maxX - iconFrame.maxX - 1.2,
                height: area.height
            )
        }

        sheet.text(context.valueOrMarker("name"), in: area, bold: true, alignment: .leading)
        return sheet.finished()
    }

    static let visitorBadge = LabelTemplate(
        id: "name.visitor",
        name: "Visitor badge",
        summary: "Name, role and date, with a reversed VISITOR banner.",
        category: .nameTags,
        tags: ["visitor", "badge", "safeguarding", "office", "reception", "batch"],
        fields: [
            Fields.name(placeholder: "Jamie Reid"),
            Fields.subtitle(id: "role", label: "Role or organisation", placeholder: "Parent helper"),
            TemplateField(
                id: "banner", label: "Banner", placeholder: "VISITOR",
                defaultValue: "VISITOR", isRequired: false
            ),
        ],
        preferredSize: LabelSize(width: 50, height: 30),
        minimumSize: LabelSize(width: 35, height: 20)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Visitor badge")
        sheet.border(style: .plain)

        let banner = sheet.take(sheet.area.height * 0.26)
        sheet.fill(banner)
        sheet.text(
            context.value("banner", default: "VISITOR"),
            in: banner.inset(by: 0.3),
            bold: true, uppercase: true, inverted: true, sizeFraction: 0.7
        )

        sheet.gap(0.6)
        let name = sheet.takeFraction(0.55)
        sheet.text(context.valueOrMarker("name"), in: name, bold: true)

        let role = sheet.rest()
        sheet.text(context.value("role", default: "{{role}}"), in: role, sizeFraction: 0.66)
        return sheet.finished()
    }

    static let withPicture = LabelTemplate(
        id: "name.pictureBox",
        name: "Name with photo box",
        summary: "A framed square for a photo or sticker, with the name beneath.",
        category: .nameTags,
        tags: ["photo", "picture", "sticker", "name", "badge", "batch"],
        fields: [Fields.name(), Fields.style([.rounded, .plain, .none])],
        preferredSize: LabelSize(width: 40, height: 50),
        minimumSize: LabelSize(width: 25, height: 30)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Name with photo box")
        sheet.border(style: context.borderStyle)
        var area = sheet.rest().inset(by: 1.2)

        let boxSide = min(area.width, area.height * 0.62)
        let box = LabelRect(
            x: area.midX - boxSide / 2, y: area.y, width: boxSide, height: boxSide
        )
        sheet.add(
            .shape(ShapeContent(kind: .rectangle, fill: .none, stroke: StrokeStyle(width: 0.35))),
            in: box
        )
        area = LabelRect(
            x: area.x, y: box.maxY + 1.0, width: area.width, height: area.maxY - box.maxY - 1.0
        )
        sheet.text(context.valueOrMarker("name"), in: area, bold: true)
        return sheet.finished()
    }

    static let bilingual = LabelTemplate(
        id: "name.bilingual",
        name: "Name in two scripts",
        summary: "A name given twice, for a classroom where a child's name is written two ways.",
        category: .nameTags,
        tags: ["bilingual", "name", "eal", "script", "inclusion", "batch"],
        fields: [
            Fields.name(label: "First form", placeholder: "Amira"),
            TemplateField(id: "second", label: "Second form", placeholder: "أميرة"),
        ],
        preferredSize: LabelSize(width: 50, height: 30),
        minimumSize: LabelSize(width: 30, height: 16)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Bilingual name")
        sheet.border(style: .hairline)
        var area = sheet.rest().inset(by: 1.2)

        let top = LabelRect(x: area.x, y: area.y, width: area.width, height: area.height * 0.48)
        let bottom = LabelRect(
            x: area.x, y: area.maxY - area.height * 0.44,
            width: area.width, height: area.height * 0.44
        )
        area = top

        sheet.text(context.valueOrMarker("name"), in: top, bold: true)
        sheet.rule(
            in: LabelRect(x: top.x + top.width * 0.25, y: top.maxY, width: top.width * 0.5, height: 0.6),
            weight: 0.25
        )
        sheet.text(context.valueOrMarker("second"), in: bottom, sizeFraction: 0.8)
        return sheet.finished()
    }

    static let pronounTag = LabelTemplate(
        id: "name.pronouns",
        name: "Name with pronouns",
        summary: "A name over the pronouns someone goes by.",
        category: .nameTags,
        tags: ["pronouns", "name", "badge", "inclusion", "batch"],
        fields: [
            Fields.name(),
            TemplateField(
                id: "pronouns",
                label: "Pronouns",
                placeholder: "they / them",
                defaultValue: "they / them"
            ),
        ],
        preferredSize: LabelSize(width: 50, height: 25),
        minimumSize: LabelSize(width: 30, height: 14)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Name with pronouns")
        sheet.border(style: .rounded)
        var area = sheet.rest().inset(by: 1.2)

        let nameBand = LabelRect(x: area.x, y: area.y, width: area.width, height: area.height * 0.62)
        let pronounBand = LabelRect(
            x: area.x, y: nameBand.maxY, width: area.width, height: area.maxY - nameBand.maxY
        )
        area = nameBand

        sheet.text(context.valueOrMarker("name"), in: nameBand, bold: true)
        sheet.text(
            context.value("pronouns", default: "they / them"),
            in: pronounBand,
            italic: true,
            sizeFraction: 0.72
        )
        return sheet.finished()
    }
}
