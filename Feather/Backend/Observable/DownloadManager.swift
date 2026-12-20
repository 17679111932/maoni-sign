//
//  enum.swift
//  Feather
//
//  Created by samara on 3.05.2025.
//

import Foundation
import Combine
import UIKit.UIImpactFeedbackGenerator
import BackgroundTasks

class Download: Identifiable, @unchecked Sendable {
	@Published var progress: Double = 0.0
	@Published var bytesDownloaded: Int64 = 0
	@Published var totalBytes: Int64 = 0
	@Published var unpackageProgress: Double = 0.0
	@Published var speedBytesPerSecond: Double = 0  // live download speed
	@Published var isPaused: Bool = false
	var lastSampleBytes: Int64 = 0
	var lastSampleTime: Date = Date()
	
	var overallProgress: Double {
		onlyArchiving
		? unpackageProgress
		: (0.3 * unpackageProgress) + (0.7 * progress)
	}
	
	var task: URLSessionDownloadTask?
	var resumeData: Data?
	// 网络切换等可恢复失败时自动重试：保留任务并尝试续传
	@Published var isAutoRetrying: Bool = false
	var retryCount: Int = 0
	
	let id: String
	let url: URL
	let fileName: String
	let onlyArchiving: Bool
	var sourceProvenance: SourceAppProvenance?
	
	init(
		id: String,
		url: URL,
		onlyArchiving: Bool = false,
		sourceProvenance: SourceAppProvenance? = nil
	) {
		self.id = id
		self.url = url
		self.onlyArchiving = onlyArchiving
		self.sourceProvenance = sourceProvenance
		self.fileName = url.lastPathComponent
	}
}

class DownloadManager: NSObject, ObservableObject {
	static let shared = DownloadManager()
	
	@Published var downloads: [Download] = []
	
	var manualDownloads: [Download] {
		downloads.filter { isManualDownload($0.id) }
	}
	
	private var _session: URLSession!
	
	#if !targetEnvironment(macCatalyst)
	private func _updateBackgroundAudioState() {
		if #unavailable(iOS 26.0){
			if !downloads.isEmpty {
				BackgroundAudioManager.shared.start()
			} else  {
				BackgroundAudioManager.shared.stop()
			}
		}
	}
	#endif
	
	override init() {
		super.init()
		let configuration = URLSessionConfiguration.default
		_session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
	}
	
	func startDownload(
		from url: URL,
		id: String = UUID().uuidString,
		sourceProvenance: SourceAppProvenance? = nil
	) -> Download {
		let requestHasSourceProvenance = sourceProvenance != nil
		if let existingDownload = downloads.first(where: {
			$0.url == url && ($0.sourceProvenance != nil) == requestHasSourceProvenance
		}) {
			resumeDownload(existingDownload)
			return existingDownload
		}
		
		let download = Download(id: id, url: url, sourceProvenance: sourceProvenance)
		
		let task = _session.downloadTask(with: url)
		download.task = task
		task.resume()
		
		downloads.append(download)
		
		#if !targetEnvironment(macCatalyst)
		if #available(iOS 26.0, *) {
			BackgroundTaskManager.shared.startTask(for: id, filename: url.lastPathComponent)
		} else {
			_updateBackgroundAudioState()
		}
		#endif
		
		return download
	}
	
	func startArchive(
		from url: URL,
		id: String = UUID().uuidString
	) -> Download {
		let download = Download(id: id, url: url, onlyArchiving: true)
		downloads.append(download)
		
		#if !targetEnvironment(macCatalyst)
		_updateBackgroundAudioState()
		#endif
		
		return download
	}
	
	/// 暂停下载：用官方接口取消并拿到 resumeData，保证后续能真正续传而非从头下载。
	func pauseDownload(_ download: Download) {
		guard !download.isPaused else { return }
		download.isPaused = true
		download.isAutoRetrying = false
		download.speedBytesPerSecond = 0

		guard let task = download.task else { return }
		// cancel() 不保证把 resumeData 放进 error.userInfo；cancel(byProducingResumeData:)
		// 是系统提供的专用接口，回调里直接给出可用于续传的数据。
		task.cancel(byProducingResumeData:) { [weak download] data in
			guard let download else { return }
			DispatchQueue.main.async {
				if let data, !data.isEmpty {
					download.resumeData = data
				}
			}
		}
	}

	func resumeDownload(_ download: Download) {
		download.isPaused = false
		download.isAutoRetrying = false
		download.speedBytesPerSecond = 0
		download.lastSampleBytes = download.bytesDownloaded
		download.lastSampleTime = Date()

		if let resumeData = download.resumeData {
			let task = _session.downloadTask(withResumeData: resumeData)
			download.task = task
			task.resume()
			download.resumeData = nil
		} else if let url = download.task?.originalRequest?.url {
			let task = _session.downloadTask(with: url)
			download.task = task
			task.resume()
		} else {
			let task = _session.downloadTask(with: download.url)
			download.task = task
			task.resume()
		}

		#if !targetEnvironment(macCatalyst)
		_updateBackgroundAudioState()
		#endif
	}
	
	func cancelDownload(_ download: Download) {
		download.task?.cancel()
		download.isPaused = false
		download.isAutoRetrying = false
		
		if let index = downloads.firstIndex(where: { $0.id == download.id }) {
			downloads.remove(at: index)
			
			#if !targetEnvironment(macCatalyst)
			_updateBackgroundAudioState()

			if #available(iOS 26.0, *) {
				BackgroundTaskManager.shared.stopTask(for: download.id, success: false)
			}
			#endif
		}
	}
	
	func isManualDownload(_ string: String) -> Bool {
		return string.contains("FeatherManualDownload")
	}
	
	func getDownload(by id: String) -> Download? {
		return downloads.first(where: { $0.id == id })
	}
	
	func getDownloadIndex(by id: String) -> Int? {
		return downloads.firstIndex(where: { $0.id == id })
	}
	
	func getDownloadTask(by task: URLSessionDownloadTask) -> Download? {
		return downloads.first(where: { $0.task == task })
	}
}

extension DownloadManager: URLSessionDownloadDelegate {
	
	func handlePachageFile(url: URL, dl: Download) throws {
		FR.handlePackageFile(url, download: dl) { err in
			if err != nil {
				let generator = UINotificationFeedbackGenerator()
				generator.notificationOccurred(.error)
			}
			
			DispatchQueue.main.async {
				if let index = DownloadManager.shared.getDownloadIndex(by: dl.id) {
					DownloadManager.shared.downloads.remove(at: index)
					
					#if !targetEnvironment(macCatalyst)
					if #available(iOS 26.0, *) {
						BackgroundTaskManager.shared.updateProgress(for: dl.id, progress: 1.0)
					}
					
					self._updateBackgroundAudioState()
					#endif
				}
			}
		}
	}
	
	func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
		guard let download = getDownloadTask(by: downloadTask) else { return }
		
		let tempDirectory = FileManager.default.temporaryDirectory
		let customTempDir = tempDirectory.appendingPathComponent("FeatherDownloads", isDirectory: true)
		
		do {
			try FileManager.default.createDirectoryIfNeeded(at: customTempDir)
			
			// Use the server-suggested filename if available, otherwise fallback
			let suggestedFileName = downloadTask.response?.suggestedFilename ?? download.fileName
			let destinationURL = customTempDir.appendingPathComponent(suggestedFileName)
			
			try FileManager.default.removeFileIfNeeded(at: destinationURL)
			try FileManager.default.moveItem(at: location, to: destinationURL)
			
			try handlePachageFile(url: destinationURL, dl: download)
		} catch {
			print("Error handling downloaded file: \(error.localizedDescription)")
		}
	}
	
	func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
		guard let download = getDownloadTask(by: downloadTask) else { return }
		
		DispatchQueue.main.async {
			// 数据恢复写入说明网络已经恢复，清零自动重试计数
			download.retryCount = 0
			download.isAutoRetrying = false
			download.progress = totalBytesExpectedToWrite > 0
			? Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
			: 0
			download.bytesDownloaded = totalBytesWritten
			download.totalBytes = totalBytesExpectedToWrite

			// Compute live speed from bytes written over elapsed time.
			let now = Date()
			let elapsed = now.timeIntervalSince(download.lastSampleTime)
			if elapsed >= 0.5 {
				let delta = totalBytesWritten - download.lastSampleBytes
				download.speedBytesPerSecond = Double(delta) / elapsed
				download.lastSampleBytes = totalBytesWritten
				download.lastSampleTime = now
			}
			
			#if !targetEnvironment(macCatalyst)
			if #available(iOS 26.0, *) {
				BackgroundTaskManager.shared.updateProgress(for: download.id, progress: download.overallProgress)
			}
			#endif
		}
	}
	
	func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
		guard
			let error = error,
			let downloadTask = task as? URLSessionDownloadTask,
			let download = downloads.first(where: { $0.task?.taskIdentifier == downloadTask.taskIdentifier })
		else {
			return
		}

		let nsError = error as NSError
		// NSURLErrorCancelled 由我们主动触发（暂停 or 删除）。
		// 暂停时 resumeData 已由 cancelByProducingResumeData 回调保存；这里绝不能
		// 把任务从列表移除，否则点"继续"时会重新新建 task 从头下载。
		if nsError.code == NSURLErrorCancelled {
			return
		}

		// 切换网络、信号中断等属于可恢复错误：保留任务，存下 resumeData 并自动重试
		let recoverableCodes: Set<Int> = [
			NSURLErrorTimedOut,
			NSURLErrorCannotFindHost,
			NSURLErrorCannotConnectToHost,
			NSURLErrorNetworkConnectionLost,
			NSURLErrorDNSLookupFailed,
			NSURLErrorNotConnectedToInternet,
			NSURLErrorDataNotAllowed,
			NSURLErrorCannotLoadFromNetwork,
			NSURLErrorSecureConnectionFailed
		]
		if recoverableCodes.contains(nsError.code) {
			if let data = nsError.userInfo[NSURLSessionDownloadTaskResumeData] as? Data, !data.isEmpty {
				download.resumeData = data
			}
			download.isPaused = true
			download.isAutoRetrying = true
			download.speedBytesPerSecond = 0
			download.retryCount += 1

			// 最多自动重试 10 次（约 30 秒）；之后仍保留在列表中，可手动点继续。
			if download.retryCount <= 10 {
				DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self, weak download] in
					guard
						let self,
						let download,
						download.isAutoRetrying,
						self.downloads.contains(where: { $0.id == download.id })
					else { return }
					self.resumeDownload(download)
				}
			} else {
				download.isAutoRetrying = false
			}
			return
		}

		DispatchQueue.main.async {
			if let index = self.getDownloadIndex(by: download.id) {
				self.downloads.remove(at: index)
			}
		}
	}
}
