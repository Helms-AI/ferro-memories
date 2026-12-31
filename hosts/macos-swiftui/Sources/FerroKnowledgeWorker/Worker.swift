import Foundation
import FerroScopedKnowledge

@main
struct Worker {
    static func main() {
        do {
            guard CommandLine.arguments.count == 1 else { throw ReadFailure.invalid }
            let input = FileHandle.standardInput
            var frame = Data()
            while let chunk = try input.read(upToCount: KnowledgeWorker.limit + 1 - frame.count), !chunk.isEmpty {
                frame.append(chunk)
                guard frame.count <= KnowledgeWorker.limit else { throw ReadFailure.invalid }
            }
            let reply = KnowledgeWorker.installed.run(frame)
            guard reply.status == 0 else { exit(reply.status) }
            try FileHandle.standardOutput.write(contentsOf: reply.output)
        } catch {
            // Malformed or unsupported invocations disclose no request material.
            exit(64)
        }
    }
}
