import Foundation

/// Complete OCR extraction data for a card
struct OCRData: Sendable, Codable {
    let fullText: String
    let segments: [OCRField]
    let extractedAt: Date
    let confidence: Float
    let algorithmVersion: String

    init(fullText: String, segments: [OCRField], extractedAt: Date = Date(), confidence: Float, algorithmVersion: String = "1.0") {
        self.fullText = fullText
        self.segments = segments
        self.extractedAt = extractedAt
        self.confidence = confidence
        self.algorithmVersion = algorithmVersion
    }
}

/// Individual OCR field segment
struct OCRField: Sendable, Codable, Identifiable {
    let id: String
    let type: OCRFieldType
    var value: String
    let confidence: Float?
    let sourceLineIndex: Int? // Which line(s) from original OCR

    init(id: String = UUID().uuidString, type: OCRFieldType, value: String, confidence: Float? = nil, sourceLineIndex: Int? = nil) {
        self.id = id
        self.type = type
        self.value = value
        self.confidence = confidence
        self.sourceLineIndex = sourceLineIndex
    }
}

/// Types of fields that can be auto-detected
enum OCRFieldType: String, Sendable, Codable, CaseIterable {
    case personName = "person_name"
    case address = "address"
    case memberId = "member_id"
    case membershipLevel = "membership_level"
    case season = "season"
    case expirationDate = "expiration_date"
    case phoneNumber = "phone_number"
    case email = "email"
    case website = "website"
    case pin = "pin"
    case cardType = "card_type"
    case other = "other"

    var displayName: String {
        switch self {
        case .personName: return String(localized: "Name")
        case .address: return String(localized: "Address")
        case .memberId: return String(localized: "Membership number")
        case .membershipLevel: return String(localized: "Membership Level")
        case .season: return String(localized: "Season/Year")
        case .expirationDate: return String(localized: "Expires On")
        case .phoneNumber: return String(localized: "Phone Number")
        case .email: return String(localized: "Email")
        case .website: return String(localized: "Website")
        case .pin: return "PIN"
        case .cardType: return String(localized: "Card Type")
        case .other: return String(localized: "Other")
        }
    }

    var icon: String {
        switch self {
        case .personName: return "person.fill"
        case .address: return "mappin.and.ellipse"
        case .memberId: return "number"
        case .membershipLevel: return "star.fill"
        case .season: return "calendar.badge.clock"
        case .expirationDate: return "calendar"
        case .phoneNumber: return "phone.fill"
        case .email: return "envelope.fill"
        case .website: return "link"
        case .pin: return "lock.fill"
        case .cardType: return "creditcard.fill"
        case .other: return "text.alignleft"
        }
    }
}
