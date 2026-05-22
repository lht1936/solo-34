import SwiftUI
import AVKit
import AppKit

class VideoEditorWindow: NSWindowController {
    static func show(with videoURL: URL) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 700),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.center()
        window.title = "视频编辑"
        
        let videoEditor = VideoEditor()
        let gifConverter = GIFConverter()
        
        let contentView = VideoEditorView(videoURL: videoURL)
            .environmentObject(videoEditor)
            .environmentObject(gifConverter)
        
        window.contentView = NSHostingView(rootView: contentView)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        
        Task {
            await videoEditor.loadVideo(url: videoURL)
        }
    }
}

struct VideoEditorView: View {
    let videoURL: URL
    @EnvironmentObject var videoEditor: VideoEditor
    @EnvironmentObject var gifConverter: GIFConverter
    @State private var player: AVPlayer?
    @State private var isPlaying = false
    @State private var currentTime: Double = 0
    @State private var showTextInput = false
    @State private var newText = ""
    @State private var maxFileSize: Double = 50
    @State private var exportFormat: ExportFormat = .mp4
    @State private var exportMessage = ""
    @State private var trimStart: Double = 0
    @State private var trimEnd: Double = 0
    
    enum ExportFormat {
        case mp4, gif
    }
    
    var body: some View {
        VStack(spacing: 16) {
            videoPlayerSection
            
            Divider()
            
            editingControlsSection
            
            Divider()
            
            exportSection
        }
        .padding()
        .onAppear {
            player = AVPlayer(url: videoURL)
            trimStart = videoEditor.trimRange.lowerBound
            trimEnd = videoEditor.trimRange.upperBound
        }
        .onChange(of: trimStart) { newValue in
            videoEditor.trimRange = newValue...trimEnd
        }
        .onChange(of: trimEnd) { newValue in
            videoEditor.trimRange = trimStart...newValue
        }
        .onChange(of: videoEditor.videoDuration) { newValue in
            trimEnd = newValue
        }
        .sheet(isPresented: $showTextInput) {
            textInputSheet
        }
    }
    
    private var videoPlayerSection: some View {
        Group {
            if let player = player {
                VideoPlayer(player: player)
                    .frame(height: 300)
                    .cornerRadius(12)
                    .overlay(
                        GeometryReader { geometry in
                            Color.clear
                                .onTapGesture { location in
                                    if showTextInput && !newText.isEmpty {
                                        videoEditor.addTextOverlay(newText, at: location)
                                        newText = ""
                                        showTextInput = false
                                    }
                                }
                        }
                    )
                
                HStack {
                    Button(action: {
                        if isPlaying {
                            player.pause()
                        } else {
                            player.play()
                        }
                        isPlaying.toggle()
                    }) {
                        Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                            .font(.title2)
                    }
                    .buttonStyle(.plain)
                    
                    Text(formatTime(currentTime))
                        .font(.caption)
                        .monospacedDigit()
                    
                    Slider(value: $currentTime, in: 0...videoEditor.videoDuration) { editing in
                        if !editing {
                            player.seek(to: CMTime(seconds: currentTime, preferredTimescale: 600))
                        }
                    }
                    
                    Text(formatTime(videoEditor.videoDuration))
                        .font(.caption)
                        .monospacedDigit()
                }
            }
        }
    }
    
    private var editingControlsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("编辑工具")
                .font(.headline)
            
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("裁剪范围")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    HStack {
                        TextField("开始", value: $trimStart, formatter: NumberFormatter())
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 80)
                        Text("-")
                        TextField("结束", value: $trimEnd, formatter: NumberFormatter())
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 80)
                        Text("秒")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                
                VStack(alignment: .leading, spacing: 4) {
                    Text("播放速度")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    Picker("速度", selection: $videoEditor.speedRate) {
                        Text("0.5x").tag(0.5)
                        Text("1x").tag(1.0)
                        Text("1.5x").tag(1.5)
                        Text("2x").tag(2.0)
                        Text("3x").tag(3.0)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 200)
                }
            }
            
            HStack(spacing: 12) {
                Button(action: {
                    showTextInput = true
                }) {
                    Label("添加文字", systemImage: "text.badge.plus")
                }
                
                if !videoEditor.textOverlays.isEmpty {
                    Menu {
                        ForEach(videoEditor.textOverlays) { overlay in
                            Button(overlay.text) {
                                videoEditor.removeTextOverlay(overlay.id)
                            }
                        }
                    } label: {
                        Label("移除文字 (\(videoEditor.textOverlays.count))", systemImage: "text.badge.minus")
                    }
                }
            }
        }
    }
    
    private var exportSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("导出")
                .font(.headline)
            
            HStack(spacing: 16) {
                Picker("格式", selection: $exportFormat) {
                    Text("MP4").tag(ExportFormat.mp4)
                    Text("GIF").tag(ExportFormat.gif)
                }
                .pickerStyle(.segmented)
                .frame(width: 150)
                
                VStack(alignment: .leading, spacing: 4) {
                    Text("最大文件大小: \(Int(maxFileSize)) MB")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Slider(value: $maxFileSize, in: 1...500, step: 5)
                        .frame(width: 200)
                }
            }
            
            HStack(spacing: 12) {
                Button(action: exportVideo) {
                    Label("导出视频", systemImage: "square.and.arrow.down")
                        .font(.headline)
                }
                .disabled(videoEditor.isProcessing || gifConverter.isConverting)
                
                if videoEditor.isProcessing || gifConverter.isConverting {
                    ProgressView(value: videoEditor.isProcessing ? videoEditor.progress : gifConverter.progress)
                        .frame(width: 150)
                }
                
                if !exportMessage.isEmpty {
                    Text(exportMessage)
                        .font(.caption)
                        .foregroundColor(.green)
                }
            }
        }
    }
    
    private var textInputSheet: some View {
        VStack(spacing: 16) {
            Text("添加文字标注")
                .font(.headline)
            
            TextField("输入文字", text: $newText)
                .textFieldStyle(.roundedBorder)
                .frame(width: 250)
            
            Text("点击视频画面放置文字")
                .font(.caption)
                .foregroundColor(.secondary)
            
            HStack {
                Button("取消") {
                    showTextInput = false
                    newText = ""
                }
                Button("完成") {
                    showTextInput = false
                }
                .disabled(newText.isEmpty)
            }
        }
        .padding()
        .frame(width: 300)
    }
    
    private func exportVideo() {
        Task {
            do {
                let outputURL: URL
                
                if exportFormat == .gif {
                    outputURL = try await gifConverter.convertVideoToGIF(
                        videoURL: videoURL,
                        fps: 10,
                        maxFileSize: Int(maxFileSize)
                    )
                } else {
                    outputURL = try await videoEditor.exportVideo(
                        maxFileSize: Int(maxFileSize)
                    )
                }
                
                exportMessage = "已保存到: \(outputURL.lastPathComponent)"
                
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                    exportMessage = ""
                }
                
                NSWorkspace.shared.activateFileViewerSelecting([outputURL])
            } catch {
                exportMessage = "导出失败: \(error.localizedDescription)"
            }
        }
    }
    
    private func formatTime(_ time: Double) -> String {
        let minutes = Int(time) / 60
        let seconds = Int(time) % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }
}
