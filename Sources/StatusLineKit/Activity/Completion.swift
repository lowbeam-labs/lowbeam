/// Something that is done, such as a request or a command. All times are in seconds, and moments since 1970.
struct Completion: Equatable {
    /// When it has begun, for what can go on after all: that is the same one then. Nil for what is over for good.
    var began: Double?
    var ended: Double
    /// How long it took.
    var seconds: Double
}
