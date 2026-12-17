import AVFoundation
import Foundation
import NxlvKit

extension ModuleMusicPlayer {
    func checkBufferedPlayback() throws {
        var bytes = [UInt8](repeating: 0, count: 1084 + 1024 + 64)
        bytes[950] = 1
        for (index, value) in "M.K.".utf8.enumerated() { bytes[1080 + index] = value }
        bytes[43] = 32; bytes[45] = 64; bytes[49] = 32
        bytes[1084] = 1; bytes[1085] = 172; bytes[1086] = 16
        // End the pattern on row two to exercise repeated tracker restart and crossfade.
        bytes[1102] = 0x0D
        for frame in 0..<64 { bytes[2108 + frame] = UInt8(bitPattern: frame < 32 ? 100 : -100) }
        let module = try ProTrackerModule(data: Data(bytes))
        load(module, url: URL(fileURLWithPath: "/tmp/buffer-fixture.mod"))
        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 512)
        defer { stop(); engine.disableManualRenderingMode() }
        try start()
        synthesisQueue.sync {}
        precondition(sourceNode?.isPlaying == true && scheduledFrames == Int64(bufferedFrameCount * bufferCount))
        let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 512)!
        // A control thread may hold the synthesis lock. Buffered rendering must still complete.
        lock.lock()
        let begin = DispatchTime.now().uptimeNanoseconds
        let status = try engine.renderOffline(512, to: output)
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - begin) / 1_000_000
        // Cover a 140 ms worker stall, beyond the old 93 ms reserve.
        for _ in 0..<11 {
            let bufferedStatus = try engine.renderOffline(512, to: output)
            precondition(bufferedStatus == .success)
        }
        let bufferedEnergy = (0..<Int(output.frameLength)).reduce(0.0) {
            $0 + abs(Double(output.floatChannelData![0][$1]))
        }
        lock.unlock()
        precondition(status == .success)
        precondition(bufferedEnergy > 0.01, "Tracker reserve ran dry during a bounded synthesis stall")
        // The reverse source shares this engine and runs during forward music.
        // A UI command or recorder must never block its render callback.
        rewindAudio.drain()
        var energy = 0.0
        var previousSeconds = 0.0
        for _ in 0..<80 {
            let result = try engine.renderOffline(512, to: output)
            precondition(result == .success)
            synthesisQueue.sync {}
            rewindAudio.drain()
            for channel in 0..<2 {
                for frame in 0..<Int(output.frameLength) {
                    let sample = output.floatChannelData![channel][frame]
                    precondition(sample.isFinite)
                    energy += Double(sample * sample)
                }
            }
            let seconds = sourceSeconds
            precondition(seconds >= previousSeconds - 0.025)
            previousSeconds = seconds
        }
        precondition(energy > 0 && previousSeconds > 0.5 && scheduledFrames > Int64(bufferedFrameCount * bufferCount))
        precondition(previousLoopTail.count == loopCrossfadeFrames)
        // The first loop sample must join the final sample, rather than jump
        // back to the beginning of the saved tail.
        lock.lock()
        previousLoopTail = [(left: -0.7, right: 0.7), (left: 0.3, right: -0.3)]
        loopBlendIndex = 0
        let join = nextSourceFrameLocked()
        lock.unlock()
        precondition(abs(join.left - 0.3) < 0.00001 && abs(join.right + 0.3) < 0.00001)
        engine.stop()
        try resumeOutput()
        synthesisQueue.sync {}
        precondition(sourceNode?.isPlaying == true && engine.isRunning, "Tracker did not restore its queue after engine reset")
        setMuted(true)
        precondition(spatialMixer.outputVolume == 0)
        stop()
        try start()
        synthesisQueue.sync {}
        precondition(scheduledFrames == Int64(bufferedFrameCount * bufferCount) && sourceNode?.isPlaying == true)
        precondition(spatialMixer.outputVolume == 0)
        suspendOutput(spinDownDuration: 0.12)
        precondition(lock.withLock { pauseFadeTotalFrames == Int(sampleRate * 0.12) && outputSuspended })
        precondition(reverb.wetDryMix == 0 && engine.isRunning,
                     "Scene brake retained its long reverb tail or cut before queued PCM could fade")
        try resumeOutput()
        precondition(pauseWorkItem == nil && engine.isRunning,
                     "Rapid fold reactivation left a pending tracker engine stop")
        suspendOutput(spinDownDuration: 0.12)
        suspendOutput(immediately: true)
        precondition(!engine.isRunning && pauseWorkItem == nil && lock.withLock { pauseFadeFrames == 0 },
                     "Backgrounding did not immediately override the tracker brake")
        print("PASS queued MOD playback, finite signal, source clock, refill, loop crossfade, immediate mute and restart; render with synthesis lock held: \(elapsed) ms")
    }
}

extension MusicRewindBuffer {
    func checkBufferedReverse() throws {
        let engine = AVAudioEngine()
        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
        let node = source(format: format)
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 512)
        let input = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 44100)!
        input.frameLength = 44100
        for channel in 0..<2 {
            for frame in 0..<44100 { input.floatChannelData![channel][frame] = Float(sin(Double(frame) * 0.05)) * 0.2 }
        }
        record(input)
        try engine.start()
        precondition(trigger())
        let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 512)!
        lock.lock()
        let began = ProcessInfo.processInfo.systemUptime
        var energy = 0.0
        for _ in 0..<2 {
            let status = try engine.renderOffline(512, to: output)
            precondition(status == .success)
            record(output)
            energy += (0..<512).reduce(0) { $0 + abs(Double(output.floatChannelData![0][$1])) }
        }
        let elapsed = ProcessInfo.processInfo.systemUptime - began
        lock.unlock()
        precondition(energy > 0.01 && elapsed < 0.1, "Reverse audio stopped during a bounded control stall")
        cancel()
        engine.stop()
        engine.disableManualRenderingMode()
        print("PASS buffered reverse audio survives a held history lock without zeroing output")
    }
}

extension SoundEffectPlayer {
    func checkIdleWorkAndHistory() {
        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
        let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1024)!
        output.frameLength = 1024
        let buffers = UnsafeMutableAudioBufferListPointer(output.mutableAudioBufferList)
        for index in voices.indices { fillVoice(index, buffers: buffers, frames: 1024, sampleTime: 0) }
        precondition((0..<1024).allSatisfy { output.floatChannelData![0][$0] == 0 && recentSamplePositions[$0] == Int64($0) })
        voices[1] = Voice(samples: [Float](repeating: 0.1, count: 1024), isActive: true)
        voices[3] = Voice(samples: [Float](repeating: 0.2, count: 1024), isActive: true)
        // Silent sources before and after active sources must not erase the mixed history.
        for index in voices.indices { fillVoice(index, buffers: buffers, frames: 1024, sampleTime: 1024) }
        precondition((1024..<1984).allSatisfy { abs(recentSamples[$0] - 0.18) < 0.00001 })
        precondition(recentSamples[2047] == 0, "Effect endpoint did not fade out")
        silence()
        let source = (0..<1088).map { Float($0 % 17) / 32 }
        voices[0] = Voice(samples: source, isActive: true, gain: 0.5, distanceGain: 0.75)
        level = 0.25
        let start = recentSampleLimit - 317
        fillVoice(0, buffers: buffers, frames: 1024, sampleTime: Double(start))
        for frame in 0..<1024 {
            let slot = (start + frame) % recentSampleLimit
            let history = source[frame] * 0.5 * 0.75
            precondition(recentSamplePositions[slot] == Int64(start + frame))
            precondition(recentSamples[slot] == history && output.floatChannelData![0][frame] == history * 0.25)
        }
        precondition(voices[0].position == 1024 && voices[0].lastSample == recentSamples[(start + 1023) % recentSampleLimit])
        fillVoice(0, buffers: buffers, frames: 64, sampleTime: Double(start + 1024))
        precondition(output.floatChannelData![0][63] == 0 && voices[0].position == 1088)
        // Check two full voices across the wrap with different output and history gains.
        let left = (0..<900).map { Float(($0 % 37) - 18) / 19 }
        let right = (0..<900).map { Float(($0 % 23) - 11) / 17 }
        voices[0] = Voice(samples: left, position: 7, isActive: true, gain: 0.7, distanceGain: 0.83)
        voices[1] = Voice(samples: right, position: 13, isActive: true, gain: 0.47, distanceGain: 0.59)
        level = 0.31
        let wrap = 2 * recentSampleLimit - 107
        for voice in 0...1 {
            fillVoice(voice, buffers: buffers, frames: 512, sampleTime: Double(wrap))
            for frame in 0..<512 {
                let sample = voice == 0 ? left[7 + frame] : right[13 + frame]
                let expected = sample * Float(level) * voices[voice].gain * voices[voice].distanceGain
                precondition(output.floatChannelData![0][frame] == expected, "Spatial output changed")
                let slot = (wrap + frame) % recentSampleLimit
                let a = left[7 + frame] * voices[0].gain * voices[0].distanceGain
                let b = right[13 + frame] * voices[1].gain * voices[1].distanceGain
                precondition(recentSamples[slot] == (voice == 0 ? a : a + b), "Rewind mix changed")
            }
        }
        precondition(voices[0].position == 519 && voices[1].position == 525)
        print("PASS exact spatial gains and two-voice rewind history across the ring boundary")
        silence()
        let begin = DispatchTime.now().uptimeNanoseconds
        for block in 0..<100 {
            for index in voices.indices { fillVoice(index, buffers: buffers, frames: 1024, sampleTime: Double((block + 2) * 1024)) }
        }
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - begin) / 1_000_000 / 100
        print("PASS \(voices.count) silent spatial sources and exact mixed rewind history; idle 1024-frame block: \(elapsed) ms (host debug build)")
    }
}

try ModuleMusicPlayer().checkBufferedPlayback()
let reverseBuffer = MusicRewindBuffer()
try reverseBuffer.checkBufferedReverse()
SoundEffectPlayer().checkIdleWorkAndHistory()

extension SoundEffectPlayer {
    func checkResourceAdmission() {
        let budget = fixedResources!
        precondition(voices.count == budget.audioVoiceLimit)
        library[.yippee] = [Float](repeating: 0.1, count: 44_100)
        rates[.yippee] = 44_100
        let cues = [PositionedSoundCue](repeating: .init(.yippee, at: .init(x: 80, y: 80)), count: 4_000)
        play(cues)
        func rescues() -> Int {
            voices.reduce(0) { $0 + ($1.isActive && $1.isRescue ? 1 : 0) + $1.rescueLayers.count }
        }
        precondition(rescues() == budget.rescueVoiceLimit, "Rescue overflow escaped the device budget")
        for _ in 0..<4_000 { play(samples: [0.1, 0.2], rate: 44_100) }
        play(.timerWarning)
        precondition(voices.filter(\.isActive).count <= budget.audioVoiceLimit)
        precondition(rescues() <= budget.rescueVoiceLimit)
        precondition(voices.contains { $0.isActive && $0.priority == ClassicSoundEffect.timerWarning.presentationPriority },
                     "Stacked effects prevented a warning")
        applyVoiceBudgetLocked(voiceLimit: 6, rescueLimit: 2)
        precondition(voices.filter(\.isActive).count <= 6 && rescues() <= 2,
                     "Pressure failed to trim existing sources and rescue layers")
        precondition(voices.contains { $0.isActive && $0.priority == ClassicSoundEffect.timerWarning.presentationPriority },
                     "Pressure trimmed the warning before decorative effects")
        setVoiceLimit(6)
        for _ in 0..<4_000 { play(samples: [0.1, 0.2], rate: 44_100) }
        precondition(voices.filter(\.isActive).count <= 6, "Later sounds bypassed the reduced admission limit")
        let replay = replayPlayer()
        precondition(replay.requestedVoiceLimit == requestedVoiceLimit && replay.rescueVoiceLimit == rescueVoiceLimit,
                     "Replay discarded the source device's audio budget")
        silence()
        precondition(voices.allSatisfy { !$0.isActive && $0.rescueLayers.isEmpty })
    }
}
for gib in [2, 4, 8, 16] {
    let resources = DeviceEffectResources(physicalMemory: UInt64(gib) * 1_073_741_824, processorCount: 8)
    SoundEffectPlayer(resources: resources).checkResourceAdmission()
    SoundEffectPlayer(resources: resources.underPressure(thermalLevel: 0, lowPower: false, memoryPressure: true)).checkResourceAdmission()
}
print("PASS bounded sources and rescue layers on 2/4/8/16 GiB devices, pressure trimming, warning priority and replay budgets")


extension BufferedAudioSource {
    // Advance the offline clock between worker jobs. AVFoundation can
    // otherwise hold a player lock while the worker schedules a buffer.
    func renderBlock(_ engine: AVAudioEngine, to output: AVAudioPCMBuffer) throws -> AVAudioEngineManualRenderingStatus {
        let result = try returns.sync { try engine.renderOffline(512, to: output) }
        // A drain alone can finish before AVFoundation submits the completion.
        // Count this wait in the render budget. Allow only the current block in flight.
        let rendered = Int(engine.manualRenderingSampleTime) / frames
        let deadline = ProcessInfo.processInfo.systemUptime + 0.1
        let steadyDepth = nodes.count > 1 ? depth + 1 : depth
        while diagnostics.refills < steadyDepth + rendered - 1 {
            precondition(ProcessInfo.processInfo.systemUptime < deadline, "Missing refill at block \(rendered)")
            Thread.sleep(forTimeInterval: 0.0001)
        }
        return result
    }

    func holdWorkerForResumeCheck(entered: DispatchSemaphore, release: DispatchSemaphore) {
        queue.async {
            entered.signal()
            release.wait()
        }
    }
}

extension MusicRewindBuffer {
    func checkIdleCancellationDoesNotWaitForWorker() {
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
        _ = source(format: format)
        let entered = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        bufferedSource!.holdWorkerForResumeCheck(entered: entered, release: release)
        precondition(entered.wait(timeout: .now() + 2) == .success)
        DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(300)) { release.signal() }
        let began = ProcessInfo.processInfo.systemUptime
        cancel(clearHistory: true)
        let elapsed = ProcessInfo.processInfo.systemUptime - began
        precondition(elapsed < 0.1, "Idle rewind cancellation waited for its worker")
        bufferedSource?.drain()
        print("PASS idle rewind cancellation does not wait for its worker")
    }
}
let idleRewind = MusicRewindBuffer()
idleRewind.checkIdleCancellationDoesNotWaitForWorker()

extension ModuleMusicPlayer {
    func checkTempoUpdateDoesNotWaitForSynthesis() throws {
        let completed = DispatchSemaphore(value: 0)
        lock.lock()
        DispatchQueue.global().async {
            self.setTempoScale(0.72)
            completed.signal()
        }
        let result = completed.wait(timeout: .now() + .milliseconds(250))
        lock.unlock()
        if result != .success { _ = completed.wait(timeout: .now() + 2) }
        precondition(result == .success, "Tempo change waited for tracker synthesis")
        precondition(tempoLock.withLock { tempoScale } == 0.72, "Tempo update was lost")
        setTempoScale(0.1)
        precondition(tempoLock.withLock { tempoScale } == 0.5, "Tempo limit changed")
        var bytes = [UInt8](repeating: 0, count: 1084 + 1024 + 64)
        bytes[950] = 1
        for (index, value) in "M.K.".utf8.enumerated() { bytes[1080 + index] = value }
        bytes[43] = 32; bytes[45] = 64; bytes[49] = 32
        bytes[1084] = 1; bytes[1085] = 172; bytes[1086] = 16
        load(try ProTrackerModule(data: Data(bytes)), url: URL(fileURLWithPath: "/tmp/tempo-fixture.mod"))
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
        let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 512)!
        output.frameLength = 512
        let buffers = UnsafeMutableAudioBufferListPointer(output.mutableAudioBufferList)
        setTempoScale(1)
        fill(buffers, frames: 512)
        let normal = sourceFrames
        precondition(scheduledFrames == 512, "The tracker did not publish its first output block")
        setTempoScale(0.5)
        fill(buffers, frames: 512)
        precondition(sourceFrames - normal == 256, "Tempo was not applied to generated music")
        precondition(scheduledFrames == 1024, "Tracker tempo changed the output clock")
        setMuted(true)
        fill(buffers, frames: 512)
        precondition(sourceFrames == normal + 256 && scheduledFrames == 1536,
                     "A muted block must advance only the output clock")
        print("PASS tracker fills publish source and output counts together at both speeds and on mute")
        print("PASS tempo update does not wait for tracker synthesis")
    }
}
try ModuleMusicPlayer().checkTempoUpdateDoesNotWaitForSynthesis()

extension SoundEffectPlayer {
    func checkSuspensionDoesNotWaitForBusyWorker() throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 512)
        try start()
        defer { stop(); engine.disableManualRenderingMode() }
        let entered = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        bufferedSource!.holdWorkerForResumeCheck(entered: entered, release: release)
        precondition(entered.wait(timeout: .now() + 2) == .success)
        DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(300)) { release.signal() }
        let started = ProcessInfo.processInfo.systemUptime
        suspendOutput()
        let elapsed = ProcessInfo.processInfo.systemUptime - started
        precondition(elapsed < 0.1, "Effects suspension waited for a busy PCM worker")
        precondition(outputSuspended && !engine.isRunning, "Effects output did not pause")
        let resumed = DispatchSemaphore(value: 0)
        DispatchQueue.global().async { try? self.resumeOutput(); resumed.signal() }
        precondition(resumed.wait(timeout: .now() + .milliseconds(80)) == .timedOut,
                     "Resume skipped the queued stop")
        precondition(!engine.isRunning, "Engine restarted before stale queued effects were cleared")
        precondition(resumed.wait(timeout: .now() + 2) == .success, "Effects failed to resume")
        precondition(!outputSuspended && engine.isRunning, "Effects output did not resume")
        print("PASS effects suspension does not wait for a busy PCM worker and can resume")
    }

    func checkBufferedEffects() throws {
        let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
        try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 512)
        let tone = (0..<44100).map { Float(sin(Double($0) * 0.05)) * 0.9 }
        for _ in voices.indices { play(samples: tone, rate: 44100, gain: 1) }
        try start()
        defer { stop(); engine.disableManualRenderingMode() }
        let entered = DispatchSemaphore(value: 0)
        let release = DispatchSemaphore(value: 0)
        bufferedSource!.holdWorkerForResumeCheck(entered: entered, release: release)
        precondition(entered.wait(timeout: .now() + 2) == .success)
        DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(300)) { release.signal() }
        let resumeBegan = ProcessInfo.processInfo.systemUptime
        try resumeOutput()
        let resumeElapsed = ProcessInfo.processInfo.systemUptime - resumeBegan
        precondition(resumeElapsed < 0.1, "An active effects engine waited for its busy audio worker")
        print("PASS active effects resume does not wait for a busy audio worker")
        let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 512)!
        let source = bufferedSource!
        for _ in 0..<16 {
            let status = try source.renderBlock(engine, to: output)
            precondition(status == .success)
            bufferedSource?.drain()
        }
        let warmRefills = source.diagnostics.refills
        let queued = source.unconsumedBlockCount()
        guard queued == 5 else {
            print("FAIL expected five effects blocks after warmup. Found \(queued).")
            exit(1)
        }
        print("PASS spatial playback keeps a block for the device render quantum")
        controlLock.lock()
        let began = ProcessInfo.processInfo.systemUptime
        var energy = 0.0
        for _ in 0..<16 {
            let status = try source.renderBlock(engine, to: output)
            precondition(status == .success)
            for frame in 0..<512 {
                let sample = output.floatChannelData![0][frame]
                precondition(sample.isFinite && abs(sample) <= 1.001, "Effect chorus clipped")
                energy += Double(sample * sample)
            }
            bufferedSource?.drain()
        }
        let elapsed = ProcessInfo.processInfo.systemUptime - began
        controlLock.unlock()
        print("Mixed 8192 frames under control contention in \(elapsed * 1000) ms with energy \(energy)")
        precondition(source.diagnostics.refills >= warmRefills + 15, "The worker missed effect refills")
        precondition(energy > 1, "The effect chorus was silent")
        precondition(elapsed < 0.1, "The effect chorus exceeded the 100 ms render budget")
        bufferedSource?.drain()
        library[.explode] = tone
        setNukeActive(true)
        for index in 0..<24 {
            play(.explode, at: GameplaySoundPoint(x: Double(index * 32), y: 20))
        }
        for _ in 0..<12 {
            let status = try source.renderBlock(engine, to: output)
            precondition(status == .success)
            precondition((0..<512).allSatisfy {
                let sample = output.floatChannelData![0][$0]
                return sample.isFinite && abs(sample) <= 1.001
            }, "Mass explosions produced invalid or clipped effects")
            bufferedSource?.drain()
        }
        setNukeActive(false)
        setMuted(true)
        for block in 0..<6 {
            let status = try source.renderBlock(engine, to: output)
            precondition(status == .success)
            bufferedSource?.drain()
            // AVAudioMixerNode ramps a volume change to avoid a discontinuity.
            // Require silence after two blocks (23 ms), including limiter latency.
            if block >= 2 {
                precondition((0..<512).allSatisfy { output.floatChannelData![0][$0] == 0 }, "Mute leaked queued effects beyond its short mixer ramp")
            }
        }
        print("PASS buffered spatial chorus survives control contention, limits peaks and mutes queued PCM")
    }
}
let lifecycleEffects = SoundEffectPlayer(voiceCount: 2)
try lifecycleEffects.checkSuspensionDoesNotWaitForBusyWorker()
let bufferedEffects = SoundEffectPlayer(voiceCount: 24)
try bufferedEffects.checkBufferedEffects()
let callbackEffects = SoundEffectPlayer(voiceCount: 4)
callbackEffects.onPlay = { [weak callbackEffects] _, _, _ in callbackEffects?.setVolume(0.5) }
callbackEffects.play(.builderWarning)
precondition(callbackEffects.volume == 0.5, "Replay callback did not run synchronously outside the effects lock")
print("PASS synchronous replay capture can re-enter effect controls without blocking synthesis")

extension BufferedAudioSource {
    func unconsumedBlockCount() -> Int {
        returns.sync { batches.filter { $0.pending == nodes.count }.count }
    }

    func checkStaggeredEffects() {
        queue.sync {
            // The first callback must schedule the replacement and the extra
            // block. Slower voices can still own all four startup blocks.
            let initial = batches.prefix(depth)
            for batch in initial { batch.pending = nodes.count }
            refillsDue = 1
            for batch in initial.dropLast() {
                guard let free = replacement(afterConsuming: batch) else {
                    preconditionFailure("The leading voice waited for the delayed voice")
                }
                precondition(!initial.contains { $0 === free }, "A delayed voice lost its samples")
                precondition(free.pending == 0, "A pending refill reused a busy buffer")
                free.pending = nodes.count
                if batch === initial.first {
                    guard let extra = takeReplacement() else { preconditionFailure("Missing device block") }
                    precondition(extra !== free && extra.pending == 0)
                    extra.pending = nodes.count
                }
                precondition(takeReplacement() == nil, "The device block was queued twice")
            }
            precondition(replacement(afterConsuming: initial.last!) == nil)
            precondition(refillsDue == 1, "A full pool lost the refill request")
            let released = initial.first!
            precondition(replacement(afterConsuming: released) === released)
            precondition(refillsDue == 0, "The first release did not satisfy the pending refill")
            precondition(replacement(afterConsuming: initial.dropFirst().first!) == nil,
                         "The second player generated a duplicate refill")
        }
        print("PASS staggered voices retain their buffers and service a pending refill exactly once")
    }

    func checkEarlyRequest() {
        queue.sync {
            // Two 512-frame renders at 48 kHz consume about 941 source
            // frames at 44.1 kHz. The next callback can arrive on time.
            consumedEnd = 4096
            requestRefill(played: 4096 + 941)
            precondition(refillsDue == 2 && requestedEarly, "Late completion lost the partial render")
            requestRefill(played: 4096 + 1024)
            precondition(refillsDue == 2 && !requestedEarly, "The next callback repeated a refill")
            requestRefill(played: 4096 + 1791)
            precondition(refillsDue == 3 && !requestedEarly)
            requestRefill(played: 4096 + 2304)
            requestRefill(played: 4096 + 2816)
            precondition(refillsDue == 6 && requestedEarly)
            requestRefill(played: nil)
            precondition(refillsDue == 6 && !requestedEarly, "An unavailable clock repeated a refill")
            requestRefill(played: 4096 + 4096)
            precondition(refillsDue == 7 && !requestedEarly, "A complete block has its own callback")
            requestRefill(played: 4096 + 4096 + 24576)
            precondition(refillsDue == 8 && !requestedEarly, "An old clock increased the playback depth")
        }
        print("PASS late completions request one early refill and skip the duplicate")
    }
}
BufferedAudioSource(label: "test.staggered",
    format: AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!, count: 2) { _, _, _ in
    preconditionFailure("A buffer ownership check should not synthesize audio")
}.checkStaggeredEffects()
BufferedAudioSource(label: "test.partial-render",
    format: AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!, count: 2) { _, _, _ in
    preconditionFailure("A refill count check must not synthesize samples")
}.checkEarlyRequest()

private func checkOfflineEffectClock() throws {
    let engine = AVAudioEngine()
    let input = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
    let output = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2)!
    let source = BufferedAudioSource(label: "test.offline-clock", format: input, count: 2) { _, buffer, _ in
        buffer.floatChannelData![0].update(repeating: 0, count: Int(buffer.frameLength))
    }
    for node in source.nodes {
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: input)
    }
    try engine.enableManualRenderingMode(.offline, format: output, maximumFrameCount: 480)
    try engine.start()
    defer { engine.stop(); engine.disableManualRenderingMode() }
    let buffer = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: 480)!
    // Advance the engine before the effects start. Only the next 10 ms belong to the source.
    let before = try engine.renderOffline(480, to: buffer)
    precondition(before == .success)
    source.start()
    precondition(source.diagnostics.refills == 4, "Effects must start with four blocks")
    let after = try engine.renderOffline(480, to: buffer)
    precondition(after == .success)
    source.stop()
    guard source.playedFrame == 441 else {
        print("FAIL expected 441 source frames after 480 output frames. Got \(source.playedFrame).")
        exit(1)
    }
    source.start()
    let resumed = try engine.renderOffline(480, to: buffer)
    precondition(resumed == .success)
    source.stop()
    precondition(source.playedFrame == 4 * 512 + 441, "The restarted clock included an earlier render")
    print("PASS offline effects count source frames from the start of playback")
}
try checkOfflineEffectClock()

extension BufferedAudioSource {
    func signalWorker(_ ready: DispatchSemaphore) {
        returns.async { ready.signal() }
    }

    func checkDeliveryWhileBusy(_ engine: AVAudioEngine, to output: AVAudioPCMBuffer,
                                release: DispatchSemaphore) throws -> Bool {
        try returns.sync {
            // Keep the completion queue busy while the worker finishes.
            // The fifth block must reach the mixer before this queue returns.
            release.signal()
            effectsWorker!.drain()
            for _ in 0..<3 {
                let result = try engine.renderOffline(512, to: output)
                precondition(result == .success)
            }
            return (0..<512).allSatisfy { output.floatChannelData![0][$0] > 0.01 }
        }
    }
}

private func checkCompletionsDuringSynthesis() throws {
    let engine = AVAudioEngine()
    let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
    let filling = DispatchSemaphore(value: 0)
    let release = DispatchSemaphore(value: 0)
    let source = BufferedAudioSource(label: "test.slow-fill", format: format, count: 2) { index, buffer, frame in
        if index == 0 && frame == 4 * 512 {
            filling.signal()
            _ = release.wait(timeout: .now() + 2)
        }
        buffer.floatChannelData![0].update(repeating: 0.1, count: Int(buffer.frameLength))
    }
    for node in source.nodes {
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
    }
    try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 512)
    try engine.start()
    defer { source.stop(); engine.stop(); engine.disableManualRenderingMode() }
    source.start()
    let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 512)!
    for _ in 0..<2 {
        let status = try engine.renderOffline(512, to: output)
        precondition(status == .success)
    }
    precondition(filling.wait(timeout: .now() + 1) == .success)
    let ready = DispatchSemaphore(value: 0)
    source.signalWorker(ready)
    let responsive = ready.wait(timeout: .now() + 0.1) == .success
    guard responsive else {
        release.signal()
        print("FAIL a slow fill blocked effects completions")
        exit(1)
    }
    guard try source.checkDeliveryWhileBusy(engine, to: output, release: release) else {
        print("FAIL effects delivery waited for the completion queue")
        exit(1)
    }
    source.drain()
    precondition(source.unconsumedBlockCount() == 5)
    let stats = source.diagnostics
    guard (stats.minimumReserveFrames ?? 0) > 0, stats.emptyReserveObservations == 0 else {
        print("FAIL the reserve did not match the samples at delivery")
        exit(1)
    }
    print("PASS effects completions continue while a fill is blocked")
    print("PASS the fifth effects block plays while the completion queue is busy")
}
try checkCompletionsDuringSynthesis()

private func checkEffectsRefillDuringControlWork() throws {
    let engine = AVAudioEngine()
    let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
    let filling = DispatchSemaphore(value: 0)
    let source = BufferedAudioSource(label: "test.busy-controls", format: format, count: 24) { index, buffer, frame in
        let replacement = frame >= 4 * 512
        buffer.floatChannelData![0].update(repeating: replacement && index == 0 ? 0.25 : 0,
                                           count: Int(buffer.frameLength))
        if index == 0 && frame == 4 * 512 { filling.signal() }
    }
    for node in source.nodes {
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
    }
    try engine.enableManualRenderingMode(.offline, format: format, maximumFrameCount: 512)
    try engine.start()
    defer { source.stop(); engine.stop(); engine.disableManualRenderingMode() }
    source.start()
    let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 512)!
    guard try source.renderAcrossBusyControls(engine, to: output, filling: filling) else {
        print("FAIL the first effects refill waited for the control queue")
        exit(1)
    }
    print("PASS 24 voices replace the startup buffers while the control queue is busy")
}

extension BufferedAudioSource {
    fileprivate func renderAcrossBusyControls(_ engine: AVAudioEngine, to output: AVAudioPCMBuffer,
                                              filling: DispatchSemaphore) throws -> Bool {
        // Hold the control queue before any completion can request a refill.
        try queue.sync {
            for block in 0..<5 {
                if block == 2 {
                    guard filling.wait(timeout: .now() + 1) == .success else { return false }
                    effectsWorker!.drain()
                }
                let result = try engine.renderOffline(512, to: output)
                guard result == .success, output.frameLength == 512 else { return false }
            }
            return (0..<512).allSatisfy { output.floatChannelData![0][$0] > 0.01 }
        }
    }
}
try checkEffectsRefillDuringControlWork()

private func checkQueueDiagnostics() throws {
    var stats = AudioBufferStatistics()
    let budget = 3 * 512.0 / 44100
    stats.recordQueueWait(since: 10, until: 20_000_010, reserveSeconds: budget)
    precondition(stats.longestQueueWaitStage == .completion)
    stats.recordQueueWait(since: 10, until: 35_000_010, reserveSeconds: budget, stage: .synthesis)
    precondition(stats.longestQueueWaitStage == .synthesis && stats.queueWaitsOverReserve == 1)
    stats.recordQueueWait(since: 10, until: 39_000_010, reserveSeconds: budget, stage: .delivery)
    stats.recordQueueWait(since: 10, until: 36_000_010, reserveSeconds: budget)
    precondition(stats.longestQueueWaitStage == .delivery && stats.queueWaitsOverReserve == 3)
    let data = try JSONEncoder().encode(stats)
    var legacy = try JSONSerialization.jsonObject(with: data) as! [String: Any]
    legacy.removeValue(forKey: "longestQueueWaitStage")
    let old = try JSONDecoder().decode(AudioBufferStatistics.self, from: JSONSerialization.data(withJSONObject: legacy))
    precondition(old.longestQueueWaitStage == nil && old.queueWaitsOverReserve == 3)
    print("PASS all three waits use the original deadline and older diagnostics still decode")
}
try checkQueueDiagnostics()

extension BufferedAudioSource {
    func checkDetachedCompletion() {
        let engine = AVAudioEngine()
        for node in nodes { engine.attach(node) }
        queue.sync {
            playbackEngine = engine
            running = true
            let batch = batches[0]
            batch.pending = nodes.count
            let token = generation
            let now = DispatchTime.now().uptimeNanoseconds
            consume(batch, token: token - 1, submitted: now)
            precondition(batch.pending == nodes.count)
            engine.detach(nodes[0])
            for _ in nodes { consume(batch, token: token, submitted: now) }
            precondition(!running && generation != token && statistics.refills == 0)
        }
        stopAfterPausingEngine()
        drain()
        start()
        precondition(diagnostics.starts == 0)
    }
}
for count in [1, 4] {
    let format = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!
    BufferedAudioSource(label: "test.detached", format: format, count: count) { _, _, _ in
        preconditionFailure("A detached node requested more samples")
    }.checkDetachedCompletion()
}
print("PASS detached mono and spatial callbacks, stale completions and queued stops")


extension BufferedAudioSource {
    func checkReleasedEngine() {
        queue.sync {
            autoreleasepool {
                let engine = AVAudioEngine()
                engine.attach(nodes[0])
                playbackEngine = engine
                running = true
                batches[0].pending = 1
            }
            precondition(playbackEngine == nil)
            consume(batches[0], token: generation, submitted: DispatchTime.now().uptimeNanoseconds)
            precondition(!running && statistics.refills == 0)
        }
    }
}
BufferedAudioSource(label: "test.owner-release",
    format: AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 1)!) { _, _, _ in
    preconditionFailure("A released engine requested more samples")
}.checkReleasedEngine()
print("PASS queued playback completion after engine release")
