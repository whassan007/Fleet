import Foundation

/// Whether a code-review worker's reply names any of the files it was given.
///
/// A bare "No defects found" that names none of its files is not a review Fleet can verify, and the
/// zero-findings gate (`DeliverableVerifier`) would reject it later. Checking at the worker lets Fleet
/// ask that worker once for per-file coverage instead of failing the whole run. Pure.
public enum ReviewCoverage {
    public static func namesAnyFile(_ text: String, files: [InspectedFile]) -> Bool {
        let lower = text.lowercased()
        return files.contains { !$0.path.isEmpty && lower.contains($0.path.lowercased()) }
    }
}
