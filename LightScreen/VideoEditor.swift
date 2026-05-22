import Foundation
import AVFoundation
import CoreImage
import SwiftUI

@MainActor
class VideoEditor: ObservableObject {
    @Published var videoURL: URL?
    @Published var trimRange: ClosedRange<Double> = 0...1
    @Published var speedRate: Double = 1.0
    @Published var textOverlays: [TextOverlay] = []
    @Published var isProcessing = false
    @Published var progress: Double = 0
    @Published var videoDuration: Double = 0
    
    func loadVideo(url: URL) async {
        videoURL = url
        let asset = AVAsset(url: url)
        do {
            videoDuration = try await asset.load(.duration).seconds
            trimRange = 0...videoDuration
        } catch {
            print("加载视频失败: \(error)")
        }
    }
    
    func addTextOverlay(_ text: String, at position: CGPoint, fontSize: CGFloat = 24, color: NSColor = .white) {
        let overlay = TextOverlay(
            id: UUID(),
            text: text,
            position: position,
            fontSize: fontSize,
            color: CIColor(color: color) ?? CIColor.white,
            startTime: trimRange.lowerBound,
            endTime: trimRange.upperBound
        )
        textOverlays.append(overlay)
    }
    
    func removeTextOverlay(_ id: UUID) {
        textOverlays.removeAll { $0.id == id }
    }
    
    func exportVideo(maxFileSize: Int? = nil) async throws -> URL {
        isProcessing = true
        progress = 0
        defer { isProcessing = false }
        
        guard let videoURL = videoURL else { throw NSError(domain: "VideoEditor", code: -1, userInfo: [NSLocalizedDescriptionKey: "没有视频"]) }
        
        let documentsPath = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyyMMdd_HHmmss"
        let outputURL = documentsPath.appendingPathComponent("edited_\(dateFormatter.string(from: Date())).mp4")
        
        let asset = AVAsset(url: videoURL)
        let composition = AVMutableComposition()
        
        let videoTrack = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
        let sourceVideoTrack = try await asset.load(.tracks).first { $0.mediaType == .video }
        
        guard let sourceVideoTrack = sourceVideoTrack, let videoTrack = videoTrack else {
            throw NSError(domain: "VideoEditor", code: -2, userInfo: [NSLocalizedDescriptionKey: "无法获取视频轨道"])
        }
        
        let startTime = CMTime(seconds: trimRange.lowerBound, preferredTimescale: 600)
        let endTime = CMTime(seconds: trimRange.upperBound, preferredTimescale: 600)
        let timeRange = CMTimeRange(start: startTime, end: endTime)
        
        try videoTrack.insertTimeRange(timeRange, of: sourceVideoTrack, at: .zero)
        
        if speedRate != 1.0 {
            let scaledDuration = CMTimeMultiplyByFloat64(videoTrack.timeRange.duration, multiplier: 1.0 / Float64(speedRate))
            videoTrack.scaleTimeRange(videoTrack.timeRange, toDuration: scaledDuration)
        }
        
        var bitRate: Int = 5_000_000
        if let maxSize = maxFileSize {
            let duration = composition.duration.seconds
            let targetBitRate = Int(Double(maxSize * 8 * 1024 * 1024) / duration)
            bitRate = min(targetBitRate, 10_000_000)
        }
        
        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: try await sourceVideoTrack.load(.naturalSize).width,
            AVVideoHeightKey: try await sourceVideoTrack.load(.naturalSize).height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: bitRate
            ]
        ]
        
        let outputSettings = videoSettings
        
        let exportSession = AssetExportSession(asset: composition, videoOutputSettings: outputSettings)
        exportSession.textOverlays = textOverlays
        
        let exportProgress = try await exportSession.export(to: outputURL)
        
        for await progress in exportProgress {
            self.progress = progress
        }
        
        return outputURL
    }
}

struct TextOverlay: Identifiable {
    let id: UUID
    let text: String
    let position: CGPoint
    let fontSize: CGFloat
    let color: CIColor
    let startTime: TimeInterval
    let endTime: TimeInterval
}

class AssetExportSession {
    let asset: AVAsset
    let videoOutputSettings: [String: Any]
    var textOverlays: [TextOverlay] = []
    
    init(asset: AVAsset, videoOutputSettings: [String: Any]) {
        self.asset = asset
        self.videoOutputSettings = videoOutputSettings
    }
    
    func export(to outputURL: URL) async throws -> AsyncStream<Double> {
        if FileManager.default.fileExists(atPath: outputURL.path) {
            try FileManager.default.removeItem(at: outputURL)
        }
        
        let reader = try AVAssetReader(asset: asset)
        let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)
        
        let videoTrack = try await asset.load(.tracks).first { $0.mediaType == .video }!
        let videoSize = try await videoTrack.load(.naturalSize)
        
        let outputSettings = videoOutputSettings
        
        let readerOutput = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ])
        reader.add(readerOutput)
        
        let writerInput = AVAssetWriterInput(mediaType: .video, outputSettings: outputSettings)
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: writerInput, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: videoSize.width,
            kCVPixelBufferHeightKey as String: videoSize.height
        ])
        writer.add(writerInput)
        
        reader.startReading()
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)
        
        return AsyncStream { continuation in
            Task {
                let context = CIContext()
                let duration = asset.duration.seconds
                var frameCount = 0
                
                while reader.status == .reading {
                    if let sampleBuffer = readerOutput.copyNextSampleBuffer() {
                        let presentationTime = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
                        
                        if let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) {
                            var outputPixelBuffer: CVPixelBuffer?
                            CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &outputPixelBuffer)
                            
                            if let outputPixelBuffer = outputPixelBuffer {
                                let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
                                
                                let currentTime = presentationTime.seconds
                                let filteredImage = self.addTextOverlays(to: ciImage, at: currentTime, videoSize: videoSize)
                                
                                context.render(filteredImage, to: outputPixelBuffer)
                                
                                while !writerInput.isReadyForMoreMediaData {
                                    try? await Task.sleep(nanoseconds: 10_000_000)
                                }
                                
                                adaptor.append(outputPixelBuffer, withPresentationTime: presentationTime)
                                
                                frameCount += 1
                                if frameCount % 10 == 0 {
                                    let progress = currentTime / duration
                                    continuation.yield(progress)
                                }
                            }
                        }
                    } else {
                        break
                    }
                }
                
                writerInput.markAsFinished()
                await writer.finishWriting()
                reader.cancelReading()
                
                continuation.yield(1.0)
                continuation.finish()
            }
        }
    }
    
    private func addTextOverlays(to image: CIImage, at time: TimeInterval, videoSize: CGSize) -> CIImage {
        var result = image
        
        for overlay in textOverlays {
            if time >= overlay.startTime && time <= overlay.endTime {
                let textImage = createTextImage(text: overlay.text, fontSize: overlay.fontSize, color: overlay.color)
                let x = overlay.position.x - textImage.extent.width / 2
                let y = videoSize.height - overlay.position.y - textImage.extent.height / 2
                let transformed = textImage.transformed(by: CGAffineTransform(translationX: x, y: y))
                result = transformed.composited(over: result)
            }
        }
        
        return result
    }
    
    private func createTextImage(text: String, fontSize: CGFloat, color: CIColor) -> CIImage {
        let font = NSFont.boldSystemFont(ofSize: fontSize)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: NSColor(ciColor: color)
        ]
        
        let size = (text as NSString).size(withAttributes: attributes)
        let image = NSImage(size: size)
        image.lockFocus()
        (text as NSString).draw(at: .zero, withAttributes: attributes)
        image.unlockFocus()
        
        let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil)!
        return CIImage(cgImage: cgImage)
    }
}
