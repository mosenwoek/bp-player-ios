//
//  ServerIcons.swift
//  BP Player for iOS
//
//  照搬 Android 的 17 个内置服务器图标（GIF 动画）。
//  对应 Android: ServerIconStore.java (706 行) + assets/server-icons-local/
//
//  iOS 用 UIImageView + animatedImage 播 GIF，和 Android 的
//  AnimatedImageDrawable 行为一致。
//

import SwiftUI
#if canImport(UIKit)
import UIKit
import ImageIO
#endif

// MARK: - 内置图标库

public enum BuiltinServerIcons {

    /// 与 APK 里 assets/server-icons-local/ 下的文件名完全一致
    public static let ids: [String] = [
        "1000024167", "1000024175", "1000024176", "1000024177", "1000024178",
        "1000024179", "1000024181", "1000024182", "1000024183", "1000024184",
        "1000024185", "1000024186", "1000024187", "1000024188", "1000024189",
        "1000024190"
    ]

    /// 从 bundle 里取 GIF 原始数据
    public static func data(_ id: String) -> Data? {
        guard let url = Bundle.main.url(forResource: id,
                                        withExtension: "gif",
                                        subdirectory: "AndroidAssets/server-icons-local")
                ?? Bundle.main.url(forResource: id, withExtension: "gif") else {
            return nil
        }
        return try? Data(contentsOf: url)
    }

    #if canImport(UIKit)
    /// GIF → 动画 UIImage
    public static func image(_ id: String) -> UIImage? {
        guard let data = data(id) else { return nil }
        return animatedImage(data: data)
    }

    static func animatedImage(data: Data) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let count = CGImageSourceGetCount(source)
        guard count > 1 else {
            guard let cg = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
            return UIImage(cgImage: cg)
        }

        var frames: [UIImage] = []
        var duration: Double = 0
        for i in 0..<count {
            guard let cg = CGImageSourceCreateImageAtIndex(source, i, nil) else { continue }
            frames.append(UIImage(cgImage: cg))
            if let props = CGImageSourceCopyPropertiesAtIndex(source, i, nil) as? [String: Any],
               let gif = props[kCGImagePropertyGIFDictionary as String] as? [String: Any] {
                let delay = (gif[kCGImagePropertyGIFUnclampedDelayTime as String] as? Double)
                    ?? (gif[kCGImagePropertyGIFDelayTime as String] as? Double)
                    ?? 0.1
                duration += max(delay, 0.02)
            }
        }
        guard !frames.isEmpty else { return nil }
        return UIImage.animatedImage(with: frames, duration: max(duration, 0.1))
    }
    #endif
}

// MARK: - 图标视图（SwiftUI 包装）

#if canImport(UIKit)
public struct AnimatedServerIcon: UIViewRepresentable {
    public let id: String
    public var contentMode: UIView.ContentMode

    public init(id: String, contentMode: UIView.ContentMode = .scaleAspectFill) {
        self.id = id
        self.contentMode = contentMode
    }

    public func makeUIView(context: Context) -> UIImageView {
        let v = UIImageView()
        v.contentMode = contentMode
        v.clipsToBounds = true
        v.image = BuiltinServerIcons.image(id)
        return v
    }

    public func updateUIView(_ uiView: UIImageView, context: Context) {
        if uiView.image == nil {
            uiView.image = BuiltinServerIcons.image(id)
        }
    }
}
#endif

// MARK: - 服务器图标选择器（对应 ServerIconsActivity）

struct ServerIconPicker: View {
    @Environment(\.bpTheme) private var theme
    @Environment(\.dismiss) private var dismiss

    let serverId: String
    let onPick: (String?) -> Void

    @State private var selected: String?

    private let columns = [GridItem(.adaptive(minimum: 68, maximum: 84), spacing: 12)]

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 12) {
                    // 不用图标
                    Button {
                        selected = nil
                    } label: {
                        VStack(spacing: 5) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(theme.card)
                                    .frame(width: 64, height: 64)
                                LucideGlyph(.xmark, size: 20, color: theme.textMute)
                            }
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(selected == nil ? theme.accent : .clear,
                                                  lineWidth: 2)
                            )
                            Text("默认").font(.system(size: 9)).foregroundStyle(theme.textMute)
                        }
                    }
                    .buttonStyle(.plain)

                    ForEach(BuiltinServerIcons.ids, id: \.self) { id in
                        Button {
                            selected = id
                        } label: {
                            VStack(spacing: 5) {
                                #if canImport(UIKit)
                                AnimatedServerIcon(id: id)
                                    .frame(width: 64, height: 64)
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                #else
                                RoundedRectangle(cornerRadius: 14).fill(theme.card)
                                    .frame(width: 64, height: 64)
                                #endif
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .strokeBorder(selected == id ? theme.accent : .clear,
                                                          lineWidth: 2)
                                    )
                                Text(id.suffix(3)).font(.system(size: 8, design: .monospaced))
                                    .foregroundStyle(theme.textMute)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(18)
            }
            .background(theme.bg.ignoresSafeArea())
            .navigationTitle("选择服务器图标")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        onPick(selected)
                        dismiss()
                    }
                }
            }
            .onAppear { selected = ServerIconStorage.stored(serverId) }
        }
    }
}

// MARK: - 图标存储

enum ServerIconStorage {
    private static let keyPrefix = "bp.serverIcon."

    /// 存的是内置图标 id 或用户自选图片的文件名
    static func stored(_ serverId: String) -> String? {
        UserDefaults.standard.string(forKey: keyPrefix + serverId)
    }

    static func store(_ icon: String?, for serverId: String) {
        if let icon {
            UserDefaults.standard.set(icon, forKey: keyPrefix + serverId)
        } else {
            UserDefaults.standard.removeObject(forKey: keyPrefix + serverId)
        }
    }

    private static var directory: URL? {
        guard let docs = FileManager.default.urls(for: .documentDirectory,
                                                  in: .userDomainMask).first else { return nil }
        let dir = docs.appendingPathComponent("ServerIcons", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    #if canImport(UIKit)
    static func save(_ image: UIImage, for serverId: String) -> String? {
        guard let dir = directory,
              let data = image.jpegData(compressionQuality: 0.85) else { return nil }
        let name = "\(serverId).jpg"
        try? data.write(to: dir.appendingPathComponent(name))
        store(name, for: serverId)
        return name
    }

    static func load(_ name: String) -> UIImage? {
        guard let dir = directory else { return nil }
        return UIImage(contentsOfFile: dir.appendingPathComponent(name).path)
    }
    #endif

    /// 判断某个标识是内置 id 还是本地文件
    static func isBuiltin(_ icon: String) -> Bool {
        BuiltinServerIcons.ids.contains(icon)
    }
}

// MARK: - 统一图标渲染

/// 服务器图标：优先内置 GIF，其次用户图片，最后首字母
struct ServerIconView: View {
    let server: EmbyServer
    var size: CGFloat = 42
    @Environment(\.bpTheme) private var theme

    private var icon: String? {
        server.iconName ?? ServerIconStorage.stored(server.id)
    }

    var body: some View {
        ZStack {
            Circle().fill(theme.accent.opacity(0.16))
                .frame(width: size, height: size)

            if let icon {
                if ServerIconStorage.isBuiltin(icon) {
                    #if canImport(UIKit)
                    AnimatedServerIcon(id: icon)
                        .frame(width: size, height: size)
                        .clipShape(Circle())
                    #else
                    Text(String(server.displayName.prefix(1)))
                        .font(.system(size: size * 0.42, weight: .semibold))
                        .foregroundStyle(theme.accent)
                    #endif
                } else {
                    #if canImport(UIKit)
                    if let img = ServerIconStorage.load(icon) {
                        Image(uiImage: img).resizable().scaledToFill()
                            .frame(width: size, height: size).clipShape(Circle())
                    } else {
                        initial
                    }
                    #else
                    initial
                    #endif
                }
            } else {
                initial
            }
        }
    }

    private var initial: some View {
        Text(String(server.displayName.prefix(1)))
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(theme.accent)
    }
}
