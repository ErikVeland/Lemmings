import Foundation
import Metal
#if canImport(NxlvKit)
import NxlvKit
#endif

/// Capabilities select the platform budget. System pressure can constrain it.
public struct FXDeviceProfile: Sendable {
    public let desktop: Bool
    public let prefersFullDesktopEffects: Bool
    public let prefersFixedMobileEffects: Bool
    public let initialQuality: FXQuality
    public let maximumQuality: FXQuality
    public let supportsEnhancedEffects: Bool
    public let maximumOverlayPixels: Int

    public init(hasMetal: Bool, modernGPU: Bool, enhancedEffectsSupported: Bool,
                processorCount: Int, recommendedWorkingSet: UInt64, television: Bool = false,
                physicalMemory: UInt64 = .max, desktop: Bool = false,
                mobile: Bool = false, foldable: Bool = false) {
        self.desktop = desktop
        prefersFullDesktopEffects = desktop && hasMetal && modernGPU
        prefersFixedMobileEffects = mobile && !television && hasMetal && (modernGPU || foldable)
        let resources = DeviceEffectResources(physicalMemory: physicalMemory, processorCount: processorCount)
        maximumQuality = prefersFixedMobileEffects ? .full
            : hasMetal ? FXQuality(rawValue: resources.qualityCeiling)! : .minimal
        // TV omits the extra full-screen speed and cinematic explosion surface.
        supportsEnhancedEffects = prefersFixedMobileEffects
            || (hasMetal && enhancedEffectsSupported && resources.enhancedEffectsAllowed && !television)
        let seed: FXQuality = prefersFixedMobileEffects ? .full
            : !hasMetal || processorCount <= 2 ? .minimal : (modernGPU && !television ? .full : .balanced)
        initialQuality = FXQuality(rawValue: min(seed.rawValue, maximumQuality.rawValue))!
        // Reserve capacity for simultaneous surfaces, textures and the game itself.
        let pixels: UInt64 = recommendedWorkingSet > 0 ? recommendedWorkingSet / 64
            : prefersFullDesktopEffects ? 33_554_432 : 1_048_576
        // All M-series Macs retain native 5K/6K effects, including 8 GiB models.
        let roomyDesktop = prefersFullDesktopEffects
        let surfaceLimit = roomyDesktop ? 33_554_432 : resources.maximumOverlayPixels
        let pixelBudget = Int(min(UInt64(surfaceLimit), max(262_144, pixels)))
        maximumOverlayPixels = min(television ? 720_000 : surfaceLimit, pixelBudget)
    }

    public static func detect(device: MTLDevice?, mobile: Bool, television: Bool = false, foldable: Bool = false,
                              allowFixedMobileEffects: Bool = true) -> Self {
        let cores = ProcessInfo.processInfo.processorCount
        #if targetEnvironment(simulator)
        let simulator = true
        #else
        let simulator = false
        #endif
        return Self(hasMetal: device != nil, modernGPU: device?.supportsFamily(.apple7) == true,
                    enhancedEffectsSupported: allowsEnhancedEffects(hasMetal: device != nil, mobile: mobile,
                        processorCount: cores, supportsApple4: device?.supportsFamily(.apple4) == true, simulator: simulator),
                    processorCount: cores, recommendedWorkingSet: device?.recommendedMaxWorkingSetSize ?? 0,
                    television: television, physicalMemory: ProcessInfo.processInfo.physicalMemory,
                    desktop: !mobile && !television, mobile: mobile && allowFixedMobileEffects, foldable: foldable)
    }

    /// Simulator exposes an Apple 2-like translation layer, not the named phone's GPU.
    static func allowsEnhancedEffects(hasMetal: Bool, mobile: Bool, processorCount: Int,
                                      supportsApple4: Bool, simulator: Bool) -> Bool {
        hasMetal && (!mobile || (processorCount > 2 && (supportsApple4 || simulator)))
    }
}

/// Soft effects scale independently of the sharp playfield and selection outline.
public struct FXPresentationBudget: Sendable {
    public let cpuQuality: FXQuality
    public let gpuQuality: FXQuality
    public let framesPerSecond: Double
    public let maximumOverlayPixels: Int
    public let enhancedEffectsAllowed: Bool
    private let effectsFollowCPU: Bool
    private var effectsQuality: FXQuality { effectsFollowCPU ? quality : gpuQuality }
    public var bloomAllowed: Bool { effectsQuality != .minimal }

    public var quality: FXQuality { FXQuality(rawValue: min(cpuQuality.rawValue, gpuQuality.rawValue))! }
    public var rescueHazeAllowed: Bool { enhancedEffectsAllowed && quality == .full && framesPerSecond >= 60 }
    public var bloomScale: Double { gpuQuality.bloomScale }
    public var overlayScale: Double { gpuQuality.overlayScale }
    public var effectHz: Double { min(framesPerSecond, effectsQuality.effectHz) }
    public var trailLimit: Int { cpuQuality.trailLimit }
    public var trailEchoLimit: Int { cpuQuality.trailEchoLimit }
    public var explosionLimit: Int { gpuQuality.explosionLimit }
    /// TV keeps native menu/HUD lettering without a 4K floating-point playfield.
    public func televisionPlayfieldScale(nativeScale: Double) -> Double {
        guard nativeScale.isFinite, nativeScale > 0 else { return 1 }
        return min(1, nativeScale)
    }
    /// Drop optional bloom under pressure or when presentation cannot sustain 60 Hz.
    public var televisionBloomAllowed: Bool { quality != .minimal && framesPerSecond >= 60 }

    public init(cpuQuality: FXQuality, gpuQuality: FXQuality, framesPerSecond: Double = 60,
                maximumOverlayPixels: Int = 8_388_608, enhancedEffectsAllowed: Bool = true, effectsFollowCPU: Bool = true) {
        self.cpuQuality = cpuQuality; self.gpuQuality = gpuQuality
        self.effectsFollowCPU = effectsFollowCPU
        self.framesPerSecond = framesPerSecond.isFinite ? max(1, min(60, framesPerSecond)) : 60
        self.maximumOverlayPixels = max(1, maximumOverlayPixels)
        // Desktop effects keep submitting smaller frames so GPU recovery remains measurable.
        self.enhancedEffectsAllowed = enhancedEffectsAllowed && (!effectsFollowCPU || min(cpuQuality.rawValue, gpuQuality.rawValue) > FXQuality.minimal.rawValue)
    }

    public func overlayRenderScale(width: Double, height: Double, nativeScale: Double) -> Double {
        guard width.isFinite, height.isFinite, nativeScale.isFinite,
              width > 0, height > 0, nativeScale > 0 else { return 1 }
        return min(nativeScale * overlayScale, sqrt(Double(maximumOverlayPixels) / width / height))
    }
}

/// Fixed-quality devices can use a separate budget for optional effects.
public struct AdaptiveFXPerformance: Sendable {
    public let profile: FXDeviceProfile
    public private(set) var cpu: AdaptiveFXQuality
    public private(set) var gpu: AdaptiveFXQuality
    private var ceiling: FXQuality
    private var framesPerSecond: Double = 60
    private var maximumOverlayPixels: Int
    private var enhancedEffectsAllowed: Bool
    private let tracksFrameCost: Bool
    private var cpuCosts: [String: (seconds: Double, at: Double)] = [:]
    private var gpuCosts: [String: (seconds: Double, at: Double)] = [:]

    public init(profile: FXDeviceProfile, adaptFixedEffects: Bool = false) {
        self.profile = profile; ceiling = profile.maximumQuality
        tracksFrameCost = adaptFixedEffects || (!profile.prefersFullDesktopEffects && !profile.prefersFixedMobileEffects)
        maximumOverlayPixels = profile.maximumOverlayPixels
        enhancedEffectsAllowed = profile.supportsEnhancedEffects
        cpu = AdaptiveFXQuality(initial: profile.initialQuality)
        gpu = AdaptiveFXQuality(initial: profile.initialQuality)
    }

    /// Older Macs enable speed trails and the full-screen overlay after both budgets reach full quality.
    public var allowsSpeedEffects: Bool {
        !profile.desktop || profile.prefersFullDesktopEffects || (cpu.quality == .full && gpu.quality == .full)
    }

    private var lastGameplayFrameStart: Double?

    public mutating func recordGameplayFrame(seconds: Double, now: Double) {
        guard seconds.isFinite, seconds >= 0, now.isFinite else { return }
        let start = now - seconds
        let interval = lastGameplayFrameStart.map { start - $0 } ?? 0
        lastGameplayFrameStart = start
        // AppKit can spend time drawing and handling input between timer callbacks.
        let late = interval > 0 && interval <= 1 ? max(0, interval - 1 / framesPerSecond) : 0
        recordCPU(max(seconds, late), now: now)
    }

    public var presentation: FXPresentationBudget {
        FXPresentationBudget(cpuQuality: cpu.quality, gpuQuality: gpu.quality,
                             framesPerSecond: framesPerSecond, maximumOverlayPixels: maximumOverlayPixels,
                             enhancedEffectsAllowed: enhancedEffectsAllowed, effectsFollowCPU: !profile.prefersFullDesktopEffects)
    }

    public mutating func setPressure(ceiling: FXQuality, framesPerSecond: Double, now: Double,
                                    resources: DeviceEffectResources? = nil) {
        guard now.isFinite, framesPerSecond.isFinite, framesPerSecond > 0 else { return }
        self.framesPerSecond = min(60, framesPerSecond)
        if profile.prefersFixedMobileEffects && !tracksFrameCost {
            // Keep the same visual quality on capable iOS devices. Only an
            // emergency can temporarily suspend the extra Metal surface.
            let emergency = resources?.requiresVisualEmergencyBudget == true
            self.ceiling = emergency ? .minimal : .full
            maximumOverlayPixels = emergency ? min(profile.maximumOverlayPixels, 262_144) : profile.maximumOverlayPixels
            enhancedEffectsAllowed = profile.supportsEnhancedEffects && !emergency
            cpu = AdaptiveFXQuality(initial: self.ceiling)
            gpu = AdaptiveFXQuality(initial: self.ceiling)
            return
        }
        self.ceiling = FXQuality(rawValue: min(profile.maximumQuality.rawValue, ceiling.rawValue, resources?.qualityCeiling ?? 2))!
        let resourcePixels = resources?.maximumOverlayPixels ?? profile.maximumOverlayPixels
        // Memory warnings use the small emergency surface on every platform.
        maximumOverlayPixels = profile.prefersFullDesktopEffects && resourcePixels > 262_144
            ? profile.maximumOverlayPixels : min(profile.maximumOverlayPixels, resourcePixels)
        enhancedEffectsAllowed = profile.supportsEnhancedEffects && (resources?.enhancedEffectsAllowed ?? true)
        if profile.prefersFullDesktopEffects && !tracksFrameCost {
            // M-series Macs use full effects unless explicit resource pressure limits them.
            // Restore immediately when that pressure clears, including while paused.
            cpu = AdaptiveFXQuality(initial: self.ceiling)
            gpu = AdaptiveFXQuality(initial: self.ceiling)
        } else {
            cpu.restrict(to: self.ceiling, now: now); gpu.restrict(to: self.ceiling, now: now)
        }
    }

    public mutating func recordCPU(_ seconds: Double, source: String = "frame", now: Double) {
        guard seconds.isFinite, seconds >= 0, now.isFinite else { return }
        guard tracksFrameCost else { return }
        cpuCosts = cpuCosts.filter { now >= $0.value.at && now - $0.value.at < 0.5 }
        cpuCosts[source] = (seconds, now)
        cpu.observe(cpuSeconds: cpuCosts.values.reduce(0) { $0 + $1.seconds }, gpuSeconds: 0, now: now,
                    ceiling: ceiling, framesPerSecond: framesPerSecond)
    }

    public mutating func recordGPU(_ seconds: Double, source: String, now: Double) {
        guard seconds.isFinite, seconds >= 0, now.isFinite else { return }
        guard tracksFrameCost else { return }
        // Completion samples are estimates of active surface cost, not end-to-end latency.
        gpuCosts = gpuCosts.filter { now >= $0.value.at && now - $0.value.at < 0.5 }
        gpuCosts[source] = (seconds, now)
        gpu.observe(cpuSeconds: 0, gpuSeconds: gpuCosts.values.reduce(0) { $0 + $1.seconds }, now: now,
                    ceiling: ceiling, framesPerSecond: framesPerSecond)
    }
}
