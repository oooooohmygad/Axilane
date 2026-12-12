/// Phone navigation icon identities; leave MainTab routing and raw values in the host.
enum PolarisMainTabIconCatalog {
    static func normal(for tab: MainTab) -> String {
        switch tab {
        case .vehicle: return "car.side"
        case .device: return "square.grid.2x2"
        case .mirror: return "gauge.with.dots.needle.50percent"
        case .settings: return "person.crop.circle"
        }
    }

    static func selected(for tab: MainTab) -> String {
        switch tab {
        case .vehicle: return "car.side.fill"
        case .device: return "square.grid.2x2.fill"
        case .mirror: return "gauge.with.dots.needle.50percent"
        case .settings: return "person.crop.circle.fill"
        }
    }
}
