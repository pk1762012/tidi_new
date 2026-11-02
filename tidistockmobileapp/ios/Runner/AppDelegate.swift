import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  private var secureField: UITextField?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)

    let controller = window?.rootViewController as! FlutterViewController
    let channel = FlutterMethodChannel(
      name: "com.tidi.tidistockmobileapp/screen_protection",
      binaryMessenger: controller.binaryMessenger
    )

    channel.setMethodCallHandler { [weak self] (call, result) in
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

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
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
