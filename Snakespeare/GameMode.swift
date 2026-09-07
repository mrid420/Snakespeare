//
//  GameMode.swift
//  Snakespeare
//

import Foundation

enum GameMode: String, Equatable {
    case dailyWord
    case classic
    case timeAttack

    /// Wall-clock length of a Time Attack run. Daily Word and Classic have no timer.
    var runDuration: TimeInterval? {
        switch self {
        case .dailyWord, .classic: return nil
        case .timeAttack: return 60
        }
    }

    var wordGoal: Int {
        switch self {
        case .dailyWord: return 1
        case .timeAttack: return 3
        case .classic: return 0
        }
    }

    /// Flat payout for finishing Classic, or for winning Time Attack on top of per-word points.
    var winPoints: Int {
        switch self {
        case .classic: return 50
        case .timeAttack: return 20
        case .dailyWord: return 0
        }
    }

    /// Payout for each scored word in Time Attack (3 words = 30).
    var pointsPerWord: Int {
        switch self {
        case .timeAttack: return 10
        case .dailyWord, .classic: return 0
        }
    }

    var minimumWordLength: Int {
        switch self {
        case .dailyWord, .classic: return 0
        case .timeAttack: return 3
        }
    }

    var maximumWordLength: Int {
        switch self {
        case .dailyWord, .classic, .timeAttack: return 12
        }
    }
}
