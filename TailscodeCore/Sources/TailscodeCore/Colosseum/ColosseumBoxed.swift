/// A large value that changes seldom, held once by every copy of whoever has it: a fighter is copied many times for
/// each frame, and what it was read from has dozens of parts that each would be counted.
@propertyWrapper struct ColosseumBoxed<Value: Sendable>: Sendable {
    private final class Box: Sendable {
        let value: Value
        init(_ value: Value) { self.value = value }
    }

    private var box: Box

    init(wrappedValue: Value) { box = Box(wrappedValue) }

    var wrappedValue: Value {
        _read { yield box.value }
        set { box = Box(newValue) }
    }
}
