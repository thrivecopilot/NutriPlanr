#!/usr/bin/env bash
# Model tests only. No Apple frameworks or production/test sources are changed.
set -euo pipefail
if [[ $(uname -s) != Linux ]]; then echo 'Linux-only harness; use the app test target on macOS.' >&2; exit 2; fi
config=${1:-debug}; mode=${2:-serial}; runs=${3:-1}
case "$config" in debug|release) ;; *) echo "Expected debug or release" >&2; exit 2;; esac
case "$mode" in serial) flag=--no-parallel;; parallel) flag=--parallel;; *) echo "Expected serial or parallel" >&2; exit 2;; esac
[[ $runs =~ ^[1-9][0-9]*$ ]] || { echo 'Expected a positive run count' >&2; exit 2; }
root=$(cd "$(dirname "$0")/.." && pwd)
pkg=$(mktemp -d)
trap 'rm -rf -- "$pkg"' EXIT
mkdir -p "$pkg"/{Sources/{nutriplanr,SwiftUI,HealthKit},Tests/nutriplanrTests,preferences}
cp "$root"/nutriplanr/Models/*.swift "$root"/nutriplanr/ViewModels/AppStateManager.swift "$pkg/Sources/nutriplanr/"
# Linux test fixtures are ordinary temporary files; Apple's security-scoped
# document access is not available or testable here. Keep this shim out of the app.
cat > "$pkg/Sources/nutriplanr/LinuxFixtureURL.swift" <<'SWIFT'
#if os(Linux)
import Foundation
extension URL {
    func startAccessingSecurityScopedResource() -> Bool { false }
    func stopAccessingSecurityScopedResource() {}
}
#endif
SWIFT
for src in "$root"/nutriplanrTests/*.swift; do
    # Skip only the unchanged, assertion-free Xcode template. Include future real tests there.
    if [[ ${src##*/} == nutriplanrTests.swift && $(git hash-object "$src") == 330784c980ad2e0d234e07074637746eea8cb971 ]]; then continue; fi
    cp "$src" "$pkg/Tests/nutriplanrTests/"
done
cat > "$pkg/Package.swift" <<'SWIFT'
// swift-tools-version: 6.0
import PackageDescription
let package = Package(name: "PortableNutriPlanr", targets: [
    .target(name: "HealthKit"), .target(name: "SwiftUI"),
    .target(name: "nutriplanr", dependencies: ["HealthKit", "SwiftUI"]),
    .testTarget(name: "nutriplanrTests", dependencies: ["nutriplanr"])
], swiftLanguageModes: [.v5])
SWIFT
# Only enough surface for the observation annotations and an unused import.
# Observation and HealthKit are not exercised. Foundation persistence is unchanged.
echo '// Empty on Linux' > "$pkg/Sources/HealthKit/Stub.swift"
cat > "$pkg/Sources/SwiftUI/Stub.swift" <<'SWIFT'
public protocol ObservableObject: AnyObject {}
@propertyWrapper public struct Published<Value> {
    public var wrappedValue: Value
    public init(wrappedValue: Value) { self.wrappedValue = wrappedValue }
}
SWIFT
cd "$pkg"
export XDG_CONFIG_HOME="$pkg/preferences"
swift --version
swift build --build-tests -Xswiftc -enable-testing -c "$config"
failures=0
for ((i=1;i<=runs;i++)); do
    echo "Portable models: $config $mode $i/$runs"
    if ! swift test --skip-build -c "$config" "$flag"; then failures=$((failures+1)); fi
done
echo "$((runs-failures))/$runs test runs passed ($config, $mode)"
(( failures == 0 ))
