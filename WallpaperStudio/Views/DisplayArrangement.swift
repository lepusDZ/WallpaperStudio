import SwiftUI

struct DisplayArrangement: View {
    let displays: [DisplayDescriptor]

    var body: some View {
        let canvas = displays.reduce(CGRect.null) { $0.union($1.logicalFrame) }
        GeometryReader { proxy in
            let scale = min(proxy.size.width / max(1, canvas.width), proxy.size.height / max(1, canvas.height))
            ZStack(alignment: .topLeading) {
                ForEach(displays) { display in
                    let frame = display.logicalFrame
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.accentColor.opacity(0.25))
                        .overlay { Text(display.name).font(.caption).lineLimit(1).padding(2) }
                        .frame(width: frame.width * scale, height: frame.height * scale)
                        .offset(x: (frame.minX - canvas.minX) * scale, y: (canvas.maxY - frame.maxY) * scale)
                        .accessibilityLabel(display.name)
                }
            }
        }.frame(height: 72)
    }
}
