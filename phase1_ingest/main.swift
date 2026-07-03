import Foundation

print("[Phase1] Starting multi-PDF ingestion...")

let pdfFolder    = "/Users/animeshrai/Desktop/AARUUSH"
let outputFolder = "/Users/animeshrai/Desktop/faiss_outputs"

// Create output folder if needed
try? FileManager.default.createDirectory(
    atPath: outputFolder,
    withIntermediateDirectories: true
)

// Get all PDFs in folder
let fileManager = FileManager.default
guard let files = try? fileManager.contentsOfDirectory(atPath: pdfFolder) else {
    print("[Phase1] Failed to read pdfs folder")
    exit(1)
}

let pdfFiles = files.filter { $0.hasSuffix(".pdf") }
print("[Phase1] Found \(pdfFiles.count) PDFs: \(pdfFiles)")

guard !pdfFiles.isEmpty else {
    print("[Phase1] No PDFs found in \(pdfFolder)")
    exit(1)
}

// Load embedding model
// NOTE: set this to wherever nomic-embed.gguf lives on THIS machine.
// (Was previously hardcoded to another user's home directory.)
let modelPath = "/Users/animeshrai/Documents/mac_os/ios_app/nomic-embed.gguf"
EmbeddingService.shared.loadModelFromPath(modelPath) { success, error in
    guard success else {
        print("[Phase1] Failed to load embedding model: \(error ?? "unknown")")
        exit(1)
    }

    print("[Phase1] Embedding model loaded successfully")

    func processNext(index: Int) {
        guard index < pdfFiles.count else {
            // ── All PDFs processed ────────────────────────────────────────
            // Write manifest with clean names (no .pdf extension, no path)
            let manifest = pdfFiles.map { $0.replacingOccurrences(of: ".pdf", with: "") }.sorted()
            let manifestURL = URL(fileURLWithPath: "\(outputFolder)/manifest.json")
            let manifestData = try? JSONEncoder().encode(manifest)
            try? manifestData?.write(to: manifestURL)
            print("[Phase1] ✅ All done! Processed \(pdfFiles.count) PDFs")
            print("[Phase1] Manifest: \(manifest)")
            print("[Phase1] Manifest written to \(outputFolder)/manifest.json")
            exit(0)
        }

        let pdfFile  = pdfFiles[index]
        let pdfName  = pdfFile.replacingOccurrences(of: ".pdf", with: "")  // clean name
        let pdfPath  = "\(pdfFolder)/\(pdfFile)"                            // full path for reading
        let pdfOutput = "\(outputFolder)/\(pdfName)"                        // output folder

        // Skip if already processed
        if fileManager.fileExists(atPath: "\(pdfOutput)/faiss_index.bin") {
            print("[Phase1] Skipping '\(pdfName)' — already processed")
            processNext(index: index + 1)
            return
        }

        print("[Phase1] Processing: '\(pdfName)'")

        // Reset FAISS for this PDF
        FAISSService.shared.clearAll()

        // ── KEY FIX: pass both the full path (for reading) and clean name (for saving) ──
        RAGService.shared.ingestPDF(named: pdfPath, cleanName: pdfName) { success, message in
            if success {
                // Save index to PDF-specific folder
                FAISSService.shared.saveToPath(pdfOutput)
                print("[Phase1] ✅ Done: '\(pdfName)' → \(pdfOutput)")
            } else {
                print("[Phase1] ❌ Failed: '\(pdfName)' — \(message)")
            }
            processNext(index: index + 1)
        }
    }

    processNext(index: 0)
}

RunLoop.main.run()
