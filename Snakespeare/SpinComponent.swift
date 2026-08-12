//
//  SpinComponent.swift
//  Snakespeare
//
//  Created by Mridul Bhagat on 12/08/26.
//

import RealityKit

/// A component that spins the entity around a given axis.
struct SpinComponent: Component {
    let spinAxis: SIMD3<Float> = [0, 1, 0]
}
