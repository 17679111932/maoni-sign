//
//  DefaultSourcesLoader.swift
//  Feather
//
//  从服务端签名时注入的 signing-assets/sources.json 读取软件源列表，
//  在首次启动时自动导入到 Feather 的 Sources（Core Data）。
//  token / 域名等敏感信息只留在服务端，用户无需在 App 内配置。
//

import Foundation
import AltSourceKit
import NimbleJSON
import OSLog
import UIKit.UIImpactFeedbackGenerator

final class DefaultSourcesLoader {
	static let shared = DefaultSourcesLoader()
	private init() {}

	private let didImportKey = "feather.didImportDefaultSources"
	private let dataService = NBFetchService()

	private struct Manifest: Decodable {
		let sources: [SourceEntry]
		let manifest_url: String?
	}

	private struct SourceEntry: Decodable {
		let name: String?
		let url: String
		let icon_url: String?
	}

	// MARK: - Default source URLs (for Add Source "Featured" section)

	/// 从签名时注入的 sources.json 读取默认源地址；没有则返回空数组。
	static func defaultSourceURLs() -> [URL] {
		guard let assetsURL = Bundle.main.url(forResource: "signing-assets", withExtension: nil) else { return [] }
		let manifestURL = assetsURL.appendingPathComponent("sources.json")
		guard
			let data = try? Data(contentsOf: manifestURL),
			let manifest = try? JSONDecoder().decode(Manifest.self, from: data)
		else { return [] }
		return manifest.sources.compactMap { URL(string: $0.url) }
	}

	// MARK: - Auto import on launch

	func autoImportIfNeeded() {
		guard !UserDefaults.standard.bool(forKey: didImportKey) else {
			Logger.misc.debug("[DefaultSources] already imported, skip")
			return
		}
		guard let assetsURL = Bundle.main.url(forResource: "signing-assets", withExtension: nil) else {
			Logger.misc.debug("[DefaultSources] no signing-assets, skip")
			return
		}
		let manifestURL = assetsURL.appendingPathComponent("sources.json")
		guard FileManager.default.fileExists(atPath: manifestURL.path) else {
			Logger.misc.debug("[DefaultSources] no injected sources.json, skip")
			return
		}

		do {
			let data = try Data(contentsOf: manifestURL)
			let manifest = try JSONDecoder().decode(Manifest.self, from: data)
			importManifest(manifest) { count in
				UserDefaults.standard.set(true, forKey: self.didImportKey)
				Logger.misc.info("[DefaultSources] imported \(count) source(s)")
			}
		} catch {
			Logger.misc.error("[DefaultSources] failed to read manifest: \(error.localizedDescription)")
		}
	}

	// MARK: - Manual refresh (from manifest_url), used by URL scheme

	func refreshFromManifest(completion: @escaping (Result<Int, Error>) -> Void) {
		guard let assetsURL = Bundle.main.url(forResource: "signing-assets", withExtension: nil) else {
			completion(.failure(LoaderError.noManifest))
			return
		}
		let manifestURL = assetsURL.appendingPathComponent("sources.json")
		guard
			let localData = try? Data(contentsOf: manifestURL),
			let local = try? JSONDecoder().decode(Manifest.self, from: localData),
			let remoteString = local.manifest_url,
			let remoteURL = URL(string: remoteString)
		else {
			completion(.failure(LoaderError.noManifest))
			return
		}

		URLSession.shared.dataTask(with: remoteURL) { data, _, error in
			if let error {
				completion(.failure(error))
				return
			}
			guard let data else {
				completion(.failure(LoaderError.noManifest))
				return
			}
			do {
				let remote = try JSONDecoder().decode(RemoteResponse.self, from: data)
				guard remote.code == 1 else {
					completion(.failure(LoaderError.api(remote.msg)))
					return
				}
				let manifest = Manifest(sources: remote.data.sources, manifest_url: remoteString)
				self.importManifest(manifest) { count in
					completion(.success(count))
				}
			} catch {
				completion(.failure(error))
			}
		}.resume()
	}

	private struct RemoteResponse: Decodable {
		let code: Int
		let msg: String
		let data: RemoteData
	}

	private struct RemoteData: Decodable {
		let name: String?
		let sources: [SourceEntry]
	}

	// MARK: - Import

	private func importManifest(_ manifest: Manifest, completion: @escaping (Int) -> Void) {
		let entries = manifest.sources.compactMap { entry -> (URL, SourceEntry)? in
			guard let url = URL(string: entry.url) else { return nil }
			return (url, entry)
		}
		guard !entries.isEmpty else {
			completion(0)
			return
		}

		let group = DispatchGroup()
		var repos: [URL: ASRepository] = [:]
		let lock = NSLock()

		for (url, entry) in entries {
			let identifier = url.absoluteString
			guard !Storage.shared.sourceExists(identifier) else { continue }

			group.enter()
			dataService.fetch(from: url) { (result: Result<ASRepository, Error>) in
				switch result {
				case .success(let repo):
					lock.lock()
					repos[url] = repo
					lock.unlock()
				case .failure(let error):
					Logger.misc.error("[DefaultSources] fetch \(entry.url) failed: \(error.localizedDescription)")
				}
				group.leave()
			}
		}

		group.notify(queue: .main) {
			guard !repos.isEmpty else {
				completion(0)
				return
			}
			Storage.shared.addSources(repos: repos) { _ in
				completion(repos.count)
			}
		}
	}

	enum LoaderError: LocalizedError {
		case noManifest
		case api(String)

		var errorDescription: String? {
			switch self {
			case .noManifest: return "未找到软件源清单，请重新签名安装"
			case .api(let message): return "软件源接口返回错误：\(message)"
			}
		}
	}
}
