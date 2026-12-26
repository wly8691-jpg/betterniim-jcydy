import Foundation
import LabelKit

/// Designs for the walls, tables and routines of a classroom.
enum ClassroomTemplates {
    static let all: [LabelTemplate] = [
        tableNumber, jobChart, wordWall, learningObjective, stationSign,
        seatNumber, taskCard, vocabularyCard, groupRoster, dateStamp,
    ]

    static let tableNumber = LabelTemplate(
        id: "class.tableNumber",
        name: "Table number",
        summary: "A single large number or letter, readable across the room.",
        category: .classroomLabels,
        tags: ["table", "group", "number", "seating", "batch"],
        fields: [
            TemplateField(id: "number", label: "Number or letter", placeholder: "3", defaultValue: "3"),
            Fields.subtitle(id: "caption", label: "Caption", placeholder: "Table"),
            Fields.style([.bold, .rounded, .plain, .none]),
        ],
        preferredSize: LabelSize(width: 40, height: 40),
        minimumSize: LabelSize(width: 15, height: 15)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Table number")
        sheet.border(style: context.borderStyle)
        var area = sheet.rest().inset(by: 1.2)

        let caption = context.values["caption"] ?? ""
        if !caption.isEmpty {
            let band = LabelRect(x: area.x, y: area.y, width: area.width, height: area.height * 0.22)
            sheet.text(caption, in: band, uppercase: true, sizeFraction: 0.75)
            area = LabelRect(
                x: area.x, y: band.maxY, width: area.width, height: area.maxY - band.maxY
            )
        }
        sheet.text(
            context.valueOrMarker("number"), in: area, bold: true, sizeFraction: 0.95
        )
        return sheet.finished()
    }

    static let jobChart = LabelTemplate(
        id: "class.jobChart",
        name: "Classroom job",
        summary: "A job title with a picture and a space for whoever is doing it.",
        category: .classroomLabels,
        tags: ["job", "helper", "monitor", "responsibility", "chart", "batch"],
        fields: [
            TemplateField(id: "job", label: "Job", placeholder: "Line leader", defaultValue: "Line leader"),
            Fields.subtitle(id: "name", label: "Who", placeholder: "Amira"),
            Fields.icon,
        ],
        preferredSize: LabelSize(width: 50, height: 25),
        minimumSize: LabelSize(width: 30, height: 14)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Classroom job")
        sheet.border(style: .rounded)
        var area = sheet.rest().inset(by: 1.0)

        if let icon = context.iconIdentifier() {
            let side = min(area.height * 0.8, area.width * 0.24)
            sheet.symbol(
                icon,
                in: LabelRect(x: area.x, y: area.midY - side / 2, width: side, height: side)
            )
            area = LabelRect(
                x: area.x + side + 1.2, y: area.y,
                width: area.width - side - 1.2, height: area.height
            )
        }

        let jobBand = LabelRect(x: area.x, y: area.y, width: area.width, height: area.height * 0.58)
        sheet.text(
            context.valueOrMarker("job"), in: jobBand,
            bold: true, alignment: .leading
        )
        let nameBand = LabelRect(
            x: area.x, y: jobBand.maxY, width: area.width, height: area.maxY - jobBand.maxY
        )
        let name = context.values["name"] ?? ""
        if name.isEmpty {
            sheet.writingLines(count: 1, in: nameBand)
        } else {
            sheet.text(name, in: nameBand, alignment: .leading, sizeFraction: 0.7)
        }
        return sheet.finished()
    }

    static let wordWall = LabelTemplate(
        id: "class.wordWall",
        name: "Word wall card",
        summary: "A word in large type with its meaning underneath.",
        category: .classroomLabels,
        tags: ["word", "vocabulary", "wall", "spelling", "literacy", "batch"],
        fields: [
            TemplateField(id: "word", label: "Word", placeholder: "photosynthesis"),
            Fields.subtitle(id: "meaning", label: "Meaning", placeholder: "how plants make food"),
        ],
        preferredSize: LabelSize(width: 60, height: 30),
        minimumSize: LabelSize(width: 30, height: 15)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Word wall card")
        sheet.border(style: .hairline)
        var area = sheet.rest().inset(by: 1.2)

        let meaning = context.values["meaning"] ?? ""
        let wordHeight = meaning.isEmpty ? area.height : area.height * 0.58
        let wordBand = LabelRect(x: area.x, y: area.y, width: area.width, height: wordHeight)
        sheet.text(context.valueOrMarker("word"), in: wordBand, bold: true)

        if !meaning.isEmpty {
            let rule = LabelRect(x: area.x, y: wordBand.maxY, width: area.width, height: 0.6)
            sheet.rule(in: rule, weight: 0.25)
            let band = LabelRect(
                x: area.x, y: rule.maxY, width: area.width, height: area.maxY - rule.maxY
            )
            sheet.text(meaning, in: band, italic: true, sizeFraction: 0.62)
        }
        area = wordBand
        return sheet.finished()
    }

    static let learningObjective = LabelTemplate(
        id: "class.objective",
        name: "Learning objective",
        summary: "A sticker for the top of a page: today's objective, with a self-assessment row.",
        category: .classroomLabels,
        tags: ["objective", "learning", "marking", "book", "assessment", "wall"],
        fields: [
            TemplateField(
                id: "objective", label: "Objective",
                placeholder: "I can add two-digit numbers"
            ),
            TemplateField(
                id: "date", label: "Date", placeholder: "{{date}}",
                defaultValue: "{{date}}", isRequired: false
            ),
        ],
        preferredSize: LabelSize(width: 70, height: 25),
        minimumSize: LabelSize(width: 40, height: 15)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Learning objective")

        // `rest()` consumes the whole area; bands must be taken from `area`.
        let dateBand = sheet.take(sheet.area.height * 0.2)
        sheet.text(
            context.value("date", default: "{{date}}"),
            in: dateBand, alignment: .trailing, sizeFraction: 0.7
        )

        let objective = sheet.takeFraction(0.62)
        sheet.text(
            context.valueOrMarker("objective"), in: objective,
            bold: true, alignment: .leading
        )

        let assessment = sheet.rest()
        // Three boxes for a child to tick how they found it.
        sheet.checkboxes(
            count: 3,
            in: LabelRect(
                x: assessment.maxX - assessment.height * 3.6,
                y: assessment.y,
                width: assessment.height * 3.4,
                height: assessment.height
            ),
            rounded: true
        )
        return sheet.finished()
    }

    static let stationSign = LabelTemplate(
        id: "class.station",
        name: "Station sign",
        summary: "A learning-centre sign: a picture, a title and how many can work there.",
        category: .classroomLabels,
        tags: ["station", "centre", "center", "area", "rotation", "capacity"],
        fields: [
            TemplateField(id: "title", label: "Station", placeholder: "Reading corner"),
            Fields.subtitle(id: "capacity", label: "How many", placeholder: "4 children"),
            Fields.icon,
        ],
        preferredSize: LabelSize(width: 60, height: 40),
        minimumSize: LabelSize(width: 30, height: 20)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Station sign")
        sheet.border(style: .rounded)
        var area = sheet.rest().inset(by: 1.2)

        if let icon = context.iconIdentifier() {
            let side = min(area.height * 0.42, area.width * 0.4)
            sheet.symbol(
                icon,
                in: LabelRect(x: area.midX - side / 2, y: area.y, width: side, height: side)
            )
            area = LabelRect(
                x: area.x, y: area.y + side + 1.0,
                width: area.width, height: area.height - side - 1.0
            )
        }

        let capacity = context.values["capacity"] ?? ""
        let titleHeight = capacity.isEmpty ? area.height : area.height * 0.62
        let titleBand = LabelRect(x: area.x, y: area.y, width: area.width, height: titleHeight)
        sheet.text(context.valueOrMarker("title"), in: titleBand, bold: true)

        if !capacity.isEmpty {
            sheet.text(
                capacity,
                in: LabelRect(
                    x: area.x, y: titleBand.maxY,
                    width: area.width, height: area.maxY - titleBand.maxY
                ),
                sizeFraction: 0.7
            )
        }
        return sheet.finished()
    }

    static let seatNumber = LabelTemplate(
        id: "class.seatNumber",
        name: "Seat or peg number",
        summary: "A number with a name beneath, for numbered seats, pegs and trays.",
        category: .classroomLabels,
        tags: ["seat", "peg", "tray", "number", "register", "batch"],
        fields: [
            TemplateField(id: "number", label: "Number", placeholder: "{{#}}", defaultValue: "{{#}}"),
            Fields.name(),
        ],
        preferredSize: LabelSize(width: 40, height: 20),
        minimumSize: LabelSize(width: 20, height: 10)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Seat number")
        sheet.border(style: .plain)
        var area = sheet.rest().inset(by: 0.8)

        let numberWidth = area.width * 0.32
        let numberFrame = LabelRect(
            x: area.x, y: area.y, width: numberWidth, height: area.height
        )
        sheet.fill(numberFrame)
        sheet.text(
            context.value("number", default: "{{#}}"), in: numberFrame,
            bold: true, inverted: true, sizeFraction: 0.7
        )

        area = LabelRect(
            x: numberFrame.maxX + 1.0, y: area.y,
            width: area.maxX - numberFrame.maxX - 1.0, height: area.height
        )
        sheet.text(context.valueOrMarker("name"), in: area, bold: true, alignment: .leading)
        return sheet.finished()
    }

    static let taskCard = LabelTemplate(
        id: "class.taskCard",
        name: "Task card",
        summary: "A numbered instruction with a box to tick when it is done.",
        category: .classroomLabels,
        tags: ["task", "instruction", "checklist", "steps", "independent", "batch"],
        fields: [
            TemplateField(id: "step", label: "Step", placeholder: "{{#}}", defaultValue: "{{#}}"),
            TemplateField(id: "task", label: "What to do", placeholder: "Read pages 4 to 9"),
        ],
        preferredSize: LabelSize(width: 60, height: 20),
        minimumSize: LabelSize(width: 35, height: 10)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Task card")
        sheet.border(style: .rounded)
        var area = sheet.rest().inset(by: 1.0)

        let stepWidth = area.height * 0.9
        sheet.add(
            .shape(ShapeContent(kind: .ellipse, fill: .solid, stroke: .none)),
            in: LabelRect(x: area.x, y: area.midY - stepWidth / 2, width: stepWidth, height: stepWidth)
        )
        sheet.text(
            context.value("step", default: "{{#}}"),
            in: LabelRect(x: area.x, y: area.midY - stepWidth / 2, width: stepWidth, height: stepWidth),
            bold: true, inverted: true, sizeFraction: 0.6
        )

        let tickSide = area.height * 0.7
        let tick = LabelRect(
            x: area.maxX - tickSide, y: area.midY - tickSide / 2,
            width: tickSide, height: tickSide
        )
        sheet.checkboxes(count: 1, in: tick, rounded: true)

        area = LabelRect(
            x: area.x + stepWidth + 1.4, y: area.y,
            width: tick.x - area.x - stepWidth - 2.4, height: area.height
        )
        sheet.text(context.valueOrMarker("task"), in: area, alignment: .leading, sizeFraction: 0.5)
        return sheet.finished()
    }

    static let vocabularyCard = LabelTemplate(
        id: "class.vocabulary",
        name: "Vocabulary in two languages",
        summary: "A word and its translation, for a bilingual classroom or a language lesson.",
        category: .classroomLabels,
        tags: ["vocabulary", "language", "translation", "eal", "mfl", "batch"],
        fields: [
            TemplateField(id: "word", label: "Word", placeholder: "the window"),
            TemplateField(id: "translation", label: "Translation", placeholder: "la fenêtre"),
        ],
        preferredSize: LabelSize(width: 50, height: 25),
        minimumSize: LabelSize(width: 30, height: 14)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Vocabulary card")
        sheet.border(style: .hairline)
        var area = sheet.rest().inset(by: 1.0)

        let top = LabelRect(x: area.x, y: area.y, width: area.width, height: area.height * 0.46)
        let bottom = LabelRect(
            x: area.x, y: area.maxY - area.height * 0.46,
            width: area.width, height: area.height * 0.46
        )
        sheet.text(context.valueOrMarker("word"), in: top, bold: true)
        sheet.rule(
            in: LabelRect(x: area.x + area.width * 0.2, y: area.midY - 0.3, width: area.width * 0.6, height: 0.6),
            weight: 0.25
        )
        sheet.text(context.valueOrMarker("translation"), in: bottom, italic: true)
        area = top
        return sheet.finished()
    }

    static let groupRoster = LabelTemplate(
        id: "class.groupRoster",
        name: "Group roster",
        summary: "A group name over ruled lines for the members' names.",
        category: .classroomLabels,
        tags: ["group", "team", "roster", "members", "table"],
        fields: [
            TemplateField(id: "group", label: "Group", placeholder: "Red group"),
            TemplateField(
                id: "lines", label: "Lines", placeholder: "4", defaultValue: "4",
                kind: .number, isRequired: false
            ),
        ],
        preferredSize: LabelSize(width: 50, height: 40),
        minimumSize: LabelSize(width: 30, height: 25)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Group roster")
        sheet.border(style: .plain)

        let heading = sheet.take(sheet.area.height * 0.24)
        sheet.fill(heading)
        sheet.text(
            context.valueOrMarker("group"), in: heading.inset(by: 0.4),
            bold: true, uppercase: true, inverted: true, sizeFraction: 0.7
        )

        let lines = min(8, max(1, Int(context.value("lines", default: "4")) ?? 4))
        sheet.writingLines(count: lines, in: sheet.rest().inset(by: 1.2))
        return sheet.finished()
    }

    static let dateStamp = LabelTemplate(
        id: "class.dateStamp",
        name: "Date stamp",
        summary: "Today's date, for the corner of a page or a piece of work.",
        category: .classroomLabels,
        tags: ["date", "marking", "book", "stamp", "work"],
        fields: [
            TemplateField(
                id: "date", label: "Date", placeholder: "{{date}}",
                defaultValue: "{{date}}"
            ),
            Fields.subtitle(id: "note", label: "Note", placeholder: "Marked"),
        ],
        preferredSize: LabelSize(width: 40, height: 12),
        minimumSize: LabelSize(width: 20, height: 6)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Date stamp")
        var area = sheet.rest()
        let note = context.values["note"] ?? ""

        if note.isEmpty {
            sheet.text(context.value("date", default: "{{date}}"), in: area, bold: true)
        } else {
            let noteBand = LabelRect(
                x: area.x, y: area.y, width: area.width, height: area.height * 0.42
            )
            sheet.text(note, in: noteBand, uppercase: true, sizeFraction: 0.8)
            sheet.text(
                context.value("date", default: "{{date}}"),
                in: LabelRect(
                    x: area.x, y: noteBand.maxY,
                    width: area.width, height: area.maxY - noteBand.maxY
                ),
                bold: true
            )
            area = noteBand
        }
        return sheet.finished()
    }
}
