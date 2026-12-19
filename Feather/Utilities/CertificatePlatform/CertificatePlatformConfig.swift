//
//  CertificatePlatformConfig.swift
//  Feather
//
//  Certificate station integration. No UI changes required:
//  settings are provisioned via feather://cert-platform-config?...
//

import Foundation
import UIKit
import Security

enum CertificatePlatformConfig {
	static let defaultEndpoint = "https://cer.zyxq.cc/api/Getcertificate"

	private enum Key {
		static let endpoint = "feather.certPlatform.endpoint"
		static let udid = "feather.certPlatform.udid"
		static let autoSync = "feather.certPlatform.autoSync"
		static let fingerprints = "feather.certPlatform.fingerprints"
		static let tokenAccount = "feather.certPlatform.token"
	}

	static var endpoint: URL {
		let raw = UserDefaults.standard.string(forKey: Key.endpoint) ?? defaultEndpoint
		return URL(string: raw) ?? URL(string: defaultEndpoint)!
	}

	static var udid: String {
		if let custom = UserDefaults.standard.string(forKey: Key.udid), !custom.isEmpty {
			return custom
		}
		return UIDevice.current.identifierForVendor?.uuidString ?? ""
	}

	static var autoSync: Bool {
		get { UserDefaults.standard.object(forKey: Key.autoSync) as? Bool ?? true }
		set { UserDefaults.standard.set(newValue, forKey: Key.autoSync) }
	}

	static var token: String? {
		get { Keychain.string(for: Key.tokenAccount) }
		set {
			if let value = newValue, !value.isEmpty {
				Keychain.save(value, for: Key.tokenAccount)
			} else {
				Keychain.delete(for: Key.tokenAccount)
			}
		}
	}

	static func configure(endpoint: String?, token: String?, udid: String?, autoSync: Bool?) {
		if let endpoint, !endpoint.isEmpty {
			UserDefaults.standard.set(endpoint, forKey: Key.endpoint)
		}
		if let token {
			self.token = token
		}
		if let udid, !udid.isEmpty {
			UserDefaults.standard.set(udid, forKey: Key.udid)
		}
		if let autoSync {
			self.autoSync = autoSync
		}
	}

	static func hasImported(_ fingerprint: String) -> Bool {
		(UserDefaults.standard.array(forKey: Key.fingerprints) as? [String] ?? []).contains(fingerprint)
	}

	static func markImported(_ fingerprint: String) {
		var set = Set(UserDefaults.standard.array(forKey: Key.fingerprints) as? [String] ?? [])
		set.insert(fingerprint)
		UserDefaults.standard.set(Array(set), forKey: Key.fingerprints)
	}
}

private enum Keychain {
	static func save(_ value: String, for account: String) {
		guard let data = value.data(using: .utf8) else { return }
		let query: [String: Any] = [
			kSecClass as String: kSecClassGenericPassword,
			kSecAttrService as String: "com.feather.certplatform",
			kSecAttrAccount as String: account,
			kSecValueData as String: data,
			kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly
		]
		let status = SecItemAdd(query as CFDictionary, nil)
		if status == errSecDuplicateItem {
			SecItemUpdate(
				[kSecClass as String: kSecClassGenericPassword,
				 kSecAttrService as String: "com.feather.certplatform",
				 kSecAttrAccount as String: account] as CFDictionary,
				[kSecValueData as String: data] as CFDictionary
			)
		}
	}

	static func string(for account: String) -> String? {
		let query: [String: Any] = [
			kSecClass as String: kSecClassGenericPassword,
			kSecAttrService as String: "com.feather.certplatform",
			kSecAttrAccount as String: account,
			kSecReturnData as String: true,
			kSecMatchLimit as String: kSecMatchLimitOne
		]
		var item: CFTypeRef?
		guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
			  let data = item as? Data else { return nil }
		return String(data: data, encoding: .utf8)
	}

	static func delete(for account: String) {
		SecItemDelete([
			kSecClass as String: kSecClassGenericPassword,
			kSecAttrService as String: "com.feather.certplatform",
			kSecAttrAccount as String: account
		] as CFDictionary)
	}
}
