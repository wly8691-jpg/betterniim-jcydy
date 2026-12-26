import LabelKit
import SwiftUI

/// Insert a `{{field}}` marker without having to know the syntax.
///
/// Merge fields are the feature that turns one design into a class set, and
/// they were previously reachable only by knowing to type two braces. A teacher
/// should not have to learn a syntax to print thirty name tags, so the markers
/// are offered as buttons: the built-ins always, and every column of pasted
/// data as soon as there is some.
struct PlaceholderPicker: View {
    /// Column names from the label's own data, if a list has been pasted.
    let columns: [String]
    let onInsert: (String) -> Void

    @State private var isNamingField = false
    @State private var newFieldName = ""

    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(columns, id: \.self) { column in
                    chip(marker: "{{\(column)}}", title: column, symbol: "tablecells")
                }

                chip(
                    marker: "{{\(PlaceholderResolver.rowNumberKey)}}",
                    title: String(localized: "Number", bundle: .module),
                    symbol: "number"
                )
                chip(
                    marker: "{{\(PlaceholderResolver.dateKey)}}",
                    title: String(localized: "Date", bundle: .module),
                    symbol: "calendar"
                )
                chip(
                    marker: "{{\(PlaceholderResolver.timeKey)}}",
                    title: String(localized: "Time", bundle: .module),
                    symbol: "clock"
                )

                Button {
                    newFieldName = ""
                    isNamingField = true
                } label: {
                    chipLabel(
                        title: String(localized: "New field", bundle: .module),
                        symbol: "plus"
                    )
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.capsule)
            }
            .padding(.vertical, 2)
        }
        .scrollIndicators(.hidden)
        .alert(
            Text("Name the field", bundle: .module),
            isPresented: $isNamingField
        ) {
            TextField(String(localized: "Name", bundle: .module), text: $newFieldName)
                .textInputAutocapitalizationCompat()
            Button {
                let name = newFieldName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { return }
                onInsert("{{\(name)}}")
            } label: {
                Text("Add", bundle: .module)
            }
            Button(role: .cancel) {} label: { Text("Cancel", bundle: .module) }
        } message: {
            Text(
                """
                Whatever you call it here is the column name to use when you \
                paste your list.
                """,
                bundle: .module
            )
        }
    }

    private func chip(marker: String, title: String, symbol: String) -> some View {
        Button {
            onInsert(marker)
        } label: {
            chipLabel(title: title, symbol: symbol)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.capsule)
        .help(marker)
    }

    private func chipLabel(title: String, symbol: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.caption2)
            Text(title).font(.caption.weight(.medium))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .fixedSize()
    }
}

extension View {
    /// Field names are lower case by convention, and autocapitalising the
    /// first letter makes `{{Name}}` not match a column called `name`.
    @ViewBuilder
    func textInputAutocapitalizationCompat() -> some View {
        #if os(iOS)
        textInputAutocapitalization(.never)
        #else
        self
        #endif
    }
}
