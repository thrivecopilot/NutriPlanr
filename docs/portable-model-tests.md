# Run the portable model tests on Linux

From the repo root with Swift 6.2.4 on PATH:

```sh
scripts/test-portable-models.sh debug
scripts/test-portable-models.sh release
# Repeat the same compiled suite, once at a time:
scripts/test-portable-models.sh debug serial 16
```

The runner copies this checkout's model sources, app-state manager and unit tests into a temporary Swift package. It excludes only the empty template test. SwiftUI observation declarations and an unused HealthKit import have compile-only stand-ins. Foundation, UserDefaults, encoding, store/app logic, and test assertions are real. Each invocation uses a fresh preferences directory. It does not build the app, exercise the UI, or access Apple Health.

Recipe import tests read ordinary files under a temporary directory. The runner supplies a Linux-only stand-in for the two security-scoped URL methods there: no access grant is acquired, and normal file I/O and errors still use Foundation. This does not verify Apple file-provider permissions or document-picker behavior. Test those from the native app with a synthetic Saved JSON file.

**Why serial?** Even when every test uses a unique suite, an immediate read after a write can return the wrong data when named suites are active concurrently on the tested Linux Foundation runtime. A suite-level `.serialized` trait cannot isolate it from other suites. This small model suite runs serially as a whole by default, without retrying individual tests or modifying their expectations. An optional diagnostic deliberately restores concurrency:

```sh
scripts/test-portable-models.sh debug parallel 16
```

The runner reports all repetitions and exits nonzero if any repetition failed. A green parallel run does not establish the absence of the intermittently observed failure.

## Reproduce without NutriPlanr

```sh
probe=$(mktemp -d)
swiftc scripts/diagnostics/NamedDefaultsProbe.swift -o "$probe/test"
XDG_CONFIG_HOME="$probe/prefs" "$probe/test" 1 during
XDG_CONFIG_HOME="$probe/prefs" "$probe/test" 8 during
XDG_CONFIG_HOME="$probe/prefs" "$probe/test" 8 after
```

One worker owns each suite and checks each write immediately. Every suite has a unique name; no two workers write the same domain. `during` removes each domain after its last read. `after` delays all removals until all workers finish. The exit code is 1 if any immediate readback differs, or 0 if all match. Neither probe nor app tests read real profiles. This isolates a Linux Foundation symptom, not a particular internal Foundation bug and not an iOS defect. Run the native unit and UI targets on an Apple platform before drawing conclusions about the app there.

## Historical combined checkout from issue #21

The normal runner always tests the current checkout. To reproduce the larger suite reported in #21, use a **separate, disposable** worktree; the two patches are not needed by this PR. With the relevant PR objects fetched, run from a checkout containing this guide:

```sh
testtree=$(mktemp -d)/combined
git worktree add --detach "$testtree" a581f3bd
git diff 5dc2bc70 a3cede22 | git -C "$testtree" apply --3way # PR #5 only
git diff 55f0acd1 4604976a | git -C "$testtree" apply --3way # PR #19 only
mkdir -p "$testtree/scripts"
cp scripts/test-portable-models.sh "$testtree/scripts/"
"$testtree/scripts/test-portable-models.sh" debug serial 16
"$testtree/scripts/test-portable-models.sh" release serial 8
"$testtree/scripts/test-portable-models.sh" debug parallel 16 # diagnostic, may fail
```
