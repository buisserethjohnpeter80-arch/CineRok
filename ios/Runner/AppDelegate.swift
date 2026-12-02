import Flutter
import AVFoundation
import CoreImage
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

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "CineRokMediaPlugin") else {
      return
    }
    CineRokMediaPlugin.register(
      with: registrar
    )
  }
}

private final class CineRokMediaPlugin: NSObject, FlutterPlugin {
  private let thumbnailQueue = DispatchQueue(
    label: "com.cinerok.media-thumbnails",
    qos: .utility
  )
  private let exportQueue = DispatchQueue(
    label: "com.cinerok.video-export",
    qos: .userInitiated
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
    if call.method == "exportTimeline" {
      exportTimeline(call, result: result)
      return
    }
    if call.method == "saveExportToGallery" {
      saveExportToGallery(call, result: result)
      return
    }
    if call.method == "shareExport" {
      shareExport(call, result: result)
      return
    }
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

  private func exportTimeline(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard
      let args = call.arguments as? [String: Any],
      let clips = args["clips"] as? [[String: Any]],
      let trackTypes = args["trackTypes"] as? [String: String]
    else {
      result(FlutterError(code: "invalid_arguments", message: "Missing timeline export data", details: nil))
      return
    }
    let width = args["outputWidth"] as? Int ?? 1920
    let height = args["outputHeight"] as? Int ?? 1080
    let frameRate = args["frameRate"] as? Int ?? 30
    let bitrate = args["videoBitrate"] as? Int ?? 9_000_000
    guard
      (2...4096).contains(width), (2...4096).contains(height),
      width.isMultiple(of: 2), height.isMultiple(of: 2),
      [24, 30, 60].contains(frameRate), (1_000_000...60_000_000).contains(bitrate)
    else {
      result(FlutterError(code: "invalid_export_profile", message: "Unsupported export settings", details: nil))
      return
    }
    guard clips.contains(where: { ["video", "image"].contains($0["type"] as? String ?? "") }) else {
      result(FlutterError(code: "empty_timeline", message: "Add a video or photo before exporting", details: nil))
      return
    }

    exportQueue.async {
      do {
        let outputURL = try self.renderTimeline(
          clips: clips,
          trackTypes: trackTypes,
          width: width,
          height: height,
          frameRate: frameRate,
          bitrate: bitrate
        )
        DispatchQueue.main.async { result(outputURL.path) }
      } catch {
        let message = error.localizedDescription
        DispatchQueue.main.async {
          result(FlutterError(code: "export_failed", message: message, details: nil))
        }
      }
    }
  }

  private func renderTimeline(
    clips: [[String: Any]],
    trackTypes: [String: String],
    width: Int,
    height: Int,
    frameRate: Int,
    bitrate: Int
  ) throws -> URL {
    let composition = AVMutableComposition()
    let videoClips = clips.filter { clip in
      let type = clip["type"] as? String ?? ""
      let trackID = clip["trackId"] as? String ?? ""
      return trackTypes[trackID] == "video" && ["video", "image"].contains(type)
    }
    let audioClips = clips.filter { clip in
      let type = clip["type"] as? String ?? ""
      let trackID = clip["trackId"] as? String ?? ""
      return trackTypes[trackID] == "audio" && type == "audio"
    }
    guard !videoClips.isEmpty else {
      throw NSError(domain: "CineRokExport", code: 1, userInfo: [NSLocalizedDescriptionKey: "Add a video or photo to a visible video track."])
    }

    var trackOrders: [String: Int] = [:]
    for clip in clips {
      guard let trackID = clip["trackId"] as? String else { continue }
      trackOrders[trackID] = clip["trackOrder"] as? Int ?? 0
    }
    var renderClips: [[String: Any]] = []
    var temporaryStillURLs: [URL] = []
    defer {
      for url in temporaryStillURLs { try? FileManager.default.removeItem(at: url) }
    }
    var audioMixParameters: [AVMutableAudioMixInputParameters] = []
    var totalDurationUs: Int64 = 0

    for clip in videoClips {
      let type = clip["type"] as? String ?? ""
      guard let sourcePath = clip["path"] as? String, FileManager.default.fileExists(atPath: sourcePath) else {
        throw NSError(domain: "CineRokExport", code: 2, userInfo: [NSLocalizedDescriptionKey: "A video or photo used by this project is missing."])
      }
      let startUs = (clip["timelineStartUs"] as? NSNumber)?.int64Value ?? 0
      let sourceInUs = (clip["sourceInUs"] as? NSNumber)?.int64Value ?? 0
      let sourceOutUs = (clip["sourceOutUs"] as? NSNumber)?.int64Value ?? 0
      let speed = max(0.25, min(4, (clip["speed"] as? NSNumber)?.doubleValue ?? 1))
      let sourceDurationUs = sourceOutUs - sourceInUs
      guard sourceDurationUs > 0 else { continue }
      let timelineDurationUs = Int64((Double(sourceDurationUs) / speed).rounded())
      guard timelineDurationUs > 0 else { continue }
      let sourceURL: URL
      let rangeStartUs: Int64

      if type == "image" {
        sourceURL = try makeStillVideo(
          imagePath: sourcePath,
          durationUs: sourceDurationUs,
          width: width,
          height: height,
          frameRate: frameRate,
          bitrate: bitrate
        )
        temporaryStillURLs.append(sourceURL)
        rangeStartUs = 0
      } else {
        sourceURL = URL(fileURLWithPath: sourcePath)
        rangeStartUs = sourceInUs
      }

      let asset = AVURLAsset(url: sourceURL)
      guard let sourceTrack = asset.tracks(withMediaType: .video).first else {
        throw NSError(domain: "CineRokExport", code: 3, userInfo: [NSLocalizedDescriptionKey: "A video clip could not be read."])
      }
      let compositionTrack = composition.addMutableTrack(
        withMediaType: .video,
        preferredTrackID: kCMPersistentTrackID_Invalid
      )!
      let start = CMTime(value: startUs, timescale: 1_000_000)
      let sourceDuration = CMTime(value: sourceDurationUs, timescale: 1_000_000)
      let targetDuration = CMTime(value: timelineDurationUs, timescale: 1_000_000)
      try compositionTrack.insertTimeRange(
        CMTimeRange(start: CMTime(value: rangeStartUs, timescale: 1_000_000), duration: sourceDuration),
        of: sourceTrack,
        at: start
      )
      if abs(speed - 1) > 0.0001 {
        compositionTrack.scaleTimeRange(
          CMTimeRange(start: start, duration: sourceDuration),
          toDuration: targetDuration
        )
      }
      let endUs = startUs + timelineDurationUs
      totalDurationUs = max(totalDurationUs, endUs)
      var renderClip = clip
      renderClip["_compositionTrackID"] = compositionTrack.trackID
      renderClip["_assetPath"] = sourceURL.path
      renderClip["_startUs"] = startUs
      renderClip["_endUs"] = endUs
      renderClip["_trackOrder"] = trackOrders[clip["trackId"] as? String ?? ""] ?? 0
      renderClips.append(renderClip)

      if type == "video", let sourceAudio = asset.tracks(withMediaType: .audio).first {
        let audioTrack = composition.addMutableTrack(
          withMediaType: .audio,
          preferredTrackID: kCMPersistentTrackID_Invalid
        )!
        do {
          try audioTrack.insertTimeRange(
            CMTimeRange(start: CMTime(value: sourceInUs, timescale: 1_000_000), duration: sourceDuration),
            of: sourceAudio,
            at: start
          )
          if abs(speed - 1) > 0.0001 {
            audioTrack.scaleTimeRange(CMTimeRange(start: start, duration: sourceDuration), toDuration: targetDuration)
          }
          let parameters = AVMutableAudioMixInputParameters(track: audioTrack)
          parameters.setVolume(Float(max(0, min(1, (clip["volume"] as? NSNumber)?.doubleValue ?? 1))), at: start)
          audioMixParameters.append(parameters)
        } catch {
          // A video can still export if its optional embedded audio is unreadable.
        }
      }
    }

    for clip in audioClips {
      guard let sourcePath = clip["path"] as? String, FileManager.default.fileExists(atPath: sourcePath) else {
        continue
      }
      let asset = AVURLAsset(url: URL(fileURLWithPath: sourcePath))
      guard let sourceTrack = asset.tracks(withMediaType: .audio).first else { continue }
      let startUs = (clip["timelineStartUs"] as? NSNumber)?.int64Value ?? 0
      let sourceInUs = (clip["sourceInUs"] as? NSNumber)?.int64Value ?? 0
      let sourceOutUs = (clip["sourceOutUs"] as? NSNumber)?.int64Value ?? 0
      let speed = max(0.25, min(4, (clip["speed"] as? NSNumber)?.doubleValue ?? 1))
      let sourceDurationUs = sourceOutUs - sourceInUs
      guard sourceDurationUs > 0 else { continue }
      let targetDurationUs = Int64((Double(sourceDurationUs) / speed).rounded())
      let start = CMTime(value: startUs, timescale: 1_000_000)
      let sourceDuration = CMTime(value: sourceDurationUs, timescale: 1_000_000)
      let targetDuration = CMTime(value: targetDurationUs, timescale: 1_000_000)
      let audioTrack = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)!
      try audioTrack.insertTimeRange(
        CMTimeRange(start: CMTime(value: sourceInUs, timescale: 1_000_000), duration: sourceDuration),
        of: sourceTrack,
        at: start
      )
      if abs(speed - 1) > 0.0001 {
        audioTrack.scaleTimeRange(CMTimeRange(start: start, duration: sourceDuration), toDuration: targetDuration)
      }
      let parameters = AVMutableAudioMixInputParameters(track: audioTrack)
      parameters.setVolume(Float(max(0, min(1, (clip["volume"] as? NSNumber)?.doubleValue ?? 1))), at: start)
      audioMixParameters.append(parameters)
      totalDurationUs = max(totalDurationUs, startUs + targetDurationUs)
    }

    guard totalDurationUs > 0 else {
      throw NSError(domain: "CineRokExport", code: 4, userInfo: [NSLocalizedDescriptionKey: "This project has no clips to export."])
    }
    let canvas = CGSize(width: width, height: height)
    let breakpoints = Set(renderClips.flatMap { [($0["_startUs"] as? Int64 ?? 0), ($0["_endUs"] as? Int64 ?? 0)] })
      .union([0, totalDurationUs])
      .sorted()
    var instructions: [AVMutableVideoCompositionInstruction] = []
    if breakpoints.count > 1 {
      for index in 0..<(breakpoints.count - 1) {
        let startUs = breakpoints[index]
        let endUs = breakpoints[index + 1]
        guard endUs > startUs else { continue }
        let active = renderClips.filter {
          ($0["_startUs"] as? Int64 ?? 0) <= startUs && ($0["_endUs"] as? Int64 ?? 0) >= endUs
        }.sorted {
          ($0["_trackOrder"] as? Int ?? 0) > ($1["_trackOrder"] as? Int ?? 0)
        }
        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(
          start: CMTime(value: startUs, timescale: 1_000_000),
          duration: CMTime(value: endUs - startUs, timescale: 1_000_000)
        )
        instruction.backgroundColor = UIColor.black.cgColor
        instruction.layerInstructions = active.compactMap { clip in
          guard let trackID = clip["_compositionTrackID"] as? CMPersistentTrackID,
            let track = composition.track(withTrackID: trackID) else { return nil }
          let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
          let asset = AVURLAsset(url: URL(fileURLWithPath: clip["_assetPath"] as? String ?? ""))
          let sourceTrack = asset.tracks(withMediaType: .video).first
          if let sourceTrack {
            layer.setTransform(
              fittedTransform(
                sourceTrack: sourceTrack,
                canvas: canvas,
                cropScale: (clip["cropScale"] as? NSNumber)?.doubleValue ?? 1,
                rotationDegrees: (clip["rotationDegrees"] as? NSNumber)?.doubleValue ?? 0
              ),
              at: CMTime(value: clip["_startUs"] as? Int64 ?? startUs, timescale: 1_000_000)
            )
          }
          let opacity = Float(max(0, min(1, (clip["opacity"] as? NSNumber)?.doubleValue ?? 1)))
          layer.setOpacity(opacity, at: CMTime(value: startUs, timescale: 1_000_000))
          layer.setOpacity(0, at: CMTime(value: endUs, timescale: 1_000_000))
          return layer
        }
        instructions.append(instruction)
      }
    }

    let videoComposition = AVMutableVideoComposition(asset: composition) { request in
      var image = request.sourceImage
      let timeUs = Int64(CMTimeGetSeconds(request.compositionTime) * 1_000_000)
      let activeEffect = renderClips
        .filter {
          ($0["_startUs"] as? Int64 ?? 0) <= timeUs &&
          ($0["_endUs"] as? Int64 ?? 0) > timeUs
        }
        .sorted { ($0["_trackOrder"] as? Int ?? 0) > ($1["_trackOrder"] as? Int ?? 0) }
        .first?["effect"] as? String ?? "none"
      switch activeEffect {
      case "noir":
        if let filter = CIFilter(name: "CIColorControls") {
          filter.setValue(image, forKey: kCIInputImageKey)
          filter.setValue(0, forKey: kCIInputSaturationKey)
          image = filter.outputImage ?? image
        }
      case "negative":
        if let filter = CIFilter(name: "CIColorInvert") {
          filter.setValue(image, forKey: kCIInputImageKey)
          image = filter.outputImage ?? image
        }
      case "vintage":
        image = self.applyColorMatrix(image, values: [
          0.55, 0.35, 0.10, 0, 12.0 / 255,
          0.18, 0.70, 0.12, 0, 8.0 / 255,
          0.10, 0.28, 0.62, 0, 0,
          0, 0, 0, 1, 0
        ])
      case "vivid":
        image = self.applyColorMatrix(image, values: [
          1.18, -0.08, -0.08, 0, 0,
          -0.08, 1.18, -0.08, 0, 0,
          -0.08, -0.08, 1.18, 0, 0,
          0, 0, 0, 1, 0
        ])
      default:
        break
      }
      request.finish(with: image, context: nil)
    }
    videoComposition.renderSize = canvas
    videoComposition.frameDuration = CMTime(value: 1, timescale: Int32(frameRate))
    videoComposition.instructions = instructions
    videoComposition.renderScale = 1
    let parentLayer = CALayer()
    parentLayer.frame = CGRect(origin: .zero, size: canvas)
    parentLayer.backgroundColor = UIColor.black.cgColor
    let videoLayer = CALayer()
    videoLayer.frame = parentLayer.bounds
    parentLayer.addSublayer(videoLayer)
    for clip in clips where clip["type"] as? String == "text" {
      guard
        let text = clip["textContent"] as? String, !text.isEmpty,
        let startUs = (clip["timelineStartUs"] as? NSNumber)?.int64Value,
        let sourceOutUs = (clip["sourceOutUs"] as? NSNumber)?.int64Value
      else { continue }
      let sourceInUs = (clip["sourceInUs"] as? NSNumber)?.int64Value ?? 0
      let speed = max(0.25, min(4, (clip["speed"] as? NSNumber)?.doubleValue ?? 1))
      let durationUs = Int64((Double(sourceOutUs - sourceInUs) / speed).rounded())
      addTextLayer(
        text,
        style: clip["textStyle"] as? [String: Any] ?? [:],
        startSeconds: Double(startUs) / 1_000_000,
        durationSeconds: Double(durationUs) / 1_000_000,
        totalSeconds: Double(totalDurationUs) / 1_000_000,
        canvas: canvas,
        parent: parentLayer
      )
    }
    videoComposition.animationTool = AVVideoCompositionCoreAnimationTool(
      postProcessingAsVideoLayer: videoLayer,
      in: parentLayer
    )

    let preset: String
    switch max(width, height) {
    case 3840...: preset = AVAssetExportPreset3840x2160
    case 1920...: preset = AVAssetExportPreset1920x1080
    default: preset = AVAssetExportPreset1280x720
    }
    guard AVAssetExportSession.exportPresets(compatibleWith: composition).contains(preset),
      let session = AVAssetExportSession(asset: composition, presetName: preset) else {
      throw NSError(domain: "CineRokExport", code: 5, userInfo: [NSLocalizedDescriptionKey: "This device can't export at the selected resolution. Choose a lower resolution."])
    }
    session.videoComposition = videoComposition
    if !audioMixParameters.isEmpty {
      let mix = AVMutableAudioMix()
      mix.inputParameters = audioMixParameters
      session.audioMix = mix
    }
    session.outputFileType = .mp4
    session.shouldOptimizeForNetworkUse = true
    let directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("CineRokExports", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let outputURL = directory.appendingPathComponent("CineRok-\(Int(Date().timeIntervalSince1970 * 1000)).mp4")
    try? FileManager.default.removeItem(at: outputURL)
    session.outputURL = outputURL
    let semaphore = DispatchSemaphore(value: 0)
    session.exportAsynchronously { semaphore.signal() }
    semaphore.wait()
    guard session.status == .completed else {
      try? FileManager.default.removeItem(at: outputURL)
      throw session.error ?? NSError(domain: "CineRokExport", code: 6, userInfo: [NSLocalizedDescriptionKey: "Video export did not complete."])
    }
    return outputURL
  }

  private func fittedTransform(
    sourceTrack: AVAssetTrack,
    canvas: CGSize,
    cropScale: Double,
    rotationDegrees: Double
  ) -> CGAffineTransform {
    let preferred = sourceTrack.preferredTransform
    let orientedBounds = CGRect(origin: .zero, size: sourceTrack.naturalSize).applying(preferred)
    let normalized = preferred.concatenating(
      CGAffineTransform(translationX: -orientedBounds.minX, y: -orientedBounds.minY)
    )
    let scale = min(canvas.width / max(orientedBounds.width, 1), canvas.height / max(orientedBounds.height, 1))
      * CGFloat(max(1, min(3, cropScale)))
    let fittedWidth = orientedBounds.width * scale
    let fittedHeight = orientedBounds.height * scale
    let center = CGAffineTransform(translationX: (canvas.width - fittedWidth) / 2, y: (canvas.height - fittedHeight) / 2)
    let rotateAroundCenter = CGAffineTransform(translationX: -canvas.width / 2, y: -canvas.height / 2)
      .concatenating(CGAffineTransform(rotationAngle: rotationDegrees * .pi / 180))
      .concatenating(CGAffineTransform(translationX: canvas.width / 2, y: canvas.height / 2))
    return normalized.concatenating(CGAffineTransform(scaleX: scale, y: scale))
      .concatenating(center)
      .concatenating(rotateAroundCenter)
  }

  private func applyColorMatrix(_ image: CIImage, values: [Double]) -> CIImage {
    guard values.count == 20, let filter = CIFilter(name: "CIColorMatrix") else { return image }
    filter.setValue(image, forKey: kCIInputImageKey)
    filter.setValue(CIVector(x: CGFloat(values[0]), y: CGFloat(values[1]), z: CGFloat(values[2]), w: CGFloat(values[3])), forKey: "inputRVector")
    filter.setValue(CIVector(x: CGFloat(values[5]), y: CGFloat(values[6]), z: CGFloat(values[7]), w: CGFloat(values[8])), forKey: "inputGVector")
    filter.setValue(CIVector(x: CGFloat(values[10]), y: CGFloat(values[11]), z: CGFloat(values[12]), w: CGFloat(values[13])), forKey: "inputBVector")
    filter.setValue(CIVector(x: CGFloat(values[15]), y: CGFloat(values[16]), z: CGFloat(values[17]), w: CGFloat(values[18])), forKey: "inputAVector")
    filter.setValue(CIVector(x: CGFloat(values[4]), y: CGFloat(values[9]), z: CGFloat(values[14]), w: CGFloat(values[19])), forKey: "inputBiasVector")
    return filter.outputImage ?? image
  }

  private func addTextLayer(
    _ text: String,
    style: [String: Any],
    startSeconds: Double,
    durationSeconds: Double,
    totalSeconds: Double,
    canvas: CGSize,
    parent: CALayer
  ) {
    let fontSize = CGFloat(max(12, min(88, (style["fontSize"] as? NSNumber)?.doubleValue ?? 32)))
    let family = style["fontFamily"] as? String ?? "sansSerif"
    let fontName = family == "serif" ? "Georgia" : (family == "monospace" ? "Menlo" : "HelveticaNeue")
    let isBold = style["isBold"] as? Bool ?? true
    let isItalic = style["isItalic"] as? Bool ?? false
    var traits: UIFontDescriptor.SymbolicTraits = []
    if isBold { traits.insert(.traitBold) }
    if isItalic { traits.insert(.traitItalic) }
    let baseFont = UIFont(name: fontName, size: fontSize) ?? UIFont.systemFont(ofSize: fontSize)
    let font = baseFont.fontDescriptor.withSymbolicTraits(traits).map { UIFont(descriptor: $0, size: fontSize) } ?? baseFont
    let colorValue = (style["colorValue"] as? NSNumber)?.uint32Value ?? 0xFFFFFFFF
    let backgroundValue = (style["backgroundColorValue"] as? NSNumber)?.uint32Value ?? 0xB0000000
    let textColor = UIColor(
      red: CGFloat((colorValue >> 16) & 0xFF) / 255,
      green: CGFloat((colorValue >> 8) & 0xFF) / 255,
      blue: CGFloat(colorValue & 0xFF) / 255,
      alpha: CGFloat((colorValue >> 24) & 0xFF) / 255
    )
    let backgroundColor = UIColor(
      red: CGFloat((backgroundValue >> 16) & 0xFF) / 255,
      green: CGFloat((backgroundValue >> 8) & 0xFF) / 255,
      blue: CGFloat(backgroundValue & 0xFF) / 255,
      alpha: CGFloat((backgroundValue >> 24) & 0xFF) / 255
    )
    let layer = CATextLayer()
    layer.string = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: textColor])
    layer.alignmentMode = (style["alignment"] as? String) == "left" ? .left : ((style["alignment"] as? String) == "right" ? .right : .center)
    layer.isWrapped = true
    layer.contentsScale = 2
    layer.backgroundColor = backgroundColor.cgColor
    let layerHeight = fontSize * 2.6
    let vertical = style["verticalPosition"] as? String ?? "bottom"
    let y: CGFloat = vertical == "top" ? canvas.height * 0.82 : (vertical == "center" ? canvas.height * 0.5 : canvas.height * 0.18)
    layer.frame = CGRect(x: canvas.width * 0.05, y: y - layerHeight / 2, width: canvas.width * 0.9, height: layerHeight)
    layer.opacity = 0
    parent.addSublayer(layer)
    let start = max(0, startSeconds)
    let end = min(totalSeconds, start + max(0, durationSeconds))
    guard end > start else { return }
    let fadeIn = CABasicAnimation(keyPath: "opacity")
    fadeIn.fromValue = 0
    fadeIn.toValue = 1
    fadeIn.beginTime = AVCoreAnimationBeginTimeAtZero + start
    fadeIn.duration = 0.01
    fadeIn.fillMode = .both
    fadeIn.isRemovedOnCompletion = false
    layer.add(fadeIn, forKey: "text-in")
    let fadeOut = CABasicAnimation(keyPath: "opacity")
    fadeOut.fromValue = 1
    fadeOut.toValue = 0
    fadeOut.beginTime = AVCoreAnimationBeginTimeAtZero + end
    fadeOut.duration = 0.01
    fadeOut.fillMode = .both
    fadeOut.isRemovedOnCompletion = false
    layer.add(fadeOut, forKey: "text-out")
  }

  private func makeStillVideo(
    imagePath: String,
    durationUs: Int64,
    width: Int,
    height: Int,
    frameRate: Int,
    bitrate: Int
  ) throws -> URL {
    guard let image = UIImage(contentsOfFile: imagePath)?.cgImage else {
      throw NSError(domain: "CineRokExport", code: 7, userInfo: [NSLocalizedDescriptionKey: "A photo in this project could not be opened."])
    }
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("cinerok-still-\(UUID().uuidString).mp4")
    var keepTemporaryFile = false
    defer {
      if !keepTemporaryFile { try? FileManager.default.removeItem(at: url) }
    }
    let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
    let settings: [String: Any] = [
      AVVideoCodecKey: AVVideoCodecType.h264,
      AVVideoWidthKey: width,
      AVVideoHeightKey: height,
      AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: bitrate]
    ]
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: settings)
    input.expectsMediaDataInRealTime = false
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(
      assetWriterInput: input,
      sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
        kCVPixelBufferWidthKey as String: width,
        kCVPixelBufferHeightKey as String: height,
        kCVPixelBufferCGImageCompatibilityKey as String: true,
        kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
      ]
    )
    guard writer.canAdd(input) else {
      throw NSError(domain: "CineRokExport", code: 8, userInfo: [NSLocalizedDescriptionKey: "This device can't prepare the selected photo for export."])
    }
    writer.add(input)
    guard writer.startWriting() else {
      throw writer.error ?? NSError(domain: "CineRokExport", code: 9, userInfo: nil)
    }
    writer.startSession(atSourceTime: .zero)
    let frameCount = max(1, Int(ceil(Double(durationUs) / 1_000_000 * Double(frameRate))))
    let sourceSize = CGSize(width: image.width, height: image.height)
    let scale = min(CGFloat(width) / sourceSize.width, CGFloat(height) / sourceSize.height)
    let drawSize = CGSize(width: sourceSize.width * scale, height: sourceSize.height * scale)
    let drawRect = CGRect(x: (CGFloat(width) - drawSize.width) / 2, y: (CGFloat(height) - drawSize.height) / 2, width: drawSize.width, height: drawSize.height)
    guard let pool = adaptor.pixelBufferPool else {
      throw NSError(domain: "CineRokExport", code: 10, userInfo: [NSLocalizedDescriptionKey: "Could not allocate video frames for this photo."])
    }
    for frame in 0..<frameCount {
      while !input.isReadyForMoreMediaData { Thread.sleep(forTimeInterval: 0.002) }
      var pixelBuffer: CVPixelBuffer?
      guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pixelBuffer) == kCVReturnSuccess,
        let buffer = pixelBuffer else {
        throw NSError(domain: "CineRokExport", code: 11, userInfo: [NSLocalizedDescriptionKey: "Could not render a photo frame."])
      }
      CVPixelBufferLockBaseAddress(buffer, [])
      if let context = CGContext(
        data: CVPixelBufferGetBaseAddress(buffer),
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue
      ) {
        context.setFillColor(UIColor.black.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.draw(image, in: drawRect)
      }
      CVPixelBufferUnlockBaseAddress(buffer, [])
      let presentationTime = CMTime(value: Int64(frame), timescale: Int32(frameRate))
      guard adaptor.append(buffer, withPresentationTime: presentationTime) else {
        throw writer.error ?? NSError(domain: "CineRokExport", code: 12, userInfo: [NSLocalizedDescriptionKey: "Could not encode a photo frame."])
      }
    }
    input.markAsFinished()
    let semaphore = DispatchSemaphore(value: 0)
    writer.finishWriting { semaphore.signal() }
    semaphore.wait()
    guard writer.status == .completed else {
      throw writer.error ?? NSError(domain: "CineRokExport", code: 13, userInfo: [NSLocalizedDescriptionKey: "Could not prepare the photo for export."])
    }
    keepTemporaryFile = true
    return url
  }

  private func saveExportToGallery(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard
      let args = call.arguments as? [String: Any],
      let path = args["path"] as? String,
      FileManager.default.fileExists(atPath: path)
    else {
      result(FlutterError(code: "export_missing", message: "The exported video is no longer available.", details: nil))
      return
    }
    let url = URL(fileURLWithPath: path)
    PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
      guard status == .authorized else {
        DispatchQueue.main.async {
          result(FlutterError(code: "photos_permission_denied", message: "Allow CineRok to add videos to Photos, then try again.", details: nil))
        }
        return
      }
      PHPhotoLibrary.shared().performChanges({
        PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
      }) { success, error in
        if success {
          DispatchQueue.main.async { result(url.path) }
        } else {
          DispatchQueue.main.async {
            result(FlutterError(code: "gallery_save_failed", message: error?.localizedDescription ?? "Could not save the video to Photos.", details: nil))
          }
        }
      }
    }
  }

  private func shareExport(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard
      let args = call.arguments as? [String: Any],
      let path = args["uriOrPath"] as? String,
      FileManager.default.fileExists(atPath: path)
    else {
      result(FlutterError(code: "export_missing", message: "The exported video is no longer available.", details: nil))
      return
    }
    DispatchQueue.main.async {
      guard let root = UIApplication.shared.connectedScenes
        .compactMap({ $0 as? UIWindowScene })
        .flatMap({ $0.windows })
        .first(where: \.isKeyWindow)?.rootViewController else {
        result(FlutterError(code: "share_unavailable", message: "Could not open the share menu.", details: nil))
        return
      }
      var presenter = root
      while let presented = presenter.presentedViewController { presenter = presented }
      let shareSheet = UIActivityViewController(activityItems: [URL(fileURLWithPath: path)], applicationActivities: nil)
      if let popover = shareSheet.popoverPresentationController {
        popover.sourceView = presenter.view
        popover.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.midY, width: 0, height: 0)
        popover.permittedArrowDirections = []
      }
      presenter.present(shareSheet, animated: true)
      result(nil)
    }
  }
}
