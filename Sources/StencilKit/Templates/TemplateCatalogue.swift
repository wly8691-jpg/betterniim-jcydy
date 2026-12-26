import Foundation
import LabelKit

/// Every design BetterNiim ships.
///
/// Templates are written in Swift rather than described in data, because they
/// are *parametric*: each one lays itself out against whatever label it is put
/// on, and expressing that in JSON would mean inventing a layout language and
/// then debugging it. The cost is that adding a design needs Swift; the benefit
/// is that one definition covers every label size a teacher owns.
public enum TemplateCatalogue {
    public static let all: [LabelTemplate] =
        NameTagTemplates.all
            + ClassroomTemplates.all
            + StorageTemplates.all
            + LibraryTemplates.all
            + OrganisationTemplates.all
            + RewardTemplates.all
            + SafetyTemplates.all
            + EventTemplates.all
            + FoodTemplates.all
            + OfficeTemplates.all
            + HomeTemplates.all
            + TechTemplates.all
}

// MARK: - Shared field definitions

enum Fields {
    static func style(_ options: [BorderStyle] = [.plain, .rounded, .bold, .dashed, .none])
        -> TemplateField
    {
        TemplateField(
            id: "style",
            label: "Border",
            defaultValue: options.first?.englishName ?? "Plain",
            kind: .choice(options.map(\.englishName)),
            isRequired: false
        )
    }

    static func name(
        label: String = "Name",
        placeholder: String = "Amira Okafor"
    ) -> TemplateField {
        TemplateField(id: "name", label: label, placeholder: placeholder)
    }

    static func subtitle(
        id: String = "subtitle",
        label: String,
        placeholder: String,
        required: Bool = false
    ) -> TemplateField {
        TemplateField(id: id, label: label, placeholder: placeholder, isRequired: required)
    }

    static let icon = TemplateField(
        id: "icon",
        label: "Picture",
        placeholder: "lucide/star",
        defaultValue: "",
        kind: .text,
        isRequired: false
    )
}

extension TemplateContext {
    /// The chosen border style, or a sensible default.
    var borderStyle: BorderStyle {
        guard let raw = values["style"], !raw.isEmpty else { return .plain }
        return BorderStyle.named(raw)
    }

    /// The chosen clipart identifier, if the user picked one that exists.
    func iconIdentifier(catalogue: ClipartCatalog = .shared) -> String? {
        guard let raw = values["icon"], !raw.isEmpty, catalogue.contains(raw) else { return nil }
        return raw
    }
}
