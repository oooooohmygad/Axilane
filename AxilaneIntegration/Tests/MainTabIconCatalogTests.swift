// Test the actual icon catalogue without SwiftUI or the host page runtime.
enum MainTab: CaseIterable {
    case vehicle, device, mirror, settings
}

@main
struct MainTabIconCatalogTests {
    static func main() {
        let normal: [MainTab: String] = [
            .vehicle: "car.side", .device: "square.grid.2x2",
            .mirror: "gauge.with.dots.needle.50percent", .settings: "person.crop.circle"
        ]
        let selected: [MainTab: String] = [
            .vehicle: "car.side.fill", .device: "square.grid.2x2.fill",
            .mirror: "gauge.with.dots.needle.50percent", .settings: "person.crop.circle.fill"
        ]
        precondition(normal.count == MainTab.allCases.count && selected.count == MainTab.allCases.count)
        for tab in MainTab.allCases {
            precondition(AxilaneMainTabIconCatalog.normal(for: tab) == normal[tab])
            precondition(AxilaneMainTabIconCatalog.selected(for: tab) == selected[tab])
        }
        print("Axilane phone navigation icon contracts passed.")
    }
}
