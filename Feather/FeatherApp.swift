//
//  FeatherApp.swift
//  Feather
//
//  Created by samara on 10.04.2025.
//

import SwiftUI
import Nuke
import IDeviceSwift
import OSLog

@main
struct FeatherApp: App {
	@UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
	
	let heartbeat = HeartbeatManager.shared
	
	@StateObject var downloadManager = DownloadManager.shared
	let storage = Storage.shared

	@State private var _signingDoneVisible = false
	@State private var _toastMessage: String?
	@State private var _toastToken = UUID()

	var body: some Scene {
		WindowGroup {
			VStack {
				DownloadHeaderView(downloadManager: downloadManager)
					.transition(.move(edge: .top).combined(with: .opacity))
				VariedTabbarView()
					.environment(\.managedObjectContext, storage.context)
					.onOpenURL(perform: _handleURL)
					.transition(.move(edge: .top).combined(with: .opacity))
			}
			.overlay(alignment: .top) {
				VStack(spacing: 8) {
					if _signingDoneVisible {
						Label("签名完成", systemImage: "checkmark.circle.fill")
							.font(.headline)
							.padding(.horizontal, 20)
							.padding(.vertical, 12)
							.background(.regularMaterial, in: Capsule())
							.transition(.move(edge: .top).combined(with: .opacity))
					}
					if let message = _toastMessage {
						Label(message, systemImage: "checkmark.circle.fill")
							.font(.headline)
							.padding(.horizontal, 20)
							.padding(.vertical, 12)
							.background(.regularMaterial, in: Capsule())
							.transition(.move(edge: .top).combined(with: .opacity))
					}
				}
				.padding(.top, 8)
			}
			.animation(.spring(), value: _signingDoneVisible)
			.onReceive(NotificationCenter.default.publisher(for: .featherSigningDidFinish)) { _ in
				_signingDoneVisible = true
				Task { @MainActor in
					try? await Task.sleep(nanoseconds: 2_000_000_000)
					_signingDoneVisible = false
				}
			}
			.animation(.spring(), value: _toastMessage)
			.onReceive(NotificationCenter.default.publisher(for: .featherToast)) { note in
				let message = note.object as? String ?? "已复制"
				_toastMessage = message
				let token = UUID()
				_toastToken = token
				Task { @MainActor in
					try? await Task.sleep(nanoseconds: 1_500_000_000)
					if _toastToken == token { _toastMessage = nil }
				}
			}
			.animation(.smooth, value: downloadManager.manualDownloads.description)
			.onReceive(NotificationCenter.default.publisher(for: .heartbeatInvalidHost)) { _ in
				DispatchQueue.main.async {
					UIAlertController.showAlertWithOk(
						title: "InvalidHostID",
						message: .localized("Your pairing file is invalid and is incompatible with your device, please import a valid pairing file.")
					)
				}
			}
			// dear god help me
			.onAppear {
				if let style = UIUserInterfaceStyle(rawValue: UserDefaults.standard.integer(forKey: "Feather.userInterfaceStyle")) {
					UIApplication.topViewController()?.view.window?.overrideUserInterfaceStyle = style
				}
				
				UIApplication.topViewController()?.view.window?.tintColor = UIColor(Color(hex: UserDefaults.standard.string(forKey: "Feather.userTintColor") ?? "#848ef9"))
			}
		}
	}
	
	private func _handleURL(_ url: URL) {
		if url.scheme == "feather" {
			/// feather://cert-platform-config?token=<token|base64>&udid=<udid>&endpoint=<url>&check=<cert_check.php url>&autosync=1
			/// Provision the certificate station credentials without touching the UI.
			if url.host == "cert-platform-config" {
				guard
					let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
					let queryItems = components.queryItems
				else { return }

				let values = queryItems.reduce(into: [String: String]()) { $0[$1.name.lowercased()] = $1.value }
				func decoded(_ value: String?) -> String? {
					guard let value else { return nil }
					let normalized = value.replacingOccurrences(of: " ", with: "+")
					if let data = Data(base64Encoded: normalized),
					   let string = String(data: data, encoding: .utf8),
					   !string.isEmpty { return string }
					return value.removingPercentEncoding
				}

				let token = decoded(values["token"])
				let udid = decoded(values["udid"])
				let endpoint = decoded(values["endpoint"])
				let checkEndpoint = decoded(values["check"])
				var autoSync: Bool?
				if let raw = values["autosync"] {
					autoSync = ["1", "true", "yes"].contains(raw.lowercased())
				}

				CertificatePlatformConfig.configure(
					endpoint: endpoint,
					token: token,
					udid: udid,
					autoSync: autoSync
				)
				CertCheckService.shared.configure(endpoint: checkEndpoint)

				CertificatePlatformService.shared.sync { result in
					switch result {
					case .success(let count):
						UIAlertController.showAlertWithOk(
							title: "证书站",
							message: "同步完成，导入 \(count) 张证书。"
						)
					case .failure(let error):
						UIAlertController.showAlertWithOk(
							title: "证书站",
							message: error.localizedDescription
						)
					}
				}
				return
			}
			/// feather://sources-refresh re-fetches the default sources from the backend manifest.
			if url.host == "sources-refresh" {
				DefaultSourcesLoader.shared.refreshFromManifest { result in
					let title = "软件源"
					let message: String
					switch result {
					case .success(let count): message = "同步完成，导入 \(count) 个软件源。"
					case .failure(let error): message = error.localizedDescription
					}
					DispatchQueue.main.async {
						UIAlertController.showAlertWithOk(title: title, message: message)
					}
				}
				return
			}
			/// feather://cert-sync triggers a manual sync using stored credentials.
			if url.host == "cert-sync" {
				CertificatePlatformService.shared.sync { result in
					switch result {
					case .success(let count):
						UIAlertController.showAlertWithOk(
							title: "证书站",
							message: "同步完成，导入 \(count) 张证书。"
						)
					case .failure(let error):
						UIAlertController.showAlertWithOk(
							title: "证书站",
							message: error.localizedDescription
						)
					}
				}
				return
			}
			/// feather://import-certificate?p12=<base64>&mobileprovision=<base64>&password=<base64>
			if url.host == "import-certificate" {
				guard
					let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
					let queryItems = components.queryItems
				else {
					return
				}
				
				func queryValue(_ name: String) -> String? {
					queryItems.first(where: { $0.name == name })?.value?.removingPercentEncoding
				}
				
				guard
					let p12Base64 = queryValue("p12"),
					let provisionBase64 = queryValue("mobileprovision"),
					let passwordBase64 = queryValue("password"),
					let passwordData = Data(base64Encoded: passwordBase64),
					let password = String(data: passwordData, encoding: .utf8)
				else {
					return
				}
				
				let generator = UINotificationFeedbackGenerator()
				generator.prepare()
				
				guard
					let p12URL = FileManager.default.decodeAndWrite(base64: p12Base64, pathComponent: ".p12"),
					let provisionURL = FileManager.default.decodeAndWrite(base64: provisionBase64, pathComponent: ".mobileprovision"),
					FR.checkPasswordForCertificate(for: p12URL, with: password, using: provisionURL)
				else {
					generator.notificationOccurred(.error)
					return
				}
				
				FR.handleCertificateFiles(
					p12URL: p12URL,
					provisionURL: provisionURL,
					p12Password: password
				) { error in
					if let error = error {
						UIAlertController.showAlertWithOk(title: .localized("Error"), message: error.localizedDescription)
					} else {
						generator.notificationOccurred(.success)
					}
				}
				
				return
			}
			/// feather://export-certificate?callback_template=<template>
			/// ?callback_template=: This is how we callback to the application requesting the certificate, this will be a url scheme
			/// 	example: livecontainer%3A%2F%2Fcertificate%3Fcert%3D%24%28BASE64_CERT%29%26password%3D%24%28PASSWORD%29
			/// 	decoded: livecontainer://certificate?cert=$(BASE64_CERT)&password=$(PASSWORD)
			/// $(BASE64_CERT) and $(PASSWORD) must be presenting in the callback template so we can replace them with the proper content
			if url.host == "export-certificate" {
				guard
					let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
				else {
					return
				}
				
				let queryItems = components.queryItems?.reduce(into: [String: String]()) { $0[$1.name.lowercased()] = $1.value } ?? [:]
				guard let callbackTemplate = queryItems["callback_template"]?.removingPercentEncoding else { return }
				
				FR.exportCertificateAndOpenUrl(using: callbackTemplate)
			}
			/// feather://source/<url>
			if let fullPath = url.validatedScheme(after: "/source/") {
				FR.handleSource(fullPath) { }
			}
			/// feather://install/<url.ipa>
			if
				let fullPath = url.validatedScheme(after: "/install/"),
				let downloadURL = URL(string: fullPath)
			{
				UIAlertController.showAlertWithCancel(
					title: .localized("Install"),
					message: .localized("Do you want to download and install this file?") + "\n\n\(downloadURL)",
					actions: [
						UIAlertAction(title: .localized("Install"), style: .default) { _ in
							_ = DownloadManager.shared.startDownload(from: downloadURL)
						}
					]
				)
			}
		} else {
			if url.pathExtension == "ipa" || url.pathExtension == "tipa" {
				if FileManager.default.isFileFromFileProvider(at: url) {
					guard url.startAccessingSecurityScopedResource() else { return }
					FR.handlePackageFile(url) { _ in }
				} else {
					FR.handlePackageFile(url) { _ in }
				}
				
				return
			}
		}
	}
}

class AppDelegate: NSObject, UIApplicationDelegate {
	func application(
		_ application: UIApplication,
		didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
	) -> Bool {
		_createPipeline()
		_createDocumentsDirectories()
		ResetView.clearWorkCache()
		_forceSemiLocalInstallMode()
		_addDefaultCertificates()
		DefaultSourcesLoader.shared.autoImportIfNeeded()
		CertificatePlatformService.shared.autoSyncIfNeeded()
		return true
	}

	/// 猫腻签只在本机安装：强制 Semi Local + 127.0.0.1。
	/// 本地安装器在 App 内提供 IPA，plist 由自建 sign.mnios.cn HTTPS 接口生成，
	/// 不依赖 backloop.dev / palera.in 证书包，也不上传 IPA 到任何服务器。
	private func _forceSemiLocalInstallMode() {
		let defaults = UserDefaults.standard
		defaults.set(0, forKey: "Feather.installationMethod") // Server（本地服务）
		defaults.set(1, forKey: "Feather.serverMethod")       // Semi Local（HTTP）
		defaults.set(true, forKey: "Feather.ipFix")           // 只用 127.0.0.1

		// 清掉历史 Fully Local 证书残留，避免任何 TLS 相关逻辑误触发。
		let docs = URL.documentsDirectory
		for name in ["server.crt", "server.pem", "commonName.txt"] {
			let file = docs.appendingPathComponent(name)
			if FileManager.default.fileExists(atPath: file.path) {
				try? FileManager.default.removeItem(at: file)
			}
		}
	}

	private func _createPipeline() {
		DataLoader.sharedUrlCache.diskCapacity = 0
		
		let pipeline = ImagePipeline {
			let dataLoader: DataLoader = {
				let config = URLSessionConfiguration.default
				config.urlCache = nil
				return DataLoader(configuration: config)
			}()
			let dataCache = try? DataCache(name: "ios.maoni.sign.datacache") // disk cache
			let imageCache = Nuke.ImageCache() // memory cache
			dataCache?.sizeLimit = 500 * 1024 * 1024
			imageCache.costLimit = 100 * 1024 * 1024
			$0.dataCache = dataCache
			$0.imageCache = imageCache
			$0.dataLoader = dataLoader
			$0.dataCachePolicy = .automatic
			$0.isStoringPreviewsInMemoryCache = false
		}
		
		ImagePipeline.shared = pipeline
	}
	
	private func _createDocumentsDirectories() {
		let fileManager = FileManager.default

		let directories: [URL] = [
			fileManager.archives,
			fileManager.certificates,
			fileManager.signed,
			fileManager.unsigned
		]
		
		for url in directories {
			try? fileManager.createDirectoryIfNeeded(at: url)
		}
	}
	
	private func _addDefaultCertificates() {
		guard
			UserDefaults.standard.bool(forKey: "feather.didImportDefaultCertificates") == false,
			let signingAssetsURL = Bundle.main.url(forResource: "signing-assets", withExtension: nil)
		else {
			return
		}
		
		do {
			let folderContents = try FileManager.default.contentsOfDirectory(
				at: signingAssetsURL,
				includingPropertiesForKeys: nil,
				options: .skipsHiddenFiles
			)
			
			for folderURL in folderContents {
				guard folderURL.hasDirectoryPath else { continue }
				
				let certName = folderURL.lastPathComponent
				
				let p12Url = folderURL.appendingPathComponent("cert.p12")
				let provisionUrl = folderURL.appendingPathComponent("cert.mobileprovision")
				let passwordUrl = folderURL.appendingPathComponent("cert.txt")
				
				guard
					FileManager.default.fileExists(atPath: p12Url.path),
					FileManager.default.fileExists(atPath: provisionUrl.path),
					FileManager.default.fileExists(atPath: passwordUrl.path)
				else {
					Logger.misc.warning("Skipping \(certName): missing required files")
					continue
				}
				
				let password = try String(contentsOf: passwordUrl, encoding: .utf8)
				
				FR.handleCertificateFiles(
					p12URL: p12Url,
					provisionURL: provisionUrl,
					p12Password: password,
					certificateName: certName,
					isDefault: true
				) { _ in
					
				}
			}
			UserDefaults.standard.set(true, forKey: "feather.didImportDefaultCertificates")
		} catch {
			Logger.misc.error("Failed to list signing-assets: \(error)")
		}
	}

}
