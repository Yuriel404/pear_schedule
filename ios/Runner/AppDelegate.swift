import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func application(
    _ app: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    OpenedBackupBridge.deliver(url)
    return true
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let registrar = engineBridge.pluginRegistry.registrar(
      forPlugin: "ScheduleLiveActivity"
    )
    ScheduleLiveActivityBridge.register(with: registrar)
    let backupRegistrar = engineBridge.pluginRegistry.registrar(
      forPlugin: "OpenedBackup"
    )
    OpenedBackupBridge.register(with: backupRegistrar)
  }
}

final class OpenedBackupBridge {
  private static var channel: FlutterMethodChannel?
  private static var pending: [String: Any]?

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "njust_schedule/opened_backup",
      binaryMessenger: registrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "takeInitial":
        result(pending)
        pending = nil
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    self.channel = channel
  }

  static func deliver(_ url: URL) {
    let accessed = url.startAccessingSecurityScopedResource()
    defer {
      if accessed {
        url.stopAccessingSecurityScopedResource()
      }
    }
    guard let bytes = try? Data(contentsOf: url), !bytes.isEmpty else {
      return
    }
    pending = [
      "name": url.lastPathComponent,
      "bytes": FlutterStandardTypedData(bytes: bytes),
    ]
    channel?.invokeMethod("available", arguments: nil)
  }
}
