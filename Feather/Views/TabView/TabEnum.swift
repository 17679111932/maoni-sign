//
//  TabEnum.swift
//  feather
//
//  Created by samara on 22.03.2025.
//

import SwiftUI
import NimbleViews

enum TabEnum: String, CaseIterable, Hashable {
	case sources
	case library
	case signed
	case settings
	case certificates
	
	var title: String {
		switch self {
		case .sources:     	return "资源"
		case .library: 		return "文件"
		case .signed: 		return "下载"
		case .settings: 	return "我的"
		case .certificates:	return .localized("Certificates")
		}
	}
	
	var icon: String {
		switch self {
		case .sources: 		return "shippingbox.fill"
		case .library: 		return "folder.fill"
		case .signed: 		return "arrow.down.to.line"
		case .settings: 	return "person.crop.circle.fill"
		case .certificates: return "person.text.rectangle"
		}
	}
	
	@ViewBuilder
	static func view(for tab: TabEnum) -> some View {
		switch tab {
		case .sources: DefaultSourceTabView()
		case .library: LibraryView(mode: .imported)
		case .signed: LibraryView(mode: .signed)
		case .settings: SettingsView()
		case .certificates: NBNavigationView(.localized("Certificates")) { CertificatesView() }
		}
	}
	
	static var defaultTabs: [TabEnum] {
		return [
			.sources,
			.library,
			.signed,
			.settings
		]
	}
	
	static var customizableTabs: [TabEnum] {
		return [
			.certificates
		]
	}
}
