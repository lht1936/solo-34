import Foundation
import AVFoundation
import ImageIO
import UniformTypeIdentifiers
import MobileCoreServices

@MainActor
class GIFConverter: ObservableObject {
    @Published var isConverting = false
    @Published var progress: Double = 0
    
    func convertVideoToGIF(videoURL: URL, fps: Int = 10, maxFileSize: Int? = nil) async throws -> URL {
        isConverting = true
        progress = 0
        defer { isConverting = false }
        
        let documentsPath = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyyMMdd_HHmmss"
        let outputURL = documentsPath.appendingPathComponent("output_\(dateFormatter.string(from: Date())).gif")
        
        let asset = AVAsset(url: videoURL)
        let duration = try await asset.load(.duration).seconds
        
        var targetFps = fps
        if let maxSize = maxFileSize {
            let estimatedFrames = duration * Double(fps)
            let estimatedSizePerFrame = Double(maxSize * 1024 * 1024) / estimatedFrames
            
            if estimatedSizePerFrame < 5000 {
                targetFps = max(5, Int(Double(maxSize * 1024 * 1024) / 5000.0 / duration))
            }
        }
        
        let tracks = try await asset.load(.tracks)
        guard let videoTrack = tracks.first(where: { $0.mediaType == .video }) else {
            throw NSError(domain: "GIFConverter", code: -1, userInfo: [NSLocalizedDescriptionKey: "无法获取视频轨道"])
        }
        
        let videoSize = try await videoTrack.load(.naturalSize)
        
        var scale: CGFloat = 1.0
        if let maxSize = maxFileSize {
            let pixelCount = videoSize.width * videoSize.height
            let targetPixels = CGFloat(maxSize * 1024 * 1024 * 8) / 20.0
            
            if pixelCount > targetPixels {
                scale = sqrt(targetPixels / pixelCount)
            }
        }
        
        let outputSize = CGSize(width: videoSize.width * scale, height: videoSize.height * scale)
        
        let frameInterval = 1.0 / Double(targetFps)
        var times: [CMTime] = []
        var currentTime: Double = 0
        
        while currentTime < duration {
            times.append(CMTime(seconds: currentTime, preferredTimescale: 600))
            currentTime += frameInterval
        }
        
        guard let destination = CGImageDestinationCreateWithURL(outputURL as CFURL, kUTTypeGIF, times.count, nil) else {
            throw NSError(domain: "GIFConverter", code: -2, userInfo: [NSLocalizedDescriptionKey: "无法创建 GIF 目标"])
        }
        
        let gifProperties: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFLoopCount: 0
            ] as CFDictionary
        ]
        CGImageDestinationSetProperties(destination, gifProperties as CFDictionary)
        
        let generator = AVAssetImageGenerator(asset: asset)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = outputSize
        
        let frameProperties: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFDelayTime: frameInterval
            ] as CFDictionary
        ]
        
        for (index, time) in times.enumerated() {
            do {
                let cgImage = try await generator.image(at: time).image
                let resizedImage = resizeImage(cgImage, to: outputSize)
                CGImageDestinationAddImage(destination, resizedImage, frameProperties as CFDictionary)
                
                progress = Double(index + 1) / Double(times.count)
            } catch {
                print("生成帧失败: \(error)")
            }
        }
        
        if CGImageDestinationFinalize(destination) {
            return outputURL
        } else {
            throw NSError(domain: "GIFConverter", code: -3, userInfo: [NSLocalizedDescriptionKey: "GIF 生成失败"])
        }
    }
    
    private func resizeImage(_ image: CGImage, to size: CGSize) -> CGImage {
        let context = CGContext(
            data: nil,
            width: Int(size.width),
            height: Int(size.height),
            bitsPerComponent: image.bitsPerComponent,
            bytesPerRow: 0,
            space: image.colorSpace ?? CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: image.bitmapInfo.rawValue
        )
        
        context?.interpolationQuality = .high
        context?.draw(image, in: CGRect(origin: .zero, size: size))
        
        return context?.makeImage() ?? image
    }
    
    func calculateQualityForFileSize(duration: Double, resolution: CGSize, maxFileSizeMB: Int) -> (fps: Int, scale: CGFloat) {
        let targetBytes = Double(maxFileSizeMB) * 1024 * 1024
        
        var fps = 10
        var scale: CGFloat = 1.0
        
        let bytesPerFrame = targetBytes / (duration * Double(fps))
        let pixelsPerFrame = resolution.width * resolution.height * scale * scale
        
        let bytesPerPixel = bytesPerFrame / pixelsPerFrame
        
        if bytesPerPixel < 0.5 {
            scale = sqrt((targetBytes * 0.5) / (duration * Double(fps) * resolution.width * resolution.height))
        }
        
        if scale < 0.5 {
            scale = 0.5
            fps = max(5, Int(targetBytes * 0.5 / (duration * scale * scale * resolution.width * resolution.height)))
        }
        
        return (fps, scale)
    }
}
