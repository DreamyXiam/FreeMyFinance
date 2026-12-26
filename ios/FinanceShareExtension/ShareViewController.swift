import UIKit
import UniformTypeIdentifiers

@objc(ShareViewController)
final class ShareViewController: UIViewController {
  private let appGroupId = "group.org.freemyfinance.free_my_finance"
  private let sharedFileName = "shared_bill_image.jpg"
  private var didStartHandling = false

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = UIColor.black.withAlphaComponent(0.25)

    let indicator = UIActivityIndicatorView(style: .large)
    indicator.color = .white
    indicator.translatesAutoresizingMaskIntoConstraints = false
    indicator.startAnimating()
    view.addSubview(indicator)
    NSLayoutConstraint.activate([
      indicator.centerXAnchor.constraint(equalTo: view.centerXAnchor),
      indicator.centerYAnchor.constraint(equalTo: view.centerYAnchor),
    ])
  }

  override func viewDidAppear(_ animated: Bool) {
    super.viewDidAppear(animated)
    guard !didStartHandling else { return }
    didStartHandling = true
    handleSharedItems()
  }

  private func handleSharedItems() {
    guard let items = extensionContext?.inputItems as? [NSExtensionItem] else {
      finish()
      return
    }
    let imageType = UTType.image.identifier
    for item in items {
      guard let attachments = item.attachments else { continue }
      for provider in attachments {
        if provider.hasItemConformingToTypeIdentifier(imageType) {
          provider.loadItem(forTypeIdentifier: imageType, options: nil) { [weak self] data, _ in
            guard let self = self else { return }
            self.processLoadedItem(data)
          }
          return
        }
      }
    }
    finish()
  }

  private func processLoadedItem(_ item: NSSecureCoding?) {
    var imageData: Data?
    var loadedImage: UIImage?

    if let url = item as? URL {
      if let raw = try? Data(contentsOf: url) {
        if let img = UIImage(data: raw) {
          loadedImage = img
          imageData = img.jpegData(compressionQuality: 0.9) ?? raw
        } else {
          imageData = raw
        }
      }
    } else if let img = item as? UIImage {
      loadedImage = img
      imageData = img.jpegData(compressionQuality: 0.9)
    } else if let raw = item as? Data {
      if let img = UIImage(data: raw) {
        loadedImage = img
        imageData = img.jpegData(compressionQuality: 0.9) ?? raw
      } else {
        imageData = raw
      }
    }

    guard let data = imageData, !data.isEmpty else {
      DispatchQueue.main.async { self.finish() }
      return
    }

    // Prefer App Group container; fall back to pasteboard if App Group is unavailable (e.g. wildcard signing).
    var targetUrl = URL(string: "freemyfinance://share-image?source=pasteboard")!
    if let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupId) {
      let dest = container.appendingPathComponent(sharedFileName)
      if (try? data.write(to: dest, options: .atomic)) != nil {
        targetUrl = URL(string: "freemyfinance://share-image?source=appgroup")!
      } else if let img = loadedImage ?? UIImage(data: data) {
        UIPasteboard.general.image = img
      }
    } else if let img = loadedImage ?? UIImage(data: data) {
      UIPasteboard.general.image = img
    }

    DispatchQueue.main.async {
      self.openHostApp(targetUrl) {
        self.finish()
      }
    }
  }

  private func openHostApp(_ url: URL, completion: @escaping () -> Void) {
    let modernSel = sel_registerName("openURL:options:completionHandler:")
    let legacySel = sel_registerName("openURL:")
    var responder: UIResponder? = self
    while let current = responder {
      if current.responds(to: modernSel), let imp = current.method(for: modernSel) {
        typealias OpenFunc = @convention(c) (
          AnyObject,
          Selector,
          NSURL,
          NSDictionary,
          (@convention(block) (Bool) -> Void)?
        ) -> Void
        let fn = unsafeBitCast(imp, to: OpenFunc.self)
        fn(current, modernSel, url as NSURL, NSDictionary()) { _ in
          DispatchQueue.main.async { completion() }
        }
        return
      }
      if current.responds(to: legacySel) {
        _ = current.perform(legacySel, with: url)
        break
      }
      responder = current.next
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
      completion()
    }
  }

  private func finish() {
    extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
  }
}
