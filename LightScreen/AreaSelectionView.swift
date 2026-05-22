import SwiftUI
import AppKit

class AreaSelectionWindow: NSWindow {
    var onSelection: ((CGRect) -> Void)?
    var onCancel: (() -> Void)?
    
    static func show(completion: @escaping (CGRect) -> Void) {
        let screenRect = NSScreen.main?.frame ?? .zero
        let window = AreaSelectionWindow(
            contentRect: screenRect,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.isOpaque = false
        window.backgroundColor = .clear
        window.level = .modalPanel
        window.ignoresMouseEvents = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.isMovable = false
        window.onSelection = completion
        
        let panel = KeyablePanel()
        panel.selectionWindow = window
        
        let hostingView = NSHostingView(
            rootView: AreaSelectionView { rect in
                completion(rect)
                window.close()
            } onCancel: {
                window.close()
            }
        )
        hostingView.frame = screenRect
        hostingView.autoresizingMask = [.width, .height]
        window.contentView = hostingView
        
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    
    override var canBecomeKey: Bool {
        return true
    }
    
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            self.close()
        }
    }
}

class KeyablePanel: NSPanel {
    weak var selectionWindow: AreaSelectionWindow?
    
    override var canBecomeKey: Bool {
        return true
    }
    
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            selectionWindow?.close()
        }
    }
}

struct AreaSelectionView: View {
    @State private var startPoint: CGPoint?
    @State private var endPoint: CGPoint?
    @State private var isDragging = false
    var onComplete: (CGRect) -> Void
    var onCancel: () -> Void
    
    var selectionRect: CGRect? {
        guard let start = startPoint, let end = endPoint else { return nil }
        return CGRect(
            x: min(start.x, end.x),
            y: min(start.y, end.y),
            width: abs(end.x - start.x),
            height: abs(end.y - start.y)
        )
    }
    
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black.opacity(0.4)
                    .edgesIgnoringSafeArea(.all)
                
                if let rect = selectionRect {
                    Path { path in
                        path.addRect(CGRect(origin: .zero, size: geometry.size))
                        path.addRect(rect)
                    }
                    .fill(style: FillStyle(eoFill: true, antialiased: true))
                    .foregroundColor(.clear)
                    .background(Color.black.opacity(0.4))
                    
                    Rectangle()
                        .stroke(Color.blue, lineWidth: 2)
                        .frame(width: rect.width, height: rect.height)
                        .position(x: rect.midX, y: rect.midY)
                    
                    Text("\(Int(rect.width)) × \(Int(rect.height))")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 5)
                                .fill(Color.black.opacity(0.8))
                        )
                        .position(x: rect.midX, y: max(25, rect.minY - 25))
                }
                
                VStack(spacing: 12) {
                    Text("拖动选择录制区域")
                        .font(.title2)
                        .fontWeight(.semibold)
                        .foregroundColor(.white)
                    
                    Text("按 ESC 取消")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.8))
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
                .background(
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color.black.opacity(0.7))
                )
                .position(x: geometry.size.width / 2, y: 80)
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !isDragging {
                            startPoint = value.location
                            isDragging = true
                        }
                        endPoint = value.location
                    }
                    .onEnded { value in
                        isDragging = false
                        if let rect = selectionRect, rect.width > 30, rect.height > 30 {
                            let screenHeight = geometry.size.height
                            let convertedRect = CGRect(
                                x: rect.minX,
                                y: screenHeight - rect.maxY,
                                width: rect.width,
                                height: rect.height
                            )
                            onComplete(convertedRect)
                        }
                    }
            )
        }
    }
}
