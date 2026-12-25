# Working on Eden

Rules for agents working in this repository.

## Product

- Eden is built for its owner and a few like-minded people, not for
  everyone. Prefer one opinionated behaviour over a setting.
- No AI features unless the owner asks for one. Don't extend the existing AI
  code (`AI.swift`, `AIAssist.swift` and the rest), and ask before touching
  or removing it.
- The Mac is sidebar-only: the tabs are only ever down a side of the
  window, with their titles. Don't bring back tabs across the top or a
  column of icons only.
- Borrow the best of other browsers, and copy outright where the owner says
  so. Adapt colours to Eden's palette.
- Don't name other products, browsers or their makers in issues, pull
  requests, commit messages, `CHANGELOG.md`, `README.md` or the other docs.
  Describe what Eden does in its own terms. Apple's platform (macOS, WebKit,
  iCloud, Handoff) is what Eden is built on, and is fine to name.
- Avoid noise. For example, no toast for something a well-known shortcut
  already covers, such as ⇧⌘T after closing a tab.

## Code

- Comments explain why, in plain prose that matches the existing files.
- No force-unwraps on anything that can fail. No new dependencies. No
  warnings you introduced.
- Shared code goes in `packages/EdenCore`, so the Mac and iPhone behave the
  same.
- No real keys or tokens anywhere, including tests and logs.

## Issues

- Work is tracked in GitHub Issues on `pingSubhajit/eden`, through `gh`.
  There is no other tracker.
- Larger work, such as a feature, a redesign or anything that takes
  several commits, has an issue before its pull request is opened: find
  it, or open one if there is none. A small fix or tweak, which goes
  straight to `main` without a pull request, needs no issue. An issue you
  open with `gh issue create` follows the headings of its form in
  `.github/ISSUE_TEMPLATE`, since `gh` doesn't fill the forms in itself.
- Label each issue with one type, `bug`, `feature` or `polish`, and the
  parts it touches: `macos`, `ios` (iPhone and iPad) or `core` (shared code
  in `packages/EdenCore`), the same scopes the commits use.
- Something broken that you or the owner notice along the way becomes an
  issue, not an unasked fix or something forgotten. Say in your reply that
  you filed it.
- Name the issue in the body of each commit that belongs to it (`Refs #12`).
  Work pushed straight to `main` closes it from its last commit
  (`Fixes #12`); work in a pull request closes it from the PR's description.
- When the work lands, comment on the issue with how it was verified: the
  tests that ran, what was checked on which device, what wasn't checked on
  a real device, and failures that were there before.

## Review and commit

- Decide whether to start an independent review by the risk of the
  whole change, regardless of how few lines changed.
  - Always review changes that affect privacy, security, sync, persistence
    or the risk of data loss.
  - Review significant changes to behaviour or architecture, changes to
    complex logic, and meaningful changes to builds, signing or releases.
  - Otherwise, skip independent review for documentation (including
    `AGENTS.md` and the changelog), cosmetic or wording changes, simple
    refactors and small, low-risk functional fixes.
- When review is required, get an independent review from GPT-6.1 Sol at
  high effort.
  - Give the reviewer the code and context, not your conclusions.
  - Ask it to cover correctness, architecture, optimisation, readability,
    formatting and data modelling.
  - Fix what it finds and send a fresh review each time, until nothing is
    blocking.
  - If two review rounds flag the same issue or close variants, the
    implementing agent must stop patching individual symptoms. Trace the
    whole flow, identify the shared cause and simplify the logic. Verify
    the fix against both rounds of findings, then resume the same review
    loop until nothing is blocking.
- Don't commit or push until the owner asks. When they do, break the work
  into logical conventional commits (`feat`, `fix`, `docs` and so on, with
  scopes such as `core`, `macos` and `ios`), each one building on its own.
- Larger work goes through a pull request:
  - Branch from `main` as `<type>/<issue>-<short-slug>`, such as
    `fix/12-speaker-square` or `feat/14-reader-mode`, the type being the
    commit type and the number its issue's.
  - Open the PR against `main`, title it as a conventional commit, and put
    `Fixes #12` in its description so it is tied to its issue and closes it
    on merge.
  - Merge only when the owner says so. First rebase the branch on
    `origin/main` and push it, so the PR is tested against what it lands
    on, then squash-merge it into `main` as one commit titled after the PR.
- A small fix or tweak goes straight to `main`, with the owner's permission.
- Commit only your own changes. Other sessions may have unfinished work in
  the same tree, so never sweep it into your commits.
- Every fix or feature adds its line to `CHANGELOG.md` under Unreleased.

## Build and install

- Build and install each affected app once when its changes are ready,
  even if uncommitted. Reuse a successful build of the same sources and
  settings. Docs and test-only changes need no install.
- The scripts below queue builds and tests across checkouts on this Mac.
  Run other heavy jobs through `scripts/serial` from the repository root.
- Mac: from `apps/macos`, `./build.sh > /tmp/eden-build.log && ./install.sh`. The second
  checks the build, quits Eden, replaces the app in `/Applications` whole
  and reopens it if it was open.
  - Never copy a build over the installed app by hand. That leaves behind
    files the new build dropped, which breaks the signature.
  - Install only if the build itself succeeded, as `&&` does, never through
    a pipe.
  - Another session building in the same folder can make a build fail. Wait
    and rebuild rather than install a stale app.
  - Build from the working tree, not from a cleaned-up export. An export
    signs ad hoc, which breaks iCloud and passwords.
- Build one signed Release with `scripts/serial xcodebuild` and the App Store
  Connect key for iPhone and iPad. Install it on the affected devices with
  `xcrun devicectl device install app`.

### Build performance

- Default to incremental builds. Reuse the existing build directories
  and compiled dependencies for each configuration.
- Never clean a build, clear caches or delete DerivedData without a
  specific reason. Limit cleanup to the affected files.
- Batch related edits before rebuilding. Build only the platforms and
  targets the change affects.
- Save Release builds for the final install unless an earlier check
  needs Release settings.
- Never rebuild just because another agent finished an implementation
  or review. Review agents must reuse successful builds of the same
  sources and settings unless they can name a specific verification gap.
- Avoid changes to dependencies or architecture that substantially
  increase compile time. Treat unnecessary recompilation and build
  slowdowns as performance defects.

## Testing and verifying

Tests are expensive to write, maintain and run. Add them sparingly.
The default is no new test unless there is a clear reason for one.

### When to add tests

- Test behaviour whose failure would meaningfully hurt the user.
- Prioritise data loss, privacy, security, sync, persistence, recovery,
  destructive actions and complex business logic.
- Add regression tests for meaningful bugs that could realistically recur.
- Ask yourself whether you would care if this test failed six months
  from now. If not, don't write it.
- A feature or bug fix does not automatically warrant a test.

### What not to test

- Cosmetic changes, colours, spacing, typography, exact dimensions,
  animation curves, artwork, wording and implementation details.
- Simple getters, setters, constants and straightforward mappings.
- Standard platform behaviour.
- Every permutation of the same behaviour.
- Speculative edge cases with negligible real-world impact.
- Behaviour already adequately covered by another test.

Exceptions must protect a meaningful user-facing requirement.

### Keep tests small

- Prefer extending an existing test over creating another.
- Prefer unit tests over integration tests, and integration tests
  over UI tests.
- Add a UI test only when the behaviour cannot be reliably verified
  at a lower level.
- Test shared behaviour once in EdenCore wherever possible.
- Avoid duplicating tests across Mac, iPhone and iPad.
- Avoid real-time sleeps, unnecessary app launches, network requests
  and screenshots.
- Remove obsolete and redundant tests when changing the behaviour
  they cover.
- Never weaken a meaningful assertion just to make a test pass.

### Running tests

- Run only tests directly relevant to the change.
- Cosmetic changes generally need visual verification alone.
- For shared code, run
  `scripts/serial swift test --package-path packages/EdenCore --filter <pattern>`.
- For Mac, run `apps/macos/test.sh <filter>` or `apps/macos/test.sh tools <filter>`
  for the developer tools.
- For iOS, run `apps/ios/scripts/test.sh "<simulator>" -only-testing:<identifier>`.
  The simulator comes first. With no selection it runs unit tests. Use
  `smoke` for a quick UI check or `full` for both suites.
- On a real iPhone, run `apps/ios/scripts/test-device.sh <udid> -only-testing:<identifier>`.
- Run UI tests only on the affected device or layout.
- If you boot a simulator, even through a test script, shut it down
  after your last check, including after a failure or cancellation.
  Before finishing, check for stray simulators and shut down any you
  can confirm are idle. Leave simulators in use by the owner or
  another agent running.
- Do not run entire suites for routine changes. Reserve them for
  releases, broad high-risk changes or explicit owner requests.
- Reuse successful builds and test results when the relevant code
  and configuration have not changed.
- Review agents should reuse existing verification results unless
  they have a specific reason to rerun a test.
- Never run heavy test suites concurrently.
- Check visual changes in a live window. Some effects, such as blend
  modes inside Liquid Glass, only fail live.
- State what was tested, what was skipped and what remains unverified.
  Say what wasn't checked on real devices and which failures already
  existed before your change.

### Test growth

- Every new test must justify its ongoing cost.
- Reviewers must flag unnecessary, redundant and disproportionately
  expensive tests.
- Treat unnecessary test code as a defect in the implementation.
- Prefer the smallest test suite that protects meaningful behaviour.

## Debugging

- In zsh, use `/usr/bin/log`, not `log`, which is a shell builtin.
- Eden's sync logs are under the subsystem `com.subhajit.eden`, in every build.
- iPhone logs need a cable and `sudo log collect`.

## Signing

- Eden is `com.subhajit.eden` of the team `85L83GK488` on every platform.
  `Identity.xcconfig` is the only place that says so; `SIGNING.md` has how
  builds are signed.
- The owner's Mac has no certificate for that team. Its `Identity.local.xcconfig`
  (git-ignored) builds with the former team as `com.subhajit.eden.beta`. Copy
  it, and `apps/macos/*.provisionprofile`, into a worktree that has to sign.
  Never commit it, and don't delete it unless the owner asks.
