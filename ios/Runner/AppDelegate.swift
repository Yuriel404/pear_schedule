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
    if url.scheme?.lowercased() == "likecheng" {
      switch url.path {
      case let path where path.hasPrefix("/baidu"):
        BaiduOAuthBridge.deliver(url)
      case let path where path.hasPrefix("/github"):
        GitHubOAuthBridge.deliver(url)
      default:
        break
      }
    } else {
      OpenedBackupBridge.deliver(url)
    }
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
    let oauthRegistrar = engineBridge.pluginRegistry.registrar(
      forPlugin: "BaiduOAuth"
    )
    BaiduOAuthBridge.register(with: oauthRegistrar)
    let githubOAuthRegistrar = engineBridge.pluginRegistry.registrar(
      forPlugin: "GitHubOAuth"
    )
    GitHubOAuthBridge.register(with: githubOAuthRegistrar)
  }
}

final class GitHubOAuthBridge {
  private static var channel: FlutterMethodChannel?
  private static var pending: String?

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "njust_schedule/github_oauth",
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
    guard url.scheme?.lowercased() == "likecheng",
          url.host?.lowercased() == "oauth",
          url.path.hasPrefix("/github") else {
      return
    }
    pending = url.absoluteString
    channel?.invokeMethod("available", arguments: nil)
  }
}

final class BaiduOAuthBridge {
  private static var channel: FlutterMethodChannel?
  private static var pending: String?

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "njust_schedule/baidu_oauth",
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
    guard url.scheme?.lowercased() == "likecheng",
          url.host?.lowercased() == "oauth",
          url.path.hasPrefix("/baidu") else {
      return
    }
    pending = url.absoluteString
    channel?.invokeMethod("available", arguments: nil)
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
