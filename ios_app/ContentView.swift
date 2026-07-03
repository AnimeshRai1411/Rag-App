import SwiftUI
import SwiftData
import PDFKit

// MARK: - ChatBubble
struct ChatBubble: Identifiable {
    let id = UUID()
    let text: String
    let isUser: Bool
    var sources: [ChatSource] = []
}

// MARK: - PDFViewerItem
struct PDFViewerItem: Identifiable {
    let id = UUID()
    let pdfName: String
    let pageNumber: Int
}

// MARK: - PDFViewerSheet
struct PDFViewerSheet: View {
    let pdfName:    String
    let pageNumber: Int
    let isDarkMode: Bool
    @Environment(\.dismiss) private var dismiss

    var pdfURL: URL? {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let candidates = [
            docs.appendingPathComponent("pdfs/\(pdfName).pdf"),
            docs.appendingPathComponent("\(pdfName).pdf"),
            docs.appendingPathComponent("faiss_outputs/\(pdfName)/\(pdfName).pdf"),
            docs.appendingPathComponent("faiss_outputs/\(pdfName).pdf")
        ]
        for candidate in candidates {
            if FileManager.default.fileExists(atPath: candidate.path) {
                print("[PDFViewer] Found: \(candidate.path)")
                return candidate
            }
        }
        print("[PDFViewer] Not found: '\(pdfName)'")
        candidates.forEach { print("[PDFViewer] Tried: \($0.path)") }
        return nil
    }

    var body: some View {
        NavigationStack {
            ZStack {
                (isDarkMode
                    ? Color(red: 0.07, green: 0.07, blue: 0.18)
                    : Color(red: 0.95, green: 0.96, blue: 0.98))
                .ignoresSafeArea()

                if let url = pdfURL {
                    PDFPageView(url: url, pageNumber: pageNumber)
                } else {
                    VStack(spacing: 20) {
                        Image(systemName: "doc.fill")
                            .font(.system(size: 52))
                            .foregroundColor(.orange.opacity(0.8))
                        Text("PDF Not Found")
                            .font(.headline)
                            .foregroundColor(isDarkMode ? .white : .black)
                        Text("'\(pdfName).pdf' was not found on this device.")
                            .font(.subheadline).foregroundColor(.gray)
                            .multilineTextAlignment(.center).padding(.horizontal)
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Copy your PDF to one of these locations in the Files app:")
                                .font(.caption).foregroundColor(.gray)
                            Text("• On My iPad → [App] → pdfs/\(pdfName).pdf")
                                .font(.caption2).foregroundColor(.blue)
                            Text("• On My iPad → [App] → \(pdfName).pdf")
                                .font(.caption2).foregroundColor(.blue)
                        }
                        .padding()
                        .background(isDarkMode ? Color.white.opacity(0.06) : Color.black.opacity(0.04))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .padding(.horizontal)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .navigationTitle(pageNumber > 0 ? "\(pdfName)  —  Page \(pageNumber)" : pdfName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.fontWeight(.semibold)
                }
            }
        }
    }
}

// MARK: - PDFPageView
struct PDFPageView: UIViewRepresentable {
    let url:        URL
    let pageNumber: Int

    func makeUIView(context: Context) -> PDFView {
        let pdfView = PDFView()
        pdfView.autoScales       = true
        pdfView.displayMode      = .singlePageContinuous
        pdfView.displayDirection = .vertical
        pdfView.backgroundColor  = .clear

        guard let document = PDFDocument(url: url) else { return pdfView }
        pdfView.document = document

        let targetIndex = max(0, min(pageNumber - 1, document.pageCount - 1))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            if let page = document.page(at: targetIndex) {
                pdfView.go(to: page)
                print("[PDFPageView] Jumped to page \(self.pageNumber) (index \(targetIndex))")
            }
        }
        return pdfView
    }

    func updateUIView(_ uiView: PDFView, context: Context) {}
}

// MARK: - ContentView
struct ContentView: View {
    @Environment(\.modelContext) private var modelContext

    @State private var messages:        [ChatBubble] = []
    @State private var inputText:       String = ""
    @State private var isLoading:       Bool = false
    @State private var statusMessage:   String = "Loading models..."
    @State private var isReady:         Bool = false
    @State private var errorMessage:    String = ""
    @State private var showChatList:    Bool = false
    @State private var activeSession:   StoredSession? = nil
    @State private var availablePDFs:   [String] = []
    @State private var selectedPDFs:    Set<String> = []
    @State private var showPDFPicker:   Bool = false
    @State private var chunkCount:      Int = 0
    @State private var isDarkMode:      Bool = true
    @State private var pdfViewerItem:   PDFViewerItem? = nil

    var body: some View {
        ZStack {
            backgroundView
            mainChatView
            if showChatList { sidebarOverlay }
        }
        .animation(.easeInOut(duration: 0.3), value: showChatList)
        .animation(.easeInOut(duration: 0.3), value: isDarkMode)
        .onAppear {
            provisionBundledKnowledgeBase()
            loadManifest()
            Task { await initialize() }
        }
        .sheet(isPresented: $showPDFPicker) {
            PDFPickerSheet(
                available: availablePDFs,
                selected: $selectedPDFs,
                isDarkMode: isDarkMode,
                onConfirm: { applyPDFSelection() }
            )
        }
        .sheet(item: $pdfViewerItem) { item in
            PDFViewerSheet(
                pdfName:    item.pdfName,
                pageNumber: item.pageNumber,
                isDarkMode: isDarkMode
            )
        }
    }

    // MARK: - Background
    @ViewBuilder
    private var backgroundView: some View {
        if isDarkMode {
            LinearGradient(
                colors: [Color(red: 0.05, green: 0.05, blue: 0.15),
                         Color(red: 0.08, green: 0.08, blue: 0.20)],
                startPoint: .top, endPoint: .bottom
            ).ignoresSafeArea()
        } else {
            Color(red: 0.95, green: 0.96, blue: 0.98).ignoresSafeArea()
        }
    }

    // MARK: - Sidebar
    @ViewBuilder
    private var sidebarOverlay: some View {
        Color.black.opacity(0.5)
            .ignoresSafeArea()
            .onTapGesture { withAnimation { showChatList = false } }
        HStack {
            ChatListView(
                showChatList: $showChatList,
                isDarkMode: isDarkMode,
                currentSessionID: activeSession?.id,
                onNewChat: {
                    messages = []
                    activeSession = nil
                    showChatList = false
                },
                onSessionSelected: { session in
                    showChatList = false
                    loadSession(session)
                }
            )
            .frame(width: 310)
            .transition(.move(edge: .leading))
            Spacer()
        }
    }

    // MARK: - Theme
    var bgPrimary: Color     { isDarkMode ? Color(red: 0.08, green: 0.10, blue: 0.25) : .white }
    var textPrimary: Color   { isDarkMode ? .white : Color(red: 0.1, green: 0.1, blue: 0.2) }
    var textSecondary: Color { isDarkMode ? .gray  : Color(red: 0.45, green: 0.45, blue: 0.55) }
    var dividerColor: Color  { isDarkMode ? Color.white.opacity(0.08) : Color.black.opacity(0.08) }
    var messageBg: Color     { isDarkMode ? Color(red: 0.07, green: 0.07, blue: 0.18) : Color(red: 0.95, green: 0.96, blue: 0.98) }

    // MARK: - Layout
    var mainChatView: some View {
        VStack(spacing: 0) {
            headerBar
            pdfSelectorBar
            statusBars
            messageList
            inputBar
        }
    }

    // MARK: - Header
    private var headerBar: some View {
        HStack {
            Button(action: { withAnimation { showChatList = true } }) {
                Image(systemName: "sidebar.left")
                    .foregroundColor(textPrimary).font(.title3)
                    .frame(width: 36, height: 36)
                    .background(isDarkMode ? Color.white.opacity(0.1) : Color.black.opacity(0.06))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            Spacer()
            HStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(LinearGradient(
                            colors: [Color(red: 0.2, green: 0.4, blue: 0.9), Color.purple.opacity(0.8)],
                            startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 32, height: 32)
                    Image(systemName: "text.magnifyingglass")
                        .font(.system(size: 14, weight: .semibold)).foregroundColor(.white)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("RAG App").font(.headline).foregroundColor(textPrimary)
                    Text("Offline AI").font(.caption2).foregroundColor(.blue.opacity(0.8))
                }
            }
            Spacer()
            HStack(spacing: 8) {
                Button(action: { isDarkMode.toggle() }) {
                    Image(systemName: isDarkMode ? "sun.max.fill" : "moon.fill")
                        .foregroundColor(isDarkMode ? .yellow : .indigo)
                        .font(.system(size: 14))
                        .frame(width: 36, height: 36)
                        .background(isDarkMode ? Color.white.opacity(0.1) : Color.black.opacity(0.06))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                Button(action: startNewChat) {
                    Image(systemName: "square.and.pencil")
                        .foregroundColor(textPrimary).font(.title3)
                        .frame(width: 36, height: 36)
                        .background(isDarkMode ? Color.white.opacity(0.1) : Color.black.opacity(0.06))
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(bgPrimary)
        .overlay(Rectangle().frame(height: 0.5).foregroundColor(dividerColor), alignment: .bottom)
        .shadow(color: Color.black.opacity(isDarkMode ? 0.25 : 0.05), radius: 8, x: 0, y: 4)
    }

    // MARK: - PDF Selector
    private var pdfSelectorBar: some View {
        Button { showPDFPicker = true } label: {
            HStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(selectedPDFs.isEmpty ? Color.orange.opacity(0.2) : Color.green.opacity(0.2))
                        .frame(width: 28, height: 28)
                    Image(systemName: selectedPDFs.isEmpty ? "doc.badge.plus" : "doc.on.doc.fill")
                        .font(.caption)
                        .foregroundColor(selectedPDFs.isEmpty ? .orange : .green)
                }
                if selectedPDFs.isEmpty {
                    Text("Tap to select PDFs").font(.caption).foregroundColor(.orange)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(selectedPDFs.sorted(), id: \.self) { pdf in
                                Text(pdf).font(.caption2)
                                    .foregroundColor(isDarkMode ? .white : Color(red: 0.1, green: 0.1, blue: 0.3))
                                    .padding(.horizontal, 8).padding(.vertical, 3)
                                    .background(Color.blue.opacity(isDarkMode ? 0.3 : 0.12))
                                    .clipShape(Capsule())
                                    .overlay(Capsule().stroke(Color.blue.opacity(0.4), lineWidth: 1))
                            }
                        }
                    }
                }
                Spacer()
                Image(systemName: "chevron.down").font(.caption2).foregroundColor(textSecondary)
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(isDarkMode ? Color.white.opacity(0.05) : Color.black.opacity(0.03))
        }
    }

    // MARK: - Status Bars
    @ViewBuilder
    private var statusBars: some View {
        if !isReady && errorMessage.isEmpty {
            HStack(spacing: 8) {
                ProgressView().progressViewStyle(CircularProgressViewStyle(tint: .orange)).scaleEffect(0.7)
                Text(statusMessage).foregroundColor(.orange).font(.caption)
                Spacer()
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(Color.orange.opacity(0.12))
        }
        if !errorMessage.isEmpty {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundColor(.red).font(.caption)
                Text(errorMessage).foregroundColor(.red).font(.caption)
                Spacer()
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(Color.red.opacity(0.12))
        }
        if isReady {
            HStack(spacing: 8) {
                Circle().fill(Color.green).frame(width: 6, height: 6)
                Text("Ready  ·  \(chunkCount) chunks  ·  \(selectedPDFs.count) PDF\(selectedPDFs.count == 1 ? "" : "s") selected")
                    .foregroundColor(Color.green.opacity(0.9)).font(.caption)
                Spacer()
            }
            .padding(.horizontal, 14).padding(.vertical, 6)
            .background(Color.green.opacity(0.08))
        }
    }

    // MARK: - Message List
    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 16) {
                    if messages.isEmpty && isReady { emptyStateView }
                    ForEach(messages) { msg in
                        MessageBubble(
                            message: msg,
                            isDarkMode: isDarkMode,
                            onOpenPDF: { pdfName, pageNumber in
                                pdfViewerItem = PDFViewerItem(pdfName: pdfName, pageNumber: pageNumber)
                            }
                        ).id(msg.id)
                    }
                    if isLoading {
                        TypingIndicator(isDarkMode: isDarkMode).id("typing")
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 20)
            }
            .background(messageBg)
            .onChange(of: messages.count) { _, _ in
                if let last = messages.last {
                    withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
            .onChange(of: isLoading) { _, val in
                if val { withAnimation { proxy.scrollTo("typing", anchor: .bottom) } }
            }
        }
    }

    // MARK: - Input Bar
    private var inputTextField: some View {
        let placeholder = isReady ? "Ask anything..." : "Initializing..."
        let bgColor: Color = isDarkMode ? Color.white.opacity(0.08) : Color.black.opacity(0.05)
        let borderColor: Color = inputText.isEmpty
            ? (isDarkMode ? Color.white.opacity(0.1) : Color.black.opacity(0.1))
            : Color.blue.opacity(0.5)
        return TextField(placeholder, text: $inputText, axis: .vertical)
            .lineLimit(1...4)
            .padding(.horizontal, 14).padding(.vertical, 10)
            .foregroundColor(textPrimary)
            .background(bgColor)
            .clipShape(RoundedRectangle(cornerRadius: 22))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(borderColor, lineWidth: 1))
            .disabled(!isReady || isLoading)
    }

    private var sendButton: some View {
        let gradient: LinearGradient = canSend
            ? LinearGradient(colors: [Color(red: 0.20, green: 0.45, blue: 1.0), Color(red: 0.38, green: 0.30, blue: 0.96)],
                             startPoint: .topLeading, endPoint: .bottomTrailing)
            : LinearGradient(colors: [Color.gray.opacity(0.35), Color.gray.opacity(0.28)],
                             startPoint: .topLeading, endPoint: .bottomTrailing)
        return Button(action: sendMessage) {
            ZStack {
                Circle().fill(gradient).frame(width: 44, height: 44)
                Image(systemName: "arrow.up")
                    .foregroundColor(.white).font(.system(size: 17, weight: .bold))
            }
            .shadow(color: canSend ? Color.blue.opacity(0.45) : .clear, radius: 8, x: 0, y: 4)
        }
        .disabled(!canSend)
        .scaleEffect(canSend ? 1 : 0.94)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: canSend)
    }

    private var inputBar: some View {
        VStack(spacing: 6) {
            HStack(spacing: 10) {
                inputTextField
                sendButton
            }
            Text("AI responses are generated on-device and can make mistakes. Please double-check responses.")
                .font(.system(size: 11))
                .foregroundColor(textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 8)
        }
        .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 8)
        .background(bgPrimary)
        .overlay(Rectangle().frame(height: 0.5).foregroundColor(dividerColor), alignment: .top)
        .shadow(color: Color.black.opacity(isDarkMode ? 0.2 : 0.04), radius: 8, x: 0, y: -3)
    }

    // MARK: - Empty State
    var emptyStateView: some View {
        VStack(spacing: 20) {
            Spacer().frame(height: 40)
            ZStack {
                Circle()
                    .fill(LinearGradient(colors: [Color.blue.opacity(0.35), Color.purple.opacity(0.25)],
                                        startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 84, height: 84)
                    .shadow(color: Color.blue.opacity(0.3), radius: 16, x: 0, y: 6)
                Image(systemName: "text.magnifyingglass")
                    .font(.system(size: 36, weight: .medium)).foregroundColor(textPrimary.opacity(0.85))
            }
            VStack(spacing: 8) {
                Text(selectedPDFs.isEmpty ? "No PDFs Selected" : "Ready to Chat")
                    .font(.title3).fontWeight(.semibold).foregroundColor(textPrimary)
                Text(selectedPDFs.isEmpty
                     ? "Tap the bar above to select your PDFs"
                     : "Ask any question about your documents")
                    .font(.subheadline).foregroundColor(textSecondary).multilineTextAlignment(.center)
            }
            if !selectedPDFs.isEmpty {
                VStack(spacing: 10) {
                    Text("Try asking").font(.caption).foregroundColor(textSecondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    ForEach(["Summarize the key topics",
                             "What are the main concepts?",
                             "Explain the most important points"], id: \.self) { suggestion in
                        Button { inputText = suggestion } label: {
                            HStack {
                                Image(systemName: "sparkle").font(.caption).foregroundColor(.blue)
                                Text(suggestion).font(.caption).foregroundColor(textPrimary.opacity(0.8))
                                Spacer()
                                Image(systemName: "arrow.up.right").font(.caption2).foregroundColor(textSecondary)
                            }
                            .padding(.horizontal, 14).padding(.vertical, 10)
                            .background(isDarkMode ? Color.white.opacity(0.06) : Color.black.opacity(0.04))
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10)
                                .stroke(isDarkMode ? Color.white.opacity(0.1) : Color.black.opacity(0.08), lineWidth: 1))
                        }
                    }
                }
                .padding(.horizontal, 10)
            }
        }
        .frame(maxWidth: .infinity).padding()
    }

    // MARK: - Helpers
    private var canSend: Bool {
        isReady && !isLoading
            && !inputText.trimmingCharacters(in: .whitespaces).isEmpty
    }

    // Copies the FAISS knowledge base and source PDFs bundled with the app
    // into Documents on first launch, so the app has chunks (and PDF previews)
    // without any manual file transfer.
    private func provisionBundledKnowledgeBase() {
        // Bump this string whenever the bundled knowledge base / PDFs change,
        // so the app wipes the old copy in Documents and installs the new one.
        let bundledVersion = "2026-07-dme-1"
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let versionFile = docs.appendingPathComponent(".kb_version")
        let installed = (try? String(contentsOf: versionFile, encoding: .utf8)) ?? ""
        let force = installed != bundledVersion

        provisionBundledFolder("faiss_outputs", force: force)
        provisionBundledFolder("pdfs", force: force)

        if force {
            try? bundledVersion.write(to: versionFile, atomically: true, encoding: .utf8)
        }
    }

    private func provisionBundledFolder(_ name: String, force: Bool) {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let dest = docs.appendingPathComponent(name)
        if !force && FileManager.default.fileExists(atPath: dest.path) {
            print("[Bootstrap] \(name) already present in Documents")
            return
        }
        guard let bundled = Bundle.main.url(forResource: name, withExtension: nil) else {
            print("[Bootstrap] No bundled \(name) found")
            return
        }
        do {
            if FileManager.default.fileExists(atPath: dest.path) {
                try FileManager.default.removeItem(at: dest)
            }
            try FileManager.default.copyItem(at: bundled, to: dest)
            print("[Bootstrap] Provisioned \(name) into Documents (force=\(force))")
        } catch {
            print("[Bootstrap] Failed to provision \(name): \(error)")
        }
    }

    private func loadManifest() {
        let url = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
            .appendingPathComponent("faiss_outputs/manifest.json")
        guard let data = try? Data(contentsOf: url),
              let names = try? JSONDecoder().decode([String].self, from: data)
        else { print("[Manifest] Not found"); return }
        availablePDFs = names.sorted()
        print("[Manifest] Found PDFs: \(availablePDFs)")
    }

    private func applyPDFSelection() {
        guard !selectedPDFs.isEmpty else { return }
        RAGService.shared.loadSelectedPDFs(Array(selectedPDFs)) { success, message in
            DispatchQueue.main.async {
                print("[PDF Select] \(message)")
                if success { self.chunkCount = FAISSService.shared.count() }
                else { self.errorMessage = message }
            }
        }
    }

    // MARK: - Initialize
    func initialize() async {
        statusMessage = "Loading Qwen model..."
        let llamaOK = await withCheckedContinuation { continuation in
            LlamaService.shared.loadModel { success, error in
                if !success { DispatchQueue.main.async { self.errorMessage = error ?? "Failed to load Qwen" } }
                continuation.resume(returning: success)
            }
        }
        guard llamaOK else { return }

        statusMessage = "Loading embedding model..."
        let embedOK = await withCheckedContinuation { continuation in
            EmbeddingService.shared.loadModel { success, error in
                if !success { DispatchQueue.main.async { self.errorMessage = error ?? "Failed to load embedding" } }
                continuation.resume(returning: success)
            }
        }
        guard embedOK else { return }

        statusMessage = "Loading knowledge base..."
        await withCheckedContinuation { continuation in
            RAGService.shared.loadAllPDFsFromManifest { _, message in
                print("[Init] \(message)")
                DispatchQueue.main.async { self.chunkCount = FAISSService.shared.count() }
                continuation.resume()
            }
        }

        DispatchQueue.main.async {
            self.isReady = true
            self.statusMessage = "Ready"
        }
    }

    // MARK: - Chat Actions
    func startNewChat() {
        messages = []
        activeSession = nil
    }

    func loadSession(_ session: StoredSession) {
        messages = []
        activeSession = session
        let sorted = session.sortedMessages
        print("[Session] Loading \(sorted.count) messages for '\(session.title)'")
        // Restore messages including saved sources
        messages = sorted.map { msg in
            let chatSources = msg.sortedSources.map {
                ChatSource(pdfName: $0.pdfName, chunkText: $0.chunkText, pageNumber: $0.pageNumber)
            }
            return ChatBubble(text: msg.text, isUser: msg.isUser, sources: chatSources)
        }
        if !session.pdfs.isEmpty {
            selectedPDFs = Set(session.pdfs)
            RAGService.shared.loadSelectedPDFs(session.pdfs) { _, message in
                DispatchQueue.main.async {
                    self.chunkCount = FAISSService.shared.count()
                    print("[Session Restore] \(message)")
                }
            }
        }
    }

    // MARK: - Send Message
    func sendMessage() {
        let text = inputText.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }

        let session: StoredSession
        if let existing = activeSession {
            session = existing
        } else {
            let newSession = StoredSession(title: String(text.prefix(40)), pdfs: Array(selectedPDFs))
            modelContext.insert(newSession)
            activeSession = newSession
            session = newSession
            print("[Send] Created session '\(newSession.title)'")
        }

        // Save user message
        let userMessage = StoredMessage(text: text, isUser: true, session: session)
        modelContext.insert(userMessage)
        session.messages.append(userMessage)
        print("[Send] ✅ User message saved")

        inputText = ""
        isLoading = true
        messages.append(ChatBubble(text: text, isUser: true))

        let historySnapshot = messages.map { ($0.isUser ? "User" : "Assistant", $0.text) }

        RAGService.shared.query(question: text, history: historySnapshot) { response, sources in
            DispatchQueue.main.async {
                // Save AI message
                let aiMessage = StoredMessage(text: response, isUser: false, session: session)
                self.modelContext.insert(aiMessage)
                session.messages.append(aiMessage)

                // Save sources to SwiftData so history restores them
                for source in sources {
                    let storedSource = StoredSource(
                        pdfName:    source.pdfName,
                        chunkText:  source.chunkText,
                        pageNumber: source.pageNumber,
                        message:    aiMessage
                    )
                    self.modelContext.insert(storedSource)
                    aiMessage.sources.append(storedSource)
                }

                print("[Send] ✅ AI message saved with \(sources.count) source(s)")
                self.messages.append(ChatBubble(text: response, isUser: false, sources: sources))
                self.isLoading = false
            }
        }
    }
}

// MARK: - Typing Indicator
struct TypingIndicator: View {
    let isDarkMode: Bool
    @State private var animating = false

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            HStack(spacing: 5) {
                ForEach(0..<3, id: \.self) { i in
                    Circle()
                        .fill(isDarkMode ? Color.white.opacity(0.6) : Color.black.opacity(0.4))
                        .frame(width: 7, height: 7)
                        .scaleEffect(animating ? 1.2 : 0.7)
                        .animation(.easeInOut(duration: 0.5).repeatForever().delay(Double(i) * 0.15),
                                   value: animating)
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(isDarkMode ? Color(red: 0.10, green: 0.12, blue: 0.28) : Color(red: 0.88, green: 0.90, blue: 0.95))
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18)
                .stroke(isDarkMode ? Color.white.opacity(0.08) : Color.black.opacity(0.06), lineWidth: 1))
            Spacer()
        }
        .onAppear { animating = true }
    }
}

// MARK: - PDF Picker Sheet
struct PDFPickerSheet: View {
    let available: [String]
    @Binding var selected: Set<String>
    let isDarkMode: Bool
    let onConfirm: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                (isDarkMode ? Color(red: 0.07, green: 0.07, blue: 0.18) : Color(red: 0.95, green: 0.96, blue: 0.98))
                    .ignoresSafeArea()
                if available.isEmpty {
                    VStack(spacing: 16) {
                        Image(systemName: "doc.fill").font(.system(size: 52)).foregroundColor(.gray.opacity(0.6))
                        Text("No PDFs found").font(.headline).foregroundColor(isDarkMode ? .white : .black)
                        Text("Transfer faiss_outputs/ to iPad Documents and relaunch.")
                            .font(.caption).foregroundColor(.gray).multilineTextAlignment(.center).padding(.horizontal)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(available, id: \.self) { pdf in
                        Button {
                            if selected.contains(pdf) { selected.remove(pdf) } else { selected.insert(pdf) }
                        } label: {
                            HStack(spacing: 12) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(selected.contains(pdf) ? Color.blue.opacity(0.2) : Color.white.opacity(0.05))
                                        .frame(width: 36, height: 36)
                                    Image(systemName: "doc.text.fill")
                                        .foregroundColor(selected.contains(pdf) ? .blue : .gray).font(.system(size: 16))
                                }
                                Text(pdf).foregroundColor(isDarkMode ? .white : Color(red: 0.1, green: 0.1, blue: 0.2)).font(.subheadline)
                                Spacer()
                                if selected.contains(pdf) {
                                    Image(systemName: "checkmark.circle.fill").foregroundColor(.blue).font(.title3)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .listRowBackground(isDarkMode ? Color.white.opacity(0.04) : Color.black.opacity(0.02))
                    }
                    .scrollContentBackground(.hidden)
                }
            }
            .navigationTitle("Select PDFs")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { onConfirm(); dismiss() }.disabled(selected.isEmpty).fontWeight(.semibold)
                }
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }
}

// MARK: - MessageBubble
struct MessageBubble: View {
    let message:    ChatBubble
    let isDarkMode: Bool
    let onOpenPDF:  (String, Int) -> Void
    @State private var appeared    = false
    @State private var showSource  = false
    @State private var copied      = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .bottom, spacing: 8) {
                if message.isUser {
                    Spacer(minLength: 50)
                    userBubble
                } else {
                    aiBubble
                    Spacer(minLength: 20)
                }
            }

            // AI messages: disclaimer note + actions (copy / source)
            if !message.isUser {
                HStack(alignment: .top, spacing: 5) {
                    Image(systemName: "sparkles").font(.system(size: 9))
                    Text("AI-generated response — it may be inaccurate. Please verify against the source.")
                        .font(.caption2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundColor(isDarkMode ? Color.white.opacity(0.45) : Color.black.opacity(0.4))
                .padding(.leading, 36)
                .padding(.top, 1)

                HStack(spacing: 8) {
                    Button(action: {
                        UIPasteboard.general.string = message.text
                        withAnimation { copied = true }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) {
                            withAnimation { copied = false }
                        }
                    }) {
                        HStack(spacing: 4) {
                            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 10))
                            Text(copied ? "Copied" : "Copy").font(.caption2)
                        }
                        .foregroundColor(copied ? .green : (isDarkMode ? .white.opacity(0.6) : .gray))
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(isDarkMode ? Color.white.opacity(0.06) : Color.black.opacity(0.05))
                        .clipShape(Capsule())
                    }

                    if message.sources.first != nil {
                        Button(action: {
                            withAnimation(.easeInOut(duration: 0.2)) { showSource.toggle() }
                        }) {
                            HStack(spacing: 4) {
                                Image(systemName: "doc.text.magnifyingglass").font(.system(size: 10))
                                Text("Source").font(.caption2)
                                Image(systemName: showSource ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 9))
                            }
                            .foregroundColor(.blue.opacity(0.9))
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(Color.blue.opacity(0.1))
                            .clipShape(Capsule())
                            .overlay(Capsule().stroke(Color.blue.opacity(0.25), lineWidth: 1))
                        }
                    }
                }
                .padding(.leading, 36)

                if showSource, let source = message.sources.first {
                    Button(action: { onOpenPDF(source.pdfName, source.pageNumber) }) {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Image(systemName: "doc.fill")
                                    .font(.system(size: 10)).foregroundColor(.blue)
                                Text(source.pdfName)
                                    .font(.caption2).fontWeight(.semibold)
                                    .foregroundColor(.blue).lineLimit(1)
                                Spacer()
                                if source.pageNumber > 0 {
                                    Text("Page \(source.pageNumber)")
                                        .font(.caption2).foregroundColor(.orange)
                                        .padding(.horizontal, 6).padding(.vertical, 2)
                                        .background(Color.orange.opacity(0.15))
                                        .clipShape(Capsule())
                                }
                                HStack(spacing: 3) {
                                    Text("Open").font(.caption2).foregroundColor(.blue.opacity(0.7))
                                    Image(systemName: "arrow.up.right.square")
                                        .font(.system(size: 10)).foregroundColor(.blue.opacity(0.7))
                                }
                            }
                            Text(source.chunkText.count > 220
                                 ? String(source.chunkText.prefix(220)) + "..."
                                 : source.chunkText)
                                .font(.caption2)
                                .foregroundColor(isDarkMode ? .white.opacity(0.65) : Color(red: 0.3, green: 0.3, blue: 0.4))
                                .lineLimit(5)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(10)
                        .background(isDarkMode ? Color.white.opacity(0.05) : Color.black.opacity(0.03))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.blue.opacity(0.2), lineWidth: 1))
                    }
                    .padding(.leading, 36)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
        }
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared ? 0 : 12)
        .scaleEffect(appeared ? 1 : 0.97, anchor: message.isUser ? .bottomTrailing : .bottomLeading)
        .onAppear { withAnimation(.spring(response: 0.38, dampingFraction: 0.78)) { appeared = true } }
    }

    private var userBubble: some View {
        Text(message.text).foregroundColor(.white)
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(LinearGradient(
                colors: [Color(red: 0.30, green: 0.52, blue: 1.0), Color(red: 0.16, green: 0.32, blue: 0.88)],
                startPoint: .topLeading, endPoint: .bottomTrailing))
            .clipShape(RoundedCorner(radius: 20, corners: [.topLeft, .topRight, .bottomLeft]))
            .shadow(color: Color(red: 0.2, green: 0.4, blue: 1.0).opacity(0.35), radius: 8, x: 0, y: 4)
    }

    private var aiBubble: some View {
        let textColor:   Color = isDarkMode ? .white.opacity(0.95) : Color(red: 0.11, green: 0.12, blue: 0.22)
        let bubbleBg:    Color = isDarkMode ? Color(red: 0.13, green: 0.15, blue: 0.32) : .white
        let borderColor: Color = isDarkMode ? Color.white.opacity(0.09) : Color.black.opacity(0.05)
        return HStack(alignment: .bottom, spacing: 8) {
            ZStack {
                Circle()
                    .fill(LinearGradient(
                        colors: [Color.purple.opacity(0.95), Color.blue.opacity(0.75)],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 30, height: 30)
                    .shadow(color: Color.purple.opacity(0.5), radius: 6, x: 0, y: 2)
                Image(systemName: "sparkles").font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
            }
            formattedMessage(message.text, color: textColor)
                .padding(.horizontal, 16).padding(.vertical, 12)
                .background(bubbleBg)
                .clipShape(RoundedCorner(radius: 20, corners: [.topLeft, .topRight, .bottomRight]))
                .overlay(RoundedCorner(radius: 20, corners: [.topLeft, .topRight, .bottomRight])
                    .stroke(borderColor, lineWidth: 1))
                .shadow(color: Color.black.opacity(isDarkMode ? 0.28 : 0.10), radius: 9, x: 0, y: 4)
        }
    }

    // MARK: - Lightweight markdown renderer
    // Handles headings (#, ##, ###), **bold**, numbered lists, "- " bullets,
    // and paragraph spacing so answers read as structured text, not a wall.
    private struct MDBlock { let isTable: Bool; let lines: [String] }

    @ViewBuilder
    private func formattedMessage(_ text: String, color: Color) -> some View {
        let blocks = groupIntoBlocks(text.components(separatedBy: "\n"))
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { entry in
                if entry.element.isTable {
                    tableView(entry.element.lines, color: color)
                } else {
                    ForEach(Array(entry.element.lines.enumerated()), id: \.offset) { li in
                        lineView(li.element, color: color)
                    }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    // Group consecutive table rows so they render as a grid.
    private func groupIntoBlocks(_ lines: [String]) -> [MDBlock] {
        var blocks: [MDBlock] = []
        var buf: [String] = []
        var bufTable = false
        func flush() { if !buf.isEmpty { blocks.append(MDBlock(isTable: bufTable, lines: buf)); buf = [] } }
        for raw in lines {
            let tbl = isTableLine(raw)
            if tbl != bufTable { flush(); bufTable = tbl }
            buf.append(raw)
        }
        flush()
        return blocks
    }

    private func isTableLine(_ s: String) -> Bool {
        let t = s.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return false }
        return t.contains(" | ") || (t.hasPrefix("|") && t.hasSuffix("|") && t.dropFirst().contains("|"))
    }

    @ViewBuilder
    private func lineView(_ raw: String, color: Color) -> some View {
        let line = raw.trimmingCharacters(in: .whitespaces)
        if line.isEmpty {
            Color.clear.frame(height: 3)
        } else if line == "---" || line == "***" || line == "___" {
            Rectangle().fill(color.opacity(0.15)).frame(height: 1).padding(.vertical, 3)
        } else if line.hasPrefix("### ") {
            inline(String(line.dropFirst(4)), color: color, font: .subheadline, baseWeight: .semibold)
        } else if line.hasPrefix("## ") {
            inline(String(line.dropFirst(3)), color: color, font: .headline, baseWeight: .semibold)
        } else if line.hasPrefix("# ") {
            inline(String(line.dropFirst(2)), color: color, font: .title3, baseWeight: .bold)
        } else if let r = line.range(of: "^\\d+[.)]\\s+", options: .regularExpression) {
            HStack(alignment: .top, spacing: 8) {
                Text(line[line.startIndex..<r.upperBound].trimmingCharacters(in: .whitespaces))
                    .font(.body.weight(.semibold)).foregroundColor(.blue)
                inline(String(line[r.upperBound...]), color: color, font: .body)
                Spacer(minLength: 0)
            }
        } else if line.hasPrefix("- ") {
            HStack(alignment: .top, spacing: 8) {
                Circle().fill(Color.blue.opacity(0.8))
                    .frame(width: 5, height: 5).padding(.top, 7)
                inline(String(line.dropFirst(2)), color: color, font: .body)
                Spacer(minLength: 0)
            }
        } else if line.hasPrefix("> ") {
            HStack(alignment: .top, spacing: 8) {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Color.blue.opacity(0.55)).frame(width: 3)
                inline(String(line.dropFirst(2)), color: color.opacity(0.85), font: .callout)
                Spacer(minLength: 0)
            }
            .fixedSize(horizontal: false, vertical: true)
        } else {
            inline(line, color: color, font: .body)
        }
    }

    private func tableCells(_ s: String) -> [String] {
        var t = s.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("|") { t.removeFirst() }
        if t.hasSuffix("|") { t.removeLast() }
        return t.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private func isSeparatorRow(_ s: String) -> Bool {
        let t = s.replacingOccurrences(of: "|", with: "").replacingOccurrences(of: " ", with: "")
        return !t.isEmpty && t.allSatisfy { $0 == "-" || $0 == ":" }
    }

    @ViewBuilder
    private func tableView(_ rows: [String], color: Color) -> some View {
        let dataRows = rows.map { $0.trimmingCharacters(in: .whitespaces) }
                           .filter { !$0.isEmpty && !isSeparatorRow($0) }
        VStack(spacing: 0) {
            ForEach(Array(dataRows.enumerated()), id: \.offset) { entry in
                let isHeader = entry.offset == 0
                HStack(alignment: .top, spacing: 0) {
                    ForEach(Array(tableCells(entry.element).enumerated()), id: \.offset) { cell in
                        inline(cell.element, color: color, font: .caption, baseWeight: isHeader ? .bold : .regular)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8).padding(.vertical, 6)
                    }
                }
                .background(isHeader ? Color.blue.opacity(0.18)
                            : (entry.offset % 2 == 0 ? color.opacity(0.04) : Color.clear))
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.blue.opacity(0.25), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .padding(.vertical, 2)
    }

    private func inline(_ s: String, color: Color, font: Font, baseWeight: Font.Weight = .regular) -> Text {
        let parts = s.components(separatedBy: "**")
        // "**" markers are balanced only when there's an even number of them,
        // i.e. an odd number of parts. When they're unbalanced — which happens
        // when the model opens a bold span on one line and closes it on the
        // next — we must NOT bold the remainder of the line (that produced the
        // stray-bold glitch). In that case we drop the stray markers and render
        // the text plainly instead of showing raw "**" or bolding half the line.
        let balanced = parts.count % 2 == 1
        var result = Text("")
        for (i, part) in parts.enumerated() {
            let isBold = balanced && (i % 2 == 1)
            result = result + Text(part)
                .font(font)
                .foregroundColor(color)
                .fontWeight(isBold ? .bold : baseWeight)
        }
        return result
    }
}

// MARK: - RoundedCorner
struct RoundedCorner: Shape {
    var radius: CGFloat
    var corners: UIRectCorner
    func path(in rect: CGRect) -> Path {
        let path = UIBezierPath(roundedRect: rect, byRoundingCorners: corners,
                                cornerRadii: CGSize(width: radius, height: radius))
        return Path(path.cgPath)
    }
}

#Preview { ContentView() }
