import Testing
import Foundation
import NnArgumentParserTesting

struct TestRunOutcomeTests {
    @Test
    func `A successful run returns its output and a succeeded outcome`() async {
        let result = await ReportingRoot.testRunCapturingOutcome(contextFactory: OutcomeRecorder(), args: [], interactionMode: .nonInteractive(assumeYes: false))

        #expect(result.output == "report")
        #expect(result.outcome == .succeeded)
    }

    @Test
    func `A run that writes then throws ExitCode keeps its output and reports that code`() async {
        let result = await ReportingRoot.testRunCapturingOutcome(contextFactory: OutcomeRecorder(), args: ["--exit-code", "3"], interactionMode: .nonInteractive(assumeYes: false))

        #expect(result.output == "report")
        #expect(result.outcome == .failed(message: "", exitCode: 3))
    }

    @Test
    func `A run that writes then throws an error keeps its output and reports the error`() async {
        let result = await ReportingRoot.testRunCapturingOutcome(contextFactory: OutcomeRecorder(), args: ["--fail"], interactionMode: .nonInteractive(assumeYes: false))

        #expect(result.output == "report")
        #expect(result.outcome == .failed(message: "boom", exitCode: 1))
    }

    @Test
    func `A parse failure is returned as a failed outcome instead of thrown`() async {
        let result = await ReportingRoot.testRunCapturingOutcome(contextFactory: OutcomeRecorder(), args: ["--unknown"], interactionMode: .nonInteractive(assumeYes: false))

        #expect(result.output.isEmpty)
        #expect(result.outcome.isValidationFailure)
    }

    @Test
    func `Observers are told the outcome once`() async {
        let log = OutcomeRecorder()

        _ = await ReportingRoot.testRunCapturingOutcome(contextFactory: log, args: ["--exit-code", "3"], interactionMode: .nonInteractive(assumeYes: false))

        #expect(log.outcomes == [.failed(message: "", exitCode: 3)])
    }
}


// MARK: - Helpers
private extension NnRunOutcome {
    var isValidationFailure: Bool {
        guard case .failed(_, let exitCode) = self else {
            return false
        }

        return exitCode == ExitCode.validationFailure.rawValue
    }
}


// MARK: - Test Doubles
private enum OutcomeTestError: Error, CustomStringConvertible {
    case boom

    var description: String {
        return "boom"
    }
}

private struct ReportingRoot: NnRootCommand {
    static var defaultFactory: OutcomeRecorder { OutcomeRecorder() }

    @Flag var fail = false
    @Option var exitCode: Int32?

    func run() async throws {
        let log = Self.contextFactory

        NnCompletion.register(observer: { log.record($0) })
        NnOutput.write("report")

        if fail {
            throw OutcomeTestError.boom
        }

        if let exitCode {
            throw ExitCode(exitCode)
        }
    }
}

private final class OutcomeRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [NnRunOutcome] = []

    var outcomes: [NnRunOutcome] {
        return lock.withLock { recorded }
    }

    func record(_ outcome: NnRunOutcome) {
        lock.withLock { recorded.append(outcome) }
    }
}
