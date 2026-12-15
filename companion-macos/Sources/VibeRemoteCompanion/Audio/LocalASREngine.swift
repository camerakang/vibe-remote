import CTranscribe
import Foundation
import VibeRemoteCore

/// Thread-safe in-process Apple Metal GPU / CPU GGUF inference engine backed by `CTranscribe`
/// (`transcribe.cpp v0.6.0`), plus cloud OpenAI-compatible ASR client and streaming GGUF downloader.
final class LocalASREngine: @unchecked Sendable {
    struct DownloadProgress: Equatable, Sendable {
        let modelID: String
        let downloadedBytes: Int64
        let totalBytes: Int64
        var fraction: Double {
            guard totalBytes > 0 else { return 0 }
            return max(0, min(1, Double(downloadedBytes) / Double(totalBytes)))
        }
    }

    private let computeQueue = DispatchQueue(label: "dev.vibecoding.remote.asr-compute", qos: .userInitiated)
    private let stateLock = NSLock()
    private var modelPtr: OpaquePointer?
    private var sessionPtr: OpaquePointer?
    private var loadedModelID: String?
    private var loadedAccelerator: LocalASRAccelerator?
    private var loadedBackendLabel: String = "Apple Metal / CPU (transcribe.cpp)"

    private var activeDownloads: [String: URLSessionDownloadTask] = [:]
    private var downloadDelegates: [String: StreamDownloadDelegate] = [:]

    static let modelsDirectory: URL = {
        let dir = VibeConfigPersistence.appSupportDirectory().appendingPathComponent("models", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    init() {
        transcribe_log_set(nil, nil)
        _ = transcribe_init_backends_default()
    }

    deinit {
        unloadSynchronously()
    }

    static func modelFileURL(for spec: LocalASRModelSpec) -> URL {
        modelsDirectory.appendingPathComponent(spec.filename)
    }

    static func isDownloaded(_ spec: LocalASRModelSpec) -> Bool {
        fileSizeBytes(for: spec) > 10 * 1024 * 1024
    }

    static func fileSizeBytes(for spec: LocalASRModelSpec) -> Int64 {
        let attrs = try? FileManager.default.attributesOfItem(atPath: modelFileURL(for: spec).path)
        return (attrs?[.size] as? NSNumber)?.int64Value ?? 0
    }

    static func detectedAcceleratorSummary() -> (gpuAvailable: Bool, summary: String) {
        _ = transcribe_init_backends_default()
        let metalReady = transcribe_backend_available(TRANSCRIBE_BACKEND_METAL)
        let count = Int(transcribe_device_count())
        for i in 0..<count {
            if let dev = transcribe_device_get(Int32(i)) {
                var info = transcribe_device_info()
                transcribe_device_info_init(&info)
                if transcribe_device_get_info(dev, &info) == TRANSCRIBE_OK {
                    let isGPU = info.device_type == TRANSCRIBE_DEVICE_TYPE_GPU
                        || info.device_type == TRANSCRIBE_DEVICE_TYPE_IGPU
                    if isGPU {
                        let desc = info.description.map { String(cString: $0) } ?? "Apple GPU"
                        let kind = info.kind.map { String(cString: $0).uppercased() } ?? "METAL"
                        let vramGB = Double(info.memory_total) / (1024.0 * 1024.0 * 1024.0)
                        if vramGB >= 1.0 {
                            return (true, "\(desc) (\(kind) · \(String(format: "%.0f", vramGB)) GB)")
                        }
                        return (true, "\(desc) (\(kind))")
                    }
                }
            }
        }
        if metalReady {
            return (true, "Apple Silicon Metal GPU (transcribe.cpp)")
        }
        return (false, "CPU (Accelerate · transcribe.cpp)")
    }

    static func engineVersion() -> String {
        transcribe_version().map { String(cString: $0) } ?? "0.6.0"
    }

    var currentLoadedModelID: String? {
        stateLock.lock()
        defer { stateLock.unlock() }
        return loadedModelID
    }

    var currentBackendLabel: String {
        stateLock.lock()
        defer { stateLock.unlock() }
        return loadedBackendLabel
    }

    func loadModel(id: String, accelerator: LocalASRAccelerator) async throws -> String {
        try await withCheckedThrowingContinuation { cont in
            computeQueue.async {
                do {
                    let backend = try self.ensureLoadedSync(id: id, accelerator: accelerator)
                    cont.resume(returning: backend)
                } catch {
                    cont.resume(throwing: error)
                }
            }
        }
    }

    func unload() async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            computeQueue.async {
                self.unloadSynchronously()
                cont.resume()
            }
        }
    }

    func transcribeLocal(pcm16k: [Float], settings: LocalASRSettings) async throws -> (text: String, latencyMs: Int, backend: String) {
        try await withCheckedThrowingContinuation { cont in
            computeQueue.async {
                do {
                    let backend = try self.ensureLoadedSync(id: settings.activeModelID, accelerator: settings.accelerator)
                    self.stateLock.lock()
                    let sess = self.sessionPtr
                    self.stateLock.unlock()
                    guard let sess else {
                        throw NSError(domain: "VibeLocalASR", code: 2, userInfo: [NSLocalizedDescriptionKey: "本地推理会话未初始化"])
                    }

                    let t0 = CFAbsoluteTimeGetCurrent()
                    var runParams = transcribe_run_params()
                    transcribe_run_params_init(&runParams)
                    runParams.task = TRANSCRIBE_TASK_TRANSCRIBE
                    runParams.itn = settings.enableITN ? TRANSCRIBE_ITN_MODE_ON : TRANSCRIBE_ITN_MODE_OFF
                    runParams.keep_special_tags = false

                    let langTrimmed = settings.language.trimmingCharacters(in: .whitespacesAndNewlines)
                    let status: transcribe_status = pcm16k.withUnsafeBufferPointer { buf in
                        if langTrimmed.isEmpty {
                            return transcribe_run(sess, buf.baseAddress, Int32(buf.count), &runParams)
                        } else {
                            return langTrimmed.withCString { cLang in
                                runParams.language = cLang
                                return transcribe_run(sess, buf.baseAddress, Int32(buf.count), &runParams)
                            }
                        }
                    }

                    guard status == TRANSCRIBE_OK else {
                        let msg = transcribe_status_string(Int32(status.rawValue)).map { String(cString: $0) } ?? "status \(status.rawValue)"
                        throw NSError(domain: "VibeLocalASR", code: Int(status.rawValue), userInfo: [NSLocalizedDescriptionKey: "本地 GGUF 推理失败：\(msg)"])
                    }

                    let rawOut = transcribe_full_text(sess).map { String(cString: $0) } ?? ""
                    let clean = VibeASRCodec.cleanTranscript(rawOut)
                    let ms = max(1, Int((CFAbsoluteTimeGetCurrent() - t0) * 1000.0))
                    cont.resume(returning: (clean, ms, backend))
                } catch {
                    cont.resume(throwing: error)
                }
            }
        }
    }

    /// OpenAI-compatible cloud ASR transcription (SiliconFlow SenseVoiceSmall / Groq / OpenAI / custom).
    func transcribeCloud(pcm16k: [Float], settings: CloudASRSettings) async throws -> (text: String, latencyMs: Int) {
        let endpointStr = settings.endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: endpointStr), !endpointStr.isEmpty else {
            throw NSError(domain: "VibeCloudASR", code: 1, userInfo: [NSLocalizedDescriptionKey: "请先在「语音集成」填写有效的 API Endpoint"])
        }
        if settings.provider != "local" && settings.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw NSError(domain: "VibeCloudASR", code: 2, userInfo: [NSLocalizedDescriptionKey: "请先填写云端语音 API Key"])
        }

        let i16: [Int16] = pcm16k.map { s in
            let clamped = max(-1.0, min(1.0, s))
            return Int16(clamped * 32767.0)
        }
        let wavData = VibeASRCodec.encodeWav16kMono(samples: i16)
        let boundary = "----VibeRemoteMacAsrBoundary90210"
        var body = Data()
        func appendField(_ name: String, _ value: String) {
            body.append(contentsOf: "--\(boundary)\r\n".utf8)
            body.append(contentsOf: "Content-Disposition: form-data; name=\"\(name)\"\r\n\r\n".utf8)
            body.append(contentsOf: "\(value)\r\n".utf8)
        }
        if !settings.model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            appendField("model", settings.model.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        if !settings.language.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            appendField("language", settings.language.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        if !settings.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            appendField("prompt", settings.prompt.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        appendField("response_format", "json")
        body.append(contentsOf: "--\(boundary)\r\n".utf8)
        body.append(contentsOf: "Content-Disposition: form-data; name=\"file\"; filename=\"speech.wav\"\r\n".utf8)
        body.append(contentsOf: "Content-Type: audio/wav\r\n\r\n".utf8)
        body.append(wavData)
        body.append(contentsOf: "\r\n--\(boundary)--\r\n".utf8)

        var req = URLRequest(url: url, timeoutInterval: 20)
        req.httpMethod = "POST"
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let key = settings.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !key.isEmpty {
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        req.httpBody = body

        let t0 = CFAbsoluteTimeGetCurrent()
        let (data, resp) = try await URLSession.shared.data(for: req)
        let ms = max(1, Int((CFAbsoluteTimeGetCurrent() - t0) * 1000.0))
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 200
        switch VibeASRCodec.parseASRResponse(data) {
        case let .success(text):
            if code >= 400 {
                throw NSError(domain: "VibeCloudASR", code: code, userInfo: [NSLocalizedDescriptionKey: "HTTP \(code) · \(text.prefix(120))"])
            }
            return (text, ms)
        case let .failure(msg):
            throw NSError(domain: "VibeCloudASR", code: code, userInfo: [NSLocalizedDescriptionKey: "HTTP \(code) · \(msg)"])
        }
    }

    // MARK: - Streaming GGUF Model Downloader

    func startDownload(
        spec: LocalASRModelSpec,
        useChinaMirror: Bool,
        onProgress: @escaping @Sendable (DownloadProgress) -> Void,
        onComplete: @escaping @Sendable (Result<URL, Error>) -> Void
    ) {
        stateLock.lock()
        if activeDownloads[spec.id] != nil {
            stateLock.unlock()
            return
        }
        stateLock.unlock()

        let url = spec.downloadURL(useChinaMirror: useChinaMirror)
        let dst = Self.modelFileURL(for: spec)
        let expectedTotal = Int64(spec.sizeMB) * 1024 * 1024

        let delegate = StreamDownloadDelegate(
            modelID: spec.id,
            destinationURL: dst,
            fallbackTotalBytes: expectedTotal,
            onProgress: onProgress,
            onFinish: { [weak self] result in
                self?.stateLock.lock()
                self?.activeDownloads.removeValue(forKey: spec.id)
                self?.downloadDelegates.removeValue(forKey: spec.id)
                self?.stateLock.unlock()
                onComplete(result)
            }
        )
        let session = URLSession(configuration: .default, delegate: delegate, delegateQueue: nil)
        let task = session.downloadTask(with: url)
        stateLock.lock()
        activeDownloads[spec.id] = task
        downloadDelegates[spec.id] = delegate
        stateLock.unlock()
        task.resume()
    }

    func cancelDownload(modelID: String) {
        stateLock.lock()
        let task = activeDownloads.removeValue(forKey: modelID)
        downloadDelegates.removeValue(forKey: modelID)
        stateLock.unlock()
        task?.cancel()
    }

    func deleteModel(spec: LocalASRModelSpec) throws {
        cancelDownload(modelID: spec.id)
        if currentLoadedModelID == spec.id {
            unloadSynchronously()
        }
        let url = Self.modelFileURL(for: spec)
        if FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
    }

    // MARK: - Private CTranscribe Runtime

    private func ensureLoadedSync(id: String, accelerator: LocalASRAccelerator) throws -> String {
        guard let spec = LocalASRModelSpec.find(id) else {
            throw NSError(domain: "VibeLocalASR", code: 1, userInfo: [NSLocalizedDescriptionKey: "未知的本地模型 ID：\(id)"])
        }
        let url = Self.modelFileURL(for: spec)
        guard Self.isDownloaded(spec) else {
            throw NSError(domain: "VibeLocalASR", code: 3, userInfo: [NSLocalizedDescriptionKey: "模型「\(spec.name)」尚未下载，请先在「语音集成」一键下载"])
        }

        stateLock.lock()
        if loadedModelID == id, loadedAccelerator == accelerator, sessionPtr != nil {
            let label = loadedBackendLabel
            stateLock.unlock()
            return label
        }
        stateLock.unlock()

        unloadSynchronously()

        var loadParams = transcribe_model_load_params()
        transcribe_model_load_params_init(&loadParams)
        switch accelerator {
        case .auto: loadParams.backend = TRANSCRIBE_BACKEND_AUTO
        case .metal: loadParams.backend = TRANSCRIBE_BACKEND_METAL
        case .cpu: loadParams.backend = TRANSCRIBE_BACKEND_CPU
        }

        var outModel: OpaquePointer?
        let mStatus = url.path.withCString { cPath in
            transcribe_model_load_file(cPath, &loadParams, &outModel)
        }
        guard mStatus == TRANSCRIBE_OK, let loadedModel = outModel else {
            let msg = transcribe_status_string(Int32(mStatus.rawValue)).map { String(cString: $0) } ?? "status \(mStatus.rawValue)"
            throw NSError(domain: "VibeLocalASR", code: Int(mStatus.rawValue), userInfo: [NSLocalizedDescriptionKey: "加载 GGUF 失败：\(msg)"])
        }

        var sessParams = transcribe_session_params()
        transcribe_session_params_init(&sessParams)
        sessParams.n_threads = Int32(max(4, min(8, ProcessInfo.processInfo.activeProcessorCount / 2)))

        var outSession: OpaquePointer?
        let sStatus = transcribe_session_init(loadedModel, &sessParams, &outSession)
        guard sStatus == TRANSCRIBE_OK, let loadedSession = outSession else {
            transcribe_model_free(loadedModel)
            let msg = transcribe_status_string(Int32(sStatus.rawValue)).map { String(cString: $0) } ?? "status \(sStatus.rawValue)"
            throw NSError(domain: "VibeLocalASR", code: Int(sStatus.rawValue), userInfo: [NSLocalizedDescriptionKey: "初始化会话失败：\(msg)"])
        }

        let backendRaw = transcribe_model_backend(loadedModel).map { String(cString: $0) } ?? "cpu"
        var label = backendRaw.uppercased()
        if let dev = transcribe_model_device(loadedModel) {
            var dInfo = transcribe_device_info()
            transcribe_device_info_init(&dInfo)
            if transcribe_device_get_info(dev, &dInfo) == TRANSCRIBE_OK {
                let desc = dInfo.description.map { String(cString: $0) } ?? ""
                let kind = dInfo.kind.map { String(cString: $0).uppercased() } ?? backendRaw.uppercased()
                if !desc.isEmpty {
                    label = "\(kind) GPU · \(desc)"
                } else {
                    label = "\(kind) (transcribe.cpp)"
                }
            }
        }

        stateLock.lock()
        modelPtr = loadedModel
        sessionPtr = loadedSession
        loadedModelID = id
        loadedAccelerator = accelerator
        loadedBackendLabel = label
        stateLock.unlock()
        return label
    }

    private func unloadSynchronously() {
        stateLock.lock()
        let sess = sessionPtr
        let mod = modelPtr
        sessionPtr = nil
        modelPtr = nil
        loadedModelID = nil
        loadedAccelerator = nil
        stateLock.unlock()

        if let sess { transcribe_session_free(sess) }
        if let mod { transcribe_model_free(mod) }
    }
}

private final class StreamDownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let modelID: String
    private let destinationURL: URL
    private let fallbackTotalBytes: Int64
    private let onProgress: @Sendable (LocalASREngine.DownloadProgress) -> Void
    private let onFinish: @Sendable (Result<URL, Error>) -> Void
    private var completed = false
    private var lastReport: CFAbsoluteTime = 0

    init(
        modelID: String,
        destinationURL: URL,
        fallbackTotalBytes: Int64,
        onProgress: @escaping @Sendable (LocalASREngine.DownloadProgress) -> Void,
        onFinish: @escaping @Sendable (Result<URL, Error>) -> Void
    ) {
        self.modelID = modelID
        self.destinationURL = destinationURL
        self.fallbackTotalBytes = fallbackTotalBytes
        self.onProgress = onProgress
        self.onFinish = onFinish
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let now = CFAbsoluteTimeGetCurrent()
        if now - lastReport < 0.15 { return }
        lastReport = now
        let total = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : fallbackTotalBytes
        onProgress(LocalASREngine.DownloadProgress(
            modelID: modelID,
            downloadedBytes: totalBytesWritten,
            totalBytes: total
        ))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        defer { session.finishTasksAndInvalidate() }
        if let http = downloadTask.response as? HTTPURLResponse, http.statusCode >= 400 {
            completed = true
            onFinish(.failure(NSError(domain: "VibeDownload", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: "下载返回 HTTP \(http.statusCode)，请切换国内镜像或官方源重试"])))
            return
        }
        do {
            let attrs = try FileManager.default.attributesOfItem(atPath: location.path)
            let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
            guard size > 10 * 1024 * 1024 else {
                throw NSError(domain: "VibeDownload", code: -2, userInfo: [NSLocalizedDescriptionKey: "下载文件不完整，请切换镜像源重试"])
            }
            let dir = destinationURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: destinationURL.path) {
                try FileManager.default.removeItem(at: destinationURL)
            }
            try FileManager.default.moveItem(at: location, to: destinationURL)
            completed = true
            onFinish(.success(destinationURL))
        } catch {
            completed = true
            onFinish(.failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        defer { session.finishTasksAndInvalidate() }
        if let error, !completed {
            completed = true
            onFinish(.failure(error))
        }
    }
}
