//
//  CareerCloud.swift
//  Snakespeare
//

import CloudKit
import Foundation

/// Private CloudKit career total, keyed by Sign in with Apple user ID.
/// Public leaderboard reads can copy this record later; nothing is published yet.
enum CareerCloud {
    static let containerID = "iCloud.moond0g.Snakespeare"
    static let recordType = "CareerScore"

    private static let scoreKey = "score"
    private static let appleUserIDKey = "appleUserID"
    private static let updatedAtKey = "updatedAt"

    private static var container: CKContainer {
        CKContainer(identifier: containerID)
    }

    private static var database: CKDatabase {
        container.privateCloudDatabase
    }

    static func accountStatus() async throws -> CKAccountStatus {
        try await container.accountStatus()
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

    private static func intValue(_ value: Any?) -> Int? {
        if let number = value as? Int { return number }
        if let number = value as? Int64 { return Int(number) }
        if let number = value as? NSNumber { return number.intValue }
        return nil
    }
}
