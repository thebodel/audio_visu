import ScreenCaptureKit
import AVFoundation
import Combine
import Accelerate

final class AppAudioCapture: NSObject, ObservableObject, SCStreamOutput {
    private let bandCount = 5
    private let fftSize = 2_048
    private let audioProcessingQueue = DispatchQueue(label: "widget.audio.processing")

    private var stream: SCStream?
    @Published var currentLevel: Float = 0
    @Published var currentBands: [Float] = Array(repeating: 0, count: 5)
    private var smoothedBands: [Float] = Array(repeating: 0, count: 5)
    private var peakLevel: Float = 0.12
    
    func startCapturing(appName: String) async throws {
        let shareable = try await SCShareableContent.current
        
        guard let display = shareable.displays.first else { return }
        guard let app = shareable.applications.first(where: { $0.applicationName == appName }) else {
            print("Приложение не найдено")
            return
        }
        
        let filter = SCContentFilter(display: display, including: [app], exceptingWindows: [])
        
        let config = SCStreamConfiguration()
        config.capturesAudio = true
        config.excludesCurrentProcessAudio = true
        
        let stream = SCStream(filter: filter, configuration: config, delegate: nil)
        try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: audioProcessingQueue)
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
        guard let bands = audioBands(from: sampleBuffer) else { return }

        DispatchQueue.main.async {
            self.smoothedBands = zip(self.smoothedBands, bands).map { previous, next in
                let factor: Float = next > previous ? 0.6 : 0.28
                return previous + (next - previous) * factor
            }

            self.currentBands = self.smoothedBands
            self.currentLevel = self.smoothedBands.reduce(0, +) / Float(self.smoothedBands.count)
        }
    }
    
    private func audioBands(from sampleBuffer: CMSampleBuffer) -> [Float]? {
        var bands: [Float]?

        do {
            try sampleBuffer.withAudioBufferList { audioBufferList, _ in
                let buffers = audioBufferList

                guard let streamDescriptionPointer = CMAudioFormatDescriptionGetStreamBasicDescription(
                    CMSampleBufferGetFormatDescription(sampleBuffer)!
                ) else {
                    return
                }

                let streamDescription = streamDescriptionPointer.pointee
                let sampleRate = max(Float(streamDescription.mSampleRate), 1)
                let channelCount = max(buffers.count, 1)

                guard let firstBuffer = buffers.first else { return }
                let sampleCount = Int(firstBuffer.mDataByteSize) / MemoryLayout<Float>.size
                let usableCount = min(sampleCount, fftSize)
                guard usableCount >= 32 else { return }

                var samples = Array(repeating: Float(0), count: fftSize)

                for buffer in buffers {
                    guard let data = buffer.mData?.assumingMemoryBound(to: Float.self) else {
                        continue
                    }

                    let count = min(Int(buffer.mDataByteSize) / MemoryLayout<Float>.size, usableCount)
                    for index in 0..<count {
                        samples[index] += data[index]
                    }
                }

                let scale = 1 / Float(channelCount)
                for index in 0..<usableCount {
                    samples[index] *= scale
                }

                var window = Array(repeating: Float(0), count: fftSize)
                vDSP_hann_window(&window, vDSP_Length(fftSize), Int32(vDSP_HANN_NORM))
                vDSP_vmul(samples, 1, window, 1, &samples, 1, vDSP_Length(fftSize))

                let log2n = vDSP_Length(log2(Float(fftSize)))
                guard let fftSetup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2)) else {
                    return
                }
                defer { vDSP_destroy_fftsetup(fftSetup) }

                var real = Array(repeating: Float(0), count: fftSize / 2)
                var imag = Array(repeating: Float(0), count: fftSize / 2)

                real.withUnsafeMutableBufferPointer { realPtr in
                    imag.withUnsafeMutableBufferPointer { imagPtr in
                        var splitComplex = DSPSplitComplex(realp: realPtr.baseAddress!, imagp: imagPtr.baseAddress!)

                        samples.withUnsafeBufferPointer { samplesPtr in
                            samplesPtr.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: fftSize / 2) { complexPtr in
                                vDSP_ctoz(complexPtr, 2, &splitComplex, 1, vDSP_Length(fftSize / 2))
                            }
                        }

                        vDSP_fft_zrip(fftSetup, &splitComplex, 1, log2n, FFTDirection(FFT_FORWARD))
                    }
                }

                var magnitudes = Array(repeating: Float(0), count: fftSize / 2)
                real.withUnsafeMutableBufferPointer { realPtr in
                    imag.withUnsafeMutableBufferPointer { imagPtr in
                        var splitComplex = DSPSplitComplex(realp: realPtr.baseAddress!, imagp: imagPtr.baseAddress!)
                        vDSP_zvmags(&splitComplex, 1, &magnitudes, 1, vDSP_Length(fftSize / 2))
                    }
                }

                let frequencyStep = sampleRate / Float(fftSize)
                let edges: [Float] = [40, 160, 400, 1_250, 4_000, min(12_000, sampleRate / 2)]
                var result = Array(repeating: Float(0), count: bandCount)

                for band in 0..<bandCount {
                    let startFrequency = edges[band]
                    let endFrequency = edges[band + 1]
                    let startBin = max(1, Int(startFrequency / frequencyStep))
                    let endBin = min(magnitudes.count, max(startBin + 1, Int(endFrequency / frequencyStep)))
                    guard endBin > startBin else { continue }

                    var meanPower: Float = 0
                    magnitudes[startBin..<endBin].withContiguousStorageIfAvailable { storage in
                        vDSP_meanv(storage.baseAddress!, 1, &meanPower, vDSP_Length(storage.count))
                    }

                    result[band] = sqrt(meanPower)
                }

                let framePeak = max(result.max() ?? 0, 0.0001)
                peakLevel = max(framePeak, peakLevel * 0.92)
                result = result.map { min(max($0 / peakLevel, 0), 1) }
                bands = result
            }
        } catch {
            print("Ошибка чтения аудио-буфера:", error)
            return nil
        }

        return bands
    }
}
