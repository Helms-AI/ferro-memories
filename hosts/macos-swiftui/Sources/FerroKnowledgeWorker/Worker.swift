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
            let reply = try KnowledgeWorker.reply(to: frame)
            try FileHandle.standardOutput.write(contentsOf: reply)
        } catch {
            // Malformed or unsupported invocations disclose no request material.
            exit(64)
        }
    }
}
