import Foundation
import ImageIO
import Vision
import ClipCore

/// OCR sob demanda (Vision, nível `fast`). Nunca é chamado automaticamente: só pela ação do usuário no card.
public enum TextRecognizer {
    /// Imagem muito grande é reduzida para este lado maior antes do OCR (memória e tempo limitados).
    static let maxPixel = 4096

    public static func recognize(cgImage: CGImage) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .fast
        request.usesLanguageCorrection = false
        request.automaticallyDetectsLanguage = true
        try VNImageRequestHandler(cgImage: cgImage, options: [:]).perform([request])
        let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        return RecognizedText.normalize(lines: lines)
    }

    /// Lê direto do arquivo/dados com redução (nunca decodifica um 5K inteiro de uma vez).
    public static func recognize(data: Data) throws -> String {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil), let img = thumbnail(src) else { return "" }
        return try recognize(cgImage: img)
    }

    public static func recognize(url: URL) throws -> String {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), let img = thumbnail(src) else { return "" }
        return try recognize(cgImage: img)
    }

    private static func thumbnail(_ src: CGImageSource) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(src, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ] as CFDictionary)
    }
}
