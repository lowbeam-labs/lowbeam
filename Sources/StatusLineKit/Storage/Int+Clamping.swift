extension Int {
    /// The whole part of a number, or the nearest one that there is. In a file that somebody has damaged, any number
    /// can be, and none of them may end the program.
    init(clamping value: Double) {
        self = value.isNaN ? 0 : Int(Swift.min(Swift.max(value, -1e18), 1e18))
    }
}
