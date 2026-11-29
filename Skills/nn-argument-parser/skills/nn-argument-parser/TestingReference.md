# NnArgumentParser Testing Reference

Utilities from the `NnArgumentParserTesting` module for driving whole commands in tests.

**Import:** `import NnArgumentParserTesting`. It re-exports `NnArgumentParser` (and through it ArgumentParser), so a test file needs no other NnArgumentParser import. Requires NnArgumentParser 1.1.0 or later; earlier versions also need `import NnArgumentParser`.

---

## Method: testRun(contextFactory:args:interactionMode:)

Runs a root command end-to-end in a test and returns its captured `NnOutput.write` output.

```swift
extension NnRootCommand {
    @discardableResult
    public static func testRun(contextFactory: Factory?, args: [String]?, interactionMode: InteractionMode?) async throws -> String
}
```

### Parameters

| Parameter | Type | Description |
|-----------|------|-------------|
| `contextFactory` | `Factory?` | Factory to inject for this run. When non-nil it's injected into the run's command scope. When `nil`, `defaultFactory` is used. |
| `args` | `[String]?` | The command-line arguments, e.g. `["greet", "--name", "Ada"]`. Pass `[]` for no arguments; `nil` uses process arguments. |
| `interactionMode` | `InteractionMode?` | Mode applied for the duration of the run, **after parsing**, so it overrides any parsed interactivity flags. Pass `.nonInteractive(assumeYes: false)` explicitly to suppress prompting. Pass `nil` to let the parsed args and environment decide. |

### Returns / Behavior

- All three arguments are required; none has a default. Call with `try await`.
- Returns only `NnOutput.write` output, trimmed. Plain `print` writes to stdout and is not captured. Registered output writers are bypassed during capture.
- Parses `args` via `asyncParseAsRoot`, registers `interactionMode` if non-nil, then runs the selected command, awaiting it when it conforms to `AsyncParsableCommand`. Synchronous subcommands are also supported.
- Propagates parsing and command errors. Use an async `#expect(throws:)` closure for an async call.
- Each run owns its factory, mode, and output buffer; parallel runs do not share captured output or require process-wide stdout redirection.
- The scope is discarded on return or throw. There is no mode to reset afterward.
- Installs no signal handlers. `NnInterrupt` cleanups registered during the run are discarded without being executed. To test them, use `testRunCapturingCleanups`.
- Notifies `NnCompletion` observers with the run's outcome, including a parse failure, before returning or rethrowing. An observer's `NnOutput.write` output is in the returned string only when the run succeeds; on failure the error is rethrown and the captured output is discarded. To keep it, use `testRunCapturingOutcome`.

## Method: testRunCapturingCleanups(contextFactory:args:interactionMode:)

Runs a root command exactly like `testRun`, and also returns the interrupt cleanups it registered with `NnInterrupt.register(cleanup:)`. Requires NnArgumentParser 1.0.1 or later.

```swift
extension NnRootCommand {
    public static func testRunCapturingCleanups(contextFactory: Factory?, args: [String]?, interactionMode: InteractionMode?) async throws -> NnTestRunResult
}

public struct NnTestRunResult: Sendable {
    public let output: String
    public let interruptCleanups: [@Sendable () -> Void]
}
```

### Returns / Behavior

- Takes the same three required arguments as `testRun`, with the same meaning. Call with `try await`.
- `output` is identical to what `testRun` returns: trimmed `NnOutput.write` output.
- `interruptCleanups` are last-registered-first, the order production runs them on SIGINT/SIGTERM. Cleanups registered after an `await` are included.
- **No interrupt is simulated and no cleanup runs on its own.** The test calls them, then asserts on its fakes.
- Notifies `NnCompletion` observers exactly as `testRun` does.
- The selected command must finish successfully before the result is available. If parsing or running throws, the error propagates and no result or cleanups are returned.
- Calling the returned closures does not restore the run's command scope. Capture the dependencies needed for teardown when registering the cleanup; reading `contextFactory` inside the cleanup traps when the caller has no scope. Cleanup output is not added to the returned `output` string.

### Usage Example

This fragment assumes your `MyTool` watch command registers terminal restoration and your injected `MockDependencies` lets the command finish without waiting indefinitely. The test exercises the registered teardown after the command returns.

```swift
@Test
func `Interrupting a watch restores the terminal`() async throws {
    let factory = MockDependencies()

    let result = try await MyTool.testRunCapturingCleanups(contextFactory: factory, args: ["watch"], interactionMode: .nonInteractive(assumeYes: false))
    result.interruptCleanups.forEach { $0() }

    #expect(factory.terminal.wasRestored)
}
```

## Method: testRunCapturingOutcome(contextFactory:args:interactionMode:)

Runs a root command exactly like `testRun`, but returns how the run ended instead of throwing, along with everything it wrote. Requires NnArgumentParser 3.1.0 or later.

```swift
extension NnRootCommand {
    public static func testRunCapturingOutcome(contextFactory: Factory?, args: [String]?, interactionMode: InteractionMode?) async -> NnTestRunOutcome
}

public struct NnTestRunOutcome: Sendable, Equatable {
    public let output: String
    public let outcome: NnRunOutcome
}
```

### Returns / Behavior

- Takes the same three required arguments as `testRun`, with the same meaning. Call with `await`; it does not throw.
- `output` is trimmed `NnOutput.write` output, **including what was written before a failure**.
- `outcome` is exactly what completion observers were told: `.succeeded`, or `.failed(message:exitCode:)` for a run or parse failure.
- Notifies `NnCompletion` observers exactly as `testRun` does.
- The thrown error itself is not returned. To assert on its type, use `testRun` with `#expect(throws:)`.

Use it for commands whose report and exit code both matter, such as an `NnWorkflowCommand` whose formatter conforms to `NnExitCodeResultsFormatter`.

### Usage Example

```swift
@Test
func `lint-all reports issues and exits 1`() async {
    let result = await MyTool.testRunCapturingOutcome(contextFactory: MockFactory(issues: 2), args: ["lint-all"], interactionMode: .nonInteractive(assumeYes: false))

    #expect(result.output == "2 issues found.")
    #expect(result.outcome == .failed(message: "", exitCode: 1))
}
```

## Testing completion observers

There is no separate helper: have the command register an observer inside its run's scope that records into your injected test double, run the command with `testRun`, then assert on what it recorded. Registering before `testRun` is outside that fresh scope and does not attach an observer to the run. Requires NnArgumentParser 1.2.0 or later.

The following fragment assumes `MyTool` registers an observer that records into `factory.runLog`, and its `release` command throws an error whose message is `build failed` and exit code is 1. The recorder captured by the `@Sendable` observer must be safe to share. Use `import Testing` and `import NnArgumentParserTesting` in the test file.

```swift
@Test
func `A failed release tells the run log it failed`() async throws {
    let factory = MockDependencies()

    await #expect(throws: (any Error).self) {
        try await MyTool.testRun(contextFactory: factory, args: ["release"], interactionMode: .nonInteractive(assumeYes: false))
    }

    #expect(factory.runLog.outcomes == [.failed(message: "build failed", exitCode: 1)])
}
```

A validation failure is thrown wrapped in ArgumentParser's own error type, so expect `(any Error).self` rather than `ValidationError.self`. To observe it, register in `validate()` before throwing; an observer registered only in `run()` cannot see a parse or validation failure.

The helpers rethrow even when the observer receives `.succeeded` for a thrown `CleanExit` or `ExitCode.success`. Assert on the thrown error separately; a successful outcome classification does not make captured output or cleanups available for a throwing run. To keep the output of a throwing run, use `testRunCapturingOutcome`.

## Workflow stage mocks

Requires NnArgumentParser 2.0.0 or later for the mock types shown here.

Test doubles for the three side-effecting `NnWorkflow` stages. All are `final class`es that record what they received and return a canned value. Pass `throwError: true` to make the stage throw `MockWorkflowError.stageFailed` instead.

```swift
public final class MockInspector<Facts: Sendable>: NnInspector {
    public private(set) var inspectCallCount: Int
    public init(facts: Facts, throwError: Bool)
}

public final class MockCollector<Requirements: Sendable, Answers: Sendable>: NnCollector {
    public private(set) var capturedRequirements: [Requirements]
    public init(answers: Answers, throwError: Bool)
}

public final class MockPerformer<Brief: Sendable, Results: Sendable>: NnPerformer {
    public private(set) var capturedBriefs: [Brief]
    public init(results: Results, throwError: Bool)
}

public enum MockWorkflowError: Error, Equatable {
    case stageFailed
}
```

| Mock | Returns | Records |
|------|---------|---------|
| `MockInspector` | `facts` | `inspectCallCount` |
| `MockCollector` | `answers` | `capturedRequirements`, each `requirements` value it was asked to collect |
| `MockPerformer` | `results` | `capturedBriefs`, each `brief` it was asked to perform |

There are **no interpreter mocks.** Interpreters are pure functions of their inputs, so test them directly: call `interpret(...)` and assert on the returned findings, requirements, or brief. Mock the stages *around* the one under test.

### Usage Example

```swift
import Testing
import NnArgumentParserTesting

struct PublishWorkflowTests {
    @Test
    func `An omitted version is collected and reaches the performer`() async throws {
        let inspector = MockInspector(facts: PublishFacts(latestTag: "1.2.0"), throwError: false)
        let collector = MockCollector<PublishRequirements, PublishAnswers>(answers: .init(version: .exact("1.3.0")), throwError: false)
        let performer = MockPerformer<PublishBrief, PublishResults>(results: .published, throwError: false)
        let sut = TestWorkflow(
            inspector: inspector,
            inspectionInterpreter: .init(requestedVersion: nil),
            collector: collector,
            collectionInterpreter: .init(),
            performer: performer
        )

        _ = try await sut.run()

        #expect(performer.capturedBriefs.map(\.version) == [.exact("1.3.0")])
    }
}

// The workflow under test, with the real interpreters and mocked edges.
private struct TestWorkflow: NnWorkflow {
    let inspector: MockInspector<PublishFacts>
    let inspectionInterpreter: PublishInspectionInterpreter
    let collector: MockCollector<PublishRequirements, PublishAnswers>
    let collectionInterpreter: PublishCollectionInterpreter
    let performer: MockPerformer<PublishBrief, PublishResults>
}
```

To stop a run at a given stage, pass `throwError: true` and assert with `await #expect(throws: MockWorkflowError.stageFailed) { try await sut.run() }`. Then check that later stages recorded nothing, for example `collector.capturedRequirements.isEmpty`.

### Results formatters

Results formatter protocols require NnArgumentParser 2.1.0 or later. The formatter-based `NnWorkflowCommand` requires 3.0.0 or later; in 2.1.0 it is named `NnFormattedWorkflowCommand`.

An `NnResultsFormatter` is a pure function of the results and whatever the command passed to its initializer, so test it directly, like an interpreter: build the formatter, call `message(for:)`, and assert on the string or on `nil`. To test that an `NnWorkflowCommand` writes the message, run the command through `testRun` and assert on the captured output. For an `NnExitCodeResultsFormatter`, test `exitCode(for:)` directly the same way, and use `testRunCapturingOutcome` to check the command's report and exit code together.

## Asserting on requirements

Test accessors that pull the case out of an `NnRequirement`, for asserting on what an inspection interpreter decided. Requires NnArgumentParser 1.1.0 or later.

```swift
public extension NnRequirement {
    var knownValue: Value? { get }   // the value when .known, else nil
    var unknownInfo: Info? { get }   // the info when .unknown, else nil
}
```

`NnRequirement` is deliberately **not `Equatable`**, so `#expect(requirement == .known(.write))` doesn't compile:

- The common `NnRequirement<X, Void>` shape could never conform, because `Void` can't be `Equatable`.
- Info types often hold values that aren't `Equatable`. Making production models `Equatable` only for tests isn't worth it.
- Production code never compares requirements. It only uses `ask(_:)` and `resolve(answer:)`.
- Tests usually check one field of the info, not the whole requirement.

Unwrap the case you expect with `#require`, then assert on the field you care about. The test fails at the `#require` if the requirement is in the other case.

```swift
@Test
func `An omitted version is asked for with the latest tag`() throws {
    let inspection = try PublishInspectionInterpreter(requestedVersion: nil).interpret(facts: PublishFacts(latestTag: "1.2.0"))
    let unknownVersion = try #require(inspection.requirements.version.unknownInfo)

    #expect(unknownVersion.latestTag == "1.2.0")
}

@Test
func `A passed version is known`() throws {
    let inspection = try PublishInspectionInterpreter(requestedVersion: "1.3.0").interpret(facts: PublishFacts(latestTag: "1.2.0"))
    let version = try #require(inspection.requirements.version.knownValue)

    #expect(version == .exact("1.3.0"))
}
```

For `Void` info, check whether the requirement is unknown with `#expect(requirement.unknownInfo != nil)`.

## Choose the test interaction mode explicitly

Pass `interactionMode: .nonInteractive(assumeYes: false)` to `testRun`. A test that reaches a prompt therefore **fails instead of blocking the suite** on input that will never arrive.

This only helps to the extent that your factory consults `InteractionMode.current` when building prompt-driven dependencies. A factory that hardcodes a real picker will still hang.

The explicit override is applied *after* parsing, so it wins over flags in `args`. **To test the flags themselves, pass `interactionMode: nil`:**

```swift
@Test
func `--non-interactive is honored`() async throws {
    // nil → the parsed --non-interactive flag decides, not a test override
    try await MyTool.testRun(contextFactory: MockDependencies(), args: ["add-user", "--non-interactive"], interactionMode: nil)
}

@Test
func `Prompts when a terminal is available`() async throws {
    // Explicitly opt into interactive for this run
    try await MyTool.testRun(contextFactory: MockDependencies(), args: ["add-user"], interactionMode: .interactive(assumeYes: false))
}
```

## Isolated state without running a command

`withIsolatedState(_:)` creates a fresh command scope for a synchronous or async closure. Use it when testing a factory accessor, registering a mode or output writer, or parsing a command with `InteractivityOptions` directly. `MyTool.withIsolatedState(contextFactory:_:)` also injects a factory; `contextFactory` cannot be assigned by package consumers.

```swift
import Testing
import NnArgumentParserTesting

@Test
func registeredModeIsVisible() {
    withIsolatedState {
        InteractionMode.register(.nonInteractive(assumeYes: true))
        #expect(InteractionMode.current == .nonInteractive(assumeYes: true))
    }
}
```

The scope follows `await` and is inherited by task-group children and `Task { }`, but not `Task.detached`. Reading `contextFactory` or registering state without a scope traps. `InteractionMode.current` alone can be read outside a scope and falls back to environment and terminal resolution. These helpers do not install output capture or signal handling.

## The command-testing pattern

`testRun` injects *your* `Factory`. Supply a test double of it that vends fakes, drive the real command tree, then **assert on outcomes** (printed output, values produced, side effects on your fakes) — not on interactions or call counts.

The command must emit its greeting with `NnOutput.write`, as in `ApiReference.md`.

```swift
import Testing
import NnArgumentParserTesting

struct GreetCommandTests {
    @Test
    func `Greets the provided name`() async throws {
        let output = try await MyTool.testRun(contextFactory: MockDependencies(), args: ["greet", "--name", "Ada"], interactionMode: .nonInteractive(assumeYes: false))

        #expect(output == "Hello, Ada!")
    }
}

// A test double of the tool's own factory type.
private struct MockDependencies: Dependencies {
    func makeGreeter() -> any Greeter { StubGreeter() }
}
```

## Mocking infrastructure

NnArgumentParser only requires that your `Factory` can be swapped for a test double — it's agnostic about what the factory vends. Test doubles for specific infrastructure ship with their own packages:

- **File systems** → `MockFileSystem` / `MockDirectory` — see the **NnFileKit** skill
- **Interactive pickers** → `MockSwiftPicker` — see the **SwiftPickerKit** skill
- **Shell execution** → `MockShell` — see the **NnShellKit** skill

Have your factory's test double vend those mocks, then inject the factory via `testRun`.

## Best Practices

- **Inject a fresh factory per test** — `testRun` injects the factory into its own scope; a new factory per test keeps cases isolated.
- **Assert outcomes, not interactions** — check printed output or your fakes' resulting state, not call counts.
- **`testRun` returns `NnOutput` writes** — use it for output assertions; use your injected fakes' state for side-effect assertions.
- **Test through the root command type** — `testRun` is called on the `@main` `NnRootCommand`; it runs the whole parsed command tree, so subcommands are exercised through it.
- **Pass `.nonInteractive(assumeYes: false)` explicitly** unless the test is *about* interactivity. This keeps prompt-aware dependencies from waiting for input.
- **Pass `interactionMode: nil` to exercise the flags** — otherwise the explicit mode overrides whatever `--non-interactive` / `--yes` you put in `args`.
- **Test interrupt cleanups with `testRunCapturingCleanups`** — call the returned cleanups yourself, then assert on your fakes. `testRun` discards them.
- **Test report-plus-exit-code with `testRunCapturingOutcome`** — it keeps output written before a failure and returns the `NnRunOutcome` instead of throwing.
- **Use `withIsolatedState` for direct state tests** — registration requires a scope, and the scope discards state automatically. `InteractionMode.reset()` no longer exists.
- **Test workflow interpreters directly.** They're pure, so give them inputs and assert on outputs, without mocks.
- **Test a workflow's wiring with the stage mocks.** Use real interpreters between a `MockInspector` and a `MockPerformer`, then assert on `capturedBriefs`.
- **Test an `NnWorkflowCommand` or `NnCustomResultsWorkflowCommand` end-to-end with `testRun`**, like any other command. It runs `makeWorkflow()` against your injected factory.
