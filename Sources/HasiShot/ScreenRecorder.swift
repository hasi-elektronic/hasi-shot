import AppKit
import AVFoundation
@preconcurrency import ScreenCaptureKit

/// Nimmt einen Bildschirmbereich als MP4 (H.264, 30 fps, ohne Ton) auf.
final class ScreenRecorder: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    static let maxDuration: TimeInterval = 180
    static let frameRate = 30

    private let display: SCDisplay
    private let sourceRect: CGRect      // Punkte, Ursprung oben links des Displays
    private let pixelSize: CGSize
    let outputURL: URL

    private var stream: SCStream?
    private var writer: AVAssetWriter?
    private var input: AVAssetWriterInput?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var firstTimestamp: CMTime?
    private var lastTimestamp: CMTime?
    private let queue = DispatchQueue(label: "de.hasi-elektronic.hasishot.recorder")
    private(set) var failure: Error?

    init(display: SCDisplay, sourceRect: CGRect, scale: CGFloat, outputURL: URL) {
        self.display = display
        self.sourceRect = sourceRect
        // H.264 braucht gerade Kantenlängen
        let w = Int(sourceRect.width * scale) & ~1, h = Int(sourceRect.height * scale) & ~1
        self.pixelSize = CGSize(width: max(2, w), height: max(2, h))
        self.outputURL = outputURL
    }

    func start() async throws {
        let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)
        let bitrate = Int(pixelSize.width * pixelSize.height * CGFloat(Self.frameRate) * 0.12)
        let settings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(pixelSize.width),
            AVVideoHeightKey: Int(pixelSize.height),
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: bitrate,
                AVVideoExpectedSourceFrameRateKey: Self.frameRate,
                AVVideoMaxKeyFrameIntervalKey: Self.frameRate * 2,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            ],
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
        input.expectsMediaDataInRealTime = true
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(pixelSize.width),
            kCVPixelBufferHeightKey as String: Int(pixelSize.height),
        ])
        guard writer.canAdd(input) else { throw CaptureError.failed("Video-Encoder konnte nicht eingerichtet werden") }
        writer.add(input)
        self.writer = writer; self.input = input; self.adaptor = adaptor

        let config = SCStreamConfiguration()
        config.sourceRect = sourceRect
        config.width = Int(pixelSize.width)
        config.height = Int(pixelSize.height)
        config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(Self.frameRate))
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.showsCursor = true
        config.queueDepth = 6
        let filter = SCContentFilter(display: display, excludingWindows: [])
        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        self.stream = stream
        guard writer.startWriting() else { throw writer.error ?? CaptureError.failed("Videodatei konnte nicht angelegt werden") }
        try await stream.startCapture()
    }

    /// Beendet die Aufnahme und liefert die Dauer in Sekunden.
    func stop() async throws -> TimeInterval {
        if let stream { try? await stream.stopCapture() }
        stream = nil
        guard let writer, let input else { return 0 }
        let duration: TimeInterval = await withCheckedContinuation { continuation in
            queue.async {
                let seconds: TimeInterval
                if let first = self.firstTimestamp, let last = self.lastTimestamp { seconds = CMTimeSubtract(last, first).seconds } else { seconds = 0 }
                continuation.resume(returning: seconds)
            }
        }
        if firstTimestamp == nil {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: outputURL)
            throw CaptureError.failed("Es wurden keine Bilder aufgenommen")
        }
        input.markAsFinished()
        await writer.finishWriting()
        if let error = writer.error { throw error }
        return duration
    }

    // MARK: SCStreamOutput

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let statusRaw = attachments.first?[.status] as? Int, statusRaw == SCFrameStatus.complete.rawValue,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer),
              let writer, let input, let adaptor else { return }
        let timestamp = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        if firstTimestamp == nil {
            firstTimestamp = timestamp
            writer.startSession(atSourceTime: timestamp)
        }
        guard input.isReadyForMoreMediaData else { return }
        if adaptor.append(pixelBuffer, withPresentationTime: timestamp) { lastTimestamp = timestamp }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        failure = error
    }
}

/// Steuert eine laufende Aufnahme: Zeit, automatischer Stopp, Abschluss.
@MainActor
final class RecordingSession {
    private let recorder: ScreenRecorder
    private var timer: Timer?
    private let startedAt = Date()
    var onTick: ((TimeInterval) -> Void)?
    var onAutoStop: (() -> Void)?

    init(recorder: ScreenRecorder) {
        self.recorder = recorder
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let elapsed = Date().timeIntervalSince(self.startedAt)
                self.onTick?(elapsed)
                if elapsed >= ScreenRecorder.maxDuration { self.onAutoStop?() }
            }
        }
    }

    var outputURL: URL { recorder.outputURL }

    func stop() async throws -> TimeInterval {
        timer?.invalidate()
        timer = nil
        return try await recorder.stop()
    }

    static func displayID(for screen: NSScreen) async throws -> SCDisplay {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == screen.displayID }) else { throw CaptureError.noDisplays }
        return display
    }

    nonisolated static func formatted(_ seconds: TimeInterval) -> String {
        let s = Int(seconds)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}
