import Foundation
import NaturalLanguage
import Synchronization

/// Turns text into a unit-length vector. On-device; nothing leaves the Mac.
public protocol TextEmbedder: Sendable {
    /// Changes when the model changes, so stored vectors can be rebuilt.
    var modelID: String { get }
    var dimension: Int { get }
    func embed(_ text: String) throws -> [Float]
}

public enum EmbeddingError: Error, LocalizedError {
    case modelUnavailable
    case assetsUnavailable
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case .modelUnavailable: "This Mac has no on-device English embedding model."
        case .assetsUnavailable: "The on-device embedding model hasn't downloaded yet. Connect to the internet and try again."
        case .failed(let message): "Embedding failed: \(message)"
        }
    }
}

/// Apple's on-device contextual embedding (NaturalLanguage), mean-pooled over tokens and
/// L2-normalised so cosine similarity is a dot product.
public final class ContextualTextEmbedder: TextEmbedder, @unchecked Sendable {
    public let modelID: String
    public let dimension: Int
    private let embedding: NLContextualEmbedding
    private let lock = Mutex(())
    /// The model reads at most 256 tokens; longer text is cut to roughly that many characters.
    private let maxCharacters = 1200

    public init() throws {
        guard let embedding = NLContextualEmbedding(language: .english) else { throw EmbeddingError.modelUnavailable }
        self.embedding = embedding
        modelID = "nl-contextual-\(embedding.modelIdentifier)-r\(embedding.revision)"
        dimension = embedding.dimension
    }

    /// Downloads the model assets if needed, then loads the model. Call once before embedding.
    public func prepare() async throws {
        if !embedding.hasAvailableAssets {
            let result = try await embedding.requestAssets()
            guard result == .available else { throw EmbeddingError.assetsUnavailable }
        }
        try lock.withLock { _ in try embedding.load() }
    }

    public func embed(_ text: String) throws -> [Float] {
        let input = String(text.prefix(maxCharacters))
        return try lock.withLock { _ in
            let result: NLContextualEmbeddingResult
            do {
                result = try embedding.embeddingResult(for: input, language: .english)
            } catch {
                throw EmbeddingError.failed(error.localizedDescription)
            }
            var sum = [Double](repeating: 0, count: dimension)
            var count = 0
            result.enumerateTokenVectors(in: result.string.startIndex..<result.string.endIndex) { vector, _ in
                for i in 0..<min(vector.count, sum.count) { sum[i] += vector[i] }
                count += 1
                return true
            }
            guard count > 0 else { throw EmbeddingError.failed("no tokens") }
            return VectorMath.normalized(sum.map { Float($0 / Double(count)) })
        }
    }
}

public enum VectorMath {
    public static func normalized(_ v: [Float]) -> [Float] {
        let norm = v.reduce(0) { $0 + $1 * $1 }.squareRoot()
        return norm > 0 ? v.map { $0 / norm } : v
    }

    /// Subtracts `mean` and re-normalises.
    public static func centered(_ v: [Float], on mean: [Float]) -> [Float] {
        normalized(zip(v, mean).map { $0 - $1 })
    }

    /// Dot product; equals cosine similarity for unit vectors.
    public static func dot(_ a: [Float], _ b: [Float]) -> Float {
        var sum: Float = 0
        for i in 0..<min(a.count, b.count) { sum += a[i] * b[i] }
        return sum
    }

    public static func data(_ v: [Float]) -> Data {
        v.withUnsafeBufferPointer { Data(buffer: $0) }
    }

    public static func vector(_ data: Data) -> [Float] {
        data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
    }
}
