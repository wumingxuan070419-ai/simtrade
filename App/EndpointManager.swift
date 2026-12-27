import Foundation

/// 币安官方公开线路管理：启动并发测速、自动选最快、3 秒超时切换。
/// 只用币安官方公开地址，不用假数据；全部连不上时 allDown 置 true 明确提示。
/// 手动模式（设置页选定某条线）不自动切换，但仍测延迟显示；
/// REST 请求失败时仍依次试其他线路兜底（手动模式也一样），成功后更新当前线路。
@MainActor
final class EndpointManager: ObservableObject {
    static let shared = EndpointManager()

    nonisolated static let wsCandidates: [(name: String, base: String)] = [
        (name: "data-stream.binance.vision", base: "wss://data-stream.binance.vision"),
        (name: "stream.binance.com:9443", base: "wss://stream.binance.com:9443"),
        (name: "stream.binance.com:443", base: "wss://stream.binance.com:443")
    ]

    nonisolated static let restCandidates: [(name: String, base: String)] = [
        (name: "data-api.binance.vision", base: "https://data-api.binance.vision"),
        (name: "api.binance.com", base: "https://api.binance.com"),
        (name: "api1.binance.com", base: "https://api1.binance.com"),
        (name: "api2.binance.com", base: "https://api2.binance.com"),
        (name: "api3.binance.com", base: "https://api3.binance.com"),
        (name: "api4.binance.com", base: "https://api4.binance.com")
    ]

    @Published private(set) var wsName: String
    @Published private(set) var restName: String
    @Published private(set) var wsLatencyMs: Double? = nil
    @Published private(set) var restLatencyMs: Double? = nil
    /// "auto" 或候选 name，UserDefaults 持久化。
    @Published private(set) var wsManual: String
    @Published private(set) var restManual: String
    /// WS 当前线路全轮失败，或 REST 全部线路失败时为 true。
    @Published private(set) var allDown: Bool = false
    @Published private(set) var measuring: Bool = false

    var wsBase: String {
        Self.wsCandidates.first { $0.name == wsName }?.base ?? Self.wsCandidates[0].base
    }

    var restBase: String {
        Self.restCandidates.first { $0.name == restName }?.base ?? Self.restCandidates[0].base
    }

    /// WS 线路切换后回调（自动测速选线、手动选线时触发），MarketStore 用来重连。
    /// markWSFailure 轮换不触发回调，由调用方自己重连，避免重复重连。
    var onEndpointChanged: (() -> Void)? = nil

    private static let wsManualKey = "endpoint.wsManual"
    private static let restManualKey = "endpoint.restManual"
    private nonisolated static let timeoutSeconds: Double = 3

    /// REST 专用 session：3 秒超时，不等网络恢复（waitsForConnectivity 关掉，
    /// 否则断网时会挂很久才失败，拖慢切线）。
    private nonisolated static let restSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = EndpointManager.timeoutSeconds
        config.timeoutIntervalForResource = EndpointManager.timeoutSeconds
        config.waitsForConnectivity = false
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config)
    }()

    private var wsDown = false
    private var restDown = false
    /// 本轮连续失败过的 WS 线路名，集齐全部候选即判定全挂。
    private var wsFailedNames: Set<String> = []

    private init() {
        let defaults = UserDefaults.standard
        let savedWS = defaults.string(forKey: Self.wsManualKey) ?? "auto"
        let savedREST = defaults.string(forKey: Self.restManualKey) ?? "auto"
        let initialWSManual = Self.isValidWSManual(savedWS) ? savedWS : "auto"
        let initialRESTManual = Self.isValidRESTManual(savedREST) ? savedREST : "auto"
        wsManual = initialWSManual
        restManual = initialRESTManual
        // 手动模式直接用选定线路；自动模式先用第一条，测速完再切最快的。
        wsName = initialWSManual == "auto" ? Self.wsCandidates[0].name : initialWSManual
        restName = initialRESTManual == "auto"
            ? Self.restCandidates[0].name : initialRESTManual
    }

    private nonisolated static func isValidWSManual(_ name: String) -> Bool {
        name == "auto" || wsCandidates.contains { $0.name == name }
    }

    private nonisolated static func isValidRESTManual(_ name: String) -> Bool {
        name == "auto" || restCandidates.contains { $0.name == name }
    }

    private func refreshAllDown() {
        allDown = wsDown || restDown
    }

    // MARK: - 测速与自动选线

    /// 启动并发测速（WS + REST），自动模式选最快，WS 切换时触发 onEndpointChanged。
    func startMeasuring() {
        beginMeasuring(measureWS: true, measureREST: true)
    }

    func remeasure() {
        beginMeasuring(measureWS: true, measureREST: true)
    }

    private func beginMeasuring(measureWS: Bool, measureREST: Bool) {
        guard !measuring else { return }
        measuring = true
        Task { @MainActor in
            let wsTask: Task<[String: Double], Never>? = measureWS
                ? Task { await Self.measureAllWS() } : nil
            let restTask: Task<[String: Double], Never>? = measureREST
                ? Task { await Self.measureAllREST() } : nil
            let ws = await wsTask?.value ?? [:]
            let rest = await restTask?.value ?? [:]
            if measureWS { applyWSResults(ws) }
            if measureREST { applyRESTResults(rest) }
            measuring = false
        }
    }

    private func applyWSResults(_ results: [String: Double]) {
        if wsManual == "auto", let fastest = results.min(by: { $0.value < $1.value }) {
            wsDown = false
            wsFailedNames = []
            refreshAllDown()
            if fastest.key != wsName {
                wsName = fastest.key
                wsLatencyMs = fastest.value
                onEndpointChanged?()
            } else {
                wsLatencyMs = fastest.value
            }
            return
        }
        // 手动模式不自动切换，只更新当前线路延迟与连通状态。
        wsLatencyMs = results[wsName]
        wsDown = results[wsName] == nil
        if !wsDown { wsFailedNames = [] }
        refreshAllDown()
    }

    private func applyRESTResults(_ results: [String: Double]) {
        if restManual == "auto", let fastest = results.min(by: { $0.value < $1.value }) {
            restName = fastest.key
            restLatencyMs = fastest.value
            restDown = false
            refreshAllDown()
            return
        }
        restLatencyMs = results[restName]
        restDown = results[restName] == nil
        refreshAllDown()
    }

    // MARK: - 手动选线

    /// "auto" 或候选 name；手动选立即切换并回调，切回自动则重新测速选最快。
    func setManualWS(_ name: String) {
        guard Self.isValidWSManual(name) else { return }
        wsManual = name
        UserDefaults.standard.set(name, forKey: Self.wsManualKey)
        wsFailedNames = []
        if name == "auto" {
            beginMeasuring(measureWS: true, measureREST: false)
        } else {
            let changed = name != wsName
            wsName = name
            wsLatencyMs = nil
            if changed { onEndpointChanged?() }
            // 测一下延迟显示（手动模式测速不会自动切换）。
            beginMeasuring(measureWS: true, measureREST: false)
        }
    }

    func setManualREST(_ name: String) {
        guard Self.isValidRESTManual(name) else { return }
        restManual = name
        UserDefaults.standard.set(name, forKey: Self.restManualKey)
        if name != "auto" {
            restName = name
            restLatencyMs = nil
        }
        beginMeasuring(measureWS: false, measureREST: true)
    }

    // MARK: - REST 请求（当前线路优先，3 秒超时，失败依次试其他线路）

    /// pathAndQuery 形如 "/api/v3/klines?symbol=BTCUSDT&interval=15m&limit=300"。
    /// 成功更新 restName/restLatencyMs 并清掉 REST 侧全挂标记；
    /// 全部失败返回 nil 并置 allDown（REST 侧）。
    /// timeoutSeconds 给大响应（如全量 exchangeInfo 几 MB）用：
    /// 默认 3 秒在大陆网络下经常拉不完，导致精度校验一直未加载。
    func restData(_ pathAndQuery: String, timeout: Double = 3) async -> Data? {
        let path = pathAndQuery.hasPrefix("/") ? pathAndQuery : "/" + pathAndQuery
        let session: URLSession
        if timeout == Self.timeoutSeconds {
            session = Self.restSession
        } else {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = timeout
            config.timeoutIntervalForResource = timeout
            config.waitsForConnectivity = false
            config.requestCachePolicy = .reloadIgnoringLocalCacheData
            session = URLSession(configuration: config)
        }
        // 当前线路排第一，其余按候选顺序跟上。
        var ordered = Self.restCandidates.filter { $0.name == restName }
        ordered += Self.restCandidates.filter { $0.name != restName }
        for candidate in ordered {
            guard let url = URL(string: candidate.base + path) else { continue }
            let start = Date()
            do {
                let (data, response) = try await session.data(from: url)
                guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                    continue
                }
                restName = candidate.name
                restLatencyMs = Date().timeIntervalSince(start) * 1000
                restDown = false
                refreshAllDown()
                return data
            } catch {
                continue
            }
        }
        restDown = true
        refreshAllDown()
        return nil
    }

    // MARK: - WS 失败轮换

    /// 轮换到下一条 WS 线路。手动模式不轮换返回 false；
    /// 自动模式全轮一遍都失败置 allDown 并返回 false（调用方退避后继续重试）。
    /// 返回 true 表示已切换，调用方应立即用新 wsBase 重连。
    @discardableResult
    func markWSFailure() -> Bool {
        if wsManual != "auto" {
            wsDown = true
            refreshAllDown()
            return false
        }
        wsFailedNames.insert(wsName)
        if wsFailedNames.count >= Self.wsCandidates.count {
            wsDown = true
            refreshAllDown()
            // 清空记录，退避重试后重新开始一轮轮换判定。
            wsFailedNames = []
            return false
        }
        let names = Self.wsCandidates.map { $0.name }
        let currentIndex = names.firstIndex(of: wsName) ?? 0
        for step in 1...names.count {
            let next = names[(currentIndex + step) % names.count]
            if !wsFailedNames.contains(next) {
                wsName = next
                wsLatencyMs = nil
                return true
            }
        }
        return false
    }

    func markWSSuccess() {
        wsFailedNames = []
        if wsDown {
            wsDown = false
            refreshAllDown()
        }
    }

    // MARK: - 单条线路测速（nonisolated，可并发跑）

    private nonisolated static func measureAllWS() async -> [String: Double] {
        await withTaskGroup(of: (String, Double?).self) { group in
            for candidate in wsCandidates {
                group.addTask {
                    (candidate.name, await measureWS(base: candidate.base))
                }
            }
            var results: [String: Double] = [:]
            for await (name, latency) in group {
                if let latency { results[name] = latency }
            }
            return results
        }
    }

    private nonisolated static func measureAllREST() async -> [String: Double] {
        await withTaskGroup(of: (String, Double?).self) { group in
            for candidate in restCandidates {
                group.addTask {
                    (candidate.name, await measureREST(base: candidate.base))
                }
            }
            var results: [String: Double] = [:]
            for await (name, latency) in group {
                if let latency { results[name] = latency }
            }
            return results
        }
    }

    private nonisolated static func measureREST(base: String) async -> Double? {
        guard let url = URL(string: base + "/api/v3/ping") else { return nil }
        let start = Date()
        do {
            let (_, response) = try await restSession.data(from: url)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                return nil
            }
            return Date().timeIntervalSince(start) * 1000
        } catch {
            return nil
        }
    }

    /// 连 {base}/ws/btcusdt@miniTicker，sendPing 的 pong 和首条消息谁先到算谁，
    /// 3 秒超时，测完取消。回调在任意队列，用锁防 continuation 重复 resume。
    private nonisolated static func measureWS(base: String) async -> Double? {
        guard let url = URL(string: base + "/ws/btcusdt@miniTicker") else { return nil }
        let task = URLSession.shared.webSocketTask(with: url)
        let start = Date()
        return await withCheckedContinuation {
            (continuation: CheckedContinuation<Double?, Never>) in
            let guardBox = OnceGuard()
            let finish: @Sendable (Double?) -> Void = { latency in
                guard guardBox.claim() else { return }
                task.cancel(with: .goingAway, reason: nil)
                continuation.resume(returning: latency)
            }
            // ping 和首条消息都失败才判定这条线不通。
            let failOne: @Sendable () -> Void = {
                if guardBox.recordFailure(needed: 2) { finish(nil) }
            }
            task.resume()
            task.sendPing { error in
                if error == nil {
                    finish(Date().timeIntervalSince(start) * 1000)
                } else {
                    failOne()
                }
            }
            task.receive { result in
                switch result {
                case .success:
                    finish(Date().timeIntervalSince(start) * 1000)
                case .failure:
                    failOne()
                }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeoutSeconds) {
                finish(nil)
            }
        }
    }
}

/// continuation 只 resume 一次的守卫（回调在任意队列，用锁保护）。
private final class OnceGuard: @unchecked Sendable {
    private let lock = NSLock()
    private var claimed = false
    private var failures = 0

    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if claimed { return false }
        claimed = true
        return true
    }

    /// 记录一次失败，达到 needed 次返回 true。
    func recordFailure(needed: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        failures += 1
        return failures >= needed
    }
}
