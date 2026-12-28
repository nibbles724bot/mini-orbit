import CarPlay
import UIKit

/// 由 Info.plist 的場景設定指定，車機連線時由系統建立。
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private var controller: CarPlayMapController?

    func templateApplicationScene(
        _ scene: CPTemplateApplicationScene,
        didConnect interfaceController: CPInterfaceController,
        to window: CPWindow
    ) {
        let controller = CarPlayMapController(
            interface: interfaceController,
            navigation: AppServices.shared.navigation,
            location: AppServices.shared.location,
            favorites: AppServices.shared.favorites
        )
        self.controller = controller
        window.rootViewController = controller.mapViewController
        controller.start()
    }

    func templateApplicationScene(
        _ scene: CPTemplateApplicationScene,
        didDisconnect interfaceController: CPInterfaceController,
        from window: CPWindow
    ) {
        // 只中斷車機畫面；導航會在手機上繼續。
        controller?.stop()
        controller = nil
        window.rootViewController = nil
    }
}
