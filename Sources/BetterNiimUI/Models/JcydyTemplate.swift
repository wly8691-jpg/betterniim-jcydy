import Foundation
import LabelKit
import NiimbotKit

/// 精臣云打印（JCYDY）模板 JSON → `LabelDocument`
///
/// 字段映射、单位换算和已知假设写在下方注释里（并照 Python 转换器 v0.1 的口径）。
///
/// ⚠️ 三处未在真机校过的假设（先照 Python 转换器 v0.1 的口径）：
///   · 精臣 `textAlignHorizonral` 0/1/2 → leading/center/trailing
///   · 精臣 `textAlignVertical`  0/1/2 → top/middle/bottom
///   · 精臣 `margin` 数组顺序按 [left, top, right, bottom] 读
///   · `codeType` 只确认 24 = EAN-13，其余回落 code128
enum JcydyTemplateImporter {

    // MARK: - 精臣模板 JSON 里用得到的字段

    struct Template: Decodable {
        let name: String?
        let width: Double?
        let height: Double?
        let rotate: Int?
        let paperType: Int?
        let margin: [Double]?
        let elements: [Element]?
    }

    struct Element: Decodable {
        let id: String?
        let type: String?
        let x: Double?
        let y: Double?
        let width: Double?
        let height: Double?
        let rotate: Double?
        let isLock: Int?
        let value: String?
        let fieldName: String?
        let fontSize: Double?
        let fontStyle: [String]?
        let textAlignHorizonral: Int?
        let textAlignVertical: Int?
        let codeType: Int?
        let textPosition: Int?
    }

    // MARK: - 入口

    static func decode(_ data: Data) throws -> LabelDocument {
        let template = try JSONDecoder().decode(Template.self, from: data)
        return document(from: template)
    }

    static func document(from template: Template) -> LabelDocument {
        var elements: [LabelElement] = []
        for element in template.elements ?? [] {
            if let converted = labelElement(from: element) {
                elements.append(converted)
            }
        }

        return LabelDocument(
            formatVersion: 1,
            name: template.name ?? "精臣导入",
            size: LabelSize(width: template.width ?? 50, height: template.height ?? 30),
            orientation: LabelOrientation(rawValue: template.rotate ?? 0) ?? .portrait,
            elements: elements,
            margins: insets(from: template.margin),
            labelType: labelType(from: template.paperType)
        )
    }

    // MARK: - 字段映射

    private static func insets(from margin: [Double]?) -> LabelInsets {
        guard let m = margin, m.count == 4 else { return .zero }
        // 假设顺序：[left, top, right, bottom]
        return LabelInsets(top: m[1], leading: m[0], bottom: m[3], trailing: m[2])
    }

    private static func labelType(from paperType: Int?) -> LabelType {
        guard let raw = paperType,
              let type = LabelType(rawValue: UInt8(clamping: raw)),
              LabelType.allCases.contains(type)
        else { return .withGaps }
        return type
    }

    private static func labelElement(from element: Element) -> LabelElement? {
        let frame = LabelRect(
            x: element.x ?? 0,
            y: element.y ?? 0,
            width: element.width ?? 0,
            height: element.height ?? 0
        )
        let type = (element.type ?? "").lowercased()

        let content: ElementContent
        switch type {
        case "text":
            content = .text(textContent(from: element))
        case "barcode":
            content = .barcode(barcodeContent(from: element))
        case "qrcode", "qr_code", "qr":
            content = .qrCode(QRContent(value: element.value ?? ""))
        default:
            return nil   // image / table / shape / line / date / serial 暂未映射
        }

        return LabelElement(
            id: UUID(),
            frame: frame,
            rotation: element.rotate ?? 0,
            content: content,
            isLocked: (element.isLock ?? 0) != 0,
            isHidden: false,
            name: nil
        )
    }

    private static func textContent(from element: Element) -> TextContent {
        let styles = (element.fontStyle ?? []).map { $0.lowercased() }
        let field = (element.fieldName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let fieldUsable = !field.isEmpty && !field.contains("|") && !field.contains("{") && !field.contains("}")
        let value = element.value ?? ""
        let string: String
        if !fieldUsable {
            string = value
        } else if value.isEmpty || value.contains("|") || value.contains("{") || value.contains("}") {
            string = "{{\(field)}}"
        } else {
            // Use the placeholder's fallback syntax so a label with no data rows still
            // shows the template's sample text instead of a literal {{field}}.
            string = "{{\(field)|\(value)}}"
        }
        // No usable font size in the JSON: leave it nil so autoShrink sizes to the frame
        // instead of asking for 0 pt and drawing nothing.
        let sizeMM = element.fontSize ?? 0
        let sizePT: Double? = sizeMM > 0 ? sizeMM * 72.0 / 25.4 : nil

        return TextContent(
            string: string,
            fontIdentifier: nil,                     // 精臣 fontCode（ZT001/ZT209/鸿蒙）无对应，走系统字体
            fontSize: sizePT,
            isBold: styles.contains("bold"),
            isItalic: styles.contains("italic"),
            isUnderlined: styles.contains("underline"),
            isStruckThrough: styles.contains("strikethrough") || styles.contains("strike"),
            horizontalAlignment: horizontal(element.textAlignHorizonral),
            verticalAlignment: vertical(element.textAlignVertical),
            lineSpacing: 1.0,
            letterSpacing: 0,
            autoShrink: true,
            minimumFontSize: 5,
            isInverted: false,
            textRotation: 0,
            isUppercased: false,
            wraps: true
        )
    }

    private static func barcodeContent(from element: Element) -> BarcodeContent {
        let value = element.value ?? ""
        return BarcodeContent(
            value: value,
            symbology: symbology(from: element.codeType, value: value),
            showsText: true,
            textFontSize: (element.fontSize ?? 2) * 72.0 / 25.4,
            barHeightFraction: 0.75,
            includesQuietZone: true
        )
    }

    private static func horizontal(_ raw: Int?) -> HorizontalAlignment {
        switch raw ?? 1 {
        case 0: .leading
        case 2: .trailing
        default: .center
        }
    }

    private static func vertical(_ raw: Int?) -> VerticalAlignment {
        switch raw ?? 1 {
        case 0: .top
        case 2: .bottom
        default: .middle
        }
    }

    private static func symbology(from codeType: Int?, value: String) -> BarcodeSymbology {
        if codeType == 24 {
            // EAN-13 only accepts 12 or 13 digits; anything else would fail to render
            // silently, so let those fall back to Code 128.
            let digits = value.filter(\.isNumber)
            let stripped = value.filter { !$0.isWhitespace && $0 != "-" }
            if digits.count == stripped.count, digits.count == 12 || digits.count == 13 {
                return .ean13
            }
        }
        return .code128        // 未确认的 codeType 一律回落
    }
}
