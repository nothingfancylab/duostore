/// The state of something a screen loads asynchronously.
public enum Loadable<Value: Sendable>: Sendable {
    case loading
    case loaded(Value)
    case failed(String)
}

extension Loadable: Equatable where Value: Equatable {}
