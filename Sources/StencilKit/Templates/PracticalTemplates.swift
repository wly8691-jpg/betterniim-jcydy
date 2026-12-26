import Foundation
import LabelKit

/// Filing, cables, keys and asset tracking.
enum OrganisationTemplates {
    static let all: [LabelTemplate] = [
        folderTab, filingBox, cableFlag, keyTag, assetTag, subjectColour,
    ]

    static let folderTab = LabelTemplate(
        id: "org.folderTab",
        name: "Folder tab",
        summary: "A short label for a hanging-file tab or a ring-binder spine.",
        category: .organisation,
        tags: ["folder", "file", "tab", "binder", "spine", "batch"],
        fields: [
            TemplateField(id: "title", label: "Title", placeholder: "Assessments"),
            Fields.subtitle(id: "code", label: "Code", placeholder: "A-1"),
        ],
        preferredSize: LabelSize(width: 50, height: 12),
        minimumSize: LabelSize(width: 20, height: 5)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Folder tab", margin: 0.6)
        var area = sheet.rest()
        let code = context.values["code"] ?? ""
        if !code.isEmpty {
            let width = area.width * 0.2
            sheet.text(
                code,
                in: LabelRect(x: area.x, y: area.y, width: width, height: area.height),
                bold: true, alignment: .leading, sizeFraction: 0.7, wraps: false
            )
            // A gap, or the code runs straight into the title.
            area = LabelRect(
                x: area.x + width + area.height * 0.25, y: area.y,
                width: area.width - width - area.height * 0.25, height: area.height
            )
        }
        sheet.text(
            context.valueOrMarker("title"), in: area,
            bold: true, uppercase: true, alignment: .leading, wraps: false
        )
        return sheet.finished()
    }

    static let filingBox = LabelTemplate(
        id: "org.filingBox",
        name: "Archive box",
        summary: "Contents, a year and a destroy-after date, for a records box.",
        category: .organisation,
        tags: ["archive", "box", "records", "retention", "storage", "admin"],
        fields: [
            TemplateField(id: "title", label: "Contents", placeholder: "Year 6 SATs papers"),
            Fields.subtitle(id: "year", label: "Year", placeholder: "2025/26"),
            Fields.subtitle(id: "destroy", label: "Destroy after", placeholder: "Aug 2032"),
        ],
        preferredSize: LabelSize(width: 70, height: 40),
        minimumSize: LabelSize(width: 40, height: 22)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Archive box")
        sheet.border(style: .plain)

        let title = sheet.takeFraction(0.44)
        sheet.text(context.valueOrMarker("title"), in: title.inset(by: 1.0), bold: true)
        sheet.rule(in: sheet.take(0.8))

        let footer = sheet.rest().inset(by: 1.0)
        let half = footer.width / 2
        sheet.text(
            context.value("year", default: ""),
            in: LabelRect(x: footer.x, y: footer.y, width: half, height: footer.height),
            alignment: .leading, sizeFraction: 0.5
        )
        let destroy = context.values["destroy"] ?? ""
        sheet.text(
            destroy.isEmpty ? "" : "Destroy after \(destroy)",
            in: LabelRect(x: footer.x + half, y: footer.y, width: half, height: footer.height),
            alignment: .trailing, sizeFraction: 0.5
        )
        return sheet.finished()
    }

    static let cableFlag = LabelTemplate(
        id: "org.cableFlag",
        name: "Cable flag",
        summary: "The same text twice, so it reads either way when wrapped round a cable.",
        category: .organisation,
        tags: ["cable", "wire", "flag", "wrap", "network", "it", "batch"],
        fields: [
            TemplateField(id: "title", label: "Label", placeholder: "PROJECTOR"),
        ],
        preferredSize: LabelSize(width: 40, height: 12),
        minimumSize: LabelSize(width: 20, height: 6)
    ) { context in
        // A cable flag is folded round the cable, so the same text has to appear
        // on both halves — one of them upside down — for it to be readable
        // whichever way the flag ends up facing.
        var sheet = TemplateSheet(size: context.size, name: "Cable flag", margin: 0.5)
        let area = sheet.rest()
        let half = area.height / 2
        let text = context.valueOrMarker("title")

        sheet.text(
            text,
            in: LabelRect(x: area.x, y: area.y, width: area.width, height: half),
            bold: true, uppercase: true, sizeFraction: 0.72, wraps: false, rotation: 180
        )
        sheet.text(
            text,
            in: LabelRect(x: area.x, y: area.y + half, width: area.width, height: half),
            bold: true, uppercase: true, sizeFraction: 0.72, wraps: false
        )
        return sheet.finished()
    }

    static let keyTag = LabelTemplate(
        id: "org.keyTag",
        name: "Key tag",
        summary: "What the key opens, and a number to match a board hook.",
        category: .organisation,
        tags: ["key", "tag", "room", "cupboard", "site", "batch"],
        fields: [
            TemplateField(id: "title", label: "Opens", placeholder: "Room 12 store"),
            Fields.subtitle(id: "number", label: "Hook number", placeholder: "K-07"),
        ],
        preferredSize: LabelSize(width: 40, height: 20),
        minimumSize: LabelSize(width: 20, height: 10)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Key tag")
        sheet.border(style: .rounded)
        var area = sheet.rest().inset(by: 0.8)

        let number = context.values["number"] ?? ""
        if !number.isEmpty {
            let band = LabelRect(
                x: area.x, y: area.y, width: area.width, height: area.height * 0.34
            )
            sheet.text(number, in: band, bold: true, uppercase: true, sizeFraction: 0.8)
            area = LabelRect(
                x: area.x, y: band.maxY, width: area.width, height: area.maxY - band.maxY
            )
        }
        sheet.text(context.valueOrMarker("title"), in: area, sizeFraction: 0.6)
        return sheet.finished()
    }

    static let assetTag = LabelTemplate(
        id: "org.assetTag",
        name: "Asset tag",
        summary: "A scannable asset number with the owner beneath it.",
        category: .organisation,
        tags: ["asset", "inventory", "barcode", "equipment", "audit", "it", "batch"],
        fields: [
            TemplateField(id: "code", label: "Asset number", placeholder: "BN-000142"),
            Fields.subtitle(id: "owner", label: "Belongs to", placeholder: "Class 4B"),
        ],
        preferredSize: LabelSize(width: 50, height: 25),
        minimumSize: LabelSize(width: 30, height: 14)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Asset tag")
        sheet.border(style: .hairline)
        var area = sheet.rest().inset(by: 0.8)

        let owner = context.values["owner"] ?? ""
        let codeHeight = owner.isEmpty ? area.height : area.height * 0.72
        sheet.barcode(
            context.valueOrMarker("code"),
            in: LabelRect(x: area.x, y: area.y, width: area.width, height: codeHeight),
            symbology: .code128
        )
        if !owner.isEmpty {
            sheet.text(
                owner,
                in: LabelRect(
                    x: area.x, y: area.y + codeHeight,
                    width: area.width, height: area.height - codeHeight
                ),
                sizeFraction: 0.8
            )
        }
        area = LabelRect(x: area.x, y: area.y, width: area.width, height: codeHeight)
        return sheet.finished()
    }

    static let subjectColour = LabelTemplate(
        id: "org.subject",
        name: "Subject label",
        summary: "A reversed subject name, for colour-coding books and folders.",
        category: .organisation,
        tags: ["subject", "book", "folder", "coding", "reversed", "batch"],
        fields: [
            TemplateField(id: "subject", label: "Subject", placeholder: "MATHS"),
            Fields.subtitle(id: "detail", label: "Detail", placeholder: "Class 4B"),
        ],
        preferredSize: LabelSize(width: 50, height: 20),
        minimumSize: LabelSize(width: 25, height: 10)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Subject label", margin: 0)
        let area = sheet.rest()
        sheet.fill(area)

        let detail = context.values["detail"] ?? ""
        let subjectHeight = detail.isEmpty ? area.height : area.height * 0.66
        sheet.text(
            context.valueOrMarker("subject"),
            in: LabelRect(x: area.x + 1, y: area.y, width: area.width - 2, height: subjectHeight),
            bold: true, uppercase: true, inverted: true, wraps: false
        )
        if !detail.isEmpty {
            sheet.text(
                detail,
                in: LabelRect(
                    x: area.x + 1, y: area.y + subjectHeight,
                    width: area.width - 2, height: area.height - subjectHeight
                ),
                inverted: true, sizeFraction: 0.7
            )
        }
        return sheet.finished()
    }
}

/// Stickers and cards that recognise something a child has done.
enum RewardTemplates {
    static let all: [LabelTemplate] = [
        starSticker, wellDone, rewardToken, pointsCard, miniCertificate,
    ]

    static let starSticker = LabelTemplate(
        id: "reward.star",
        name: "Star sticker",
        summary: "A star with a short message inside it.",
        category: .rewards,
        tags: ["star", "sticker", "reward", "praise", "well done"],
        fields: [
            TemplateField(
                id: "message", label: "Message", placeholder: "SUPER",
                defaultValue: "SUPER"
            ),
        ],
        preferredSize: LabelSize(width: 25, height: 25),
        minimumSize: LabelSize(width: 12, height: 12)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Star sticker", margin: 0.5)
        let area = sheet.rest()
        let side = min(area.width, area.height)
        let star = LabelRect(
            x: area.midX - side / 2, y: area.midY - side / 2, width: side, height: side
        )
        sheet.add(
            .shape(ShapeContent(kind: .star, fill: .none, stroke: StrokeStyle(width: 0.5), pointCount: 5)),
            in: star
        )
        sheet.text(
            context.value("message", default: "SUPER"),
            in: star.inset(by: side * 0.3),
            bold: true, uppercase: true, sizeFraction: 0.9
        )
        return sheet.finished()
    }

    static let wellDone = LabelTemplate(
        id: "reward.wellDone",
        name: "Well done sticker",
        summary: "A praise message over what it was for.",
        category: .rewards,
        tags: ["praise", "well done", "sticker", "marking", "reward", "batch"],
        fields: [
            TemplateField(
                id: "headline", label: "Headline", placeholder: "WELL DONE!",
                defaultValue: "WELL DONE!"
            ),
            Fields.subtitle(id: "reason", label: "What for", placeholder: "for excellent effort"),
        ],
        preferredSize: LabelSize(width: 50, height: 25),
        minimumSize: LabelSize(width: 25, height: 12)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Well done sticker")
        sheet.border(style: .rounded)
        var area = sheet.rest().inset(by: 1.0)

        let reason = context.values["reason"] ?? ""
        let headHeight = reason.isEmpty ? area.height : area.height * 0.58
        sheet.text(
            context.value("headline", default: "WELL DONE!"),
            in: LabelRect(x: area.x, y: area.y, width: area.width, height: headHeight),
            bold: true, uppercase: true
        )
        if !reason.isEmpty {
            sheet.text(
                reason,
                in: LabelRect(
                    x: area.x, y: area.y + headHeight,
                    width: area.width, height: area.height - headHeight
                ),
                italic: true, sizeFraction: 0.7
            )
        }
        area = LabelRect(x: area.x, y: area.y, width: area.width, height: headHeight)
        return sheet.finished()
    }

    static let rewardToken = LabelTemplate(
        id: "reward.token",
        name: "Reward token",
        summary: "A small round token with a value, for a class economy.",
        category: .rewards,
        tags: ["token", "point", "economy", "currency", "reward", "batch"],
        fields: [
            TemplateField(id: "value", label: "Value", placeholder: "1"),
            Fields.subtitle(id: "caption", label: "Caption", placeholder: "POINT"),
        ],
        preferredSize: LabelSize(width: 20, height: 20),
        minimumSize: LabelSize(width: 10, height: 10)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Reward token", margin: 0.4)
        let area = sheet.rest()
        let side = min(area.width, area.height)
        let circle = LabelRect(
            x: area.midX - side / 2, y: area.midY - side / 2, width: side, height: side
        )
        sheet.add(
            .shape(ShapeContent(kind: .ellipse, fill: .none, stroke: StrokeStyle(width: 0.5))),
            in: circle
        )

        let caption = context.values["caption"] ?? ""
        let inner = circle.inset(by: side * 0.2)
        if caption.isEmpty {
            sheet.text(context.valueOrMarker("value"), in: inner, bold: true, sizeFraction: 0.95)
        } else {
            let valueBand = LabelRect(
                x: inner.x, y: inner.y, width: inner.width, height: inner.height * 0.64
            )
            sheet.text(context.valueOrMarker("value"), in: valueBand, bold: true, sizeFraction: 0.95)
            sheet.text(
                caption,
                in: LabelRect(
                    x: inner.x, y: valueBand.maxY,
                    width: inner.width, height: inner.maxY - valueBand.maxY
                ),
                uppercase: true, sizeFraction: 0.85
            )
        }
        return sheet.finished()
    }

    static let pointsCard = LabelTemplate(
        id: "reward.pointsCard",
        name: "Points card",
        summary: "A name with a row of boxes to stamp or tick.",
        category: .rewards,
        tags: ["points", "stamp", "card", "loyalty", "behaviour", "batch"],
        fields: [
            Fields.name(),
            TemplateField(
                id: "boxes", label: "How many boxes", placeholder: "10", defaultValue: "10",
                kind: .number, isRequired: false
            ),
        ],
        preferredSize: LabelSize(width: 70, height: 25),
        minimumSize: LabelSize(width: 40, height: 14)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Points card")
        sheet.border(style: .rounded)

        let nameBand = sheet.takeFraction(0.4)
        sheet.text(
            context.valueOrMarker("name"), in: nameBand.inset(by: 1.0),
            bold: true, alignment: .leading, wraps: false
        )
        let boxes = min(20, max(1, Int(context.value("boxes", default: "10")) ?? 10))
        sheet.checkboxes(count: boxes, in: sheet.rest().inset(by: 1.2), rounded: true)
        return sheet.finished()
    }

    static let miniCertificate = LabelTemplate(
        id: "reward.certificate",
        name: "Mini certificate",
        summary: "An award, who it is for and what it is for, in a ruled frame.",
        category: .rewards,
        tags: ["certificate", "award", "achievement", "star of the week", "batch"],
        fields: [
            TemplateField(
                id: "award", label: "Award", placeholder: "STAR OF THE WEEK",
                defaultValue: "STAR OF THE WEEK"
            ),
            Fields.name(),
            Fields.subtitle(id: "reason", label: "For", placeholder: "for kindness to others"),
        ],
        preferredSize: LabelSize(width: 70, height: 40),
        minimumSize: LabelSize(width: 40, height: 25)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Mini certificate")
        sheet.border(style: .plain)
        sheet.border(style: .hairline, inset: 1.0)

        let award = sheet.take(sheet.area.height * 0.24)
        sheet.text(
            context.value("award", default: "STAR OF THE WEEK"), in: award.inset(by: 1.4),
            bold: true, uppercase: true, sizeFraction: 0.72
        )
        let name = sheet.takeFraction(0.5)
        sheet.text(context.valueOrMarker("name"), in: name.inset(by: 1.4), bold: true)
        sheet.text(
            context.value("reason", default: ""), in: sheet.rest().inset(by: 1.4),
            italic: true, sizeFraction: 0.62
        )
        return sheet.finished()
    }
}

/// Warnings, allergies and emergency information.
enum SafetyTemplates {
    static let all: [LabelTemplate] = [
        allergyAlert, emergencyContact, firstAidKit, equipmentWarning, evacuation,
    ]

    static let allergyAlert = LabelTemplate(
        id: "safety.allergy",
        name: "Allergy alert",
        summary: "A reversed ALLERGY banner over the name and the allergen.",
        category: .safety,
        tags: ["allergy", "allergen", "medical", "alert", "epipen", "batch"],
        fields: [
            Fields.name(),
            TemplateField(id: "allergen", label: "Allergic to", placeholder: "PEANUTS"),
            Fields.subtitle(id: "action", label: "Action", placeholder: "EpiPen in office"),
        ],
        preferredSize: LabelSize(width: 60, height: 35),
        minimumSize: LabelSize(width: 35, height: 20)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Allergy alert")
        sheet.border(style: .bold)

        let banner = sheet.take(sheet.area.height * 0.26)
        sheet.fill(banner)
        sheet.text(
            "ALLERGY", in: banner.inset(by: 0.4),
            bold: true, uppercase: true, inverted: true, sizeFraction: 0.74
        )

        let name = sheet.takeFraction(0.36)
        sheet.text(context.valueOrMarker("name"), in: name.inset(by: 0.8), bold: true)

        let allergen = sheet.takeFraction(0.6)
        sheet.text(
            context.valueOrMarker("allergen"), in: allergen.inset(by: 0.8),
            bold: true, uppercase: true, sizeFraction: 0.85
        )
        sheet.text(
            context.value("action", default: ""), in: sheet.rest().inset(by: 0.8),
            sizeFraction: 0.8
        )
        return sheet.finished()
    }

    static let emergencyContact = LabelTemplate(
        id: "safety.emergencyContact",
        name: "Emergency contact",
        summary: "A name and a number, large enough to read in a hurry.",
        category: .safety,
        tags: ["emergency", "contact", "phone", "trip", "guardian", "batch"],
        fields: [
            Fields.name(label: "Child", placeholder: "Amira Okafor"),
            TemplateField(id: "contact", label: "Contact", placeholder: "07700 900123"),
            Fields.subtitle(id: "relation", label: "Who", placeholder: "Mum"),
        ],
        preferredSize: LabelSize(width: 60, height: 30),
        minimumSize: LabelSize(width: 35, height: 18)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Emergency contact")
        sheet.border(style: .plain)
        var area = sheet.rest().inset(by: 1.0)

        let nameBand = LabelRect(x: area.x, y: area.y, width: area.width, height: area.height * 0.34)
        sheet.text(context.valueOrMarker("name"), in: nameBand, bold: true, sizeFraction: 0.72)

        let numberBand = LabelRect(
            x: area.x, y: nameBand.maxY, width: area.width, height: area.height * 0.40
        )
        sheet.text(
            context.valueOrMarker("contact"), in: numberBand,
            bold: true, font: "jetbrains-mono", sizeFraction: 0.85, wraps: false
        )
        sheet.text(
            context.value("relation", default: ""),
            in: LabelRect(
                x: area.x, y: numberBand.maxY,
                width: area.width, height: area.maxY - numberBand.maxY
            ),
            sizeFraction: 0.75
        )
        area = nameBand
        return sheet.finished()
    }

    static let firstAidKit = LabelTemplate(
        id: "safety.firstAid",
        name: "First aid kit",
        summary: "A cross, a title and the date it was last checked.",
        category: .safety,
        tags: ["first aid", "medical", "kit", "check", "expiry", "audit"],
        fields: [
            TemplateField(
                id: "title", label: "Title", placeholder: "FIRST AID",
                defaultValue: "FIRST AID"
            ),
            Fields.subtitle(id: "checked", label: "Checked", placeholder: "{{date}}"),
            Fields.subtitle(id: "location", label: "Location", placeholder: "Room 12"),
        ],
        preferredSize: LabelSize(width: 60, height: 35),
        minimumSize: LabelSize(width: 30, height: 20)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "First aid kit")
        sheet.border(style: .bold)
        var area = sheet.rest().inset(by: 1.2)

        // A cross drawn from two filled bars, which reads at any size.
        let side = min(area.height * 0.5, area.width * 0.22)
        let cross = LabelRect(x: area.x, y: area.midY - side / 2, width: side, height: side)
        sheet.fill(
            LabelRect(
                x: cross.midX - side * 0.16, y: cross.y, width: side * 0.32, height: side
            )
        )
        sheet.fill(
            LabelRect(
                x: cross.x, y: cross.midY - side * 0.16, width: side, height: side * 0.32
            )
        )

        area = LabelRect(
            x: cross.maxX + 1.6, y: area.y,
            width: area.maxX - cross.maxX - 1.6, height: area.height
        )
        let titleBand = LabelRect(x: area.x, y: area.y, width: area.width, height: area.height * 0.5)
        sheet.text(
            context.value("title", default: "FIRST AID"), in: titleBand,
            bold: true, uppercase: true, alignment: .leading
        )

        let checked = context.values["checked"] ?? ""
        let location = context.values["location"] ?? ""
        let footer = LabelRect(
            x: area.x, y: titleBand.maxY, width: area.width, height: area.maxY - titleBand.maxY
        )
        let halfHeight = footer.height / 2
        sheet.text(
            location,
            in: LabelRect(x: footer.x, y: footer.y, width: footer.width, height: halfHeight),
            alignment: .leading, sizeFraction: 0.8
        )
        sheet.text(
            checked.isEmpty ? "" : "Checked \(checked)",
            in: LabelRect(
                x: footer.x, y: footer.y + halfHeight, width: footer.width, height: halfHeight
            ),
            alignment: .leading, sizeFraction: 0.8
        )
        return sheet.finished()
    }

    static let equipmentWarning = LabelTemplate(
        id: "safety.equipment",
        name: "Equipment warning",
        summary: "A triangle warning with the hazard and what to do about it.",
        category: .safety,
        tags: ["warning", "hazard", "equipment", "caution", "dt", "science"],
        fields: [
            TemplateField(id: "hazard", label: "Hazard", placeholder: "HOT SURFACE"),
            Fields.subtitle(id: "action", label: "Instruction", placeholder: "Wear gloves"),
        ],
        preferredSize: LabelSize(width: 60, height: 30),
        minimumSize: LabelSize(width: 30, height: 16)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Equipment warning")
        sheet.border(style: .bold)
        var area = sheet.rest().inset(by: 1.2)

        let side = min(area.height * 0.8, area.width * 0.24)
        let triangle = LabelRect(x: area.x, y: area.midY - side / 2, width: side, height: side)
        sheet.add(
            .shape(ShapeContent(kind: .triangle, fill: .none, stroke: StrokeStyle(width: 0.6))),
            in: triangle
        )
        sheet.text(
            "!", in: triangle.inset(by: side * 0.22), bold: true, sizeFraction: 0.7
        )

        area = LabelRect(
            x: triangle.maxX + 1.6, y: area.y,
            width: area.maxX - triangle.maxX - 1.6, height: area.height
        )
        let hazardBand = LabelRect(
            x: area.x, y: area.y, width: area.width, height: area.height * 0.58
        )
        sheet.text(
            context.valueOrMarker("hazard"), in: hazardBand,
            bold: true, uppercase: true, alignment: .leading
        )
        sheet.text(
            context.value("action", default: ""),
            in: LabelRect(
                x: area.x, y: hazardBand.maxY,
                width: area.width, height: area.maxY - hazardBand.maxY
            ),
            alignment: .leading, sizeFraction: 0.72
        )
        return sheet.finished()
    }

    static let evacuation = LabelTemplate(
        id: "safety.evacuation",
        name: "Evacuation point",
        summary: "A room and its assembly point, for the back of a classroom door.",
        category: .safety,
        tags: ["fire", "evacuation", "assembly", "exit", "drill", "batch"],
        fields: [
            TemplateField(id: "room", label: "Room", placeholder: "Room 12"),
            TemplateField(id: "point", label: "Assembly point", placeholder: "Playground B"),
        ],
        preferredSize: LabelSize(width: 70, height: 30),
        minimumSize: LabelSize(width: 40, height: 18)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Evacuation point")

        let banner = sheet.take(sheet.area.height * 0.3)
        sheet.fill(banner)
        sheet.text(
            "IN CASE OF FIRE", in: banner.inset(by: 0.4),
            bold: true, uppercase: true, inverted: true, sizeFraction: 0.7
        )

        let room = sheet.takeFraction(0.42)
        sheet.text(context.valueOrMarker("room"), in: room, bold: true, sizeFraction: 0.7)
        sheet.text(
            context.valueOrMarker("point"), in: sheet.rest(), bold: true, uppercase: true
        )
        return sheet.finished()
    }
}

/// Badges and cards for events and trips.
enum EventTemplates {
    static let all: [LabelTemplate] = [
        conferenceBadge, appointmentSlot, tripTag, teamLabel, placeCard,
    ]

    static let conferenceBadge = LabelTemplate(
        id: "event.badge",
        name: "Event badge",
        summary: "Name, organisation and a QR code, for a training day or open evening.",
        category: .events,
        tags: ["badge", "conference", "event", "inset", "qr", "batch"],
        fields: [
            Fields.name(placeholder: "Jamie Reid"),
            Fields.subtitle(id: "organisation", label: "Organisation", placeholder: "Oakfield Primary"),
            Fields.subtitle(id: "link", label: "QR link", placeholder: "https://example.org"),
        ],
        preferredSize: LabelSize(width: 70, height: 40),
        minimumSize: LabelSize(width: 40, height: 25)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Event badge")
        sheet.border(style: .plain)
        var area = sheet.rest().inset(by: 1.2)

        let link = context.values["link"] ?? ""
        if !link.isEmpty {
            let side = min(area.height, area.width * 0.3)
            sheet.qr(
                link,
                in: LabelRect(x: area.maxX - side, y: area.midY - side / 2, width: side, height: side)
            )
            area = LabelRect(
                x: area.x, y: area.y, width: area.width - side - 1.4, height: area.height
            )
        }

        let nameBand = LabelRect(x: area.x, y: area.y, width: area.width, height: area.height * 0.6)
        sheet.text(
            context.valueOrMarker("name"), in: nameBand, bold: true, alignment: .leading
        )
        sheet.text(
            context.value("organisation", default: ""),
            in: LabelRect(
                x: area.x, y: nameBand.maxY,
                width: area.width, height: area.maxY - nameBand.maxY
            ),
            alignment: .leading, sizeFraction: 0.62
        )
        return sheet.finished()
    }

    static let appointmentSlot = LabelTemplate(
        id: "event.appointment",
        name: "Appointment slot",
        summary: "A time, a name and a room, for parents' evening.",
        category: .events,
        tags: ["appointment", "parents evening", "slot", "time", "booking", "batch"],
        fields: [
            TemplateField(id: "time", label: "Time", placeholder: "16:20"),
            Fields.name(placeholder: "Okafor family"),
            Fields.subtitle(id: "room", label: "Room", placeholder: "Room 12"),
        ],
        preferredSize: LabelSize(width: 60, height: 25),
        minimumSize: LabelSize(width: 35, height: 14)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Appointment slot")
        sheet.border(style: .hairline)
        var area = sheet.rest().inset(by: 0.8)

        let timeWidth = area.width * 0.28
        let timeFrame = LabelRect(x: area.x, y: area.y, width: timeWidth, height: area.height)
        sheet.fill(timeFrame)
        sheet.text(
            context.valueOrMarker("time"), in: timeFrame.inset(by: 0.4),
            bold: true, inverted: true, font: "jetbrains-mono", sizeFraction: 0.5, wraps: false
        )

        area = LabelRect(
            x: timeFrame.maxX + 1.2, y: area.y,
            width: area.maxX - timeFrame.maxX - 1.2, height: area.height
        )
        let nameBand = LabelRect(x: area.x, y: area.y, width: area.width, height: area.height * 0.6)
        sheet.text(context.valueOrMarker("name"), in: nameBand, bold: true, alignment: .leading)
        sheet.text(
            context.value("room", default: ""),
            in: LabelRect(
                x: area.x, y: nameBand.maxY, width: area.width, height: area.maxY - nameBand.maxY
            ),
            alignment: .leading, sizeFraction: 0.7
        )
        return sheet.finished()
    }

    static let tripTag = LabelTemplate(
        id: "event.tripTag",
        name: "School trip tag",
        summary: "A child's name, their group and a staff contact number.",
        category: .events,
        tags: ["trip", "outing", "group", "contact", "safety", "batch"],
        fields: [
            Fields.name(),
            Fields.subtitle(id: "group", label: "Group", placeholder: "Group 3"),
            TemplateField(id: "contact", label: "Staff contact", placeholder: "07700 900123"),
        ],
        preferredSize: LabelSize(width: 60, height: 35),
        minimumSize: LabelSize(width: 35, height: 20)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "School trip tag")
        sheet.border(style: .bold)

        let name = sheet.takeFraction(0.42)
        sheet.text(context.valueOrMarker("name"), in: name.inset(by: 1.0), bold: true)
        sheet.rule(in: sheet.take(0.8))

        let group = sheet.takeFraction(0.5)
        sheet.text(
            context.value("group", default: ""), in: group,
            bold: true, uppercase: true, sizeFraction: 0.72
        )
        sheet.text(
            context.valueOrMarker("contact"), in: sheet.rest(),
            font: "jetbrains-mono", sizeFraction: 0.8, wraps: false
        )
        return sheet.finished()
    }

    static let teamLabel = LabelTemplate(
        id: "event.team",
        name: "Sports day team",
        summary: "A team name in reverse with a competitor number.",
        category: .events,
        tags: ["sports day", "team", "house", "number", "competitor", "batch"],
        fields: [
            TemplateField(id: "team", label: "Team", placeholder: "RED"),
            TemplateField(id: "number", label: "Number", placeholder: "{{#}}", defaultValue: "{{#}}"),
        ],
        preferredSize: LabelSize(width: 50, height: 40),
        minimumSize: LabelSize(width: 25, height: 20)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Sports day team", margin: 0)
        let area = sheet.rest()

        let banner = LabelRect(x: area.x, y: area.y, width: area.width, height: area.height * 0.34)
        sheet.fill(banner)
        sheet.text(
            context.valueOrMarker("team"), in: banner.inset(by: 0.6),
            bold: true, uppercase: true, inverted: true
        )
        sheet.text(
            context.value("number", default: "{{#}}"),
            in: LabelRect(
                x: area.x, y: banner.maxY, width: area.width, height: area.maxY - banner.maxY
            ).inset(by: 1.0),
            bold: true, sizeFraction: 0.95
        )
        return sheet.finished()
    }

    static let placeCard = LabelTemplate(
        id: "event.placeCard",
        name: "Place card",
        summary: "A name with a rule beneath, for a seat at an event.",
        category: .events,
        tags: ["place card", "seat", "dinner", "event", "name", "batch"],
        fields: [Fields.name(), Fields.subtitle(id: "table", label: "Table", placeholder: "Table 4")],
        preferredSize: LabelSize(width: 60, height: 25),
        minimumSize: LabelSize(width: 30, height: 12)
    ) { context in
        var sheet = TemplateSheet(size: context.size, name: "Place card")
        var area = sheet.rest()
        let table = context.values["table"] ?? ""

        let nameHeight = table.isEmpty ? area.height : area.height * 0.66
        sheet.text(
            context.valueOrMarker("name"),
            in: LabelRect(x: area.x, y: area.y, width: area.width, height: nameHeight),
            bold: true
        )
        if !table.isEmpty {
            let rule = LabelRect(
                x: area.x + area.width * 0.3, y: area.y + nameHeight,
                width: area.width * 0.4, height: 0.6
            )
            sheet.rule(in: rule, weight: 0.25)
            sheet.text(
                table,
                in: LabelRect(
                    x: area.x, y: rule.maxY, width: area.width, height: area.maxY - rule.maxY
                ),
                uppercase: true, sizeFraction: 0.7
            )
        }
        area = LabelRect(x: area.x, y: area.y, width: area.width, height: nameHeight)
        return sheet.finished()
    }
}
