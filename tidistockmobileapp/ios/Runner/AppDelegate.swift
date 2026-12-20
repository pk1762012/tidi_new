import AVFoundation
import AVKit
import Flutter
import UIKit
#if canImport(WidgetKit)
import WidgetKit
#endif

@main
@objc class AppDelegate: FlutterAppDelegate {
  private var secureField: UITextField?
  private var homeWidgetChannel: FlutterMethodChannel?
  private var pendingWidgetDeepLink: String?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)

    if let controller = window?.rootViewController as? FlutterViewController {
      // 1. Existing screen protection channel
      let protectionChannel = FlutterMethodChannel(
        name: "com.tidi.tidistockmobileapp/screen_protection",
        binaryMessenger: controller.binaryMessenger
      )
      protectionChannel.setMethodCallHandler { [weak self] (call, result) in
        switch call.method {
        case "enableProtection":
          self?.enableScreenProtection()
          result(nil)
        case "disableProtection":
          self?.disableScreenProtection()
          result(nil)
        default:
          result(FlutterMethodNotImplemented)
        }
      }

      // 2. Home-Screen Morning Pulse WidgetKit shared storage bridge
      let widgetChannel = FlutterMethodChannel(
        name: "com.tidi.tidistockmobileapp/home_widget",
        binaryMessenger: controller.binaryMessenger
      )
      homeWidgetChannel = widgetChannel
      widgetChannel.setMethodCallHandler { [weak self] (call, result) in
        switch call.method {
        case "updateMorningPulseWidget":
          if let args = call.arguments as? [String: Any] {
            let groupId = (args["appGroupId"] as? String) ?? "group.com.tidi.tidistockmobileapp"
            let defaults = UserDefaults(suiteName: groupId) ?? UserDefaults.standard
            for (k, v) in args {
              defaults.set(v, forKey: "morning_pulse_\(k)")
            }
            defaults.synchronize()
            #if canImport(WidgetKit)
            if #available(iOS 14.0, *) {
              WidgetCenter.shared.reloadAllTimelines()
            }
            #endif
          }
          result(true)
        case "consumeInitialDeepLink":
          let link = self?.pendingWidgetDeepLink
          self?.pendingWidgetDeepLink = nil
          result(link)
        default:
          result(FlutterMethodNotImplemented)
        }
      }

      // 3. Picture-in-Picture (PiP) native AVPlayerViewController bridge
      let pipChannel = FlutterMethodChannel(
        name: "com.tidi.tidistockmobileapp/pip",
        binaryMessenger: controller.binaryMessenger
      )
      pipChannel.setMethodCallHandler { [weak self] (call, result) in
        switch call.method {
        case "isPipSupported":
          result(AVPictureInPictureController.isPictureInPictureSupported())
        case "enterPipMode":
          guard let args = call.arguments as? [String: Any],
                let urlStr = args["videoUrl"] as? String,
                let url = URL(string: urlStr) else {
            result(false)
            return
          }
          let positionMs = (args["positionMs"] as? NSNumber)?.intValue ?? 0
          self?.presentNativePipPlayer(url: url, positionMs: positionMs)
          result(true)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  override func application(
    _ app: UIApplication,
    open url: URL,
    options: [UIApplication.OpenURLOptionsKey: Any] = [:]
  ) -> Bool {
    if url.scheme == "tidiwealth" {
      let uriStr = url.absoluteString
      if let channel = homeWidgetChannel {
        channel.invokeMethod("onWidgetDeepLink", arguments: uriStr)
      } else {
        pendingWidgetDeepLink = uriStr
      }
      return true
    }
    return super.application(app, open: url, options: options)
  }

  private func presentNativePipPlayer(url: URL, positionMs: Int) {
    DispatchQueue.main.async { [weak self] in
      guard let root = self?.window?.rootViewController else { return }
      do {
        try AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try AVAudioSession.sharedInstance().setActive(true)
      } catch {}

      let player = AVPlayer(url: url)
      if positionMs > 0 {
        let cmTime = CMTime(value: CMTimeValue(positionMs), timescale: 1000)
        player.seek(to: cmTime)
      }
      let playerVC = AVPlayerViewController()
      playerVC.player = player
      playerVC.allowsPictureInPicturePlayback = true
      if #available(iOS 14.2, *) {
        playerVC.canStartPictureInPictureAutomaticallyFromInline = true
      }
      root.present(playerVC, animated: true) {
        player.play()
      }
    }
  }

  private func enableScreenProtection() {
    guard secureField == nil else { return }
    DispatchQueue.main.async { [weak self] in
      guard let window = self?.window else { return }
      let field = UITextField()
      field.isSecureTextEntry = true
      field.isUserInteractionEnabled = false
      field.translatesAutoresizingMaskIntoConstraints = false
      window.addSubview(field)
      NSLayoutConstraint.activate([
        field.centerXAnchor.constraint(equalTo: window.centerXAnchor),
        field.centerYAnchor.constraint(equalTo: window.centerYAnchor)
      ])
      window.layer.superlayer?.addSublayer(field.layer)
      // NOTE: this used to also run
      //   field.layer.sublayers?.first?.addSublayer(window.layer)
      // to reparent the window's layer INTO the secure field's layer. On modern
      // iOS (UIScene) window.layer.superlayer is nil, so the line above is a
      // no-op and field.layer stays a descendant of window.layer — so moving the
      // window UNDER the field creates a CoreAnimation layer-tree cycle and
      // crashes the instant a protected screen (Stock Recommendation / Model
      // Portfolio) renders. Removed (along with its disable-side undo below).
      self?.secureField = field
    }
  }

  private func disableScreenProtection() {
    DispatchQueue.main.async { [weak self] in
      guard let field = self?.secureField else { return }
      // No window-layer reparenting to undo any more (see enableScreenProtection):
      // with the cycle line gone the window's layer was never moved, so the old
      // restore here was window.layer.addSublayer(window.layer) — a layer added
      // to itself, the same crash on navigate-away. Just tear down the field.
      field.layer.removeFromSuperlayer()
      field.removeFromSuperview()
      self?.secureField = nil
    }
  }
}
