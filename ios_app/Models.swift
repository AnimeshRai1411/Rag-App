import SwiftData
import Foundation

// MARK: - StoredSession
@Model
class StoredSession {
    @Attribute(.unique) var id: UUID
    var title: String
    var pdfs: [String]
    var createdAt: Date
    @Relationship(deleteRule: .cascade, inverse: \StoredMessage.session)
    var messages: [StoredMessage]

    init(title: String, pdfs: [String]) {
        self.id        = UUID()
        self.title     = title
        self.pdfs      = pdfs
        self.createdAt = Date()
        self.messages  = []
    }

    var sortedMessages: [StoredMessage] {
        messages.sorted { $0.createdAt < $1.createdAt }
    }
}

// MARK: - StoredMessage
@Model
class StoredMessage {
    @Attribute(.unique) var id: UUID
    var text: String
    var isUser: Bool
    var createdAt: Date
    var session: StoredSession?
    // Sources saved per AI message so history loads with citations intact
    @Relationship(deleteRule: .cascade, inverse: \StoredSource.message)
    var sources: [StoredSource]

    init(text: String, isUser: Bool, session: StoredSession) {
        self.id        = UUID()
        self.text      = text
        self.isUser    = isUser
        self.createdAt = Date()
        self.session   = session
        self.sources   = []
    }

    var sortedSources: [StoredSource] {
        sources.sorted { $0.createdAt < $1.createdAt }
    }
}

// MARK: - StoredSource
// Saves the single best citation for each AI message
@Model
class StoredSource {
    @Attribute(.unique) var id: UUID
    var pdfName:    String
    var chunkText:  String
    var pageNumber: Int
    var createdAt:  Date
    var message:    StoredMessage?

    init(pdfName: String, chunkText: String, pageNumber: Int, message: StoredMessage) {
        self.id         = UUID()
        self.pdfName    = pdfName
        self.chunkText  = chunkText
        self.pageNumber = pageNumber
        self.createdAt  = Date()
        self.message    = message
    }
}
