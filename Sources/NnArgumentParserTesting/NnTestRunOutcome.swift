/// What a command left behind after `testRunCapturingOutcome`: its output and how the run ended.
public struct NnTestRunOutcome: Sendable, Equatable {
    /// The captured ``NnOutput/write(_:)`` output, trimmed, including output written before a failure.
    public let output: String

    /// How the run ended, exactly as completion observers were told.
    public let outcome: NnRunOutcome
}
