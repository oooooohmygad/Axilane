#if AXILANE_FULL_RUNTIME
import SwiftUI
import AxilaneInstrumentRuntime

/// Compile/link witness, deliberately not mounted before ownership integration.
enum FullInstrumentRuntimeLink {
    static func root(onCarPlay: @escaping () -> Void) -> some View {
        AxilaneInstrumentRoot(onCarPlay: onCarPlay)
    }
}
#endif
