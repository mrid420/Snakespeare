//
//  GameMode.swift
//  Snakespeare
//

import Foundation

enum GameMode: String, Equatable {
    case dailyWord
    case timeAttack
    case classic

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

    var winPoints: Int {
        switch self {
        case .dailyWord, .classic: return 0
        case .timeAttack: return 50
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
