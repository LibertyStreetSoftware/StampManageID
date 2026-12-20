import Foundation

@main struct BuildVisual {
    static func main() throws {
        let args = CommandLine.arguments
        let root = URL(fileURLWithPath: args[1])
        if args[2] == "--surcharges" {
            // Verify each measurement against the line fingerprint in the parent index.
            let input = try String(contentsOfFile: args[3], encoding: .utf8)
            var batch = Data()
            for line in input.split(separator: "\n") {
                let pair = line.split(separator: "\t", maxSplits: 1)
                let id = UInt32(pair[0])!
                let url = root.appendingPathComponent(String(pair[1]))
                try autoreleasepool {
                    let image = try Data(contentsOf: url)
                    guard let print = SurchargePrint.measure(image) else { return }
                    let lines = try StampFingerprint.catalogLines(image)
                    withUnsafeBytes(of: id.littleEndian) { batch.append(contentsOf: $0) }
                    withUnsafeBytes(of: lines) { batch.append(contentsOf: $0) }
                    batch.append(contentsOf: print.bytes)
                }
            }
            try batch.write(to: URL(fileURLWithPath: args[4]), options: .atomic)
            return
        }
        let center = try Data(contentsOf: URL(fileURLWithPath: args[2])).withUnsafeBytes {
            Array($0.bindMemory(to: Float.self))
        }
        let input = try String(contentsOfFile: args[3], encoding: .utf8)
        let lines = input.split(separator: "\n")
        let cpu = ProcessInfo.processInfo.activeProcessorCount
        print("Building", lines.count, "images on", cpu, "cores")
        let start = ProcessInfo.processInfo.systemUptime
        var batch = Data()
        var failures = [String]()
        for (i, line) in lines.enumerated() {
            let pair = line.split(separator: "\t", maxSplits: 1)
            let id = UInt32(pair[0])!
            let url = root.appendingPathComponent(String(pair[1]))
            autoreleasepool {
                do {
                    let image = try Data(contentsOf: url)
                    let vision = try StampFingerprint.vision(image, center: center)
                    let template = try StampFingerprint.catalogLines(image)
                    withUnsafeBytes(of: id.littleEndian) { batch.append(contentsOf: $0) }
                    withUnsafeBytes(of: vision) { batch.append(contentsOf: $0) }
                    withUnsafeBytes(of: template) { batch.append(contentsOf: $0) }
                    batch.append(contentsOf: EdgeCycles.signature(image))
                    batch.append(UInt8(StampInk.measure(image).map { $0.rawValue + 1 } ?? 0))
                } catch {
                    failures.append(String(line))
                    if failures.count < 3 { print(pair[1], error) }
                }
            }
            if i % 1000 == 999 || i == lines.count - 1 {
                print(i + 1, failures.count, Int(ProcessInfo.processInfo.systemUptime - start))
                fflush(stdout)
            }
        }
        try failures.joined(separator: "\n").write(toFile: args[4] + ".failed", atomically: true, encoding: .utf8)
        try batch.write(to: URL(fileURLWithPath: args[4]), options: .atomic)
    }
}
