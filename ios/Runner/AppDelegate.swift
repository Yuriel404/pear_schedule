import Flutter
import UIKit
import flutter_local_notifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    UNUserNotificationCenter.current().delegate = self
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let messenger = engineBridge.applicationRegistrar.messenger()
    FlutterMethodChannel(name: "njust_schedule/text_codec", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        guard call.method == "decodeGbk" else {
          result(FlutterMethodNotImplemented)
          return
        }
        guard let bytes = call.arguments as? FlutterStandardTypedData else {
          result(FlutterError(code: "invalid_arguments", message: "缺少文本字节", details: nil))
          return
        }
        let encoding = CFStringConvertEncodingToNSStringEncoding(
          CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
        )
        guard let text = String(data: bytes.data, encoding: String.Encoding(rawValue: encoding)) else {
          result(FlutterError(code: "decode_failed", message: "GBK 文本解码失败", details: nil))
          return
        }
        result(text)
      }
    FlutterMethodChannel(name: "njust_schedule/device", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        switch call.method {
        case "model":
          result(UIDevice.current.model)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
  }
}
