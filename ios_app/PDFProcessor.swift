import Foundation
import PDFKit

class PDFProcessor {
    static let shared = PDFProcessor()
    private init() {}

    // MARK: - Extract text (legacy, no page tracking)
    func extractText(from pdfName: String) -> String? {
        guard let url = resolveURL(for: pdfName) else { return nil }
        guard let pdf = PDFDocument(url: url) else {
            print("[PDFProcessor] Failed to load PDF: \(pdfName)")
            return nil
        }
        var fullText = ""
        for i in 0..<pdf.pageCount {
            if let page = pdf.page(at: i), let pageText = page.string {
                fullText += pageText + "\n"
            }
        }
        print("[PDFProcessor] Extracted \(fullText.count) chars from \(pdfName)")
        return fullText.isEmpty ? nil : fullText
    }

    // MARK: - Extract per-page text WITH page numbers
    func extractPagesWithNumbers(from pdfName: String) -> [(text: String, page: Int)]? {
        guard let url = resolveURL(for: pdfName) else { return nil }
        guard let pdf = PDFDocument(url: url) else {
            print("[PDFProcessor] Failed to load PDF: \(pdfName)")
            return nil
        }
        var pages: [(text: String, page: Int)] = []
        for i in 0..<pdf.pageCount {
            if let page = pdf.page(at: i),
               let pageText = page.string,
               !pageText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                pages.append((text: pageText, page: i + 1))
            }
        }
        print("[PDFProcessor] Extracted \(pages.count) pages from \(pdfName)")
        return pages.isEmpty ? nil : pages
    }

    // MARK: - Smart chunking: sentence-aware with table detection
    func chunkPages(_ pages: [(text: String, page: Int)],
                    chunkSize: Int = 100,
                    overlap: Int = 20) -> [(text: String, page: Int)] {
        var results: [(text: String, page: Int)] = []

        for (pageText, pageNumber) in pages {

            // --- TABLE PAGE: keep as one chunk, never split ---
            if looksLikeTable(pageText) {
                let cleaned = normalizeTableText(pageText)
                if !cleaned.isEmpty {
                    results.append((text: cleaned, page: pageNumber))
                }
                print("[PDFProcessor] Page \(pageNumber) treated as TABLE chunk")
                continue
            }

            // --- PROSE PAGE: split by sentences ---
            let sentences = splitIntoSentences(pageText)
            var currentSentences: [String] = []
            var currentWordCount = 0

            for sentence in sentences {
                let wordCount = sentence
                    .components(separatedBy: .whitespacesAndNewlines)
                    .filter { !$0.isEmpty }.count

                if currentWordCount + wordCount > chunkSize && !currentSentences.isEmpty {
                    let chunk = currentSentences
                        .joined(separator: " ")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !chunk.isEmpty {
                        results.append((text: chunk, page: pageNumber))
                    }
                    // Overlap: carry last few sentences into next chunk
                    let overlapSentences = sentencesForOverlap(currentSentences, targetWords: overlap)
                    currentSentences = overlapSentences
                    currentWordCount = overlapSentences
                        .flatMap { $0.components(separatedBy: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }.count
                }

                currentSentences.append(sentence)
                currentWordCount += wordCount
            }

            // Flush remaining sentences
            if !currentSentences.isEmpty {
                let chunk = currentSentences
                    .joined(separator: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !chunk.isEmpty {
                    results.append((text: chunk, page: pageNumber))
                }
            }
        }

        print("[PDFProcessor] Created \(results.count) smart chunks")
        return results
    }

    // MARK: - Table detection heuristics
    // Returns true if the page looks like it contains a data table
    func looksLikeTable(_ text: String) -> Bool {
        let lines = text
            .components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard lines.count >= 3 else { return false }

        let tableLineCount = lines.filter { line in
            // Has pipe characters
            let hasPipes = line.contains("|")
            // Has 3+ columns separated by wide spaces or tabs
            let hasMultipleGaps = line
                .components(separatedBy: "   ")
                .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.count >= 3
            // Has numeric values with engineering/scientific units
            let hasNumericColumns = line.range(
                of: #"\d+(\.\d+)?\s*(MPa|N\/mm|kN|mm|cm|kg|%|GPa|kPa|°C|rpm|kJ|MJ|W|kW|Hz|m\/s)"#,
                options: .regularExpression) != nil
            // Has tab-separated content
            let hasTabColumns = line.contains("\t") &&
                line.components(separatedBy: "\t").filter { !$0.isEmpty }.count >= 2

            return hasPipes || hasMultipleGaps || hasNumericColumns || hasTabColumns
        }.count

        // At least 3 lines must look like table rows
        return tableLineCount >= 3
    }

    // MARK: - Normalize table text to preserve row/column structure
    // Converts messy PDF-extracted table text into pipe-delimited rows
    private func normalizeTableText(_ text: String) -> String {
        let lines = text.components(separatedBy: "\n")
        var normalizedLines: [String] = []

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }

            // Already pipe-delimited
            if trimmed.contains("|") {
                let parts = trimmed
                    .components(separatedBy: "|")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
                if parts.count >= 2 {
                    normalizedLines.append(parts.joined(separator: " | "))
                    continue
                }
            }

            // Tab-separated
            if trimmed.contains("\t") {
                let parts = trimmed
                    .components(separatedBy: "\t")
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
                if parts.count >= 2 {
                    normalizedLines.append(parts.joined(separator: " | "))
                    continue
                }
            }

            // Wide-space separated (3+ spaces = column separator)
            let spaceParts = trimmed
                .components(separatedBy: "   ")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            if spaceParts.count >= 2 {
                normalizedLines.append(spaceParts.joined(separator: " | "))
            } else {
                normalizedLines.append(trimmed)
            }
        }

        return normalizedLines.joined(separator: "\n")
    }

    // MARK: - Split text into sentences using punctuation boundaries
    private func splitIntoSentences(_ text: String) -> [String] {
        // Normalize whitespace first
        let normalized = text
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !normalized.isEmpty else { return [] }

        // Use NSLinguisticTagger for sentence boundary detection
        var sentences: [String] = []
        let tagger = NSLinguisticTagger(tagSchemes: [.tokenType], options: 0)
        tagger.string = normalized

        let range = NSRange(normalized.startIndex..., in: normalized)
        var sentenceStart = normalized.startIndex

        // Find sentence boundaries using regex for . ! ? followed by space+capital
        let pattern = #"(?<=[.!?])\s+(?=[A-Z])"#
        if let regex = try? NSRegularExpression(pattern: pattern) {
            let matches = regex.matches(in: normalized, range: range)
            for match in matches {
                if let swiftRange = Range(match.range, in: normalized) {
                    let sentence = String(normalized[sentenceStart..<swiftRange.lowerBound])
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !sentence.isEmpty {
                        sentences.append(sentence)
                    }
                    sentenceStart = swiftRange.upperBound
                }
            }
        }

        // Append the last remaining piece
        let lastSentence = String(normalized[sentenceStart...])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !lastSentence.isEmpty {
            sentences.append(lastSentence)
        }

        // Fallback: if regex found nothing, return whole text as one chunk
        return sentences.isEmpty ? [normalized] : sentences
    }

    // MARK: - Pick trailing sentences for overlap
    private func sentencesForOverlap(_ sentences: [String], targetWords: Int) -> [String] {
        var result: [String] = []
        var wordCount = 0
        for sentence in sentences.reversed() {
            let count = sentence
                .components(separatedBy: .whitespacesAndNewlines)
                .filter { !$0.isEmpty }.count
            wordCount += count
            result.insert(sentence, at: 0)
            if wordCount >= targetWords { break }
        }
        return result
    }

    // MARK: - Legacy chunk (no page tracking, kept for compatibility)
    func chunkText(_ text: String, chunkSize: Int = 100, overlap: Int = 20) -> [String] {
        let words = text
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
        var chunks: [String] = []
        var start = 0
        while start < words.count {
            let end = min(start + chunkSize, words.count)
            let chunk = words[start..<end].joined(separator: " ")
            if !chunk.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                chunks.append(chunk)
            }
            start += chunkSize - overlap
        }
        print("[PDFProcessor] Created \(chunks.count) chunks (legacy)")
        return chunks
    }

    // MARK: - Clean PDF name
    static func cleanPDFName(_ rawName: String) -> String {
        let url = URL(fileURLWithPath: rawName)
        let lastComponent = url.lastPathComponent
        if lastComponent.lowercased().hasSuffix(".pdf") {
            return String(lastComponent.dropLast(4))
        }
        return lastComponent.isEmpty ? rawName : lastComponent
    }

    // MARK: - Resolve URL from name or full path
    func resolveURL(for pdfName: String) -> URL? {
        if FileManager.default.fileExists(atPath: pdfName) {
            return URL(fileURLWithPath: pdfName)
        }
        if let url = Bundle.main.url(forResource: pdfName, withExtension: "pdf") {
            return url
        }
        print("[PDFProcessor] PDF not found: \(pdfName)")
        return nil
    }
}
