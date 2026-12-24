import PhotosUI
import SwiftUI

/// The frame around every add and edit form: cancel, save, discard warning and save errors.
struct EditorSheet<Content: View>: View {
    let title: String
    let hasChanges: Bool
    /// Stays visible below the form while it scrolls.
    var footer: AnyView?
    /// Returns true when saved. Returns false when fields need fixing.
    let onSave: () throws -> Bool
    @ViewBuilder let content: Content

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accent) private var accent
    @State private var confirmsDiscard = false
    @State private var failure: String?
    @State private var needsFixes = false

    var body: some View {
        NavigationStack {
            ScreenBackground {
                ScrollView {
                    VStack(spacing: Spacing.l) {
                        if needsFixes {
                            StatusBadge(text: "Check the fields marked in red", tone: .critical)
                        }
                        content
                    }
                    .padding(Spacing.l)
                }
                .scrollDismissesKeyboard(.interactively)
                .safeAreaInset(edge: .bottom, spacing: 0) { footer }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if hasChanges { confirmsDiscard = true } else { dismiss() }
                    }
                    .confirmationDialog("Discard your changes?", isPresented: $confirmsDiscard, titleVisibility: .visible) {
                        Button("Discard changes", role: .destructive) { dismiss() }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).accessibilityIdentifier("editor.save")
                }
            }
            .keyboardDoneButton()
        }
        .tint(accent.foreground)
        .interactiveDismissDisabled(hasChanges)
        .failureAlert("Not saved", message: $failure)
    }

    private func save() {
        hideKeyboard()
        do {
            if try onSave() { dismiss() } else { needsFixes = true }
        } catch {
            failure = error.localizedDescription
        }
    }
}

extension View {
    /// Number keyboards have no return key, so every screen with fields needs this.
    func keyboardDoneButton() -> some View {
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done", action: hideKeyboard)
            }
        }
    }

    /// Asks before something that cannot be undone. `item` holds what is about to be removed.
    func confirmRemoval<Item>(
        _ title: String, of item: Binding<Item?>, button: String = "Delete",
        message: String = "This cannot be undone.", action: @escaping (Item) -> Void
    ) -> some View {
        confirmationDialog(
            title, isPresented: Binding(get: { item.wrappedValue != nil }, set: { if !$0 { item.wrappedValue = nil } }),
            titleVisibility: .visible, presenting: item.wrappedValue
        ) { value in
            Button(button, role: .destructive) { action(value) }
        } message: { _ in
            Text(message)
        }
    }

    func failureAlert(_ title: String, message: Binding<String?>) -> some View {
        alert(title, isPresented: Binding(
            get: { message.wrappedValue != nil }, set: { if !$0 { message.wrappedValue = nil } }
        )) {
            Button("OK") { message.wrappedValue = nil }
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }
}

/// Chooses, shows and removes one stored picture.
struct PhotoField: View {
    let label: String
    @Binding var data: Data?
    /// Logos keep transparency. Photos are stored as JPEG to save space.
    var keepsTransparency = false

    @State private var selection: PhotosPickerItem?
    @State private var failure: String?

    var body: some View {
        let pickerTitle = data == nil ? "Add \(label.lowercased())" : "Replace"
        VStack(alignment: .leading, spacing: Spacing.m) {
            if let data, let image = UIImage(data: data) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 160)
                    .clipShape(.rect(cornerRadius: Radius.control))
                    .accessibilityLabel(label)
            }
            HStack(spacing: Spacing.m) {
                PhotosPicker(selection: $selection, matching: .images) {
                    Label(pickerTitle, systemImage: "photo")
                        .frame(minHeight: 44)
                }
                if data != nil {
                    Spacer()
                    Button("Remove", role: .destructive) { data = nil }.frame(minHeight: 44)
                }
            }
            .font(.subheadline.weight(.semibold))
        }
        .onChange(of: selection) { _, item in
            guard let item else { return }
            Task {
                defer { selection = nil }
                guard let loaded = try? await item.loadTransferable(type: Data.self),
                      let prepared = Self.prepare(loaded, keepsTransparency: keepsTransparency)
                else {
                    failure = "That picture could not be read. Choose another one."
                    return
                }
                data = prepared
            }
        }
        .failureAlert("Picture not added", message: $failure)
    }

    /// Shrinks large pictures so the database and backups stay small.
    static func prepare(_ data: Data, keepsTransparency: Bool, longestSide: CGFloat = 1200) -> Data? {
        guard let image = UIImage(data: data), image.size.width > 0, image.size.height > 0 else { return nil }
        let scale = min(1, longestSide / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = !keepsTransparency
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        let draw: (UIGraphicsImageRendererContext) -> Void = { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        return keepsTransparency
            ? renderer.pngData(actions: draw)
            : renderer.jpegData(withCompressionQuality: 0.8, actions: draw)
    }
}
