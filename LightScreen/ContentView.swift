import SwiftUI

struct ContentView: View {
    @EnvironmentObject var screenRecorder: ScreenRecorder
    @State private var maxFileSize: Double = 50
    @State private var showFileSizeSetting = false
    
    var body: some View {
        VStack(spacing: 20) {
            Text("LightScreen")
                .font(.title)
                .fontWeight(.bold)
            
            if screenRecorder.isRecording {
                VStack(spacing: 16) {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(Color.red)
                            .frame(width: 12, height: 12)
                            .opacity(0.8)
                        Text("录制中")
                            .font(.headline)
                            .foregroundColor(.red)
                    }
                    
                    Text(formatTime(screenRecorder.recordingTime))
                        .font(.system(size: 36, weight: .bold, design: .monospaced))
                    
                    Button(action: {
                        screenRecorder.stopRecording()
                    }) {
                        Text("停止录制")
                            .font(.headline)
                            .foregroundColor(.white)
                            .padding(.horizontal, 40)
                            .padding(.vertical, 12)
                            .background(Color.red)
                            .cornerRadius(8)
                    }
                    .buttonStyle(.plain)
                }
            } else {
                VStack(spacing: 16) {
                    Button(action: {
                        screenRecorder.startAreaSelection()
                    }) {
                        Label("选择区域录制", systemImage: "rectangle.dashed")
                            .font(.headline)
                            .foregroundColor(.white)
                            .padding(.horizontal, 40)
                            .padding(.vertical, 16)
                            .background(Color.blue)
                            .cornerRadius(10)
                    }
                    .buttonStyle(.plain)
                    
                    Divider()
                    
                    VStack(alignment: .leading, spacing: 8) {
                        Button(action: {
                            showFileSizeSetting.toggle()
                        }) {
                            HStack {
                                Image(systemName: "gear")
                                Text("设置最大文件大小")
                                Spacer()
                                Text("\(Int(maxFileSize)) MB")
                                    .foregroundColor(.secondary)
                                Image(systemName: showFileSizeSetting ? "chevron.up" : "chevron.down")
                            }
                        }
                        .buttonStyle(.plain)
                        
                        if showFileSizeSetting {
                            VStack(spacing: 8) {
                                Slider(value: $maxFileSize, in: 1...500, step: 1) {
                                    Text("最大文件大小")
                                }
                                HStack {
                                    Text("1 MB")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                    Spacer()
                                    Text("500 MB")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                Text("超过该大小时会自动调整画质")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            .padding(.top, 8)
                        }
                    }
                    .padding()
                    .background(Color(nsColor: .controlBackgroundColor))
                    .cornerRadius(8)
                    
                    if let recordedURL = screenRecorder.recordedFileURL {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("最近录制")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            Text(recordedURL.lastPathComponent)
                                .font(.caption)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                        .background(Color(nsColor: .controlBackgroundColor))
                        .cornerRadius(8)
                    }
                }
            }
            
            Spacer()
            
            Text("文件保存在文稿文件夹中")
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding()
        .frame(width: 320, height: 400)
    }
    
    private func formatTime(_ time: TimeInterval) -> String {
        let minutes = Int(time) / 60
        let seconds = Int(time) % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }
}

struct ContentView_Previews: PreviewProvider {
    static var previews: some View {
        ContentView()
            .environmentObject(ScreenRecorder())
    }
}
