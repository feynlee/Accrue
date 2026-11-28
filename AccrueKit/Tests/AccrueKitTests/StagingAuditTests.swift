import Foundation
import Testing
@testable import AccrueKit

/// STAGING_AUDIT=/path writes, for every exercise the app shows, the staging that acts it out
/// and each checked posture as the app holds it: the bone heads and the equipment. Two audits
/// (before and after a change to shared code) show which exercises the change moved.
/// STAGING_AUDIT_IDS=0025,0043 audits just those.
struct StagingAuditTests {
    let body = Body3D(rig: try! BodyRig.bundled())
    let catalog = try! Catalog.bundled()

    @Test func audit() throws {
        guard let path = ProcessInfo.processInfo.environment["STAGING_AUDIT"] else { return }
        let ids = ProcessInfo.processInfo.environment["STAGING_AUDIT_IDS"].map { Set($0.split(separator: ",").map(String.init)) }
        func r(_ x: Double) -> Double { (x * 10000).rounded() / 10000 }
        var lines: [String] = []
        for ex in catalog.exercises where !ex.hidden {
            guard ex.familyID != nil, ids?.contains(ex.id) ?? true, let g = catalog.howTo(for: ex) else { continue }
            let plan = PropPlan(guide: g, body: body)
            let staging = plan.staging.map { String(describing: type(of: $0)) } ?? "plain"
            let shots = KeyPoses(g).shots
            var frames: [[String: Any]] = []
            for (i, shot) in shots.enumerated() {
                let end = i + 1 < shots.count ? shots[i + 1].start : 1 + shots[0].start
                let t = (shot.start + end) / 2
                let (f, props) = plan.frame(shot.pose, at: t)
                frames.append([
                    "phase": shot.keyframe.phase ?? "",
                    "heads": f.heads.mapValues { $0.map(r) },
                    "props": props.map { [$0.shape.rawValue, $0.finish.rawValue, $0.center.map(r), $0.size.map(r)] as [Any] },
                ])
            }
            let entry: [String: Any] = ["id": ex.id, "name": ex.name, "family": ex.familyID ?? "", "subtype": g.subtypeID ?? "",
                                        "equipment": g.equipment ?? "", "staging": staging, "kinds": plan.kinds.map(\.rawValue),
                                        "lift": r(plan.lift), "frames": frames]
            let data = try JSONSerialization.data(withJSONObject: entry, options: [.sortedKeys])
            lines.append(String(decoding: data, as: UTF8.self))
        }
        try lines.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
    }
}
