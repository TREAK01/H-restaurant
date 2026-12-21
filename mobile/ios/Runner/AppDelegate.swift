import Flutter
import UIKit
import Security

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
  private var pending: FlutterResult?
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "HouseholdLocal") else { return }
    let channel = FlutterMethodChannel(name: "hejiali/local", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { [weak self] call, reply in
      guard let self = self else { return }
      if ["readSession", "writeSession", "clearSession"].contains(call.method) {
        var query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "com.treak01.hejiali.session", kSecAttrAccount as String: "family"]
        var status: OSStatus
        if call.method == "readSession" {
          query[kSecReturnData as String] = true
          var found: CFTypeRef?
          status = SecItemCopyMatching(query as CFDictionary, &found)
          if status == errSecSuccess, let data = found as? Data {
            reply(String(data: data, encoding: .utf8))
            return
          }
        } else if let text = call.arguments as? String, call.method == "writeSession" {
          let values: [String: Any] = [kSecValueData as String: Data(text.utf8),
              kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
          status = SecItemUpdate(query as CFDictionary, values as CFDictionary)
          if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(values) { _, new in new } as CFDictionary, nil)
          }
        } else {
          status = SecItemDelete(query as CFDictionary)
        }
        if status == errSecSuccess || status == errSecItemNotFound { reply(nil) }
        else { reply(FlutterError(code: "vault", message: "无法访问本机凭据", details: nil)) }
        return
      }
      if call.method == "directory" {
        do {
          var dir = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("Household")
          try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
          var values = URLResourceValues()
          values.isExcludedFromBackup = true
          try dir.setResourceValues(values)
          reply(dir.path)
        } catch { reply(FlutterError(code: "storage", message: "无法打开本地目录", details: nil)) }
        return
      }
      let source: UIImagePickerController.SourceType = call.method == "camera" ? .camera : .photoLibrary
      guard self.pending == nil, UIImagePickerController.isSourceTypeAvailable(source),
        let root = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
          .flatMap({ $0.windows }).first(where: { $0.isKeyWindow })?.rootViewController else {
        reply(FlutterError(code: "picker", message: "无法打开相机或相册", details: nil))
        return
      }
      self.pending = reply
      let picker = UIImagePickerController()
      picker.sourceType = source
      picker.delegate = self
      root.present(picker, animated: true)
    }
  }

  func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
    picker.dismiss(animated: true)
    pending?(nil)
    pending = nil
  }

  func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
    defer { picker.dismiss(animated: true); pending = nil }
    guard let image = info[.originalImage] as? UIImage else { pending?(nil); return }
    let factor = min(1, 1920 / max(image.size.width, image.size.height))
    let size = CGSize(width: image.size.width * factor, height: image.size.height * factor)
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    let data = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.85) { _ in
      image.draw(in: CGRect(origin: .zero, size: size))
    }
    pending?(FlutterStandardTypedData(bytes: data))
  }
}
