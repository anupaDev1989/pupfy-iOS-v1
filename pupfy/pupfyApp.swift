//
//  pupfyApp.swift
//  pupfy
//
//  Created by Anupa De Silva on 9/9/25.
//

import SwiftUI
import SwiftData

@main
struct pupfyApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(for: [Item.self])
    }
}
