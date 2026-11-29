# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [3.1.0] - 2026-11-29

### Added

- `NnExitCodeResultsFormatter`, a results formatter that also chooses the command's exit code
  through `exitCode(for:)`. An `NnWorkflowCommand` whose formatter conforms writes the report as
  usual, then throws the chosen `ExitCode` when it isn't `.success`. ArgumentParser prints no `Error:`
  line for it, and completion observers are told `.failed(message: "", exitCode:)`. Formatters that
  don't conform are unchanged.
- `testRunCapturingOutcome(contextFactory:args:interactionMode:)` in `NnArgumentParserTesting`. It
  runs a command like `testRun` but doesn't throw, and returns an `NnTestRunOutcome` with the
  captured `output`, kept even when the run fails, and the run's `NnRunOutcome`.

## [3.0.1] - 2026-11-27

### Changed

- Rename the Claude Code API reference plugin and skill from `NnArgumentParser` to
  `nn-argument-parser`. The reference now lives at `Skills/nn-argument-parser`; use the README's
  updated installation commands: `/plugin marketplace add nikolainobadi/nn-skills-marketplace`
  and `/plugin install nn-argument-parser@nn-skills-marketplace`.

## [3.0.0] - 2026-11-24

### Changed

- Rename the formatter-based workflow command protocol from `NnFormattedWorkflowCommand` to
  `NnWorkflowCommand`, and the protocol whose conformers write their own `handleResults(_:)` from
  `NnWorkflowCommand` to `NnCustomResultsWorkflowCommand`. The name `NnFormattedWorkflowCommand` is
  removed. `NnWorkflowCommand` refines `NnCustomResultsWorkflowCommand` and inherits its `run()`.
  A command conforming to the old `NnWorkflowCommand` with its own `handleResults(_:)` no longer
  compiles: move its message into an `NnResultsFormatter`, or conform it to
  `NnCustomResultsWorkflowCommand` when it writes more than once or does anything besides writing
  (breaking).

### Removed

- Remove `NnCheck`, `NnRunnableCheck`, `NnCheckGroup`, and `NnCheckedWorkflow`. Move a shared
  precondition into each command's inspection, or keep a wrapper workflow local to the tool when the
  precondition prompts (breaking).

### Fixed

- Record an interrupt before running interrupt cleanups. The cleanup queue could fire before the
  signal handler had recorded the signal, so a cleanup, or an error it caused, could see no
  interrupt in progress.

## [2.1.0] - 2026-11-22

### Added

- Add shared checks: `NnCheck` (a workflow without a performer), `NnCheckGroup` for running several
  checks in declaration order, and `NnCheckedWorkflow` for running checks to completion before a
  workflow. A failed or declined check stops every later check and the wrapped workflow. Add
  `NnRunnableCheck`, the `run()`-only protocol that checks and groups share.
- Add `NnFormattedWorkflowCommand`, an `NnWorkflowCommand` that vends a `resultsFormatter` and gets
  `handleResults(_:)` for free: it writes the formatter's message, or nothing when the message is
  `nil`. The command builds the formatter, so parsed options can shape the output. Add
  `NnResultsFormatter`, the protocol for that formatter, and `NnStatelessResultsFormatter` for
  formatters that take nothing: a command names one with `typealias ResultsFormatter` and the
  `resultsFormatter` property is provided.

### Changed

- Require Swift 6.4 (Xcode 27) or later. Upgrade the toolchain when adopting this release (breaking).
- Make `run()` an `NnWorkflow` protocol requirement, keeping the existing implementation as its
  default. Conformers that use the default are unaffected. A conformer's own `run()` is now the one
  `NnWorkflowCommand` calls; previously the default was always called.

## [2.0.0] - 2026-11-09

### Changed

- Rename `NnCommandInspector` to `NnInspector` and `NnCommandCollector` to `NnCollector`.
  Update workflow stage conformances and explicit type references (breaking).
- Replace `NnCommandResolver` with `NnPerformer`, using `Brief` instead of `Context` and
  `perform(brief:)` instead of `resolve(context:)`. Rename workflow `ResolverType` and `resolver`
  to `PerformerType` and `performer`, and update explicit result types in `handleResults(_:)`
  to use `Workflow.PerformerType.Results` (breaking).
- Rename `NnCollectionInterpreter.Context` to `Brief`, including the associated type exposed by
  `NnPassthroughCollectionInterpreter`. Update explicit associated type declarations and references
  in collection interpreters (breaking).
- Rename the testing helpers `MockCommandInspector`, `MockCommandCollector`, and
  `MockCommandResolver` to `MockInspector`, `MockCollector`, and `MockPerformer`. Update test
  references, replace `capturedContexts` assertions with `capturedBriefs`, and use `perform(brief:)`
  for direct performer calls (breaking).

## [1.3.0] - 2026-11-03

### Added

- Add `NnTrackedInspector` for showing progress during inspection without the inspector knowing
  about it. It wraps any `NnCommandInspector` and runs its `inspect()` inside a `track` closure,
  so the package gains no progress dependency.

## [1.2.0] - 2026-10-25

### Added

- Add `NnCompletion.register(observer:)` and `NnRunOutcome` for observing command success or
  failure, including the failure message and exit code. Observers run in registration order
  before a failure is reported; clean exits count as success. Register within a command scope
  and use `NnInterrupt.register(cleanup:)` for interrupted runs, which do not notify observers.
- Notify completion observers in `testRun` and `testRunCapturingCleanups` before returning or
  rethrowing, including on parse or validation failure when an observer has been registered.
  Observer writes through `NnOutput.write(_:)` are included in captured output on successful runs.

## [1.1.0] - 2026-10-17

### Added

- Add `NnRequirement.knownValue` and `NnRequirement.unknownInfo` in `NnArgumentParserTesting`
  for asserting on requirement payloads. Each returns the matching case's payload or `nil`
  for the other case, including support for `Void` info.
- Re-export `NnArgumentParser` from `NnArgumentParserTesting`, so test files can access both
  modules' public APIs with only `import NnArgumentParserTesting`.

## [1.0.1] - 2026-10-17

### Added

- Add `NnRootCommand.testRunCapturingCleanups(contextFactory:args:interactionMode:)` in
  `NnArgumentParserTesting`, returning an `NnTestRunResult` with captured output and registered
  interrupt cleanups in reverse registration order. Invoke the returned `interruptCleanups` to
  test command teardown; the helper installs no signal handlers and does not run cleanups itself.

## [1.0.0] - 2026-10-17

### Added

- Add `NnOutput.write(_:)` for command output and `NnOutputWriter` with
  `NnOutput.register(writer:)` for routing output through an app-provided sink.
- Add `NnInterrupt.register(cleanup:)` for SIGINT and SIGTERM cleanup under the root command's
  `main()`. Cleanups run in reverse registration order before reporting `Interrupted.` and
  terminating by the signal; further `NnOutput` writes and command errors are suppressed during
  interruption. `testRun` installs no signal handlers and does not execute registered cleanups.
- Add synchronous and asynchronous `withIsolatedState` helpers to `NnArgumentParserTesting`,
  including `NnRootCommand.withIsolatedState(contextFactory:_:)` for scoped factory injection.

### Changed

- Require Swift 6.2 and ArgumentParser 1.8.2 or later. Upgrade the toolchain and dependency
  constraints when adopting this release (breaking).
- Make `NnRootCommand` and `NnWorkflowCommand` conform to `AsyncParsableCommand`, and make
  `NnWorkflow.run()`, `NnCommandInspector.inspect()`, and `NnCommandResolver.resolve(context:)`
  asynchronous. Await these calls and use async command entry points; synchronous subcommands
  remain supported (breaking).
- Keep the factory and interaction mode in a command scope that survives `await` and is inherited
  by child tasks. Reading `contextFactory` or registering an interaction mode outside a scope now
  traps, and `contextFactory` is no longer publicly settable. Run production commands through the
  root's `main()`, inject test factories through `testRun` or `withIsolatedState`, and avoid reading
  scoped state from `Task.detached` (breaking).
- Make `testRun(contextFactory:args:interactionMode:)` asynchronous and require all three arguments
  explicitly. Use `try await` and pass `.nonInteractive(assumeYes: false)` to retain the former
  prompt-suppression default, or `nil` to use parsed flags and environment resolution (breaking).
- Capture only `NnOutput.write(_:)` output in `testRun`, with a separate buffer for each parallel
  run; registered output writers are bypassed during capture. Replace `print` calls whose output
  must be asserted with `NnOutput.write(_:)` (breaking).
- Run `NnWorkflowCommand` workflows on a blocking-tolerant executor so synchronous blocking work
  in task-group children does not occupy the cooperative pool's threads.

### Removed

- Remove `InteractionMode.reset()`. Remove explicit reset calls and use `testRun` or
  `withIsolatedState` in tests; registered state is discarded when its scope ends (breaking).

## [0.3.0] - 2026-10-13

### Added

- Add `NnWorkflow` and `NnWorkflowCommand` for structuring commands as typed inspect, interpret,
  collect, interpret, and resolve stages, with `NnPassthroughCollector` and
  `NnPassthroughCollectionInterpreter` for commands that need no input.
- Add `NnInspection`, `NnRequirement`, and `NnWorkflowError` to represent findings and missing
  input, ask only for unknown values, and report when a required answer is missing.
- Add `MockCommandInspector`, `MockCommandCollector`, `MockCommandResolver`, and
  `MockWorkflowError` to `NnArgumentParserTesting` for testing workflow stages.

### Changed

- Correct the guidance for `InteractivityOptions`: declaring it once on the root command registers
  the interaction mode for every subcommand, so it does not need repeating on each prompting
  command. Declare it per-command only when that command's own `--help` should list the flags.

## [0.1.0] - 2026-08-15

### Added

- Add `NnRootCommand`, a `ParsableCommand` protocol with a `Factory` associated type and a
  `defaultFactory` requirement, giving command-line tools a dependency-injection seam.
- Add `NnRootCommand.contextFactory`, a thread-local override of `defaultFactory` so tests can
  swap a command's dependencies without affecting commands running in parallel.
- Re-export ArgumentParser from `NnArgumentParser`, so `import NnArgumentParser` alone provides
  the full ArgumentParser surface.
- Add `InteractionMode`, an `.interactive` / `.nonInteractive` mode that records whether a command
  may prompt, with an `assumeYes` value on both cases so pre-approving confirmations is
  independent of suppressing prompts.
- Add `InteractionMode.resolve(...)`, which suppresses prompting when `--non-interactive` is
  passed, when the `NO_PROMPT` environment variable is set to a non-empty value, or when standard
  input is not a terminal — so piped, redirected, and scheduled invocations never hang on a prompt.
- Add `InteractionMode.current`, `register(_:)`, and `reset()` for reading and setting the mode
  through thread-local storage.
- Add `InteractivityOptions`, an `@OptionGroup` supplying the `--non-interactive` and `--yes`
  flags and registering the resolved mode during validation. Declaring it on the root command
  registers the mode for every subcommand; declaring it per-command lists the flags in that
  command's own `--help`.
- Add the `NnArgumentParserTesting` library with `testRun(contextFactory:args:interactionMode:)`,
  which parses and runs a whole command, captures its standard output, and defaults to
  non-interactive so a test that reaches a prompt fails instead of blocking.

[Unreleased]: https://github.com/nikolainobadi/NnArgumentParser/compare/3.1.0...HEAD
[3.1.0]: https://github.com/nikolainobadi/NnArgumentParser/compare/3.0.1...3.1.0
[3.0.1]: https://github.com/nikolainobadi/NnArgumentParser/compare/3.0.0...3.0.1
[3.0.0]: https://github.com/nikolainobadi/NnArgumentParser/compare/2.1.0...3.0.0
[2.1.0]: https://github.com/nikolainobadi/NnArgumentParser/compare/2.0.0...2.1.0
[2.0.0]: https://github.com/nikolainobadi/NnArgumentParser/compare/1.3.0...2.0.0
[1.3.0]: https://github.com/nikolainobadi/NnArgumentParser/compare/1.2.0...1.3.0
[1.2.0]: https://github.com/nikolainobadi/NnArgumentParser/compare/1.1.0...1.2.0
[1.1.0]: https://github.com/nikolainobadi/NnArgumentParser/compare/1.0.1...1.1.0
[1.0.1]: https://github.com/nikolainobadi/NnArgumentParser/compare/1.0.0...1.0.1
[1.0.0]: https://github.com/nikolainobadi/NnArgumentParser/compare/0.3.0...1.0.0
[0.3.0]: https://github.com/nikolainobadi/NnArgumentParser/compare/0.2.0...0.3.0
[0.1.0]: https://github.com/nikolainobadi/NnArgumentParser/releases/tag/0.1.0
