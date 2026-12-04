/// SplitMix64: a small, fast, deterministic generator. The same seed always gives the same sequence.
struct SeededGenerator: RandomNumberGenerator, Sendable {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }

    /// A value in `0..<1` built from the top 53 bits, so it does not depend on library random APIs.
    mutating func unit() -> Double {
        Double(next() >> 11) * 0x1p-53
    }

    /// A value in `lower..<upper`.
    mutating func between(_ lower: Double, _ upper: Double) -> Double {
        lower + (upper - lower) * unit()
    }

    /// An integer in `0..<count`.
    mutating func index(below count: Int) -> Int {
        Int(next() % UInt64(max(count, 1)))
    }
}
