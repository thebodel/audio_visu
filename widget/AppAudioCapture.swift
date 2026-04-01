import ScreenCaptureKit
import AVFoundation

final class AppAudioCapture: NSObject, SCStreamOutput {
    private var stream: SCStream?

    func startCapturing(appName: String) async throws {
        let shareable = try await SCShareableContent.current

        guard let display = shareable.displays.first else {
            print("Нет доступного display")
            return
        }

        guard let app = shareable.applications.first(where: { $0.applicationName == appName }) else {
            print("Приложение \(appName) не найдено")
            return
        }

        let filter = SCContentFilter(display: display,
                                     including: [app],
                                     exceptingWindows: [])

        let config = SCStreamConfiguration()
        config.capturesAudio = true
        config.excludesCurrentProcessAudio = true

        let stream = SCStream(filter: filter, configuration: config, delegate: nil)
        try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: .main)
        try await stream.startCapture()

        self.stream = stream
    }

    func stopCapturing() async throws {
        try await stream?.stopCapture()
    }

    func stream(_ stream: SCStream,
                didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
                of outputType: SCStreamOutputType) {
        guard outputType == .audio else { return }
        print("Пришел аудио-буфер")
    }
}