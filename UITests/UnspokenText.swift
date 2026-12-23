import Vision
import XCTest

enum UnspokenText {
    /// Lines of text that can be read in a picture of the screen, between two heights, and that no element of the app has as its
    /// words: what the audit means by text that isn't represented, but by name. A line counts when most of its longer words are missing.
    static func lines(in app: XCUIApplication, below top: CGFloat, above bottom: CGFloat) -> [String] {
        guard let root = try? app.snapshot(), let picture = XCUIScreen.main.screenshot().image.cgImage else { return ["no picture to read"] }
        var spoken = ""
        func walk(_ e: any XCUIElementSnapshot) {
            spoken += " " + e.label + " " + ((e.value as? String) ?? "") + " " + e.title
            e.children.forEach(walk)
        }
        walk(root)
        spoken = spoken.lowercased()
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        do { try VNImageRequestHandler(cgImage: picture).perform([request]) } catch { return ["the picture could not be read"] }
        let height = root.frame.height
        return (request.results ?? []).compactMap { line in
            guard let best = line.topCandidates(1).first, best.confidence >= 0.5 else { return nil }
            let low = (1 - line.boundingBox.minY) * height, high = (1 - line.boundingBox.maxY) * height
            guard high > top, low < bottom else { return nil }
            let words = best.string.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count >= 4 }
            let missing = words.filter { !spoken.contains($0) }
            return missing.count * 2 > words.count ? best.string : nil
        }
    }
}
