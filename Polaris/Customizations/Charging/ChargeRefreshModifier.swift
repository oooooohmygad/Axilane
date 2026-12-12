import SwiftUI

/// Foreground refresh is rooted above all four tabs, independent of VehicleView.
@MainActor
struct PolarisChargeRefreshModifier: ViewModifier {
    @ObservedObject var model: AppModel
    @Environment(\.scenePhase) private var scenePhase

    private struct Key: Equatable {
        var active: Bool
        var loggedIn: Bool
        var vin: String?
    }

    func body(content: Content) -> some View {
        let key = Key(active: scenePhase == .active, loggedIn: model.isLoggedIn, vin: model.selectedVehicle?.vinNo)
        return content.task(id: key) {
            guard key.active, key.loggedIn, let vin = key.vin else { return }
            while !Task.isCancelled {
                guard model.isLoggedIn, WidgetSnapshot.sameVin(model.selectedVehicle?.vinNo, vin) else { return }
                await model.loadBattery(vin: vin, quiet: true)
                guard !Task.isCancelled else { return }
                let charging = model.liveBatteryOfSelected?.isLiveCharging == true
                do { try await Task.sleep(nanoseconds: PolarisChargeRefreshCoordinator.interval(charging: charging)) }
                catch { return }
            }
        }
    }
}
