import LoopstersDomain
import UIKit
import UniformTypeIdentifiers

@MainActor
@objc(OpenInLoopstersViewController)
final class OpenInLoopstersViewController: UIViewController {
    private var started = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor { traits in
            if traits.userInterfaceStyle == .dark {
                return UIColor(red: 22/255, green: 21/255, blue: 19/255, alpha: 1)
            }
            return UIColor(red: 245/255, green: 241/255, blue: 232/255, alpha: 1)
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !started else { return }
        started = true

        let type = UTType.url.identifier
        let items = extensionContext?.inputItems as? [NSExtensionItem] ?? []
        guard let provider = items.flatMap({ $0.attachments ?? [] }).first(where: {
            $0.hasItemConformingToTypeIdentifier(type)
        }) else {
            showMessage("Not a lobste.rs link.")
            return
        }

        provider.loadItem(forTypeIdentifier: type, options: nil) { [weak self] item, _ in
            let url: URL?
            switch item {
            case let value as URL: url = value
            case let text as String: url = URL(string: text)
            case let data as Data: url = URL(dataRepresentation: data, relativeTo: nil)
            default: url = nil
            }
            Task { @MainActor [weak self] in
                guard let self else { return }
                guard let url, let link = LobstersDeepLinkParser.parse(url),
                      let appURL = LobstersDeepLinkParser.appURL(for: link) else {
                    showMessage("Not a lobste.rs link.")
                    return
                }
                if await extensionContext?.open(appURL) == true {
                    finish()
                } else {
                    showMessage(appURL.absoluteString, copyURL: appURL)
                }
            }
        }
    }

    private func showMessage(_ text: String, copyURL: URL? = nil) {
        let label = UILabel()
        label.text = text
        label.font = .preferredFont(forTextStyle: .body)
        label.adjustsFontForContentSizeCategory = true
        label.numberOfLines = 0
        label.textAlignment = .center

        let done = UIButton(type: .system)
        done.configuration = .plain()
        done.configuration?.title = "Done"
        done.tintColor = .label
        done.addTarget(self, action: #selector(finish), for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [label])
        if let copyURL {
            let copy = UIButton(type: .system)
            copy.configuration = .bordered()
            copy.configuration?.title = "Copy link"
            copy.tintColor = .label
            copy.addAction(UIAction { [weak copy] _ in
                UIPasteboard.general.url = copyURL
                copy?.configuration?.title = "Copied"
                UIAccessibility.post(notification: .announcement, argument: "Copied")
            }, for: .touchUpInside)
            stack.addArrangedSubview(copy)
            copy.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        }
        stack.addArrangedSubview(done)
        stack.backgroundColor = .secondarySystemGroupedBackground
        stack.layer.cornerRadius = 12
        stack.layer.borderWidth = 1
        stack.layer.borderColor = UIColor.separator.resolvedColor(with: traitCollection).cgColor
        stack.isLayoutMarginsRelativeArrangement = true
        stack.directionalLayoutMargins = .init(top: 20, leading: 16, bottom: 16, trailing: 16)
        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: view.layoutMarginsGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: view.layoutMarginsGuide.trailingAnchor),
            done.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        ])
    }

    @objc private func finish() {
        extensionContext?.completeRequest(returningItems: nil)
    }
}
