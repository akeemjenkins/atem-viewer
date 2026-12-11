import AppKit
import AVFoundation
import CoreImage

// ATEM Viewer — a minimal live viewer for a UVC capture device (ATEM Mini Pro etc).

let preferredNameHints = ["blackmagic", "atem"]
let lastDeviceKey = "lastDeviceUniqueID"

func dlog(_ msg: String) {
    FileHandle.standardError.write(("[ATEMViewer] " + msg + "\n").data(using: .utf8)!)
}

final class PreviewView: NSView {
    let previewLayer: AVCaptureVideoPreviewLayer
    var onDoubleClick: (() -> Void)?

    init(session: AVCaptureSession) {
        previewLayer = AVCaptureVideoPreviewLayer(session: session)
        super.init(frame: .zero)
        previewLayer.videoGravity = .resizeAspect
        previewLayer.backgroundColor = NSColor.black.cgColor
        layer = previewLayer
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { onDoubleClick?() } else { super.mouseDown(with: event) }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate,
    AVCaptureVideoDataOutputSampleBufferDelegate
{
    let session = AVCaptureSession()
    let sessionQueue = DispatchQueue(label: "atemviewer.session")
    let frameQueue = DispatchQueue(label: "atemviewer.frames")
    let videoOutput = AVCaptureVideoDataOutput()
    let ciContext = CIContext()

    var window: NSWindow!
    var previewView: PreviewView!
    var statusLabel: NSTextField!
    var sourceMenu: NSMenu!
    var floatItem: NSMenuItem!

    var currentDevice: AVCaptureDevice?
    var videoSize = CGSize(width: 1920, height: 1080)
    var hasSizedForVideo = false

    // Touched on frameQueue only (except latestBuffer, guarded by lock).
    let lock = NSLock()
    var latestBuffer: CVPixelBuffer?
    var lastDims = CMVideoDimensions(width: 0, height: 0)
    var frameCount = 0

    // Command line: --snapshot <path> [--quit-after-snapshot]
    var snapshotPath: String?
    var quitAfterSnapshot = false
    var snapshotDone = false

    // MARK: Launch

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count { snapshotPath = args[i + 1] }
        quitAfterSnapshot = args.contains("--quit-after-snapshot")

        buildWindow()
        buildMenus()

        videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.setSampleBufferDelegate(self, queue: frameQueue)

        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(devicesChanged), name: AVCaptureDevice.wasConnectedNotification, object: nil)
        nc.addObserver(self, selector: #selector(devicesChanged), name: AVCaptureDevice.wasDisconnectedNotification, object: nil)

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        dlog("camera authorization status: \(AVCaptureDevice.authorizationStatus(for: .video).rawValue) (0 undetermined, 1 restricted, 2 denied, 3 authorized)")
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            startPreferredDevice()
        case .notDetermined:
            setStatus("Waiting for camera permission…")
            AVCaptureDevice.requestAccess(for: .video) { granted in
                dlog("camera access granted: \(granted)")
                DispatchQueue.main.async {
                    if granted { self.startPreferredDevice() } else { self.showDenied() }
                }
            }
        default:
            showDenied()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func showDenied() {
        setStatus("Camera access denied.\nEnable ATEM Viewer in System Settings → Privacy & Security → Camera.")
    }

    // MARK: UI

    func buildWindow() {
        let visible = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let content = fit(videoSize, into: CGSize(width: visible.width * 0.8, height: visible.height * 0.8))
        window = NSWindow(
            contentRect: NSRect(origin: .zero, size: content),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: false)
        window.title = "ATEM Viewer"
        window.backgroundColor = .black
        window.collectionBehavior = [.fullScreenPrimary]
        window.contentAspectRatio = videoSize
        window.contentMinSize = NSSize(width: 320, height: 180)
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.center()

        previewView = PreviewView(session: session)
        previewView.onDoubleClick = { [weak self] in self?.window.toggleFullScreen(nil) }
        window.contentView = previewView

        statusLabel = NSTextField(wrappingLabelWithString: "")
        statusLabel.alignment = .center
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.font = .systemFont(ofSize: 15)
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        previewView.addSubview(statusLabel)
        NSLayoutConstraint.activate([
            statusLabel.centerXAnchor.constraint(equalTo: previewView.centerXAnchor),
            statusLabel.centerYAnchor.constraint(equalTo: previewView.centerYAnchor),
            statusLabel.widthAnchor.constraint(lessThanOrEqualTo: previewView.widthAnchor, constant: -40),
        ])
    }

    func buildMenus() {
        let main = NSMenu()

        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About ATEM Viewer", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide ATEM Viewer", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Quit ATEM Viewer", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        main.addItem(submenu(appMenu, title: "ATEM Viewer"))

        let file = NSMenu(title: "File")
        file.addItem(withTitle: "Save Snapshot to Desktop", action: #selector(saveSnapshotToDesktop), keyEquivalent: "s")
        file.addItem(withTitle: "Copy Snapshot", action: #selector(copySnapshot), keyEquivalent: "c")
        file.addItem(.separator())
        file.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        main.addItem(submenu(file, title: "File"))

        sourceMenu = NSMenu(title: "Source")
        sourceMenu.delegate = self
        main.addItem(submenu(sourceMenu, title: "Source"))

        let view = NSMenu(title: "View")
        view.addItem(withTitle: "Actual Size", action: #selector(actualSize), keyEquivalent: "1")
        view.addItem(withTitle: "Half Size", action: #selector(halfSize), keyEquivalent: "2")
        view.addItem(withTitle: "Fit to Screen", action: #selector(fitToScreen), keyEquivalent: "0")
        view.addItem(.separator())
        floatItem = view.addItem(withTitle: "Float on Top", action: #selector(toggleFloat), keyEquivalent: "t")
        let fs = view.addItem(withTitle: "Enter Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        fs.keyEquivalentModifierMask = [.command, .control]
        main.addItem(submenu(view, title: "View"))

        let win = NSMenu(title: "Window")
        win.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        win.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        main.addItem(submenu(win, title: "Window"))
        NSApp.windowsMenu = win

        NSApp.mainMenu = main
    }

    func submenu(_ menu: NSMenu, title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        menu.title = title
        item.submenu = menu
        return item
    }

    func setStatus(_ text: String) {
        statusLabel.stringValue = text
        statusLabel.isHidden = text.isEmpty
    }

    func updateTitle() {
        if let d = currentDevice {
            window.title = "ATEM Viewer — \(d.localizedName) — \(Int(videoSize.width))×\(Int(videoSize.height))"
        } else {
            window.title = "ATEM Viewer"
        }
    }

    // MARK: Devices

    func devices() -> [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(
            deviceTypes: [.external, .builtInWideAngleCamera],
            mediaType: .video, position: .unspecified
        ).devices
    }

    func preferredDevice() -> AVCaptureDevice? {
        let all = devices()
        if let id = UserDefaults.standard.string(forKey: lastDeviceKey),
           let d = all.first(where: { $0.uniqueID == id }) { return d }
        if let d = all.first(where: { dev in
            preferredNameHints.contains { dev.localizedName.lowercased().contains($0) }
        }) { return d }
        return all.first(where: { $0.deviceType == .external })
    }

    func startPreferredDevice() {
        if let d = preferredDevice() {
            select(device: d, remember: false)
        } else {
            setStatus("No capture device found.\nConnect the ATEM Mini Pro via USB — it will appear automatically.")
        }
    }

    @objc func devicesChanged(_ note: Notification) {
        DispatchQueue.main.async {
            guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else { return }
            let all = self.devices()
            if let cur = self.currentDevice, all.contains(where: { $0.uniqueID == cur.uniqueID }), cur.isConnected {
                return
            }
            self.currentDevice = nil
            self.updateTitle()
            self.sessionQueue.async {
                self.session.beginConfiguration()
                self.session.inputs.forEach { self.session.removeInput($0) }
                self.session.commitConfiguration()
                DispatchQueue.main.async { self.startPreferredDevice() }
            }
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === sourceMenu else { return }
        menu.removeAllItems()
        let all = devices()
        if all.isEmpty {
            menu.addItem(withTitle: "No devices", action: nil, keyEquivalent: "")
        }
        for d in all {
            let item = menu.addItem(withTitle: d.localizedName, action: #selector(pickDevice(_:)), keyEquivalent: "")
            item.representedObject = d.uniqueID
            item.state = d.uniqueID == currentDevice?.uniqueID ? .on : .off
        }
    }

    @objc func pickDevice(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let d = devices().first(where: { $0.uniqueID == id }) else { return }
        select(device: d, remember: true)
    }

    func select(device: AVCaptureDevice, remember: Bool) {
        if remember { UserDefaults.standard.set(device.uniqueID, forKey: lastDeviceKey) }
        currentDevice = device
        setStatus("Connecting to \(device.localizedName)…")
        updateTitle()

        sessionQueue.async {
            self.session.beginConfiguration()
            self.session.inputs.forEach { self.session.removeInput($0) }
            var failure: String?
            do {
                let input = try AVCaptureDeviceInput(device: device)
                if self.session.canAddInput(input) { self.session.addInput(input) } else { failure = "Cannot use this device." }
            } catch {
                failure = error.localizedDescription
            }
            if !self.session.outputs.contains(self.videoOutput), self.session.canAddOutput(self.videoOutput) {
                self.session.addOutput(self.videoOutput)
            }

            // Use the device's largest native format at its highest frame rate, unscaled.
            var locked = false
            if failure == nil, let best = Self.bestFormat(for: device), (try? device.lockForConfiguration()) != nil {
                locked = true
                device.activeFormat = best
                if let range = best.videoSupportedFrameRateRanges.max(by: { $0.maxFrameRate < $1.maxFrameRate }) {
                    device.activeVideoMinFrameDuration = range.minFrameDuration
                    device.activeVideoMaxFrameDuration = range.minFrameDuration
                }
            }
            self.session.commitConfiguration()
            if failure == nil, !self.session.isRunning { self.session.startRunning() }
            // On macOS the lock must be held through startRunning or the session preset overrides the format.
            if locked { device.unlockForConfiguration() }

            let f = device.activeFormat.formatDescription
            let d = CMVideoFormatDescriptionGetDimensions(f)
            dlog("device: \(device.localizedName) format: \(d.width)x\(d.height) running: \(self.session.isRunning) failure: \(failure ?? "none")")
            DispatchQueue.main.async {
                if let failure { self.setStatus("Could not open \(device.localizedName):\n\(failure)") }
            }
        }
    }

    static func bestFormat(for device: AVCaptureDevice) -> AVCaptureDevice.Format? {
        device.formats.max { a, b in
            let da = CMVideoFormatDescriptionGetDimensions(a.formatDescription)
            let db = CMVideoFormatDescriptionGetDimensions(b.formatDescription)
            let pa = Int(da.width) * Int(da.height), pb = Int(db.width) * Int(db.height)
            if pa != pb { return pa < pb }
            let fa = a.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 0
            let fb = b.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 0
            return fa < fb
        }
    }

    // MARK: Frames

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        lock.lock(); latestBuffer = pb; lock.unlock()
        frameCount += 1

        let dims = CMVideoDimensions(width: Int32(CVPixelBufferGetWidth(pb)), height: Int32(CVPixelBufferGetHeight(pb)))
        if dims.width != lastDims.width || dims.height != lastDims.height {
            lastDims = dims
            dlog("receiving frames at \(dims.width)x\(dims.height)")
            DispatchQueue.main.async { self.videoSizeChanged(CGSize(width: Int(dims.width), height: Int(dims.height))) }
        }

        if let path = snapshotPath, !snapshotDone, frameCount >= 45 {
            snapshotDone = true
            let ok = writePNG(to: URL(fileURLWithPath: path))
            dlog("snapshot \(ok ? "written to" : "FAILED for") \(path)")
            if quitAfterSnapshot {
                DispatchQueue.main.async { exit(ok ? 0 : 1) }
            }
        }
    }

    func currentImage() -> CGImage? {
        lock.lock(); let pb = latestBuffer; lock.unlock()
        guard let pb else { return nil }
        let ci = CIImage(cvPixelBuffer: pb)
        return ciContext.createCGImage(ci, from: ci.extent)
    }

    @discardableResult
    func writePNG(to url: URL) -> Bool {
        guard let cg = currentImage(),
              let data = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else { return false }
        return (try? data.write(to: url)) != nil
    }

    @objc func saveSnapshotToDesktop() {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        let url = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ATEM Snapshot \(f.string(from: Date())).png")
        if !writePNG(to: url) { NSSound.beep() }
    }

    @objc func copySnapshot() {
        guard let cg = currentImage() else { NSSound.beep(); return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))])
    }

    // MARK: Sizing

    func fit(_ size: CGSize, into box: CGSize) -> CGSize {
        let s = min(box.width / size.width, box.height / size.height)
        return CGSize(width: floor(size.width * s), height: floor(size.height * s))
    }

    /// Largest content size that fits the window's screen (never upscaled past `limit` if given).
    func maxContentSize(limit: CGSize? = nil) -> CGSize {
        let visible = (window.screen ?? NSScreen.main)?.visibleFrame ?? window.frame
        let chrome = window.frame.height - window.contentLayoutRect.height
        var box = CGSize(width: visible.width, height: visible.height - chrome)
        if let limit { box = CGSize(width: min(box.width, limit.width), height: min(box.height, limit.height)) }
        return fit(videoSize, into: box)
    }

    func setContentSize(_ size: CGSize, animate: Bool = true) {
        guard !window.styleMask.contains(.fullScreen) else { return }
        let visible = (window.screen ?? NSScreen.main)?.visibleFrame ?? window.frame
        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: size))
        // Keep the title bar where it is, then clamp onto the screen.
        frame.origin.x = window.frame.midX - frame.width / 2
        frame.origin.y = window.frame.maxY - frame.height
        frame.origin.x = max(visible.minX, min(frame.origin.x, visible.maxX - frame.width))
        frame.origin.y = max(visible.minY, min(frame.origin.y, visible.maxY - frame.height))
        window.setFrame(frame, display: true, animate: animate)
    }

    func videoSizeChanged(_ size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        videoSize = size
        setStatus("")
        updateTitle()
        window.contentAspectRatio = size
        if !hasSizedForVideo {
            hasSizedForVideo = true
            // First signal: 1:1 in points if it fits, otherwise as large as the screen allows.
            setContentSize(maxContentSize(limit: size), animate: false)
            window.center()
        } else {
            // Source resolution changed: keep the current width, adopt the new aspect ratio.
            let w = window.contentLayoutRect.width
            let target = CGSize(width: w, height: floor(w * size.height / size.width))
            let maxSize = maxContentSize()
            setContentSize(target.height > maxSize.height ? maxSize : target)
        }
    }

    /// Video pixels map 1:1 to display pixels.
    @objc func actualSize() {
        let scale = window.backingScaleFactor
        let native = CGSize(width: videoSize.width / scale, height: videoSize.height / scale)
        setContentSize(maxContentSize(limit: native))
    }

    @objc func halfSize() {
        let scale = window.backingScaleFactor * 2
        setContentSize(CGSize(width: videoSize.width / scale, height: videoSize.height / scale))
    }

    @objc func fitToScreen() { setContentSize(maxContentSize()) }

    @objc func toggleFloat() {
        let on = window.level != .floating
        window.level = on ? .floating : .normal
        floatItem.state = on ? .on : .off
    }

    // Green-button zoom: largest aspect-correct frame on the current screen.
    func windowWillUseStandardFrame(_ window: NSWindow, defaultFrame: NSRect) -> NSRect {
        let content = maxContentSize()
        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: content))
        frame.origin.x = defaultFrame.midX - frame.width / 2
        frame.origin.y = defaultFrame.maxY - frame.height
        return frame
    }

    // Moved to a different display: shrink if the window no longer fits there.
    func windowDidChangeScreen(_ notification: Notification) {
        guard !window.styleMask.contains(.fullScreen), !window.inLiveResize else { return }
        let maxSize = maxContentSize()
        if window.contentLayoutRect.width > maxSize.width + 1 || window.contentLayoutRect.height > maxSize.height + 1 {
            setContentSize(maxSize)
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
