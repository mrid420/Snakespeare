//
//  CareerCloud.swift
//  Snakespeare
//

import CloudKit
import Foundation

/// Private CloudKit career total, keyed by Sign in with Apple user ID.
/// A matching public `LeaderboardScore` record powers the score-menu ranks.
enum CareerCloud {
    struct Rank: Identifiable, Sendable {
        let id: String
        let displayName: String
        let score: Int
    }

    static let containerID = "iCloud.moond0g.Snakespeare"
    static let recordType = "CareerScore"
    static let leaderboardRecordType = "LeaderboardScore"
    static let leaderboardLimit = 200

    private static let scoreKey = "score"
    private static let appleUserIDKey = "appleUserID"
    private static let displayNameKey = "displayName"
    private static let updatedAtKey = "updatedAt"

    private static var container: CKContainer {
        CKContainer(identifier: containerID)
    }

    private static var database: CKDatabase {
        container.privateCloudDatabase
    }

    private static var publicDatabase: CKDatabase {
        container.publicCloudDatabase
    }

    static func accountStatus() async throws -> CKAccountStatus {
        try await container.accountStatus()
    }

    /// iCloud account name for the signed-in Apple ID, when CloudKit will share it.
    static func fetchICloudDisplayName() async -> String? {
        do {
            let status = try await container.accountStatus()
            guard status == .available else { return nil }
            let userRecordID = try await container.userRecordID()
            if let identity = try? await container.userIdentity(forUserRecordID: userRecordID),
               let name = formattedPersonName(identity.nameComponents) {
                return name
            }
            if let participant = try? await container.shareParticipant(forUserRecordID: userRecordID),
               let name = formattedPersonName(participant.userIdentity.nameComponents) {
                return name
            }
            return nil
        } catch {
            return nil
        }
    }

    static func fetchScore(appleUserID: String) async throws -> Int? {
        do {
            let record = try await database.record(for: recordID(appleUserID))
            return intValue(record[scoreKey])
        } catch let error as CKError where error.code == .unknownItem {
            return nil
        }
    }

    /// Adds `points` to the cloud total, retrying on conflict. Returns the saved value.
    static func addPoints(_ points: Int, appleUserID: String) async throws -> Int {
        try await save(appleUserID: appleUserID) { current in
            current + max(points, 0)
        }
    }

    static func replaceScore(_ score: Int, appleUserID: String) async throws -> Int {
        try await save(appleUserID: appleUserID) { _ in max(score, 0) }
    }

    /// Writes this player's career total to the public board (create or replace).
    static func publishLeaderboard(score: Int, appleUserID: String, displayName: String) async throws {
        let name = publicDisplayName(displayName)
        let id = leaderboardRecordID(appleUserID)
        var lastError: Error = CKError(.internalError)
        for _ in 0..<8 {
            do {
                let record: CKRecord
                do {
                    record = try await publicDatabase.record(for: id)
                } catch let error as CKError where error.code == .unknownItem {
                    record = CKRecord(recordType: leaderboardRecordType, recordID: id)
                }
                record[scoreKey] = max(score, 0) as NSNumber
                record[appleUserIDKey] = appleUserID as NSString
                record[displayNameKey] = name as NSString
                record[updatedAtKey] = Date() as NSDate
                _ = try await publicDatabase.save(record)
                return
            } catch let error as CKError where error.code == .serverRecordChanged {
                lastError = error
                continue
            } catch {
                throw error
            }
        }
        throw lastError
    }

    /// Highest career totals from every published player.
    static func fetchLeaderboard() async throws -> [Rank] {
        let query = CKQuery(recordType: leaderboardRecordType, predicate: NSPredicate(value: true))
        query.sortDescriptors = [NSSortDescriptor(key: scoreKey, ascending: false)]

        var ranks: [Rank] = []
        var cursor: CKQueryOperation.Cursor?
        repeat {
            let remaining = leaderboardLimit - ranks.count
            guard remaining > 0 else { break }
            let page: (matchResults: [(CKRecord.ID, Result<CKRecord, Error>)], queryCursor: CKQueryOperation.Cursor?)
            if let cursor {
                page = try await publicDatabase.records(
                    continuingMatchFrom: cursor,
                    desiredKeys: [scoreKey, appleUserIDKey, displayNameKey],
                    resultsLimit: remaining
                )
            } else {
                page = try await publicDatabase.records(
                    matching: query,
                    inZoneWith: nil,
                    desiredKeys: [scoreKey, appleUserIDKey, displayNameKey],
                    resultsLimit: remaining
                )
            }
            cursor = page.queryCursor
            for (_, result) in page.matchResults {
                guard case .success(let record) = result, let rank = rank(from: record) else { continue }
                ranks.append(rank)
            }
        } while cursor != nil && ranks.count < leaderboardLimit

        return ranks.sorted {
            if $0.score != $1.score { return $0.score > $1.score }
            return $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
        }
    }

    private static func save(appleUserID: String, apply: (Int) -> Int) async throws -> Int {
        let id = recordID(appleUserID)
        var lastError: Error = CKError(.internalError)
        for _ in 0..<8 {
            do {
                let record: CKRecord
                let current: Int
                do {
                    record = try await database.record(for: id)
                    current = intValue(record[scoreKey]) ?? 0
                } catch let error as CKError where error.code == .unknownItem {
                    record = CKRecord(recordType: recordType, recordID: id)
                    current = 0
                }
                let next = apply(current)
                record[scoreKey] = next as NSNumber
                record[appleUserIDKey] = appleUserID as NSString
                record[updatedAtKey] = Date() as NSDate
                _ = try await database.save(record)
                return next
            } catch let error as CKError where error.code == .serverRecordChanged {
                lastError = error
                continue
            } catch {
                throw error
            }
        }
        throw lastError
    }

    private static func recordID(_ appleUserID: String) -> CKRecord.ID {
        CKRecord.ID(recordName: "career-\(appleUserID)")
    }

    private static func leaderboardRecordID(_ appleUserID: String) -> CKRecord.ID {
        CKRecord.ID(recordName: "board-\(appleUserID)")
    }

    static func formattedPersonName(_ components: PersonNameComponents?) -> String? {
        guard let components else { return nil }
        var copy = PersonNameComponents()
        copy.givenName = components.givenName
        copy.middleName = components.middleName
        copy.familyName = components.familyName
        copy.nickname = components.nickname
        copy.namePrefix = components.namePrefix
        copy.nameSuffix = components.nameSuffix
        let given = copy.givenName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let family = copy.familyName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let nick = copy.nickname?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if given.isEmpty && family.isEmpty && nick.isEmpty { return nil }
        let formatted = PersonNameComponentsFormatter.localizedString(from: copy, style: .default)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !formatted.isEmpty { return formatted }
        let joined = [given, family].filter { !$0.isEmpty }.joined(separator: " ")
        if !joined.isEmpty { return joined }
        return nick.isEmpty ? nil : nick
    }

    private static func publicDisplayName(_ displayName: String) -> String {
        let trimmed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed.caseInsensitiveCompare("Apple ID") == .orderedSame {
            return "player"
        }
        return String(trimmed.prefix(24))
    }

    private static func rank(from record: CKRecord) -> Rank? {
        let id = stringValue(record[appleUserIDKey]) ?? record.recordID.recordName
        guard !id.isEmpty else { return nil }
        let name = stringValue(record[displayNameKey]).flatMap { raw in
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : String(trimmed.prefix(24))
        } ?? "player"
        return Rank(id: id, displayName: name, score: intValue(record[scoreKey]) ?? 0)
    }

    private static func stringValue(_ value: Any?) -> String? {
        if let string = value as? String { return string }
        if let string = value as? NSString { return string as String }
        return nil
    }

    private static func intValue(_ value: Any?) -> Int? {
        if let number = value as? Int { return number }
        if let number = value as? Int64 { return Int(number) }
        if let number = value as? NSNumber { return number.intValue }
        return nil
    }
}
