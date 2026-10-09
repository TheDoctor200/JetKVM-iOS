import UIKit
@preconcurrency import Vision

/// Reads an IP or MAC address off a photo of a device label or a router's client list.
enum OCRService {
  static func recognizeDetails(in image: UIImage) async throws -> OCRDetails {
    guard let cgImage = image.cgImage else { throw OCRError.invalidImage }

    return try await withCheckedThrowingContinuation { continuation in
      let request = VNRecognizeTextRequest { request, error in
        if let error {
          continuation.resume(throwing: error)
          return
        }
        let text = (request.results as? [VNRecognizedTextObservation] ?? [])
          .compactMap { $0.topCandidates(1).first?.string }
          .joined(separator: "\n")
        continuation.resume(returning: LabelScanner.details(in: text))
      }
      // Addresses are not words, so language correction only gets in the way.
      request.recognitionLevel = .accurate
      request.usesLanguageCorrection = false
      request.recognitionLanguages = ["en-US"]
      DispatchQueue.global(qos: .userInitiated).async {
        do {
          try VNImageRequestHandler(cgImage: cgImage, options: [:]).perform([request])
        } catch {
          continuation.resume(throwing: error)
        }
      }
    }
  }
}

enum OCRError: LocalizedError {
  case invalidImage

  var errorDescription: String? {
    "The selected photo could not be processed."
  }
}
