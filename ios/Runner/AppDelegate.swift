import Flutter
import Photos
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
      case let path where path.hasPrefix("/account"):
        AccountOAuthBridge.deliver(url)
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
    let accountOAuthRegistrar = engineBridge.pluginRegistry.registrar(
      forPlugin: "AccountOAuth"
    )
    AccountOAuthBridge.register(with: accountOAuthRegistrar)
    let imageSaveRegistrar = engineBridge.pluginRegistry.registrar(
      forPlugin: "ImageSave"
    )
    ImageSaveBridge.register(with: imageSaveRegistrar)
  }
}

final class ImageSaveBridge {
  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "njust_schedule/image_saver",
      binaryMessenger: registrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      guard call.method == "saveImageToGallery" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let arguments = call.arguments as? [String: Any],
        let bytes = (arguments["bytes"] as? FlutterStandardTypedData)?.data,
        let image = UIImage(data: bytes) else {
        result(
          FlutterError(
            code: "invalid_args",
            message: "缺少图片数据或图片格式无法识别",
            details: nil
          )
        )
        return
      }
      let fileName = arguments["fileName"] as? String ?? "梨课程图片.png"

      let save: () -> Void = {
        PHPhotoLibrary.shared().performChanges({
          PHAssetChangeRequest.creationRequestForAsset(from: image)
        }) { success, error in
          DispatchQueue.main.async {
            if success {
              result([
                "location": "系统照片",
                "fileName": fileName,
                "inGallery": true,
              ])
            } else {
              result(
                FlutterError(
                  code: "save_failed",
                  message: error?.localizedDescription ?? "写入系统照片失败",
                  details: nil
                )
              )
            }
          }
        }
      }

      let deny: () -> Void = {
        DispatchQueue.main.async {
          result(
            FlutterError(
              code: "photo_permission",
              message: "未获得系统照片写入权限",
              details: nil
            )
          )
        }
      }

      if #available(iOS 14.0, *) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
          if status == .authorized || status == .limited {
            save()
          } else {
            deny()
          }
        }
      } else {
        PHPhotoLibrary.requestAuthorization { status in
          if status == .authorized {
            save()
          } else {
            deny()
          }
        }
      }
    }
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

final class AccountOAuthBridge {
  private static var channel: FlutterMethodChannel?
  private static var pending: String?

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "njust_schedule/account_oauth",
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
          url.path.hasPrefix("/account") else {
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
