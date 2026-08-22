//
//  GameMode.swift
//  Snakespeare
//

import Foundation

enum GameMode: String, Equatable {
    case dailyWord
    case timeAttack

    /// Wall-clock length of a Time Attack run. Daily Word has no timer.
    var runDuration: TimeInterval? {
        switch self {
        case .dailyWord: return nil
        case .timeAttack: return 60
        }
    }

    var wordGoal: Int {
        switch self {
        case .dailyWord: return 1
        case .timeAttack: return 3
        }
    }

    var winPoints: Int {
        switch self {
        case .dailyWord: return 0
        case .timeAttack: return 50
        }
    }

    var minimumWordLength: Int {
        switch self {
        case .dailyWord: return 0
        case .timeAttack: return 3
        }
    }

    var maximumWordLength: Int {
        switch self {
        case .dailyWord: return .max
        case .timeAttack: return 12
        }
    }
}
