package com.example.guardme

import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.*

/** Single producer. Each delivered PCM copy belongs to the receiver, which must erase it. */
internal class SpeechStream(
    preFrames: Int = 15,
    private val enrollment: Boolean = false,
    private val monitoring: Boolean = false,
    private val adaptive: Boolean = monitoring,
    private val isolate: Boolean = monitoring,
    private val boundary: Boolean = adaptive,
    private val emit: (Segment) -> Unit
) {
    companion object {
        const val RATE = 16000
        const val FRAME = 320
        const val MAX = 300
        private const val START = 3
        private const val END = 21
        private const val TAIL = 8
    }
    data class Segment(val pcm: ByteArray, val start: Long, val end: Long,
                       val ready: Long, val clipped: Int, val limited: Boolean)

    private val ring = ShortArray((preFrames.also { require(it in 10..25) } + START) * FRAME)
    private val clip = ShortArray(MAX * FRAME)
    private val frame = ShortArray(FRAME)
    private var previousSample = 0.0
    private var filtered = 0.0
    private var partial = 0
    private var head = 0
    private var retained = 0
    private var used = 0
    private var attack = 0
    private var quiet = 0
    private var saturated = false
    // Estimate the room before prompting speech. Ignore transient peaks and retain pre-roll.
    // A sustained gain step can look like speech after startup calibration.
    // Use only level history, never a word or a DTW score, to recognize the bed.
    private val bed = DoubleArray(60)
    private var bedCount = 0

    private fun trackBed(level: Double, clean: Boolean) {
        if (!monitoring || (!active && !saturated)) return
        if (bedCount >= bed.size && clean) {
            val low = bed.minOrNull()!!
            val high = bed.maxOrNull()!!
            if (low >= max(7.0, floor * 2) && high <= low * 1.6 &&
                (saturated || (level >= high * 2.8 && sustainedPeak <= high * 1.6))) {
                // A new onset over a stable bed gets the original pre-roll.
                // A capped buffer has already been erased and cannot be reused.
                floor = (low + high) / 2
                if (active) {
                    retained = min(used, ring.size - START * FRAME)
                    clip.copyInto(ring, 0, used - retained, used)
                    head = retained
                    clip.fill(0, 0, used)
                    used = 0
                }
                quiet = 0
                attack = 0
                saturated = false
                sustainedPeak = 0.0
                previousLevel = 0.0
                bedCount = 0
                return
            }
        }
        bed[bedCount++ % bed.size] = if (clean) level else 0.0
    }

    // Local, temporary reference for competing audio. Never teach the persistent
    // floor from a loud voice. Estimate the valleys, not the mean of speech.
    private val recent = DoubleArray(60)
    private val ranked = DoubleArray(60)
    private var received = 0
    private var valley = 0.0
    private fun updateValley(level: Double) {
        recent[received++ % recent.size] = level
        if (received >= recent.size && received % 5 == 0) {
            recent.copyInto(ranked)
            ranked.sort()
            valley = ranked[9]
        }
    }

    private val room = DoubleArray(18)
    private val tailLevels = DoubleArray(END)
    private var measured = 0
    val ready get() = !enrollment || measured == room.size
    private var previousLevel = 0.0
    private var sustainedPeak = 0.0
    var samples = 0L
        private set
    var floor = 8.0
        private set
    val active get() = used > 0

    fun feed(input: ShortArray, count: Int = input.size) {
        require(count in 1..input.size)
        var offset = 0
        while (offset < count) {
            val n = min(FRAME - partial, count - offset)
            input.copyInto(frame, partial, offset, offset + n)
            partial += n
            offset += n
            if (partial == FRAME) {
                partial = 0
                samples += FRAME
                process()
            }
        }
    }

    private fun rememberFrame() {
        frame.copyInto(ring, head)
        head = (head + FRAME) % ring.size
        retained = min(ring.size, retained + FRAME)
    }

    private fun process() {
        var sum = 0.0
        var power = 0.0
        var peak = 0
        for (sample in frame) {
            sum += sample
            power += sample.toDouble() * sample
            peak = max(peak, abs(sample.toInt()))
        }
        val mean = sum / FRAME
        val raw = sqrt(max(0.0, power / FRAME - mean * mean))
        // Rumble-weighted envelope only. Retain the original samples for MFCC.
        val level = if (adaptive) {
            var energy = 0.0
            for (sample in frame) {
                filtered = 0.93 * (filtered + sample - previousSample)
                previousSample = sample.toDouble()
                energy += filtered * filtered
            }
            max(raw * 0.25, sqrt(energy / FRAME))
        } else raw
        var flips = 0
        for (i in 1 until FRAME) if ((frame[i] > mean) != (frame[i-1] > mean)) flips++
        // A high crossing rate alone also describes periodic high-frequency content.
        // Check short-lag structure before treating a frame as broadband noise.
        var broadband = false
        if (flips > FRAME * 0.38) {
            var lag1 = 0.0
            var lag2 = 0.0
            for (i in 2 until FRAME) {
                val value = frame[i] - mean
                lag1 += value * (frame[i-1] - mean)
                lag2 += value * (frame[i-2] - mean)
            }
            broadband = max(abs(lag1), abs(lag2)) < 0.30 * FRAME * raw * raw
        }
        val impulse = peak - abs(mean) > 10 * raw
        val samplingRoom = !ready
        if (samplingRoom) {
            room[measured++] = level
            if (ready) {
                room.sort()
                floor = room[room.size / 2].coerceAtLeast(3.0)
                room.fill(0.0)
            }
        }
        if (boundary) updateValley(level)
        trackBed(level, !impulse && !broadband)
        val onset = !samplingRoom && !impulse && !broadband && level >= max(12.0, floor * 2.8)
        // A single click cannot set the reference peak. Avoid holding a segment
        // indefinitely on low-frequency fan noise or microphone gain recovery.
        if (enrollment && (active || onset)) {
            val clean = if (impulse || broadband) 0.0 else level
            sustainedPeak = max(sustainedPeak, min(previousLevel, clean))
            previousLevel = clean
        } else {
            previousLevel = 0.0
            sustainedPeak = 0.0
        }
        val release = if (enrollment) max(floor * 2.0, sustainedPeak * (if (adaptive) 0.16 else 0.10)) else floor * 1.6
        // Only use a relative endpoint after a sustained rise. A uniform vowel
        // must still reach the cap instead of becoming a new noise floor.
        val localRelease = if (boundary && (active || saturated) && valley > floor * 2.8) {
            min(sustainedPeak * 0.32, ranked[30] * 2.8)
        } else 0.0
        val hold = !impulse && !broadband && level >= max(7.0, max(release, localRelease))

        if (saturated) {
            // Recover on a new attack over variable dialogue even if a full
            // uninterrupted quiet interval was unavailable. Never emit the cap.
            if (boundary && bedCount >= 30 && valley > 0 && onset &&
                level >= max(valley * 3.5, ranked[45] * 2.0)) {
                saturated = false
                quiet = 0
                bedCount = 0
                sustainedPeak = 0.0
                previousLevel = 0.0
            }
        }
        if (saturated) {
            if (boundary) rememberFrame()
            if (adaptive && !hold) tailLevels[quiet] = level
            quiet = if (hold) 0 else quiet + 1
            if (quiet >= END) {
                if (adaptive) {
                    // A loud, capped segment can leave a sustained tail above the old
                    // onset but below release. Only calibrate from a stable quiet run.
                    tailLevels.sort()
                    if (tailLevels[END-3] <= tailLevels[2] * 1.6)
                        floor = max(floor, tailLevels[END/2])
                    tailLevels.fill(0.0)
                    sustainedPeak = 0.0
                    previousLevel = 0.0
                }
                saturated = false
                bedCount = 0
                quiet = 0
            }
            return
        }
        if (active) {
            frame.copyInto(clip, used)
            used += FRAME
            if (enrollment && !hold) tailLevels[quiet] = level
            quiet = if (hold) 0 else quiet + 1
            if (quiet >= END) complete(false)
            else if (used == clip.size) complete(true)
            return
        }
        rememberFrame()
        attack = if (onset) attack + 1 else 0
        // Freeze on likely speech. Bound upward drift on sustained non-speech.
        if (!samplingRoom && !impulse && !onset && (broadband || level < max(12.0, floor * 1.6))) {
            val target = level.coerceIn(3.0, floor * 2.0)
            floor += (target - floor) * if (target > floor) 0.10 else 0.18
        }
        if (attack == START) {
            val begin = (head - retained + ring.size) % ring.size
            val first = min(retained, ring.size - begin)
            ring.copyInto(clip, 0, begin, begin + first)
            ring.copyInto(clip, first, 0, retained - first)
            used = retained
            head = 0
            retained = 0
            ring.fill(0)
            attack = 0
        }
    }

    // One interval around a prominent sustained foreground sound. Do not search
    // for a better score, split words on internal pauses or retry a rejected match.
    private fun bounds(frames: Int): IntRange {
        val all = 0 until frames
        if (frames < 75) return all
        val envelope = DoubleArray(frames) { f ->
            var sum = 0.0
            var sq = 0.0
            for (i in f * FRAME until (f+1) * FRAME) {
                val v = clip[i].toDouble()
                sum += v
                sq += v*v
            }
            sqrt(max(0.0, sq/FRAME - (sum/FRAME).pow(2)))
        }
        val sorted = envelope.sortedArray()
        val peak = sorted[frames-4]
        val base = sorted[frames/4]
        if (peak < max(12.0, base * 4)) return all
        val cut = max(base * 2, peak * 0.18)
        var first = frames
        var last = -1
        for (i in 1 until frames) if (min(envelope[i], envelope[i-1]) >= cut) {
            first = min(first, i-1)
            last = i
        }
        if (last - first < 8) return all
        return max(0, first - 10)..min(frames-1, last + 10)
    }

    private fun complete(limited: Boolean) {
        val n = used - max(0, quiet - TAIL) * FRAME
        val range = if (isolate && !limited) bounds(n / FRAME) else 0 until n / FRAME
        val offset = range.first * FRAME
        val length = (range.last + 1) * FRAME - offset
        val start = samples - used + offset
        var clipped = 0
        for (i in 0 until n) if (abs(clip[i].toInt()) >= 32760) clipped++
        val pcm = ByteArray(length * 2)
        ByteBuffer.wrap(pcm).order(ByteOrder.LITTLE_ENDIAN).asShortBuffer().put(clip, offset, length)
        clip.fill(0, 0, used)
        used = 0
        bedCount = 0
        saturated = limited
        if (!limited) {
            if (enrollment) {
                // Use only the completed 420 ms quiet run, never an internal pause.
                // A gain change can leave post-speech noise above the old onset
                // threshold but below the previous speaker peak's release level.
                tailLevels.sort()
                floor = max(floor, tailLevels[END / 2])
                tailLevels.fill(0.0)
                sustainedPeak = 0.0
                previousLevel = 0.0
            }
            quiet = 0
        }
        emit(Segment(pcm, start, start + length, samples, clipped, limited))
    }

    /** Stop, discontinuity or revoked permission discards all unfinished audio. */
    fun clear() {
        filtered = 0.0
        previousSample = 0.0
        received = 0
        valley = 0.0
        recent.fill(0.0)
        ranked.fill(0.0)
        frame.fill(0)
        ring.fill(0)
        clip.fill(0)
        partial = 0
        head = 0
        retained = 0
        used = 0
        attack = 0
        quiet = 0
        saturated = false
        bedCount = 0
        bed.fill(0.0)
        room.fill(0.0)
        measured = 0
        tailLevels.fill(0.0)
        previousLevel = 0.0
        sustainedPeak = 0.0
        floor = 8.0
    }
}
