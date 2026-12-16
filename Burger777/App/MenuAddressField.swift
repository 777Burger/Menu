import SwiftUI
import UIKit
import Combine

/// Own the field for the whole admin session. Browser and timer updates must
/// not rewrite a selection, marked text, or a hardware keyboard's insertion point.
@MainActor
final class MenuAddressInput: NSObject, ObservableObject, UITextFieldDelegate {
    @Published private(set) var text: String
    @Published private(set) var focused = false
    fileprivate let field = UITextField(frame: .zero)

    init(url: URL) {
        text = url.absoluteString
        super.init()
        field.text = text
        field.delegate = self
        field.placeholder = "https://"
        field.accessibilityLabel = "رابط المنيو"
        field.accessibilityIdentifier = "admin.menuURL"
        field.keyboardType = .URL
        field.textContentType = .URL
        field.returnKeyType = .done
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.spellCheckingType = .no
        field.smartQuotesType = .no
        field.smartDashesType = .no
        field.smartInsertDeleteType = .no
        field.semanticContentAttribute = .forceLeftToRight
        field.textAlignment = .left
        field.font = .monospacedSystemFont(ofSize: 17, weight: .regular)
        field.textColor = .white
        field.tintColor = .systemOrange
        field.clearButtonMode = .whileEditing
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.addTarget(self, action: #selector(changed), for: .editingChanged)
    }

    func selectAddress() {
        if field.becomeFirstResponder() { field.selectAll(nil) }
    }

    func replace(with value: String) {
        field.unmarkText()
        field.text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        changed()
    }

    func finish() {
        field.unmarkText()
        field.resignFirstResponder()
        changed()
    }

    @objc private func changed() {
        let current = field.text ?? ""
        if text != current { text = current }
    }

    func textFieldDidBeginEditing(_ textField: UITextField) {
        focused = true
    }

    func textFieldDidEndEditing(_ textField: UITextField) {
        focused = false
        changed()
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        finish()
        return true
    }
}

@MainActor
struct MenuAddressField: UIViewRepresentable {
    let input: MenuAddressInput

    func makeUIView(context: Context) -> UITextField { input.field }

    // The native text system handles editing, copy/paste and keyboard commands.
    func updateUIView(_ uiView: UITextField, context: Context) {}
}
