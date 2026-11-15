import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  override func scene(
    _ scene: UIScene,
    openURLContexts URLContexts: Set<UIOpenURLContext>
  ) {
    for context in URLContexts {
      if context.url.scheme?.lowercased() == "likecheng" {
        BaiduOAuthBridge.deliver(context.url)
      } else {
        OpenedBackupBridge.deliver(context.url)
      }
    }
    super.scene(scene, openURLContexts: URLContexts)
  }
}
