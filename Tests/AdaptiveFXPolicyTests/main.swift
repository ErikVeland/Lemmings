import Foundation

private struct Failure: Error { let message: String }
private func require(_ value: @autoclosure () -> Bool, _ message: String) throws {
    if !value() { throw Failure(message: message) }
}

@main struct AdaptiveFXPolicyTests {
    static func main() throws {
        for simulator in [false, true] {
            try require(FXDeviceProfile.allowsEnhancedEffects(hasMetal: true, mobile: true,
                processorCount: 8, supportsApple4: false, simulator: simulator) == simulator,
                "Simulator translation must not be treated as an old physical GPU")
            for (metal, cores) in [(false, 8), (true, 2)] {
                try require(!FXDeviceProfile.allowsEnhancedEffects(hasMetal: metal, mobile: true,
                    processorCount: cores, supportsApple4: false, simulator: simulator),
                    "Simulator must retain Metal and processor limits")
            }
        }
        let modern = FXDeviceProfile(hasMetal: true, modernGPU: true, enhancedEffectsSupported: true,
                                     processorCount: 8, recommendedWorkingSet: 1_073_741_824)
        let gib: UInt64 = 1_073_741_824
        // Duo reports its display form independently of the GPU family and RAM tier.
        for (modernGPU, foldable) in [(true, false), (false, true)] {
            let mobile = FXDeviceProfile(hasMetal: true, modernGPU: modernGPU, enhancedEffectsSupported: modernGPU,
                processorCount: 6, recommendedWorkingSet: gib, physicalMemory: 4 * gib,
                mobile: true, foldable: foldable)
            var effects = AdaptiveFXPerformance(profile: mobile)
            let resources = DeviceEffectResources(physicalMemory: 4 * gib, processorCount: 6)
            for tick in 0..<600 {
                effects.recordCPU(0.030, now: Double(tick) / 60)
                effects.recordGPU(0.030, source: "nuke", now: Double(tick) / 60)
            }
            let ordinaryPressure = resources.underPressure(thermalLevel: 2, lowPower: true, memoryPressure: false)
            effects.setPressure(ceiling: .minimal, framesPerSecond: 60, now: 11, resources: ordinaryPressure)
            let budget = effects.presentation
            try require(mobile.prefersFixedMobileEffects && budget.quality == .full && budget.enhancedEffectsAllowed
                        && budget.explosionLimit == 8 && budget.effectHz == 60,
                        "Duo or newer iOS lost the cinematic nuke due to RAM tier, frame cost or routine pressure")
            for (thermalLevel, memoryPressure) in [(3, false), (0, true)] {
                effects.setPressure(ceiling: .minimal, framesPerSecond: 60, now: 12,
                    resources: resources.underPressure(thermalLevel: thermalLevel, lowPower: false,
                                                       memoryPressure: memoryPressure))
                try require(!effects.presentation.enhancedEffectsAllowed && effects.presentation.maximumOverlayPixels <= 262_144,
                            "A capable mobile device ignored critical heat or a memory warning")
                effects.setPressure(ceiling: .full, framesPerSecond: 60, now: 13, resources: resources)
                try require(effects.presentation.enhancedEffectsAllowed && effects.presentation.quality == .full,
                            "Full effects did not return as soon as emergency pressure cleared")
            }
        }
        let olderPhone = FXDeviceProfile(hasMetal: true, modernGPU: false, enhancedEffectsSupported: true,
            processorCount: 6, recommendedWorkingSet: gib, physicalMemory: 4 * gib, mobile: true)
        let noMetalDuo = FXDeviceProfile(hasMetal: false, modernGPU: false, enhancedEffectsSupported: false,
            processorCount: 6, recommendedWorkingSet: 0, mobile: true, foldable: true)
        try require(!olderPhone.prefersFixedMobileEffects && olderPhone.maximumQuality == .balanced
                    && !noMetalDuo.supportsEnhancedEffects,
                    "An old iOS device skipped adaptation or a device without Metal enabled shaders")
        print("PASS Duo and newer iOS full effects, older iOS budget and emergency-only visual protection")
        let desktop = FXDeviceProfile(hasMetal: true, modernGPU: true, enhancedEffectsSupported: true,
            processorCount: 12, recommendedWorkingSet: 18 * gib, physicalMemory: 24 * gib, desktop: true)
        var mac = AdaptiveFXPerformance(profile: desktop)
        let macResources = DeviceEffectResources(physicalMemory: 24 * gib, processorCount: 12)
        mac.setPressure(ceiling: .full, framesPerSecond: 60, now: 0, resources: macResources)
        for tick in 0..<600 {
            let now = Double(tick) / 60
            mac.recordCPU(0.025, now: now)
            mac.recordGPU(0.002, source: "effects", now: now)
        }
        let roomy = mac.presentation
        try require(roomy.cpuQuality == .full && roomy.gpuQuality == .full
                    && roomy.enhancedEffectsAllowed && roomy.bloomAllowed && roomy.effectHz == 60
                    && roomy.explosionLimit == 8 && roomy.trailLimit == 24,
                    "A CPU-bound M4 Pro-class Mac lost unrelated GPU effects")
        try require(roomy.overlayRenderScale(width: 3008, height: 1692, nativeScale: 2) == 2,
                    "A capable desktop downscaled a native 6K overlay without GPU pressure")
        // CPU/GPU timing can include capture, shader startup and unrelated system work.
        // M-series Macs keep full effects throughout these samples.
        for tick in 600..<1800 {
            let now = Double(tick) / 60
            mac.recordCPU(0.025, now: now)
            mac.recordGPU(0.025, source: "effects", now: now)
        }
        try require(mac.presentation.gpuQuality == .full && mac.presentation.cpuQuality == .full
                    && mac.presentation.enhancedEffectsAllowed && mac.presentation.effectHz == 60,
                    "Routine frame timing reduced M-series desktop effects")
        let warning = macResources.underPressure(thermalLevel: 0, lowPower: false, memoryPressure: true)
        mac.setPressure(ceiling: .full, framesPerSecond: 60, now: 51, resources: warning)
        try require(!mac.presentation.enhancedEffectsAllowed && mac.presentation.maximumOverlayPixels <= 262_144,
                    "Desktop policy ignored a real memory warning")
        mac.setPressure(ceiling: .minimal, framesPerSecond: 30, now: 52, resources: macResources)
        try require(mac.presentation.gpuQuality == .minimal && mac.presentation.effectHz == 30,
                    "Desktop policy ignored a real thermal ceiling")
        mac.setPressure(ceiling: .full, framesPerSecond: 60, now: 53, resources: macResources)
        try require(mac.presentation.gpuQuality == .full && mac.presentation.enhancedEffectsAllowed,
                    "M-series effects remained reduced after real pressure cleared")
        for profile in [desktop, FXDeviceProfile(hasMetal: true, modernGPU: false, enhancedEffectsSupported: false,
            processorCount: 6, recommendedWorkingSet: gib, physicalMemory: 4 * gib, mobile: true, foldable: true)] {
            var rescue = AdaptiveFXPerformance(profile: profile, adaptFixedEffects: true)
            try require(rescue.presentation.rescueHazeAllowed, "Capable device lost its rescue haze")
            for tick in 0..<180 {
                let now = Double(tick) / 60
                rescue.recordGameplayFrame(seconds: 0.002, now: now)
                rescue.recordGPU(0.020, source: "crt", now: now)
            }
            try require(!rescue.presentation.rescueHazeAllowed, "Rescue haze ignored sustained GPU load")
            for tick in 180..<1_200 {
                let now = Double(tick) / 60
                rescue.recordGameplayFrame(seconds: 0.002, now: now)
                rescue.recordGPU(0.002, source: "crt", now: now)
            }
            try require(rescue.presentation.rescueHazeAllowed, "Rescue haze did not return after recovery")
            for tick in 1_200..<1_380 {
                rescue.recordGameplayFrame(seconds: 0.002, now: 20 + Double(tick - 1_200) / 30)
            }
            try require(!rescue.presentation.rescueHazeAllowed, "Rescue haze ignored late scene frames")
        }
        var lowRateRescue = AdaptiveFXPerformance(profile: desktop, adaptFixedEffects: true)
        lowRateRescue.setPressure(ceiling: .full, framesPerSecond: 30, now: 0)
        try require(!lowRateRescue.presentation.rescueHazeAllowed, "Rescue haze ran at a reduced frame target")
        print("PASS rescue haze fallback, measured recovery and reduced cadence")
        let baseM1 = FXDeviceProfile(hasMetal: true, modernGPU: true, enhancedEffectsSupported: true,
            processorCount: 8, recommendedWorkingSet: 5 * gib, physicalMemory: 8 * gib, desktop: true)
        var entryMac = AdaptiveFXPerformance(profile: baseM1)
        entryMac.setPressure(ceiling: .full, framesPerSecond: 60, now: 0,
            resources: DeviceEffectResources(physicalMemory: 8 * gib, processorCount: 8))
        try require(entryMac.presentation.cpuQuality == .full && entryMac.presentation.gpuQuality == .full
                    && entryMac.presentation.enhancedEffectsAllowed
                    && entryMac.presentation.overlayRenderScale(width: 3008, height: 1692, nativeScale: 2) == 2,
                    "An 8 GiB M1 inherited mobile effect limits")
        let smallMac = FXDeviceProfile(hasMetal: true, modernGPU: false, enhancedEffectsSupported: true,
            processorCount: 4, recommendedWorkingSet: gib, physicalMemory: 8 * gib, desktop: true)
        try require(smallMac.initialQuality == .balanced && smallMac.maximumOverlayPixels <= 2_097_152,
                    "Resource-constrained desktops lost their conservative startup and surface limit")
        var olderDesktop = AdaptiveFXPerformance(profile: smallMac)
        for tick in 0..<600 { olderDesktop.recordGPU(0.025, source: "effects", now: Double(tick) / 60) }
        try require(olderDesktop.presentation.gpuQuality == .minimal,
                    "An older Intel-class desktop lost measured GPU scaling")
        try require(!olderDesktop.allowsSpeedEffects && !olderDesktop.presentation.enhancedEffectsAllowed,
                    "GPU pressure kept expensive Intel Mac effects active")
        var delayed = AdaptiveFXPerformance(profile: smallMac)
        try require(!delayed.allowsSpeedEffects, "Intel Mac started with speed effects enabled")
        for frame in 0..<1000 {
            let now = Double(frame) / 60
            delayed.recordGameplayFrame(seconds: 0.002, now: now)
            delayed.recordGPU(0.002, source: "crt", now: now)
        }
        try require(delayed.allowsSpeedEffects, "Intel Mac could not earn speed effects")
        for frame in 0..<240 {
            delayed.recordGameplayFrame(seconds: 0.002, now: 17 + Double(frame) / 25)
        }
        try require(!delayed.allowsSpeedEffects && !delayed.presentation.bloomAllowed,
                    "Late frames with cheap timer callbacks kept Intel Mac effects active")
        let saving = macResources.underPressure(thermalLevel: 0, lowPower: true, memoryPressure: false)
        mac.setPressure(ceiling: .balanced, framesPerSecond: 30, now: 54, resources: saving)
        try require(!mac.presentation.enhancedEffectsAllowed && mac.presentation.effectHz == 30,
                    "M-series policy ignored explicit power saving")
        print("PASS M-series Macs: full native 6K HDR on 8/24 GiB, timing immunity, real pressure limits and immediate recovery")

        let older = FXDeviceProfile(hasMetal: true, modernGPU: false, enhancedEffectsSupported: false,
                                    processorCount: 2, recommendedWorkingSet: 33_554_432)
        let unavailable = FXDeviceProfile(hasMetal: false, modernGPU: true, enhancedEffectsSupported: true,
                                          processorCount: 8, recommendedWorkingSet: 0)
        try require(older.initialQuality == .minimal && older.maximumQuality == .full,
                    "Older devices must be able to earn higher quality through measurements")
        try require(!older.supportsEnhancedEffects && !unavailable.supportsEnhancedEffects,
                    "Quality must not enable an unsupported rendering path")
        var promotion = AdaptiveFXPerformance(profile: older)
        for tick in 0..<1_800 {
            let now = Double(tick) / 60
            promotion.recordCPU(0.002, now: now)
            promotion.recordGPU(0.002, source: "crt", now: now)
        }
        try require(promotion.presentation.quality == .full, "A capable older device could not recover to full quality")
        print("PASS capability seeds, software fallback and measured promotion on older devices")

        var cpuPressure = AdaptiveFXPerformance(profile: modern)
        var gpuPressure = AdaptiveFXPerformance(profile: modern)
        for tick in 0..<480 {
            let now = Double(tick) / 60
            cpuPressure.recordCPU(0.02, now: now)
            cpuPressure.recordGPU(0.002, source: "crt", now: now)
            gpuPressure.recordCPU(0.002, now: now)
            gpuPressure.recordGPU(0.02, source: "crt", now: now)
        }
        try require(cpuPressure.presentation.cpuQuality == .minimal && cpuPressure.presentation.gpuQuality == .full,
                    "CPU pressure reduced unrelated GPU detail")
        try require(gpuPressure.presentation.gpuQuality == .minimal && gpuPressure.presentation.cpuQuality == .full,
                    "GPU pressure reduced unrelated CPU detail")
        try require(cpuPressure.presentation.bloomScale == 1 && cpuPressure.presentation.trailLimit == 6,
                    "CPU pressure did not select the independent presentation budgets")
        print("PASS independent CPU/GPU pressure and resource budgets")

        var at30 = AdaptiveFXPerformance(profile: modern)
        var at60 = AdaptiveFXPerformance(profile: modern)
        at30.setPressure(ceiling: .full, framesPerSecond: 30, now: 0)
        for tick in 0..<180 {
            let now = Double(tick) / 30
            at30.recordGPU(0.02, source: "crt", now: now)
            at60.recordGPU(0.02, source: "crt", now: now)
        }
        try require(at30.presentation.gpuQuality == .full && at60.presentation.gpuQuality == .minimal,
                    "Pressure thresholds did not follow the requested frame interval")
        try require(at30.presentation.effectHz == 30, "Effects exceeded the presentation target")
        at30.setPressure(ceiling: .minimal, framesPerSecond: 20, now: 10)
        try require(at30.presentation.quality == .minimal && at30.presentation.effectHz == 20,
                    "Thermal pressure was not immediate while paused")
        at30.setPressure(ceiling: .full, framesPerSecond: 60, now: 11)
        for tick in 0..<600 {
            let now = 11 + Double(tick) / 60
            at30.recordCPU(0.002, now: now); at30.recordGPU(0.002, source: "crt", now: now)
        }
        try require(at30.presentation.quality == .minimal, "Restored power caused premature recovery")
        print("PASS frame interval, thermal restriction, effect cadence and slow recovery")

        var aggregate = AdaptiveFXPerformance(profile: modern)
        for tick in 0..<180 {
            let now = Double(tick) / 60
            aggregate.recordGPU(0.008, source: "crt", now: now)
            aggregate.recordGPU(0.008, source: "effects", now: now)
        }
        try require(aggregate.presentation.gpuQuality == .balanced, "Concurrent effect surfaces were budgeted separately")
        aggregate.recordGPU(0.002, source: "crt", now: 10)
        try require(abs(aggregate.gpu.smoothedCost - 0.002) < 0.000001, "Expired GPU work retained pressure after a gap")
        aggregate.recordGPU(.nan, source: "crt", now: 11)
        aggregate.recordCPU(-1, now: 11)
        try require(aggregate.gpu.smoothedCost.isFinite && aggregate.cpu.smoothedCost.isFinite,
                    "Invalid samples corrupted the budget")
        print("PASS concurrent surfaces, stale samples, lifecycle gaps and invalid measurements")

        var noGPU = AdaptiveFXPerformance(profile: unavailable)
        for tick in 0..<1_800 { noGPU.recordCPU(0.001, now: Double(tick) / 60) }
        try require(noGPU.presentation.quality == .minimal, "Measurements exceeded the software capability ceiling")
        let constrainedBudget = AdaptiveFXPerformance(profile: older).presentation
        let scale = constrainedBudget.overlayRenderScale(width: 3_840, height: 2_160, nativeScale: 2)
        try require(scale > 0 && 3_840 * 2_160 * scale * scale <= Double(older.maximumOverlayPixels) + 1,
                    "A large display exceeded the memory-derived surface budget")
        try require(constrainedBudget.overlayRenderScale(width: 200, height: 100, nativeScale: 2) == 1,
                    "Small surfaces did not retain the available visual detail")
        print("PASS unsupported Metal, memory-derived pixel bounds and native scale")

        for (gib, expectedQuality, expectedVoices) in [(2, FXQuality.minimal, 8), (4, .balanced, 12), (8, .full, 24), (16, .full, 32)] {
            let resources = DeviceEffectResources(physicalMemory: UInt64(gib) * 1_073_741_824, processorCount: 8)
            let profile = FXDeviceProfile(hasMetal: true, modernGPU: true, enhancedEffectsSupported: true,
                                          processorCount: 8, recommendedWorkingSet: 8_589_934_592,
                                          physicalMemory: UInt64(gib) * 1_073_741_824)
            try require(profile.maximumQuality == expectedQuality && resources.audioVoiceLimit == expectedVoices,
                        "Physical RAM did not constrain effect surfaces and audio sources")
            var policy = AdaptiveFXPerformance(profile: profile)
            for tick in 0..<1_800 { policy.recordCPU(0.001, now: Double(tick) / 60) }
            try require(policy.presentation.quality.rawValue <= expectedQuality.rawValue,
                        "Fast samples promoted effects beyond the memory ceiling")
            let warning = resources.underPressure(thermalLevel: 0, lowPower: false, memoryPressure: true)
            policy.setPressure(ceiling: .full, framesPerSecond: 60, now: 31, resources: warning)
            try require(!policy.presentation.bloomAllowed && !policy.presentation.enhancedEffectsAllowed
                        && policy.presentation.maximumOverlayPixels <= 262_144
                        && warning.audioVoiceLimit == 6 && warning.rescueVoiceLimit == 2,
                        "Memory pressure retained expensive surfaces or stacked sound layers")
            policy.setPressure(ceiling: .full, framesPerSecond: 60, now: 32, resources: resources)
            try require(policy.presentation.quality == .minimal, "Pressure relief restored effects without measured recovery")
            let thermal = resources.underPressure(thermalLevel: 3, lowPower: false, memoryPressure: false)
            let battery = resources.underPressure(thermalLevel: 0, lowPower: true, memoryPressure: false)
            let cpuBound = resources.limitingAudio(toQuality: 0)
            try require(thermal.audioVoiceLimit <= 6 && thermal.rescueVoiceLimit <= 2
                        && !thermal.enhancedEffectsAllowed && battery.audioVoiceLimit <= 12
                        && battery.rescueVoiceLimit <= 4 && !battery.enhancedEffectsAllowed,
                        "Power and thermal policy did not constrain audio and HDR together")
            try require(cpuBound.audioVoiceLimit <= 6 && cpuBound.rescueVoiceLimit <= 2
                        && cpuBound.maximumOverlayPixels == resources.maximumOverlayPixels,
                        "CPU audio limits changed unrelated GPU memory budgets")
            for thermal in 0...3 {
                for lowPower in [false, true] {
                    for warning in [false, true] {
                        let combined = resources.underPressure(thermalLevel: thermal, lowPower: lowPower, memoryPressure: warning)
                        try require(combined.audioVoiceLimit <= [32, 16, 10, 6][thermal]
                                    && combined.rescueVoiceLimit <= [64, 8, 4, 2][thermal],
                                    "Combined pressure weakened a thermal audio limit")
                    }
                }
            }
        }
        let twoCore = DeviceEffectResources(physicalMemory: 16 * 1_073_741_824, processorCount: 2)
        try require(twoCore.audioVoiceLimit <= 8 && twoCore.rescueVoiceLimit <= 4 && !twoCore.enhancedEffectsAllowed,
                    "Two-core devices retained a large rescue mix or HDR surface")
        print("PASS 2/4/8/16 GiB memory ceilings, audio budgets, pressure release and conservative FX recovery")

        let television = FXDeviceProfile(hasMetal: true, modernGPU: true, enhancedEffectsSupported: true,
                                         processorCount: 6, recommendedWorkingSet: 1_073_741_824, television: true, mobile: true)
        let olderTV = FXDeviceProfile(hasMetal: true, modernGPU: false, enhancedEffectsSupported: true,
                                     processorCount: 2, recommendedWorkingSet: 33_554_432, television: true)
        try require(!AdaptiveFXPerformance(profile: television).presentation.rescueHazeAllowed,
                    "Television enabled a rescue haze")
        try require(television.initialQuality == .balanced && olderTV.initialQuality == .minimal,
                    "TV must reserve capacity before effects have device measurements")
        try require(!television.prefersFixedMobileEffects && !television.supportsEnhancedEffects
                    && !olderTV.supportsEnhancedEffects && modern.supportsEnhancedEffects,
                    "TV full-screen effects policy changed another platform or enabled the costly surface")
        try require(television.maximumOverlayPixels <= 720_000, "TV allowed a desktop-sized soft overlay")
        for quality in FXQuality.allCases {
            let budget = FXPresentationBudget(cpuQuality: quality, gpuQuality: quality)
            try require(budget.televisionPlayfieldScale(nativeScale: 2) == 1,
                        "TV enabled a 4K floating-point playfield")
            try require(budget.televisionPlayfieldScale(nativeScale: 1) == 1,
                        "TV changed a 1080p playfield")
        }
        var tvPressure = AdaptiveFXPerformance(profile: television)
        try require(tvPressure.presentation.televisionBloomAllowed, "TV lost balanced CRT bloom")
        for tick in 0..<180 {
            let now = Double(tick) / 60
            tvPressure.recordCPU(0.002, now: now)
            tvPressure.recordGPU(0.020, source: "crt", now: now)
        }
        try require(!tvPressure.presentation.televisionBloomAllowed,
                    "TV retained bloom after sustained GPU pressure")
        let cpuBoundTV = FXPresentationBudget(cpuQuality: .minimal, gpuQuality: .full)
        try require(!cpuBoundTV.televisionBloomAllowed, "TV retained optional bloom during CPU pressure")
        let reducedCadenceTV = FXPresentationBudget(cpuQuality: .full, gpuQuality: .full, framesPerSecond: 30)
        try require(!reducedCadenceTV.televisionBloomAllowed, "TV restored bloom while presentation remained at 30 Hz")
        for tick in 0..<600 {
            let now = 3 + Double(tick) / 60
            tvPressure.recordCPU(0.002, now: now)
            tvPressure.recordGPU(0.002, source: "crt", now: now)
        }
        try require(!tvPressure.presentation.televisionBloomAllowed, "TV restored bloom before measured recovery")
        for tick in 600..<960 {
            let now = 3 + Double(tick) / 60
            tvPressure.recordCPU(0.002, now: now)
            tvPressure.recordGPU(0.002, source: "crt", now: now)
        }
        try require(tvPressure.presentation.televisionBloomAllowed, "TV could not recover affordable CRT bloom")
        tvPressure.setPressure(ceiling: .minimal, framesPerSecond: 60, now: 20)
        try require(!tvPressure.presentation.televisionBloomAllowed, "TV thermal pressure did not drop bloom immediately")
        print("PASS TV conservative startup, disabled full-screen effects, 4K bounds, bloom removal and measured recovery")
    }
}
