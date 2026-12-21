import Foundation
import CoreKit

public extension Freshness {
    /// Caption under list headers: "Задержка 15 мин" or "Нет сети · данные от 18:22".
    func caption(now: Date = Date()) -> String {
        switch self {
        case .live: "Данные с задержкой 15 мин"
        case .cached(let savedAt): "Офлайн · данные от \(Format.timestamp(savedAt, now: now))"
        }
    }
}
