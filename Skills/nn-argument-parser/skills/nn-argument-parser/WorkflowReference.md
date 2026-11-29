# NnArgumentParser Workflow Reference

API for structuring a command's `run()` as a typed pipeline: **inspect → interpret → collect → interpret → perform**.

**Import:** `import NnArgumentParser`

The five-stage workflow interfaces require NnArgumentParser 2.0.0 or later. Results formatters and `run()` as a protocol requirement require 2.1.0 or later.

---

## Stage semantics

Each stage has one job. The protocols enforce the data flow between stages; these definitions say what belongs in each one.

| Stage | Protocol | Job | May prompt? |
|-------|----------|-----|-------------|
| **Inspect** | `NnInspector` | Checks the command can run: tools installed, config files present, repository state. Gathers **facts only** and makes no decisions. | No |
| **Interpret inspection** | `NnInspectionInterpreter` | Turns facts (plus command-line input) into **findings**, meaning what is settled, and **requirements**, meaning what is still missing. Throws when the command can't run. | No |
| **Collect** | `NnCollector` | Prompts for the **missing** information the command needs before it can start. Optional: a command with nothing missing uses `NnPassthroughCollector`. | Yes, but only for unknown requirements |
| **Interpret collection** | `NnCollectionInterpreter` | Combines findings, requirements, and answers into the performer's **brief**. Validates answers. | No |
| **Perform** | `NnPerformer` | Does the work. Usually the largest stage, so it's split into use cases. Returns **results**. | Only for *additional* information that comes up during the work, never for what Collect exists to gather |

Decisions belong in the two interpreters. Keep them out of the inspector and the collector. If the inspector chooses between options or the collector decides whether to ask, the pipeline's separation is lost.

---

## Protocol: NnWorkflow

Groups the five stages and ties their types together, so a mismatched stage fails to compile.

```swift
public protocol NnWorkflow {
    associatedtype InspectorType: NnInspector

    associatedtype InspectionInterpreter: NnInspectionInterpreter
    where InspectionInterpreter.Facts == InspectorType.Facts

    associatedtype CollectorType: NnCollector
    where CollectorType.Requirements == InspectionInterpreter.Requirements

    associatedtype CollectionInterpreter: NnCollectionInterpreter
    where CollectionInterpreter.Findings == InspectionInterpreter.Findings,
          CollectionInterpreter.Requirements == CollectorType.Requirements,
          CollectionInterpreter.Answers == CollectorType.Answers

    associatedtype PerformerType: NnPerformer
    where PerformerType.Brief == CollectionInterpreter.Brief

    var inspector: InspectorType { get }
    var inspectionInterpreter: InspectionInterpreter { get }
    var collector: CollectorType { get }
    var collectionInterpreter: CollectionInterpreter { get }
    var performer: PerformerType { get }

    func run() async throws -> PerformerType.Results
}

public extension NnWorkflow {
    func run() async throws -> PerformerType.Results
}
```

### `run()`, a requirement with a default

Requires NnArgumentParser 2.1.0 or later for protocol dispatch to a custom `run()` implementation.

`run()` is a protocol requirement with a default, so a conforming struct doesn't write it. Because it is a requirement, a workflow that wraps another can supply its own `run()`, and `NnWorkflowCommand` calls that one. Calling such a wrapper's stages one by one skips whatever its `run()` adds. The default is:

```swift
let facts = try await inspector.inspect()
let inspection = try inspectionInterpreter.interpret(facts: facts)
let answers = try collector.collect(requirements: inspection.requirements)
let brief = try collectionInterpreter.interpret(findings: inspection.findings, requirements: inspection.requirements, answers: answers)

return try await performer.perform(brief: brief)
```

### Type flow

```
Inspector ──Facts──▶ InspectionInterpreter ──NnInspection<Findings, Requirements>──┐
                                                                                   │
        ┌──────────────────────── Requirements ────────────────────────────────────┤
        ▼                                                                          │
    Collector ──Answers──▶ CollectionInterpreter(findings, requirements, answers) ◀┘
                                     │
                                   Brief
                                     ▼
                                 Performer ──▶ Results
```

### Behavioral Notes

- **The inspector and performer are async.** Call the workflow with `try await`; collectors and both interpreters remain synchronous. A synchronous implementation can still satisfy an async stage requirement.
- **The first error stops the run.** Each stage is called with `try`. A throwing inspector means the collector never runs, and a throwing collector means the performer never runs.
- **The collector is always called.** `run()` doesn't check whether anything is missing, so the collector must skip requirements that are already known. `NnRequirement.ask(_:)` handles this.
- **Findings skip the collector.** They go straight from the inspection interpreter to the collection interpreter, so the collector sees only what it has to ask about.
- **Conform with a plain struct of five `let`s.** The associated types are inferred from the property types:

```swift
struct PublishWorkflow: NnWorkflow {
    let inspector: PublishInspector
    let inspectionInterpreter: PublishInspectionInterpreter
    let collector: PublishCollector
    let collectionInterpreter: PublishCollectionInterpreter
    let performer: PublishPerformer
}
```

---

## Protocol: NnInspector

```swift
public protocol NnInspector {
    associatedtype Facts: Sendable

    func inspect() async throws -> Facts
}
```

- Reads the environment (shell, file system, git, config) and reports what it found. A missing config is a fact (`nil`), not an error. Whether that blocks the command is for the interpreter to decide.
- **Retroactive conformance works.** An inspector defined in a library module that already has a matching `inspect() async throws -> Facts` can adopt the protocol with an empty extension in the executable:

```swift
extension ProjectInspector: @retroactive NnInspector { }
```

---

## Protocol: NnInspectionInterpreter

```swift
public protocol NnInspectionInterpreter {
    associatedtype Facts: Sendable
    associatedtype Findings: Sendable
    associatedtype Requirements: Sendable

    func interpret(facts: Facts) throws -> NnInspection<Findings, Requirements>
}
```

- Throws when a fact rules the command out, for example when the directory isn't a git repository or a required config is missing.
- Command-line input reaches this stage through the interpreter's initializer. A value the caller passed makes its requirement `.known`, and an omitted value makes it `.unknown`.

## Struct: NnInspection

What the inspection interpreter learned (`findings`) and what it still needs (`requirements`).

```swift
public struct NnInspection<Findings: Sendable, Requirements: Sendable>: Sendable {
    public let findings: Findings
    public let requirements: Requirements

    public init(findings: Findings, requirements: Requirements)
}
```

---

## Protocol: NnCollector

```swift
public protocol NnCollector {
    associatedtype Requirements: Sendable
    associatedtype Answers: Sendable

    func collect(requirements: Requirements) throws -> Answers
}
```

- **Ask only for unknown requirements.** Call `requirement.ask(prompt)` for each field. It prompts only when the requirement is `.unknown` and returns `nil` when it's known.
- **`Answers` holds only what the user answered.** Each field is optional and is `nil` when its requirement was already known. Turning a requirement and its answer back into a value is the collection interpreter's job, through `resolve(answer:)`.
- **The collector doesn't check interactivity.** It prompts through whatever picker the factory vended. In non-interactive mode, that's a non-interactive picker that answers or throws.

---

## Protocol: NnCollectionInterpreter

```swift
public protocol NnCollectionInterpreter {
    associatedtype Findings: Sendable
    associatedtype Requirements: Sendable
    associatedtype Answers: Sendable
    associatedtype Brief: Sendable

    func interpret(findings: Findings, requirements: Requirements, answers: Answers) throws -> Brief
}
```

- Resolves each requirement with its answer (`try requirements.version.resolve(answer: answers.version)`), validates what the user typed, and builds the performer's `Brief`.
- `Brief` should carry everything the performer needs, so the performer never reads facts or requirements directly.

---

## Protocol: NnPerformer

```swift
public protocol NnPerformer {
    associatedtype Brief: Sendable
    associatedtype Results: Sendable

    func perform(brief: Brief) async throws -> Results
}
```

- Performs the side effects. Split large performers into use cases (`ProjectBuilder`, `ReleasePublisher`, …) injected through `init`.
- `Results` describes what happened, often as an enum (`.released`, `.prepared`, `.dryRun`). The performer doesn't print it; the command's results formatter does (see `NnWorkflowCommand`).

---

## Enum: NnRequirement

One input the command needs, either already settled or still missing.

```swift
public enum NnRequirement<Value: Sendable, Info: Sendable>: Sendable {
    case known(Value)
    case unknown(Info)
}

public extension NnRequirement {
    func ask(_ asker: (Info) throws -> Value) rethrows -> Value?
    func resolve(answer: Value?) throws -> Value
}
```

| Case / Member | Meaning |
|---------------|---------|
| `.known(Value)` | Settled from command-line input or facts. Nobody is asked. |
| `.unknown(Info)` | Missing. `Info` carries what the collector needs to ask well, such as the candidates to pick from or the latest version. Use `Void` when nothing extra is needed. |
| `ask(_:)` | **Collector side.** Calls `asker(info)` only when `.unknown`, and returns `nil` when `.known`. Rethrows the asker's error. |
| `resolve(answer:)` | **Collection-interpreter side.** `.known(v)` returns `v` and ignores the answer. `.unknown` returns the answer or throws `NnWorkflowError.missingAnswer` if it's `nil`. |

### Usage Example

```swift
// Inspection interpreter: decide known vs unknown.
let version: NnRequirement<VersionRequest, VersionInfo> =
    input.version.map { .known($0) } ?? .unknown(.init(latestTag: facts.latestTag))

// Collector: ask only when unknown.
let answer = try requirements.version.ask(versionPrompter.collectVersion)

// Collection interpreter: merge back into a value.
let request = try requirements.version.resolve(answer: answers.version)
```

A requirement can be nested inside another requirement's `Value`. For example, each target candidate can carry its own `buildAndTest` requirement. The collector resolves the outer requirement first so it can ask about the inner one:

```swift
let selected = try requirements.target.ask(pickTarget)
let target = try requirements.target.resolve(answer: selected)
// buildAndTest is NnRequirement<BuildAndTestAnswer, Void>, so the closure takes no info.
// With a non-Void Info, the closure receives it: `{ info in ... }`.
let buildAndTest = try target.buildAndTest.ask { try buildAndTestPrompter.collect(target: target.target) }
```

## Enum: NnWorkflowError

```swift
public enum NnWorkflowError: Error, Equatable {
    case missingAnswer
}

extension NnWorkflowError: LocalizedError {
    // .missingAnswer → "A required value was neither known nor answered."
    public var errorDescription: String? { get }
}
```

Thrown by `NnRequirement.resolve(answer:)` for an `.unknown` requirement with a `nil` answer. Getting this error means the collector skipped a requirement it should have asked about.

---

## Passthrough stages

For commands that have nothing to ask. Requirements and answers are both `Void`.

```swift
public struct NnPassthroughCollector: NnCollector {
    // Requirements = Void, Answers = Void
    public init()
    public func collect(requirements: Void) throws
}

public struct NnPassthroughCollectionInterpreter<Findings: Sendable>: NnCollectionInterpreter {
    // Requirements = Void, Answers = Void, Brief = Findings
    public init()
    public func interpret(findings: Findings, requirements: Void, answers: Void) throws -> Findings
}
```

Use them together. The inspection interpreter returns `NnInspection<Findings, Void>`, and the performer's `Brief` *is* the findings:

```swift
struct StatusWorkflow: NnWorkflow {
    let inspector: StatusInspector
    let inspectionInterpreter: StatusInspectionInterpreter   // -> NnInspection<StatusFindings, Void>
    let collector: NnPassthroughCollector
    let collectionInterpreter: NnPassthroughCollectionInterpreter<StatusFindings>
    let performer: StatusPerformer                            // Brief == StatusFindings
}
```

---

## Struct: NnTrackedInspector

Requires NnArgumentParser 2.0.0 or later for the `NnInspector`-based interface shown below.

Wraps an inspector so a tool can show progress during inspection without the inspector knowing about it. Use it when inspection is slow enough that the command would otherwise look stalled. The `track` closure decides how progress is reported, so the inspector stays unchanged and the package needs no progress dependency.

```swift
public struct NnTrackedInspector<Base: NnInspector>: NnInspector {
    public init(base: Base, track: @escaping (() async throws -> Base.Facts) async throws -> Base.Facts)
    public func inspect() async throws -> Base.Facts
}
```

Name the wrapper as the workflow's inspector type, and build it in `makeWorkflow()`:

```swift
struct StatusWorkflow: NnWorkflow {
    let inspector: NnTrackedInspector<StatusInspector>
    // other stages
}

inspector: .init(base: .init(gitClient: gitClient), track: { work in
    reporter.start("Checking the repository")

    do {
        let facts = try await work()
        reporter.finish(succeeded: true)

        return facts
    } catch {
        reporter.finish(succeeded: false)
        throw error
    }
}),
```

- The wrapper covers all of `inspect()`, so it reports one activity for the whole stage.
- A fact recorded as missing, such as a failed fetch stored as `nil`, still returns normally, so `track` sees success. Only a thrown error reaches `track` as a failure.
- The closure must call `work` exactly once and return its result. The type requires a return value, but nothing enforces the single call.

---

## Protocol: NnWorkflowCommand

Requires NnArgumentParser 3.0.0 or later. In 2.1.0 this protocol is named `NnFormattedWorkflowCommand`.

An `AsyncParsableCommand` whose `run()` builds and runs a workflow, then asks a formatter for the message and writes it. This is the protocol almost every workflow command conforms to.

```swift
public protocol NnResultsFormatter {
    associatedtype Results

    func message(for results: Results) -> String?
}

public protocol NnStatelessResultsFormatter: NnResultsFormatter {
    init()
}

public protocol NnExitCodeResultsFormatter: NnResultsFormatter {
    func exitCode(for results: Results) -> ExitCode
}

public protocol NnWorkflowCommand: NnCustomResultsWorkflowCommand {
    associatedtype ResultsFormatter: NnResultsFormatter
    where ResultsFormatter.Results == Workflow.PerformerType.Results

    var resultsFormatter: ResultsFormatter { get }
}

public extension NnWorkflowCommand {
    func handleResults(_ results: Workflow.PerformerType.Results) throws
}

public extension NnWorkflowCommand where ResultsFormatter: NnExitCodeResultsFormatter {
    func handleResults(_ results: Workflow.PerformerType.Results) throws
}

public extension NnWorkflowCommand where ResultsFormatter: NnStatelessResultsFormatter {
    var resultsFormatter: ResultsFormatter { get }
}
```

| Member | Role |
|--------|------|
| `makeWorkflow()` | The command's **composition root**. Pull infrastructure from the root command's `contextFactory`, build the stages, and inject parsed options into the inspection interpreter. |
| `resultsFormatter` | Presentation. Turns `Results` into the message the command writes, or `nil` to write nothing. |

`run()` comes from `NnCustomResultsWorkflowCommand`, which this protocol refines; see that section for how it runs the workflow. The provided `handleResults(_:)` asks `resultsFormatter` for the message and writes it with `NnOutput.write`. When the message is `nil`, it writes nothing.

A command says which formatter it uses in one of two ways:

| Formatter | Conforms to | The command writes |
|-----------|-------------|--------------------|
| Needs nothing passed in | `NnStatelessResultsFormatter` | `typealias ResultsFormatter = PublishMessageFormatter`. The provided `resultsFormatter` builds it with `init()`. |
| Takes parsed options or other values | `NnResultsFormatter` | `var resultsFormatter: StatusResultsFormatter { .init(json: json) }`. Swift infers `ResultsFormatter` from the property's type, so no `typealias` is needed. |

A struct with no stored properties already has `init()`, so a stateless formatter only has to name the protocol. A command that writes neither the `typealias` nor the property fails to compile, because Swift can't infer `ResultsFormatter`.

When you write `resultsFormatter` yourself, declare it as a computed property. A stored one makes the command fail to compile with an error that it doesn't conform to `Decodable`, because ArgumentParser decodes every stored property of a command.

A command that needs more than one write, or anything besides writing, conforms to `NnCustomResultsWorkflowCommand` instead.

### Choosing the exit code

Requires NnArgumentParser 3.1.0 or later.

A formatter that also conforms to `NnExitCodeResultsFormatter` chooses the command's exit code from the results, such as exiting 1 when a lint found issues, so the command can gate CI or a pre-commit hook. Write a custom `handleResults(_:)` only when the command needs more than this.

- The provided `handleResults(_:)` writes the message exactly as it does for any formatter, then throws `exitCode(for:)` when it isn't `ExitCode.success`.
- ArgumentParser reports a thrown `ExitCode` with no `Error:` line, so the report is the only output and the process exits with the chosen code.
- Completion observers are told `.failed(message: "", exitCode: code)`, or `.succeeded` for `ExitCode.success`.
- The protocols combine. A formatter can conform to both `NnStatelessResultsFormatter` and `NnExitCodeResultsFormatter`.
- Formatters that don't conform keep their behavior. The provided `handleResults(_:)` never throws for them.

```swift
struct LintResultsFormatter: NnStatelessResultsFormatter, NnExitCodeResultsFormatter {
    func message(for results: LintResults) -> String? {
        return results.report
    }

    func exitCode(for results: LintResults) -> ExitCode {
        return results.issues.isEmpty ? .success : .failure
    }
}
```

To assert on both the report and the exit code in a test, use `testRunCapturingOutcome`; see `TestingReference.md`.

### Usage Example

```swift
struct PublishMessageFormatter: NnStatelessResultsFormatter {
    func message(for results: PublishPerformer.Results) -> String? {
        switch results {
        case .released(let version):
            return "Released \(version)."
        case .dryRun:
            return nil
        }
    }
}

extension MyTool {
    struct Publish: NnWorkflowCommand {
        typealias ResultsFormatter = PublishMessageFormatter

        static let configuration = CommandConfiguration(abstract: "Tags and publishes a release.")

        @Argument(help: "The version to publish. Prompts when omitted.")
        var version: String?

        func makeWorkflow() throws -> PublishWorkflow {
            let context = MyTool.makeContext()   // infrastructure from contextFactory

            return .init(
                inspector: .init(shell: context.shell, fileSystem: context.fileSystem),
                inspectionInterpreter: .init(requestedVersion: version),
                collector: .init(picker: context.picker),
                collectionInterpreter: .init(),
                performer: .init(shell: context.shell, picker: context.picker)
            )
        }
    }
}
```

---

## Protocol: NnCustomResultsWorkflowCommand

Requires NnArgumentParser 3.0.0 or later. In 2.x this protocol is named `NnWorkflowCommand`.

An `AsyncParsableCommand` whose `run()` builds and runs a workflow, then hands the results to the command's own `handleResults(_:)`. Use it only when the command needs more than one write, or anything besides writing; otherwise conform to `NnWorkflowCommand`.

```swift
public protocol NnCustomResultsWorkflowCommand: AsyncParsableCommand {
    associatedtype Workflow: NnWorkflow

    func makeWorkflow() throws -> Workflow
    func handleResults(_ results: Workflow.PerformerType.Results) throws
}

public extension NnCustomResultsWorkflowCommand {
    mutating func run() async throws
}
```

| Member | Role |
|--------|------|
| `makeWorkflow()` | The command's composition root, as for `NnWorkflowCommand`. |
| `handleResults(_:)` | Presentation. Write the results with `NnOutput.write` so `testRun` can capture them. This is the only stage that writes the final report to stdout. |

Don't implement `run()` yourself. The extension builds the workflow, awaits it with a blocking-tolerant executor preference, then calls synchronous `handleResults(_:)`. This lets workflow task-group children make blocking calls without occupying the cooperative pool's threads. Calling `workflow.run()` directly does not install this preference. `NnWorkflowCommand` inherits this `run()`.

### Usage Example

```swift
extension MyTool {
    struct Release: NnCustomResultsWorkflowCommand {
        static let configuration = CommandConfiguration(abstract: "Publishes a release and lists its assets.")

        func makeWorkflow() throws -> ReleaseWorkflow {
            let context = MyTool.makeContext()

            return .init(
                inspector: .init(shell: context.shell),
                inspectionInterpreter: .init(),
                collector: .init(),
                collectionInterpreter: .init(),
                performer: .init(shell: context.shell)
            )
        }

        func handleResults(_ results: ReleasePerformer.Results) throws {
            NnOutput.write("Released \(results.version).")

            for asset in results.assets {
                NnOutput.write("  \(asset)")
            }
        }
    }
}
```

---

## Migrating from 2.x

- Rename `NnFormattedWorkflowCommand` to `NnWorkflowCommand`. The old name no longer exists.
- A command on the 2.x `NnWorkflowCommand` that writes its own `handleResults(_:)` no longer compiles, because `NnWorkflowCommand` now requires a `resultsFormatter`. Either move the message into an `NnResultsFormatter` and delete `handleResults(_:)`, or conform the command to `NnCustomResultsWorkflowCommand` when it needs more than one write or anything besides writing.
- `NnCheck`, `NnRunnableCheck`, `NnCheckGroup`, and `NnCheckedWorkflow` are removed. Move a shared precondition into each command's inspection, or, when the precondition prompts, keep a wrapper workflow local to the tool that supplies its own `run()`.

---

## Best Practices

- **The inspector reports, the interpreters decide.** A missing file or an absent tool is a fact. Whether it's fatal is an interpretation.
- **Make every requirement an `NnRequirement`.** That keeps the "asked only when missing" rule enforced by the types instead of by `if` checks in the collector.
- **Put prompt details in `Info`.** The collector shouldn't read facts to find out what to offer. The interpreter that created the `.unknown` passes what's needed.
- **Validate typed answers in the collection interpreter**, not the collector. The collector records what was entered, and the interpreter decides whether it's valid.
- **The performer's use cases may prompt for follow-ups**, such as a final confirmation or an AI suggestion to accept. They never prompt for an input the command needed before it started; that's a requirement.
- **Use the passthrough stages** when a command has nothing to ask, instead of writing empty collectors.
- **Use `Sendable` value types for stage payloads.** Internal structs with `Sendable` members get the conformance implicitly. `public` ones must declare it.
