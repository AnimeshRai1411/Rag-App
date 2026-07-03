import Foundation

// MARK: - ChatSource
struct ChatSource: Identifiable {
    let id         = UUID()
    let pdfName:    String
    let chunkText:  String
    let pageNumber: Int
}

class RAGService {
    static let shared = RAGService()
    private init() {}

    var selectedPDFs: [String] = []

    // MARK: - Casual message detection
    private func isCasualMessage(_ text: String) -> Bool {
        let lower = text.lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: .punctuationCharacters)
        let exactMatches = [
            "hi","hello","hey","hii","hiii","thanks","thank you","thank you so much",
            "thanks a lot","ok","okay","k","bye","goodbye","see you","good morning",
            "good night","good afternoon","good evening","how are you","how r u",
            "what's up","wassup","nice","great","cool","awesome","sure",
            "yes","no","nope","yep","yeah","who are you","what are you"
        ]
        if exactMatches.contains(lower) { return true }
        let words = lower.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
        let casualStarters = ["hi","hey","hello","thanks","thank","bye","ok","okay",
                              "cool","great","nice","awesome"]
        if words.count <= 6 && casualStarters.contains(where: { lower.hasPrefix($0) }) {
            return true
        }
        return false
    }

    private func dynamicChunkSize(wordCount: Int) -> (size: Int, overlap: Int) {
        switch wordCount {
        case 0..<1000:      return (30, 5)
        case 1000..<5000:   return (50, 10)
        case 5000..<15000:  return (100, 20)
        case 15000..<50000: return (150, 30)
        default:            return (200, 40)
        }
    }

    // MARK: - LaTeX to Unicode
    private static func convertLatexToReadable(_ text: String) -> String {
        var result = text
        result = result.replacingOccurrences(of: "\\$\\$([^$]+)\\$\\$", with: "$1", options: .regularExpression)
        result = result.replacingOccurrences(of: "\\$([^$]+)\\$", with: "$1", options: .regularExpression)
        result = result.replacingOccurrences(of: "$", with: "")
        result = result.replacingOccurrences(of: "\\\\frac\\{([^}]+)\\}\\{([^}]+)\\}", with: "($1)/($2)", options: .regularExpression)
        result = result.replacingOccurrences(of: "\\\\sqrt\\{([^}]+)\\}", with: "√($1)", options: .regularExpression)
        result = result.replacingOccurrences(of: "\\\\sqrt", with: "√")
        let replacements: [(String, String)] = [
            ("\\\\sigma","σ"),("\\\\Sigma","Σ"),("\\\\tau","τ"),("\\\\epsilon","ε"),
            ("\\\\varepsilon","ε"),("\\\\delta","δ"),("\\\\Delta","Δ"),("\\\\theta","θ"),
            ("\\\\Theta","Θ"),("\\\\pi","π"),("\\\\Pi","Π"),("\\\\mu","μ"),
            ("\\\\alpha","α"),("\\\\beta","β"),("\\\\gamma","γ"),("\\\\Gamma","Γ"),
            ("\\\\omega","ω"),("\\\\Omega","Ω"),("\\\\lambda","λ"),("\\\\Lambda","Λ"),
            ("\\\\rho","ρ"),("\\\\eta","η"),("\\\\nu","ν"),("\\\\phi","φ"),
            ("\\\\Phi","Φ"),("\\\\psi","ψ"),("\\\\chi","χ"),("\\\\zeta","ζ"),
            ("\\\\kappa","κ"),("\\\\xi","ξ"),("\\\\times","×"),("\\\\cdot","·"),
            ("\\\\div","÷"),("\\\\pm","±"),("\\\\mp","∓"),("\\\\leq","≤"),
            ("\\\\geq","≥"),("\\\\neq","≠"),("\\\\approx","≈"),("\\\\infty","∞"),
            ("\\\\sum","Σ"),("\\\\int","∫"),("\\\\partial","∂"),("\\\\nabla","∇"),
            ("\\\\therefore","∴"),("\\\\because","∵"),("\\\\equiv","≡"),("\\\\propto","∝")
        ]
        for (latex, unicode) in replacements {
            result = result.replacingOccurrences(of: latex, with: unicode)
        }
        result = result.replacingOccurrences(of: "\\^\\{2\\}", with: "²", options: .regularExpression)
        result = result.replacingOccurrences(of: "\\^\\{3\\}", with: "³", options: .regularExpression)
        result = result.replacingOccurrences(of: "\\^\\{n\\}", with: "ⁿ", options: .regularExpression)
        result = result.replacingOccurrences(of: "\\^\\{T\\}", with: "ᵀ", options: .regularExpression)
        result = result.replacingOccurrences(of: "\\^2", with: "²")
        result = result.replacingOccurrences(of: "\\^3", with: "³")
        result = result.replacingOccurrences(of: "\\^n", with: "ⁿ")
        result = result.replacingOccurrences(of: "_\\{([^}]+)\\}", with: "_$1", options: .regularExpression)
        result = result.replacingOccurrences(of: "\\{", with: "")
        result = result.replacingOccurrences(of: "\\}", with: "")
        result = result.replacingOccurrences(of: "\\\\([a-zA-Z]+)", with: "$1", options: .regularExpression)
        result = result.replacingOccurrences(of: "\\\\", with: "")
        return result
    }

    // MARK: - Clean response
    // Skips list/bullet stripping if the answer contains table-structured content
    func cleanResponse(_ text: String) -> String {
        var result = text
        result = Self.convertLatexToReadable(result)

        // Keep structure (bold, headings, lists) so the UI can render it nicely.
        // Only strip code fences / inline-code markers and normalize bullet glyphs.
        result = result.replacingOccurrences(of: "```[a-zA-Z]*", with: "", options: .regularExpression)
        result = result.replacingOccurrences(of: "`([^`]+)`", with: "$1", options: .regularExpression)
        result = result.replacingOccurrences(of: "(?m)^[ \\t]*[•‣◦▸▪▫]\\s+", with: "- ", options: .regularExpression)
        result = result.replacingOccurrences(of: "\\n{3,}", with: "\n\n", options: .regularExpression)

        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Helpers
    private func wantsDetailedAnswer(_ question: String) -> Bool {
        let lower = question.lowercased()
        let triggers = ["explain","describe","elaborate","detail","list all","summarize",
                        "summary","overview","compare","difference","how does","how do",
                        "what are","what is","tell me about","walk me through","steps",
                        "process","types of","kinds of","advantages","disadvantages",
                        "pros","cons","give me","examples","full","complete","everything about"]
        return triggers.contains { lower.contains($0) }
    }

    // MARK: - Detect if retrieved chunks contain tabular data
    private func chunksContainTable(_ chunks: [FAISSService.SearchResult]) -> Bool {
        return chunks.contains { chunk in
            PDFProcessor.shared.looksLikeTable(chunk.text) ||
            chunk.text.contains(" | ") ||
            chunk.text.contains("\t")
        }
    }

    private func buildHistoryBlock(from history: [(String, String)], maxTurns: Int = 3) -> String {
        guard !history.isEmpty else { return "" }
        let lines = history.suffix(maxTurns * 2).map { role, text -> String in
            let truncated = text.count > 200 ? String(text.prefix(200)) + "..." : text
            return "\(role): \(truncated)"
        }
        return lines.joined(separator: "\n")
    }

    // MARK: - Ingestion (Mac)
    func ingestPDF(named pdfPath: String,
                   cleanName: String? = nil,
                   completion: @escaping (Bool, String) -> Void) {
        if !FAISSService.shared.isEmpty() {
            completion(true, "Knowledge base ready with \(FAISSService.shared.count()) chunks")
            return
        }
        DispatchQueue.global(qos: .userInitiated).async {
            let sourceName = cleanName ?? PDFProcessor.cleanPDFName(pdfPath)
            guard let pages = PDFProcessor.shared.extractPagesWithNumbers(from: pdfPath) else {
                DispatchQueue.main.async { completion(false, "Failed to extract text from PDF") }
                return
            }
            let totalWords = pages.map {
                $0.text.components(separatedBy: .whitespacesAndNewlines).count
            }.reduce(0, +)
            let (chunkSize, overlap) = self.dynamicChunkSize(wordCount: totalWords)
            let chunks = PDFProcessor.shared.chunkPages(pages, chunkSize: chunkSize, overlap: overlap)
            var ingested = 0
            for (i, chunk) in chunks.enumerated() {
                if let embedding = EmbeddingService.shared.embed(text: "search_document: \(chunk.text)") {
                    FAISSService.shared.addChunk(text: chunk.text, source: sourceName,
                                                embedding: embedding, pageNumber: chunk.page)
                    ingested += 1
                    if i % 50 == 0 {
                        print("[RAG] Embedded \(i+1)/\(chunks.count) — page \(chunk.page)")
                    }
                }
            }
            FAISSService.shared.save()
            DispatchQueue.main.async {
                completion(true, "Ingested \(ingested) chunks from \(sourceName).")
            }
        }
    }

    // MARK: - Load all PDFs from manifest
    func loadAllPDFsFromManifest(completion: @escaping (Bool, String) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
                .appendingPathComponent("faiss_outputs/manifest.json")
            guard let data = try? Data(contentsOf: url),
                  let allPDFs = try? JSONDecoder().decode([String].self, from: data),
                  !allPDFs.isEmpty
            else {
                DispatchQueue.main.async {
                    completion(false, "No PDFs found. Transfer faiss_outputs to Documents.")
                }
                return
            }
            FAISSService.shared.loadIndexes(for: allPDFs)
            DispatchQueue.main.async {
                completion(true, "Loaded \(allPDFs.count) PDF(s) — \(FAISSService.shared.count()) chunks")
            }
        }
    }

    // MARK: - Load selected PDFs
    func loadSelectedPDFs(_ pdfs: [String], completion: @escaping (Bool, String) -> Void) {
        selectedPDFs = pdfs
        DispatchQueue.global(qos: .userInitiated).async {
            FAISSService.shared.loadIndexes(for: pdfs)
            let total = FAISSService.shared.count()
            DispatchQueue.main.async {
                completion(total > 0, total > 0
                    ? "Loaded \(pdfs.count) PDF(s) — \(total) chunks"
                    : "Failed to load PDFs — 0 chunks.")
            }
        }
    }

    // MARK: - Query
    func query(question: String,
               history: [(String, String)] = [],
               completion: @escaping (String, [ChatSource]) -> Void) {

        DispatchQueue.global(qos: .userInitiated).async {

            if self.isCasualMessage(question) {
                let casualPrompt = """
                You are a warm, friendly AI assistant.
                The user said: "\(question)".
                Reply naturally in 1-3 sentences.
                Use **word** to bold key terms if helpful.
                No bullet points, no roman numerals, no LaTeX, no dollar signs.
                """
                LlamaService.shared.generateResponse(prompt: casualPrompt) { answer in
                    DispatchQueue.main.async { completion(self.cleanResponse(answer), []) }
                }
                return
            }

            if FAISSService.shared.isEmpty() {
                // No PDFs loaded — behave like a general-purpose chatbot.
                let chatPrompt = """
                You are a helpful, friendly AI assistant. Answer the user's question clearly,
                accurately, and conversationally. Be thorough where it helps.
                Use **word** to bold important terms.
                No bullet points, no roman numerals, no LaTeX, no dollar signs.

                Question: \(question)
                Answer:
                """
                LlamaService.shared.generateResponse(prompt: chatPrompt) { answer in
                    DispatchQueue.main.async { completion(self.cleanResponse(answer), []) }
                }
                return
            }

            guard let questionEmbedding = EmbeddingService.shared.embed(
                text: "search_query: \(question)"
            ) else {
                DispatchQueue.main.async { completion("Error: Failed to embed question.", []) }
                return
            }

            let rawChunks = FAISSService.shared.search(queryEmbedding: questionEmbedding, topK: 10)
            print("[RAG] Raw chunks: \(rawChunks.count) | scores: \(rawChunks.map { String(format: "%.3f", $0.score) })")

            guard !rawChunks.isEmpty else {
                DispatchQueue.main.async {
                    completion("No relevant information found in selected PDFs.", [])
                }
                return
            }

            // Deduplicate by first 60 chars
            var seen = Set<String>()
            let deduped = rawChunks.filter { chunk in
                let key = String(chunk.text.prefix(60))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if seen.contains(key) { return false }
                seen.insert(key)
                return true
            }

            let contextChunks = Array(deduped.prefix(6))

            let bestChunk = deduped.first!
            let sources: [ChatSource] = bestChunk.source.isEmpty ? [] : [
                ChatSource(pdfName:    bestChunk.source,
                           chunkText:  bestChunk.text,
                           pageNumber: bestChunk.page)
            ]

            print("[RAG] Best source: '\(bestChunk.source)' page \(bestChunk.page) score \(String(format: "%.3f", bestChunk.score))")

            // --- TABLE-AWARE CONTEXT FORMATTING ---
            let hasTableData = self.chunksContainTable(contextChunks)

            let context = contextChunks.map { chunk -> String in
                let tag = PDFProcessor.shared.looksLikeTable(chunk.text) ? "[TABLE]" : "[TEXT]"
                return "\(tag) [\(chunk.source) — page \(chunk.page)]\n\(chunk.text)"
            }.joined(separator: "\n\n---\n\n")

            let historyBlock = self.buildHistoryBlock(from: history)
            let isDetail     = self.wantsDetailedAnswer(question)
            let lengthHint   = isDetail
                ? "Give a complete but focused answer covering the key points. Do not repeat yourself or pad with filler."
                : "Answer directly in one or two short paragraphs. Do not add filler."

            // Inject table reading instruction when relevant
            let tableInstruction = hasTableData ? """

            IMPORTANT: Some context below is marked [TABLE]. Each line in a [TABLE] block is one row.
            Values separated by " | " are columns in that row.
            Read each row carefully. Match column headers to values precisely before answering.
            Do not guess or interpolate values not present in the table rows.
            """ : ""

            let formatRules = """
            Rules:
            - Answer using ONLY the document context. Do not invent facts.
            - Be accurate and specific: use the exact values, names, and terms from the context.
            - When asked for names, emails, phone numbers, titles, roles, or dates, copy them
              CHARACTER-FOR-CHARACTER exactly as written in the context. Never paraphrase,
              autocomplete, correct, or invent them. Do not change "sponsorship" to "sponsoring".
            - If a requested detail (a name, an email, etc.) is not present in the context,
              say plainly that it is not mentioned in the document. Do NOT guess it.
            - Do not repeat sentences or add generic filler.

            Formatting:
            - Use **bold** for key terms.
            - For steps or multiple items, use a numbered list (1. 2. 3.) or "- " bullets.
            - Separate distinct points with a blank line.
            - Math in plain Unicode: σ, τ, π, ε, √, ×, ÷, ±, ≤, ≥. No LaTeX.
            - \(lengthHint)
            """

            let ragPrompt: String
            if historyBlock.isEmpty {
                ragPrompt = """
                You are a knowledgeable assistant. Answer using only the document context below.
                \(tableInstruction)

                \(formatRules)

                Document context:
                \(context)

                Question: \(question)
                Answer:
                """
            } else {
                ragPrompt = """
                You are a knowledgeable assistant. Answer using only the document context below.
                Consider the conversation history for follow-up questions.
                \(tableInstruction)

                \(formatRules)

                Conversation so far:
                \(historyBlock)

                Document context:
                \(context)

                Question: \(question)
                Answer:
                """
            }

            LlamaService.shared.generateResponse(prompt: ragPrompt) { answer in
                DispatchQueue.main.async {
                    completion(self.cleanResponse(answer), sources)
                }
            }
        }
    }
}
