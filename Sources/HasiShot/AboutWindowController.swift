import AppKit

final class AboutWindowController: NSWindowController {
    init() {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 360, height: 250), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Über HasiShot"
        window.isReleasedWhenClosed = false
        super.init(window: window)
        let info = Bundle.main.infoDictionary ?? [:]
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"

        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.setFrameSize(NSSize(width: 96, height: 96))
        icon.widthAnchor.constraint(equalToConstant: 96).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 96).isActive = true

        let name = NSTextField(labelWithString: "HasiShot")
        name.font = .boldSystemFont(ofSize: 20)
        let versionLabel = NSTextField(labelWithString: "Version \(version) (\(build))")
        versionLabel.textColor = .secondaryLabelColor
        let author = NSTextField(labelWithString: "Entwickelt von Hamdi Güncavdı\nHasi Elektronic · Vaihingen/Enz")
        author.alignment = .center
        let link = NSTextField(labelWithString: "hasi-elektronic.de · 07042/16391")
        link.textColor = .linkColor
        link.font = .systemFont(ofSize: 12)
        let year = Calendar.current.component(.year, from: Date())
        let copyright = NSTextField(labelWithString: "© \(year) Hasi Elektronic. Screenshots mit Markierung, für Mac und Windows.")
        copyright.font = .systemFont(ofSize: 11)
        copyright.textColor = .secondaryLabelColor

        let stack = NSStackView(views: [icon, name, versionLabel, author, link, copyright])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let container = NSView()
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor),
        ])
        window.contentView = container
        window.setContentSize(stack.fittingSize)
        window.center()
    }

    required init?(coder: NSCoder) { fatalError("nicht unterstützt") }

    func present() {
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }
}
