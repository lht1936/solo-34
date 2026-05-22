import SwiftUI
import AppKit

class AreaSelectionWindow: NSWindow {
    var onSelection: ((CGRect) -> Void)?
    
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
        window.level = .screenSaver
        window.ignoresMouseEvents = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.onSelection = completion
        
        let hostingView = NSHostingView(rootView: AreaSelectionView { rect in
            completion(rect)
            window.close()
        })
        hostingView.frame = screenRect
        window.contentView = hostingView
        
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

struct AreaSelectionView: View {
    @State private var startPoint: CGPoint?
    @State private var endPoint: CGPoint?
    var onComplete: (CGRect) -> Void
    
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
                Color.black.opacity(0.5)
                    .edgesIgnoringSafeArea(.all)
                
                if let rect = selectionRect {
                    Path { path in
                        path.addRect(geometry.frame(in: .global))
                        path.addRect(rect)
                    }
                    .fill(style: FillStyle(eoFill: true))
                    .foregroundColor(.clear)
                    .background(Color.black.opacity(0.5))
                    
                    Rectangle()
                        .stroke(Color.blue, lineWidth: 2)
                        .frame(width: rect.width, height: rect.height)
                        .position(x: rect.midX, y: rect.midY)
                    
                    Text("\(Int(rect.width)) x \(Int(rect.height))")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.white)
                        .padding(6)
                        .background(Color.black.opacity(0.7))
                        .cornerRadius(4)
                        .position(x: rect.midX, y: rect.minY - 20)
                }
                
                VStack {
                    Text("拖动选择录制区域")
                        .font(.title2)
                        .fontWeight(.semibold)
                        .foregroundColor(.white)
                        .padding()
                        .background(Color.black.opacity(0.6))
                        .cornerRadius(8)
                    Spacer()
                }
                .padding(.top, 40)
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if startPoint == nil {
                            startPoint = value.location
                        }
                        endPoint = value.location
                    }
                    .onEnded { _ in
                        if let rect = selectionRect, rect.width > 50, rect.height > 50 {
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
