import UIKit
import UniformTypeIdentifiers

/// Does not open the host app, load web pages, inspect pasteboards or read profiles.
final class ShareViewController: UIViewController {
    private let details = UILabel()
    private let save = UIButton(type: .system)
    private let cancel = UIButton(type: .system)
    private var candidate: URL?
    private var requestID = UUID()
    private var finished = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        let heading = UILabel()
        heading.text = "Share to NutriPlanr"
        heading.font = .preferredFont(forTextStyle: .title2)
        for label in [heading, details] {
            label.numberOfLines = 0
            label.adjustsFontForContentSizeCategory = true
        }
        details.font = .preferredFont(forTextStyle: .body)
        details.text = "Reading the shared link…"
        save.setTitle("Queue for review", for: .normal)
        save.addTarget(self, action: #selector(accept), for: .touchUpInside)
        save.isEnabled = false
        cancel.setTitle("Cancel", for: .normal)
        cancel.addTarget(self, action: #selector(abandon), for: .touchUpInside)
        for button in [save, cancel] {
            button.titleLabel?.font = .preferredFont(forTextStyle: .headline)
            button.titleLabel?.adjustsFontForContentSizeCategory = true
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        }
        let scroll = UIScrollView()
        let stack = UIStackView(arrangedSubviews: [heading, details, save, cancel])
        stack.axis = .vertical; stack.spacing = 14
        scroll.translatesAutoresizingMaskIntoConstraints = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll); scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -40),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -20),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -20)
        ])
        preferredContentSize = CGSize(width: 360, height: 340)
        readLink()
    }

    private func readLink() {
        guard let items = extensionContext?.inputItems as? [NSExtensionItem], items.count == 1 else { unsupported(); return }
        let attachments = items[0].attachments ?? []
        if attachments.isEmpty {
            // Some text hosts supply their user-selected text here instead of an
            // NSItemProvider. Accept only the whole string as a single permalink.
            guard let text = items[0].attributedContentText?.string,
                  let source = SharedRecipeLink.canonical(text) else { unsupported(); return }
            show(source); return
        }
        guard attachments.count == 1 else { unsupported(); return }
        let provider = attachments[0]
        let isURL = provider.hasItemConformingToTypeIdentifier(UTType.url.identifier)
        guard isURL || provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) else {
            unsupported(); return
        }
        let token = UUID(); requestID = token
        // Treat actual media, text with multiple links and shortened URLs as unsupported.
        // A late provider callback after timeout/cancel cannot re-enable Save.
        let receive: (String?) -> Void = { [weak self] value in
            let result = value.flatMap(SharedRecipeLink.canonical)
            DispatchQueue.main.async { [weak self] in
                guard let self, !self.finished, self.requestID == token else { return }
                self.requestID = UUID()
                guard let result else { self.unsupported(); return }
                self.show(result)
            }
        }
        // Some hosts supply Foundation's encoded public.url data rather than
        // an NSURL or plain UTF-8. Ask NSItemProvider for its *typed* URL; never
        // deserialize an arbitrary object graph or follow a file/redirect.
        if isURL && provider.canLoadObject(ofClass: NSURL.self) {
            _ = provider.loadObject(ofClass: NSURL.self) { value, error in
                receive(error == nil ? (value as? URL)?.absoluteString : nil)
            }
        } else {
            provider.loadItem(forTypeIdentifier: isURL ? UTType.url.identifier : UTType.plainText.identifier, options: nil) {
                item, error in
                if error != nil { receive(nil) }
                else if let url = item as? URL { receive(url.absoluteString) }
                else if let raw = item as? String { receive(raw) }
                else if let data = item as? Data, data.count <= 2048 { receive(String(data: data, encoding: .utf8)) }
                else { receive(nil) }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
            guard let self, !self.finished, self.requestID == token else { return }
            self.requestID = UUID()
            self.details.text = "The host did not provide a link in time. Cancel and share again, or use the Recipe inbox."
        }
    }

    private func show(_ result: URL) {
        candidate = result
        details.text = "\(result.absoluteString)\n\nQueue only this source link on this device. Share a public page you have permission to use. Open Recipes in NutriPlanr to review it before saving to your profile."
        save.isEnabled = true
    }

    private func unsupported() {
        candidate = nil; save.isEnabled = false
        details.text = SharedRecipeError.unsupported.localizedDescription
    }

    @objc private func accept() {
        guard !finished, let candidate else { return }
        do {
            let added = try SharedRecipeQueue.local().enqueue(candidate.absoluteString)
            finished = true
            save.isHidden = true
            details.text = added
                ? "Queued. Open Recipes in NutriPlanr to review this link."
                : "This link is already queued. Open Recipes in NutriPlanr to review it."
            cancel.setTitle("Done", for: .normal)
        } catch {
            details.text = "\(candidate.absoluteString)\n\n\(error.localizedDescription)"
        }
    }

    @objc private func abandon() {
        requestID = UUID()
        if finished {
            extensionContext?.completeRequest(returningItems: nil)
        } else {
            finished = true
            extensionContext?.cancelRequest(withError: NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError))
        }
    }
}
