//
//  Item.swift
//  pupfy
//
//  Created by Anupa De Silva on 9/9/25.
//

import Foundation
#if canImport(SwiftData)
import SwiftData

@available(iOS 17.0, *)
@Model
final class Item {
    var timestamp: Date
    
    init(timestamp: Date) {
        self.timestamp = timestamp
    }
}
#endif
