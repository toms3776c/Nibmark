import CoreGraphics
import Vision

/// Reads Japanese and English text in an image, entirely on this Mac.
public enum TextRecognizer {
    /// Returns an empty string when the image holds no readable text. This takes
    /// a while, so call it off the main thread.
    public static func recognize(in image: CGImage) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        // Japanese has to come first; its model also reads English.
        request.recognitionLanguages = ["ja-JP", "en-US"]
        request.usesLanguageCorrection = true
        try VNImageRequestHandler(cgImage: image).perform([request])

        let fragments = (request.results ?? []).compactMap { observation -> TextFragment? in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            let box = VNImageRectForNormalizedRect(observation.boundingBox, image.width, image.height)
            return TextFragment(text: candidate.string, box: box)
        }
        return TextLayout.string(from: fragments)
    }
}
