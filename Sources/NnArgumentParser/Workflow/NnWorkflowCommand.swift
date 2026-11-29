import ArgumentParser

// MARK: - Results Formatter
public protocol NnResultsFormatter {
    associatedtype Results

    func message(for results: Results) -> String?
}

// MARK: - Stateless Results Formatter
// A formatter that needs nothing passed in, so a command can name it instead of building it.
public protocol NnStatelessResultsFormatter: NnResultsFormatter {
    init()
}

// MARK: - Exit Code Results Formatter
/// A formatter that also chooses the command's exit code from the results.
///
/// A command whose formatter conforms writes the report exactly as any ``NnWorkflowCommand`` does,
/// then throws the chosen code when it isn't `ExitCode.success`. ArgumentParser reports a thrown
/// `ExitCode` with no `Error:` line, so the report is the only output and the process exits with
/// that code. Completion observers are told `.failed(message: "", exitCode:)`.
///
/// Formatters that don't conform never throw from the provided `handleResults(_:)`.
public protocol NnExitCodeResultsFormatter: NnResultsFormatter {
    func exitCode(for results: Results) -> ExitCode
}

// MARK: - Workflow Command
public protocol NnWorkflowCommand: NnCustomResultsWorkflowCommand {
    associatedtype ResultsFormatter: NnResultsFormatter
    where ResultsFormatter.Results == Workflow.PerformerType.Results

    var resultsFormatter: ResultsFormatter { get }
}

// MARK: - Handle Results
public extension NnWorkflowCommand {
    func handleResults(_ results: Workflow.PerformerType.Results) throws {
        if let message = resultsFormatter.message(for: results) {
            NnOutput.write(message)
        }
    }
}

// MARK: - Handle Results With Exit Code
public extension NnWorkflowCommand where ResultsFormatter: NnExitCodeResultsFormatter {
    /// Writes the formatter's message, if any, then throws its exit code when it isn't success.
    func handleResults(_ results: Workflow.PerformerType.Results) throws {
        let formatter = resultsFormatter

        if let message = formatter.message(for: results) {
            NnOutput.write(message)
        }

        let code = formatter.exitCode(for: results)

        if code != .success {
            throw code
        }
    }
}

// MARK: - Stateless Formatter
public extension NnWorkflowCommand where ResultsFormatter: NnStatelessResultsFormatter {
    var resultsFormatter: ResultsFormatter {
        return .init()
    }
}
