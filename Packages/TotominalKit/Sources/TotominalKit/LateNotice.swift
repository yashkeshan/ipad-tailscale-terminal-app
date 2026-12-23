import Observation

/// Tells observers about a change once the new value is in place, not just before.
///
/// `@Observable` normally gives notice first. SwiftUI then sometimes redraws at once, while
/// the old value is still there, and takes the later change as already drawn: a tapped tab
/// is marked as selected but the window keeps showing the other one. With the notice after
/// the change, whatever redraws at once is right.
///
/// Every `@Observable` class here declares one by the name the macro would use, and the
/// macro then leaves out its own:
///
///     private let _$observationRegistrar = LateNotice()
public struct LateNotice: Sendable {
    private let registrar = ObservationRegistrar()

    public init() {}

    public func access<Subject: Observable, Member>(_ subject: Subject, keyPath: KeyPath<Subject, Member>) {
        registrar.access(subject, keyPath: keyPath)
    }

    /// Too early to say anything.
    public func willSet<Subject: Observable, Member>(_ subject: Subject, keyPath: KeyPath<Subject, Member>) {}

    public func didSet<Subject: Observable, Member>(_ subject: Subject, keyPath: KeyPath<Subject, Member>) {
        registrar.willSet(subject, keyPath: keyPath)
        registrar.didSet(subject, keyPath: keyPath)
    }

    public func withMutation<Subject: Observable, Member, Result>(
        of subject: Subject, keyPath: KeyPath<Subject, Member>, _ mutation: () throws -> Result
    ) rethrows -> Result {
        defer { didSet(subject, keyPath: keyPath) }
        return try mutation()
    }
}
