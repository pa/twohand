// Draws the app icon and the picture behind the DMG window. Run through ./artwork.sh.
import AppKit
import SwiftUI

let out = URL(fileURLWithPath: CommandLine.arguments[1])
let ink = Color(red: 0.11, green: 0.11, blue: 0.12), blue = Color(red: 0.04, green: 0.52, blue: 1)

/// A trackpad in nine parts, with a finger on the first.
struct Icon: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 185, style: .continuous)
                .fill(LinearGradient(colors: [Color(white: 0.24), Color(white: 0.09)], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 185, style: .continuous).strokeBorder(.white.opacity(0.14), lineWidth: 4))
                .frame(width: 824, height: 824)
                .shadow(color: .black.opacity(0.3), radius: 12, y: 10)
            VStack(spacing: 22) {
                ForEach(0..<3) { r in
                    HStack(spacing: 22) {
                        ForEach(0..<3) { c in
                            RoundedRectangle(cornerRadius: 40, style: .continuous)
                                .fill(r == 0 && c == 0 ? AnyShapeStyle(blue) : AnyShapeStyle(.white.opacity(0.13)))
                                .overlay { if r == 0 && c == 0 { Circle().fill(.white).frame(width: 56) } }
                                .frame(width: 190, height: 130)
                        }
                    }
                }
            }
        }.frame(width: 1024, height: 1024)
    }
}

struct Window: View {
    func step(_ n: Int, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(n)").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).frame(width: 24, height: 24).background(Circle().fill(blue))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(ink)
                Text(text).font(.system(size: 12)).foregroundStyle(ink.opacity(0.65))
            }.padding(.top, 3)
        }
    }
    var body: some View {
        ZStack(alignment: .topLeading) {
            Color(white: 0.96)
            Image(systemName: "arrow.right").font(.system(size: 34, weight: .medium)).foregroundStyle(ink.opacity(0.3)).position(x: 330, y: 135)
            VStack(alignment: .leading, spacing: 14) {
                step(1, "Drag Twohand onto Applications", "Then open it from there.")
                step(2, "macOS stops it the first time. Click Done.", "Twohand is not registered with Apple, so macOS asks you to allow it.")
                step(3, "Open System Settings > Privacy & Security", "Scroll down to the message about Twohand and click Open Anyway. You do this once.")
            }
            .padding(20).frame(width: 580, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(.white))
            .offset(x: 40, y: 248)
        }.frame(width: 660, height: 490)
    }
}

@MainActor func save(_ v: some View, _ name: String, scale: CGFloat) {
    let r = ImageRenderer(content: v); r.scale = scale
    let rep = NSBitmapImageRep(cgImage: r.cgImage!)
    try! rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name))
}
MainActor.assumeIsolated {
    for s in [16, 32, 128, 256, 512] {
        save(Icon(), "icon_\(s)x\(s).png", scale: CGFloat(s) / 1024)
        save(Icon(), "icon_\(s)x\(s)@2x.png", scale: CGFloat(s) / 512)
    }
    save(Window(), "dmg.png", scale: 1); save(Window(), "dmg@2x.png", scale: 2)
}
