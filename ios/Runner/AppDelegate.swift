import Flutter
import AVFoundation
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    CineRokMediaPlugin.register(
      with: engineBridge.pluginRegistry.registrar(forPlugin: "CineRokMediaPlugin")
    )
  }
}

private final class CineRokMediaPlugin: NSObject, FlutterPlugin {
  private let thumbnailQueue = DispatchQueue(
    label: "com.cinerok.media-thumbnails",
    qos: .utility
  )

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "cinerok/media",
      binaryMessenger: registrar.messenger()
    )
    let instance = CineRokMediaPlugin()
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "videoThumbnail" else {
      result(FlutterMethodNotImplemented)
      return
    }
    guard
      let args = call.arguments as? [String: Any],
      let sourcePath = args["sourcePath"] as? String,
      let positionMs = args["positionMs"] as? Int,
      let outputPath = args["outputPath"] as? String
    else {
      result(FlutterError(code: "invalid_arguments", message: "Missing video thumbnail arguments", details: nil))
      return
    }

    let maxWidth = min(max(args["maxWidth"] as? Int ?? 640, 64), 2048)
    let maxHeight = min(max(args["maxHeight"] as? Int ?? 640, 64), 2048)
    thumbnailQueue.async {
      let asset = AVURLAsset(url: URL(fileURLWithPath: sourcePath))
      let generator = AVAssetImageGenerator(asset: asset)
      generator.appliesPreferredTrackTransform = true
      generator.maximumSize = CGSize(
        width: CGFloat(maxWidth),
        height: CGFloat(maxHeight)
      )
      do {
        let image = try generator.copyCGImage(
          at: CMTime(value: Int64(positionMs), timescale: 1000),
          actualTime: nil
        )
        let outputURL = URL(fileURLWithPath: outputPath)
        try FileManager.default.createDirectory(
          at: outputURL.deletingLastPathComponent(),
          withIntermediateDirectories: true
        )
        guard let data = UIImage(cgImage: image).jpegData(compressionQuality: 0.80) else {
          DispatchQueue.main.async {
            result(FlutterError(code: "thumbnail_failed", message: "Could not encode video frame", details: nil))
          }
          return
        }
        try data.write(to: outputURL, options: .atomic)
        DispatchQueue.main.async { result(outputURL.path) }
      } catch {
        let message = error.localizedDescription
        DispatchQueue.main.async {
          result(FlutterError(code: "thumbnail_failed", message: message, details: nil))
        }
      }
    }
  }
}
