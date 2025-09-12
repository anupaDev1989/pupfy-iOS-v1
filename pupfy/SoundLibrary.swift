//
//  SoundLibrary.swift
//  pupfy
//
//  Central registry for app sounds and their matching icons.
//

import Foundation
import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

struct SoundItem: Identifiable, Hashable {
    enum Icon: Hashable {
        case asset(String)       // Image set name inside Assets.xcassets (e.g., "ic_dog-bark")
        case symbol(String)      // SF Symbol fallback (e.g., "pawprint")
    }
    let id: String             // kebab-case identifier, e.g. "dog-bark"
    let displayName: String    // Human readable name
    let fileBaseName: String   // Base file name (without extension)
    let fileExtension: String  // e.g. "mp3"
    let icon: Icon             // icon to show on the UI button
}

enum SoundLibrary {
    // MARK: - Registry
    // Add new sounds here. For best consistency, use file names like: snd_<id>.<ext>
    static let all: [SoundItem] = [
        // Your added files in Resources/Sounds/
        SoundItem(id: "cat1", displayName: "Cat", fileBaseName: "cat1-ac1", fileExtension: "mp3", icon: .symbol("pawprint")),
        SoundItem(id: "mouse1", displayName: "Mouse", fileBaseName: "mouse1-am1", fileExtension: "mp3", icon: .symbol("pawprint")),
        SoundItem(id: "toy", displayName: "Toy", fileBaseName: "toy-to1", fileExtension: "mp3", icon: .symbol("pawprint")),
        SoundItem(id: "whistle", displayName: "Whistle", fileBaseName: "whistle-ws1", fileExtension: "mp3", icon: .symbol("dot.radiowaves.left.and.right"))
    ]

    static let defaultIds: [String] = ["cat1", "mouse1", "whistle"]

    static func item(for id: String) -> SoundItem? { all.first { $0.id == id } }

    static func randomItem() -> SoundItem? { all.randomElement() }

    // MARK: - Helpers
    static func url(for item: SoundItem) -> URL? {
        // Search common locations in the bundle, including preserved folder references
        let bundle = Bundle.main
        if let u = bundle.url(forResource: item.fileBaseName, withExtension: item.fileExtension) { return u }
        if let u = bundle.url(forResource: item.fileBaseName, withExtension: item.fileExtension, subdirectory: "Resources/Sounds") { return u }
        if let u = bundle.url(forResource: item.fileBaseName, withExtension: item.fileExtension, subdirectory: "Sounds") { return u }
        // Last resort: path-based lookup
        let candidates = ["Resources/Sounds", "Sounds", ""]
        for dir in candidates {
            if let path = bundle.path(forResource: item.fileBaseName, ofType: item.fileExtension, inDirectory: dir) {
                return URL(fileURLWithPath: path)
            }
        }
        return nil
    }

    static func image(for id: String) -> Image {
        guard let item = item(for: id) else { return Image(systemName: "questionmark") }
        switch item.icon {
        case .asset(let name):
            #if canImport(UIKit)
            if UIImage(named: name) != nil {
                return Image(name)
            } else {
                return Image(systemName: "pawprint")
            }
            #else
            return Image(name)
            #endif
        case .symbol(let systemName):
            return Image(systemName: systemName)
        }
    }
}
