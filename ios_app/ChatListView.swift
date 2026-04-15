import SwiftUI
import SwiftData

struct ChatListView: View {
    @Binding var showChatList: Bool
    let isDarkMode: Bool
    let currentSessionID: UUID?
    let onNewChat: () -> Void
    let onSessionSelected: (StoredSession) -> Void

    @Query(sort: \StoredSession.createdAt, order: .reverse)
    var sessions: [StoredSession]

    @Environment(\.modelContext) private var modelContext

    // Edit state
    @State private var editingSession: StoredSession? = nil
    @State private var editingTitle: String = ""
    @State private var showDeleteConfirm: Bool = false
    @State private var sessionToDelete: StoredSession? = nil

    var body: some View {
        ZStack {
            (isDarkMode
                ? Color(red: 0.06, green: 0.06, blue: 0.16)
                : Color(red: 0.97, green: 0.97, blue: 0.99))
            .ignoresSafeArea()

            VStack(spacing: 0) {
                // Header
                HStack {
                    Text("Chats")
                        .font(.title2).fontWeight(.bold)
                        .foregroundColor(isDarkMode ? .white : Color(red: 0.1, green: 0.1, blue: 0.2))
                    Spacer()
                    Button(action: onNewChat) {
                        Image(systemName: "square.and.pencil")
                            .foregroundColor(.blue).font(.title3)
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 16)
                .background(isDarkMode ? Color(red: 0.08, green: 0.08, blue: 0.20) : Color.white)
                .overlay(Rectangle().frame(height: 1)
                    .foregroundColor(isDarkMode ? Color.white.opacity(0.08) : Color.black.opacity(0.08)),
                         alignment: .bottom)

                // Session list
                if sessions.isEmpty {
                    Spacer()
                    VStack(spacing: 12) {
                        Image(systemName: "bubble.left.and.bubble.right")
                            .font(.system(size: 40)).foregroundColor(.gray.opacity(0.5))
                        Text("No chats yet").font(.subheadline).foregroundColor(.gray)
                        Text("Start a new chat to begin").font(.caption).foregroundColor(.gray.opacity(0.7))
                    }
                    Spacer()
                } else {
                    ScrollView {
                        LazyVStack(spacing: 4) {
                            ForEach(sessions) { session in
                                SessionRow(
                                    session: session,
                                    isActive: session.id == currentSessionID,
                                    isDarkMode: isDarkMode,
                                    onTap: { onSessionSelected(session) },
                                    onEdit: {
                                        editingSession = session
                                        editingTitle = session.title
                                    },
                                    onDelete: {
                                        sessionToDelete = session
                                        showDeleteConfirm = true
                                    }
                                )
                            }
                        }
                        .padding(.vertical, 8)
                    }
                }
            }
        }
        // Edit title sheet
        .sheet(item: $editingSession) { session in
            EditTitleSheet(
                title: $editingTitle,
                isDarkMode: isDarkMode,
                onSave: {
                    let trimmed = editingTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        session.title = trimmed
                        try? modelContext.save()
                    }
                    editingSession = nil
                },
                onCancel: { editingSession = nil }
            )
        }
        // Delete confirmation
        .confirmationDialog(
            "Delete Chat",
            isPresented: $showDeleteConfirm,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let session = sessionToDelete {
                    modelContext.delete(session)
                    try? modelContext.save()
                    sessionToDelete = nil
                }
            }
            Button("Cancel", role: .cancel) { sessionToDelete = nil }
        } message: {
            Text("This will permanently delete this chat and all its messages.")
        }
    }
}

// MARK: - Edit Title Sheet
struct EditTitleSheet: View {
    @Binding var title: String
    let isDarkMode: Bool
    let onSave: () -> Void
    let onCancel: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            ZStack {
                (isDarkMode ? Color(red: 0.07, green: 0.07, blue: 0.18) : Color(red: 0.95, green: 0.96, blue: 0.98))
                    .ignoresSafeArea()
                VStack(spacing: 20) {
                    Text("Rename Chat")
                        .font(.headline)
                        .foregroundColor(isDarkMode ? .white : .black)
                        .padding(.top, 20)

                    TextField("Chat title", text: $title)
                        .padding(14)
                        .background(isDarkMode ? Color.white.opacity(0.08) : Color.black.opacity(0.05))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .foregroundColor(isDarkMode ? .white : .black)
                        .focused($focused)
                        .padding(.horizontal, 20)

                    Spacer()
                }
            }
            .onAppear { focused = true }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { onSave() }
                        .fontWeight(.semibold)
                        .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { onCancel() }
                }
            }
        }
        .presentationDetents([.height(200)])
    }
}

// MARK: - Session Row
struct SessionRow: View {
    let session: StoredSession
    let isActive: Bool
    let isDarkMode: Bool
    let onTap: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                // Icon
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(isActive
                            ? Color.blue.opacity(0.3)
                            : (isDarkMode ? Color.white.opacity(0.06) : Color.black.opacity(0.05)))
                        .frame(width: 36, height: 36)
                    Image(systemName: "bubble.left.fill")
                        .font(.system(size: 14))
                        .foregroundColor(isActive ? .blue : .gray)
                }

                // Text
                VStack(alignment: .leading, spacing: 3) {
                    Text(session.title)
                        .font(.subheadline)
                        .fontWeight(isActive ? .semibold : .regular)
                        .foregroundColor(isDarkMode ? .white : Color(red: 0.1, green: 0.1, blue: 0.2))
                        .lineLimit(1)
                    HStack(spacing: 4) {
                        if !session.pdfs.isEmpty {
                            Text(session.pdfs.prefix(2).joined(separator: ", "))
                                .font(.caption2).foregroundColor(.blue.opacity(0.8)).lineLimit(1)
                        }
                        Spacer()
                        Text("\(session.messages.count) msgs")
                            .font(.caption2).foregroundColor(.gray)
                    }
                }
                Spacer()
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(isActive ? Color.blue.opacity(isDarkMode ? 0.15 : 0.08) : Color.clear)
            )
            .padding(.horizontal, 8)
        }
        // Swipe left to delete
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive, action: onDelete) {
                Label("Delete", systemImage: "trash")
            }
        }
        // Swipe right to edit
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            Button(action: onEdit) {
                Label("Rename", systemImage: "pencil")
            }
            .tint(.blue)
        }
        // Long press menu
        .contextMenu {
            Button(action: onEdit) {
                Label("Rename", systemImage: "pencil")
            }
            Button(role: .destructive, action: onDelete) {
                Label("Delete", systemImage: "trash")
            }
        }
    }
}
