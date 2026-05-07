import Foundation

class FAISSService {
    static let shared = FAISSService()

    // Multi-PDF indexes (iOS)
    private var indexes:  [String: OpaquePointer?] = [:]
    private var chunkMap: [String: [String]] = [:]
    private var sourceMap:[String: [String]] = [:]
    private var pageMap:  [String: [Int]] = [:]      // ← page numbers per chunk

    // Single index (Mac ingestion)
    private var activeIndex:   OpaquePointer?
    private var activeChunks:  [String] = []
    private var activeSources: [String] = []
    private var activePages:   [Int] = []             // ← page numbers

    private let dimensions: Int32 = 768

    private init() {
        activeIndex = OpaquePointer(bitPattern: Int(bitPattern: faiss_index_create(dimensions)))
        print("[FAISS] Initialized")
    }

    // MARK: - Add chunk (Mac ingestion)
    // source should be the clean PDF name (no path, no extension)
    // pageNumber is 1-based
    func addChunk(text: String, source: String, embedding: [Float], pageNumber: Int = 0) {
        // Always clean the source name so iOS never sees a Mac path
        let cleanSource = PDFProcessor.cleanPDFName(source)
        var embeddingCopy = embedding
        faiss_index_add(activeIndex, &embeddingCopy, dimensions)
        activeChunks.append(text)
        activeSources.append(cleanSource)
        activePages.append(pageNumber)
    }

    // MARK: - Empty / Count
    func isEmpty() -> Bool {
        #if targetEnvironment(macCatalyst) || os(macOS)
        return faiss_index_count(activeIndex) == 0 && indexes.isEmpty
        #else
        return indexes.isEmpty
        #endif
    }

    func count() -> Int {
        #if targetEnvironment(macCatalyst) || os(macOS)
        let activeCount = Int(faiss_index_count(activeIndex))
        return activeCount + indexes.values.reduce(0) { $0 + Int(faiss_index_count($1)) }
        #else
        return indexes.values.reduce(0) { $0 + Int(faiss_index_count($1)) }
        #endif
    }

    func clearAll() {
        faiss_index_reset(activeIndex)
        activeChunks  = []
        activeSources = []
        activePages   = []
        indexes.removeAll()
        chunkMap.removeAll()
        sourceMap.removeAll()
        pageMap.removeAll()
        print("[FAISS] Cleared all data")
    }

    // MARK: - Save (Mac ingestion)
    private func writeData(to url: URL,
                           index: OpaquePointer?,
                           chunks: [String],
                           sources: [String],
                           pages: [Int]) {
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let indexPath = url.appendingPathComponent("faiss_index.bin").path
        faiss_index_save(index, indexPath)

        // Three parallel arrays stored as [String:[String]]
        let payload: [String: [String]] = [
            "chunks":  chunks,
            "sources": sources,
            "pages":   pages.map { String($0) }
        ]
        if let data = try? JSONEncoder().encode(payload) {
            try? data.write(to: url.appendingPathComponent("chunks.json"))
        }
        print("[FAISS] Saved \(chunks.count) chunks to \(url.lastPathComponent)")
    }

    func save() {
        writeData(to: getStorageURL(),
                  index: activeIndex,
                  chunks: activeChunks,
                  sources: activeSources,
                  pages: activePages)
    }

    func saveToPath(_ folderPath: String) {
        writeData(to: URL(fileURLWithPath: folderPath),
                  index: activeIndex,
                  chunks: activeChunks,
                  sources: activeSources,
                  pages: activePages)
    }

    // MARK: - Load single index (legacy)
    func load() -> Bool {
        let dir = getStorageURL()
        let indexPath = dir.appendingPathComponent("faiss_index.bin").path
        let chunksURL = dir.appendingPathComponent("chunks.json")
        guard FileManager.default.fileExists(atPath: indexPath),
              let data = try? Data(contentsOf: chunksURL),
              let decoded = try? JSONDecoder().decode([String: [String]].self, from: data)
        else {
            print("[FAISS] No saved index found"); return false
        }
        activeIndex   = OpaquePointer(bitPattern: Int(bitPattern: faiss_index_load(indexPath)))
        activeChunks  = decoded["chunks"]  ?? []
        activeSources = (decoded["sources"] ?? []).map { PDFProcessor.cleanPDFName($0) }
        activePages   = (decoded["pages"]   ?? []).compactMap { Int($0) }
        print("[FAISS] Loaded \(activeChunks.count) chunks")
        return true
    }

    // MARK: - Load multiple indexes (iOS)
    func loadIndexes(for pdfNames: [String]) {
        indexes.removeAll()
        chunkMap.removeAll()
        sourceMap.removeAll()
        pageMap.removeAll()

        for name in pdfNames {
            let folder    = getPDFOutputURL(for: name)
            let indexPath = folder.appendingPathComponent("faiss_index.bin").path
            let chunksURL = folder.appendingPathComponent("chunks.json")

            guard FileManager.default.fileExists(atPath: indexPath),
                  let data = try? Data(contentsOf: chunksURL),
                  let decoded = try? JSONDecoder().decode([String: [String]].self, from: data)
            else {
                print("[FAISS] Could not load index for: \(name) at \(folder.path)")
                continue
            }

            let cleanName   = PDFProcessor.cleanPDFName(name)
            indexes[cleanName]   = OpaquePointer(bitPattern: Int(bitPattern: faiss_index_load(indexPath)))
            chunkMap[cleanName]  = decoded["chunks"]  ?? []
            // Always clean sources when loading too
            sourceMap[cleanName] = (decoded["sources"] ?? []).map { PDFProcessor.cleanPDFName($0) }
            pageMap[cleanName]   = (decoded["pages"]   ?? []).compactMap { Int($0) }

            print("[FAISS] Loaded \(chunkMap[cleanName]?.count ?? 0) chunks for: \(cleanName)")
        }

        print("[FAISS] Total chunks loaded: \(count())")
    }

    // MARK: - Search result type
    struct SearchResult {
        let text:   String
        let source: String  // clean PDF name, no path, no extension
        let page:   Int     // 1-based page number
        let score:  Float
    }

    // MARK: - Search
    func search(queryEmbedding: [Float], topK: Int = 5) -> [SearchResult] {
        if !indexes.isEmpty {
            return searchAllIndexes(queryEmbedding: queryEmbedding, topK: topK)
        }
        return searchIndex(activeIndex,
                           chunks: activeChunks,
                           sources: activeSources,
                           pages: activePages,
                           queryEmbedding: queryEmbedding,
                           topK: topK)
    }

    private func searchAllIndexes(queryEmbedding: [Float], topK: Int) -> [SearchResult] {
        var all: [SearchResult] = []
        for (name, index) in indexes {
            let chunks  = chunkMap[name]  ?? []
            let sources = sourceMap[name] ?? []
            let pages   = pageMap[name]   ?? []
            let results = searchIndex(index,
                                      chunks: chunks,
                                      sources: sources,
                                      pages: pages,
                                      queryEmbedding: queryEmbedding,
                                      topK: topK)
            all.append(contentsOf: results)
        }
        return Array(all.sorted { $0.score > $1.score }.prefix(topK))
    }

    private func searchIndex(_ index: OpaquePointer?,
                             chunks: [String],
                             sources: [String],
                             pages: [Int],
                             queryEmbedding: [Float],
                             topK: Int) -> [SearchResult] {
        let total = Int(faiss_index_count(index))
        guard total > 0 else { return [] }
        let k = min(topK, total)
        var indices   = [Int](repeating: -1, count: k)
        var distances = [Float](repeating: 0, count: k)
        var queryCopy = queryEmbedding
        faiss_index_search(index, &queryCopy, dimensions, Int32(k), &indices, &distances)

        var results: [SearchResult] = []
        for i in 0..<k {
            let idx = indices[i]
            guard idx >= 0 && idx < chunks.count else { continue }
            let score   = 1.0 / (1.0 + distances[i])
            let page    = idx < pages.count   ? pages[idx]   : 0
            let source  = idx < sources.count ? sources[idx] : ""
            results.append(SearchResult(text: chunks[idx],
                                        source: PDFProcessor.cleanPDFName(source),
                                        page: page,
                                        score: score))
        }
        return results
    }

    // MARK: - Storage Paths
    private func getStorageURL() -> URL {
        #if targetEnvironment(macCatalyst) || os(macOS)
      return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
            .appendingPathComponent("Desktop/faiss_output")
        #else
        return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
            .appendingPathComponent("faiss_output")
        #endif
    }

    private func getPDFOutputURL(for pdfName: String) -> URL {
        let cleanName = PDFProcessor.cleanPDFName(pdfName)
        #if targetEnvironment(macCatalyst) || os(macOS)
      return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
            .appendingPathComponent("Desktop/faiss_outputs/\(cleanName)")
        #else
        return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
            .appendingPathComponent("faiss_outputs/\(cleanName)")
        #endif
    }
}
