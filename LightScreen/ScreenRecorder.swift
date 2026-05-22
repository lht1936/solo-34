import Foundation
import AVFoundation
import ScreenCaptureKit
import CoreGraphics
import SwiftUI

@MainActor
class ScreenRecorder: ObservableObject {
    @Published var isRecording = false
    @Published var selectedArea: CGRect?
    @Published var recordedFileURL: URL?
    @Published var recordingTime: TimeInterval = 0
    
    private var captureSession: SCStream?
    private var assetWriter: AVAssetWriter?
    private var assetWriterInput: AVAssetWriterInput?
    private var startTime: CMTime?
    private var timer: Timer?
    
    private var availableContent: SCShareableContent?
    
    func requestPermission() async -> Bool {
        do {
            availableContent = try await SCShareableContent.current
            return true
        } catch {
            print("权限请求失败: \(error)")
            return false
        }
    }
    
    func startAreaSelection() {
        AreaSelectionWindow.show { [weak self] rect in
            self?.selectedArea = rect
            self?.startRecording(in: rect)
        }
    }
    
    func startRecording(in rect: CGRect) {
        Task {
            guard await requestPermission() else { return }
            
            let documentsPath = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            let dateFormatter = DateFormatter()
            dateFormatter.dateFormat = "yyyyMMdd_HHmmss"
            let outputURL = documentsPath.appendingPathComponent("recording_\(dateFormatter.string(from: Date())).mp4")
            
            recordedFileURL = outputURL
            
            do {
                assetWriter = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)
                
                let videoSettings: [String: Any] = [
                    AVVideoCodecKey: AVVideoCodecType.h264,
                    AVVideoWidthKey: Int(rect.width),
                    AVVideoHeightKey: Int(rect.height),
                    AVVideoCompressionPropertiesKey: [
                        AVVideoAverageBitRateKey: 5_000_000,
                        AVVideoMaxKeyFrameIntervalKey: 30
                    ] as [String: Any]
                ]
                
                assetWriterInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
                assetWriterInput?.expectsMediaDataInRealTime = true
                
                if let assetWriter = assetWriter, let input = assetWriterInput {
                    if assetWriter.canAdd(input) {
                        assetWriter.add(input)
                    }
                    assetWriter.startWriting()
                }
                
                try await setupScreenCapture(in: rect)
                isRecording = true
                recordingTime = 0
                
                await MainActor.run {
                    self.timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
                        Task { @MainActor in
                            self?.recordingTime += 1
                        }
                    }
                }
                
            } catch {
                print("开始录制失败: \(error)")
            }
        }
    }
    
    private func setupScreenCapture(in rect: CGRect) async throws {
        guard let content = availableContent else { return }
        
        let display = content.displays.first!
        
        let filter = SCContentFilter(display: display, excludingWindows: [])
        let configuration = SCStreamConfiguration()
        
        configuration.width = Int(rect.width * 2)
        configuration.height = Int(rect.height * 2)
        configuration.sourceRect = CGRect(
            x: rect.origin.x / display.frame.width,
            y: rect.origin.y / display.frame.height,
            width: rect.width / display.frame.width,
            height: rect.height / display.frame.height
        )
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.showsCursor = true
        
        let stream = SCStream(filter: filter, configuration: configuration, delegate: nil)
        captureSession = stream
        
        let output = StreamOutput { [weak self] sampleBuffer in
            self?.processSampleBuffer(sampleBuffer)
        }
        
        try stream.addStreamOutput(output, type: .screen, sampleHandlerQueue: DispatchQueue(label: "captureQueue"))
        try await stream.startCapture()
    }
    
    private func processSampleBuffer(_ sampleBuffer: CMSampleBuffer) {
        guard let assetWriter = assetWriter,
              let input = assetWriterInput,
              CMSampleBufferDataIsReady(sampleBuffer) else { return }
        
        if startTime == nil {
            startTime = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
            assetWriter.startSession(atSourceTime: startTime!)
        }
        
        if input.isReadyForMoreMediaData {
            input.append(sampleBuffer)
        }
    }
    
    func stopRecording() {
        timer?.invalidate()
        timer = nil
        isRecording = false
        
        Task {
            do {
                try await captureSession?.stopCapture()
            } catch {
                print("停止录制失败: \(error)")
            }
            captureSession = nil
            
            assetWriterInput?.markAsFinished()
            await assetWriter?.finishWriting()
            
            startTime = nil
            assetWriter = nil
            assetWriterInput = nil
            
            await MainActor.run {
                if let url = recordedFileURL {
                    VideoEditorWindow.show(with: url)
                }
            }
        }
    }
}

class StreamOutput: NSObject, SCStreamOutput {
    var handler: (CMSampleBuffer) -> Void
    
    init(handler: @escaping (CMSampleBuffer) -> Void) {
        self.handler = handler
    }
    
    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of outputType: SCStreamOutputType) {
        handler(sampleBuffer)
    }
}
