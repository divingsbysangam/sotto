import Foundation

/// Pure lifetime decisions; scheduling and process termination belong to the helper.
struct HelperIdleController {
    enum Action: Equatable { case none, arm, disarm, exit }
    enum Pressure { case warning, critical }
    private(set) var connections = 0
    private(set) var requests = 0
    private(set) var armed = false

    mutating func start() -> Action { armIfIdle() }

    mutating func connect() -> Action {
        connections += 1
        guard armed else { return .none }
        armed = false
        return .disarm
    }

    mutating func disconnect() -> Action {
        guard connections > 0 else { return .none }
        connections -= 1
        return armIfIdle()
    }

    mutating func requestStarted() -> Action {
        requests += 1
        guard armed else { return .none }
        armed = false
        return .disarm
    }

    mutating func requestEnded() -> Action {
        guard requests > 0 else { return .none }
        requests -= 1
        return armIfIdle()
    }

    func pressure(_ level: Pressure) -> Action {
        switch level {
        case .critical: return .exit
        case .warning: return connections == 0 ? .exit : .none
        }
    }

    private mutating func armIfIdle() -> Action {
        guard connections == 0, requests == 0, !armed else { return .none }
        armed = true
        return .arm
    }
}
