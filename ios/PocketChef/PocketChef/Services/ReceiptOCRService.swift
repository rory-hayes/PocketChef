import Foundation
import UIKit
import Vision

enum ReceiptOCRServiceError: Error {
    case noTextFound
}

protocol ReceiptTextRecognizing {
    func recognizeLines(from cgImage: CGImage) async throws -> [String]
}

struct VisionReceiptTextRecognizer: ReceiptTextRecognizing {
    func recognizeLines(from cgImage: CGImage) async throws -> [String] {
        try await withCheckedThrowingContinuation { continuation in
            let request = VNRecognizeTextRequest { request, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }

                let observations = request.results as? [VNRecognizedTextObservation] ?? []
                let lines = observations.compactMap { observation in
                    observation.topCandidates(1).first?.string
                }
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }

                continuation.resume(returning: lines)
            }
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true

            let handler = VNImageRequestHandler(cgImage: cgImage)
            do {
                try handler.perform([request])
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }
}

final class ReceiptOCRService {
    private let recognizer: ReceiptTextRecognizing

    init(recognizer: ReceiptTextRecognizing = VisionReceiptTextRecognizer()) {
        self.recognizer = recognizer
    }

    func extractLines(from image: UIImage) async throws -> [String] {
        guard let cgImage = image.cgImage else {
            throw ReceiptOCRServiceError.noTextFound
        }

        let lines = try await recognizer.recognizeLines(from: cgImage)
        if lines.isEmpty {
            throw ReceiptOCRServiceError.noTextFound
        }
        return lines
    }
}
