package com.vmtst.oc_pocket

import android.content.Context
import android.media.AudioAttributes
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import androidx.annotation.RequiresApi
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlin.math.max
import kotlin.math.roundToInt

/**
 * Port of dsh-Go's Android FeelPlugin haptic engine (no sounds).
 * Plays the same beat grammar with composition primitives, tuned clicks,
 * amplitude waveforms or predefined effects, whichever the motor supports.
 */
class FeelChannel(messenger: BinaryMessenger, context: Context) : MethodChannel.MethodCallHandler {
    private val methods = MethodChannel(messenger, "oc_pocket/feel").also { it.setMethodCallHandler(this) }
    private val vibrator: Vibrator? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
        context.getSystemService(VibratorManager::class.java)?.defaultVibrator
    } else {
        @Suppress("DEPRECATION")
        context.getSystemService(Vibrator::class.java)
    }
    private val patterns = HashMap<String, List<Beat>>()
    private val plans = HashMap<String, List<Step>>()
    private var primitives: Primitives? = null
    private var motor: Motor? = null
    private val later = Handler(Looper.getMainLooper())
    private var lastHaptic: String? = null
    private var lastHapticUntil = 0L
    private var strength = 1f

    private data class Beat(val at: Int, val intensity: Float, val sharpness: Float, val swell: Int)
    private class Step(val at: Int, val effect: VibrationEffect, val length: Int = 0)
    private enum class Motor { COMPOSED, TUNED, AMPLITUDE, BASIC }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "probe" -> {
                val usable = vibrator?.takeIf { Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && it.hasVibrator() }
                result.success(
                    mapOf(
                        "haptics" to (usable != null),
                        "sounds" to false,
                        "motor" to when {
                            usable != null && amplitudeControlled(usable) -> "amplitude"
                            else -> "basic"
                        },
                    )
                )
            }
            "patterns" -> {
                (call.arguments as? Map<*, *>)?.let(::setPatterns)
                result.success(null)
            }
            "haptic" -> {
                val map = call.arguments as? Map<*, *>
                val name = (call.arguments as? String) ?: (map?.get("name") as? String)
                (map?.get("strength") as? Number)?.let { updateStrength(it.toFloat()) }
                if (name != null && strength > 0f) vibrate(name)
                result.success(null)
            }
            "strength" -> {
                (call.arguments as? Number)?.let { updateStrength(it.toFloat()) }
                result.success(null)
            }
            "load", "play", "stop" -> result.success(null)
            "stopPending" -> {
                later.removeCallbacksAndMessages(null)
                lastHaptic = null
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun setPatterns(raw: Map<*, *>) {
        patterns.clear()
        plans.clear()
        for ((name, beats) in raw) {
            if (name !is String || beats !is List<*>) continue
            patterns[name] = beats.mapNotNull { beat ->
                val values = (beat as? List<*>)?.map { (it as? Number)?.toFloat() ?: return@mapNotNull null }
                if (values == null || values.size != 4) return@mapNotNull null
                Beat(values[0].roundToInt(), values[1].coerceIn(0f, 1f), values[2].coerceIn(0f, 1f), values[3].roundToInt())
            }.sortedBy { it.at }
        }
    }

    private fun updateStrength(value: Float) {
        val next = value.coerceIn(0f, 1f)
        if (next != strength) {
            strength = next
            plans.clear()
        }
    }

    private fun vibrate(name: String) {
        val v = vibrator ?: return
        if (strength <= 0f || Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val steps = plans.getOrPut(name) { plan(v, patterns[name] ?: return) ?: return }
        later.removeCallbacksAndMessages(null)
        val start = SystemClock.uptimeMillis()
        for (step in steps) {
            if (step.at <= 0) {
                vibrateNow(v, step.effect)
            } else {
                later.postAtTime({
                    vibrateNow(v, step.effect)
                    lastHapticUntil = max(lastHapticUntil, SystemClock.uptimeMillis() + step.length + 150)
                }, name, start + step.at)
            }
        }
        lastHaptic = name
        lastHapticUntil = start + (patterns[name]?.maxOfOrNull { it.at + it.swell } ?: 0) + 150
    }

    private fun vibrateNow(vibrator: Vibrator, effect: VibrationEffect) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            vibrator.vibrate(effect, VibrationAttributes.createForUsage(VibrationAttributes.USAGE_TOUCH))
        } else {
            @Suppress("DEPRECATION")
            vibrator.vibrate(effect, TOUCH)
        }
    }

    private fun motor(v: Vibrator): Motor = motor ?: when {
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && Primitives(v).also { primitives = it }.crisp -> Motor.COMPOSED
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && tunedClicks(v) -> Motor.TUNED
        v.hasAmplitudeControl() -> Motor.AMPLITUDE
        else -> Motor.BASIC
    }.also { motor = it }

    @RequiresApi(Build.VERSION_CODES.R)
    private fun tunedClicks(v: Vibrator) = v.areEffectsSupported(*TUNED_CLICKS).all {
        it == Vibrator.VIBRATION_EFFECT_SUPPORT_YES
    }

    private fun amplitudeControlled(v: Vibrator): Boolean =
        try {
            v.hasAmplitudeControl()
        } catch (_: Throwable) {
            false
        }

    private fun plan(v: Vibrator, beats: List<Beat>): List<Step>? {
        if (beats.isEmpty() || strength <= 0f) return null
        if (amplitudeControlled(v)) return listOf(Step(0, waveform(beats)))
        return listOf(Step(0, basicWaveform(beats)))
    }

    @RequiresApi(Build.VERSION_CODES.Q)
    private fun tuned(v: Vibrator, beats: List<Beat>): List<Step>? {
        val steps = ArrayList<Step>()
        for ((index, beat) in beats.withIndex()) {
            if (beat.swell > 0) {
                if (!v.hasAmplitudeControl()) continue
                val end = beats.getOrNull(index + 1)?.at ?: (beat.at + beat.swell)
                val length = minOf(beat.swell, end - beat.at)
                if (length > 0) steps.add(Step(beat.at, waveform(listOf(beat.copy(at = 0, swell = length))), length))
            } else {
                val scaled = beat.intensity * strength
                val id = when {
                    scaled < 0.55f -> VibrationEffect.EFFECT_TICK
                    scaled < 0.8f -> VibrationEffect.EFFECT_CLICK
                    else -> VibrationEffect.EFFECT_HEAVY_CLICK
                }
                steps.add(Step(beat.at, VibrationEffect.createPredefined(id)))
            }
        }
        return steps.ifEmpty { null }
    }

    @RequiresApi(Build.VERSION_CODES.S)
    private class Primitives(v: Vibrator) {
        private val ids = intArrayOf(
            VibrationEffect.Composition.PRIMITIVE_CLICK,
            VibrationEffect.Composition.PRIMITIVE_TICK,
            VibrationEffect.Composition.PRIMITIVE_THUD,
            VibrationEffect.Composition.PRIMITIVE_LOW_TICK,
            VibrationEffect.Composition.PRIMITIVE_QUICK_RISE,
            VibrationEffect.Composition.PRIMITIVE_SLOW_RISE,
        )
        private val supported = ids.zip(v.arePrimitivesSupported(*ids).toList()).toMap()
        private val lengths = ids.zip(v.getPrimitiveDurations(*ids).toList()).toMap()
        fun has(id: Int) = supported[id] == true
        fun length(id: Int) = lengths[id] ?: 0
        val crisp get() = has(VibrationEffect.Composition.PRIMITIVE_CLICK) && has(VibrationEffect.Composition.PRIMITIVE_TICK)
    }

    @RequiresApi(Build.VERSION_CODES.S)
    private fun composed(v: Vibrator, beats: List<Beat>): VibrationEffect? {
        val kit = primitives ?: Primitives(v).also { primitives = it }
        val click = VibrationEffect.Composition.PRIMITIVE_CLICK
        val tick = VibrationEffect.Composition.PRIMITIVE_TICK
        if (!kit.crisp) return null
        fun tap(beat: Beat): Pair<Int, Float> {
            val light = beat.intensity < 0.45f
            val round = beat.sharpness < 0.5f
            val id = when {
                round && light && kit.has(VibrationEffect.Composition.PRIMITIVE_LOW_TICK) ->
                    VibrationEffect.Composition.PRIMITIVE_LOW_TICK
                round && !light && kit.has(VibrationEffect.Composition.PRIMITIVE_THUD) ->
                    VibrationEffect.Composition.PRIMITIVE_THUD
                light -> tick
                else -> click
            }
            val base = if (light) beat.intensity * 1.8f else beat.intensity
            return id to (base.coerceIn(0f, 1f) * strength).coerceIn(0.01f, 1f)
        }
        val composition = VibrationEffect.startComposition()
        var cursor = 0
        var added = 0
        for ((index, beat) in beats.withIndex()) {
            val (id, scale, start) = if (beat.swell > 0) {
                val rise = if (beat.swell >= 250) VibrationEffect.Composition.PRIMITIVE_SLOW_RISE else VibrationEffect.Composition.PRIMITIVE_QUICK_RISE
                if (!kit.has(rise)) continue
                val from = max(beat.at, beat.at + beat.swell - kit.length(rise))
                val next = beats.getOrNull(index + 1)
                if (next != null && max(cursor, from) + kit.length(rise) > next.at) continue
                Triple(rise, (beat.intensity.coerceIn(0f, 1f) * strength).coerceIn(0.01f, 1f), from)
            } else {
                val (id, scale) = tap(beat)
                Triple(id, scale, beat.at)
            }
            composition.addPrimitive(id, scale, max(0, start - cursor))
            cursor = max(cursor, start) + kit.length(id)
            added++
        }
        return if (added == 0) null else composition.compose()
    }

    private fun waveform(beats: List<Beat>): VibrationEffect {
        val timings = ArrayList<Long>()
        val amplitudes = ArrayList<Int>()
        var cursor = 0
        fun hold(ms: Int, amplitude: Int) {
            if (ms <= 0) return
            timings.add(ms.toLong())
            amplitudes.add(amplitude)
            cursor += ms
        }
        for (beat in beats) {
            hold(beat.at - cursor, 0)
            if (beat.swell > 0) {
                val steps = 4
                val each = max(1, beat.swell / steps)
                for (step in 1..steps) hold(each, amplitude(beat.intensity * step / steps))
            } else {
                val base = if (beat.sharpness >= 0.5f) 12 else 22
                val length = max(5, (base * (0.55f + 0.45f * strength)).roundToInt())
                hold(length, amplitude(beat.intensity))
            }
        }
        return VibrationEffect.createWaveform(timings.toLongArray(), amplitudes.toIntArray(), -1)
    }

    private fun basicWaveform(beats: List<Beat>): VibrationEffect {
        val timings = ArrayList<Long>()
        var cursor = 0
        fun hold(ms: Int) {
            if (ms <= 0) return
            timings.add(ms.toLong())
            cursor += ms
        }
        for (beat in beats) {
            hold(beat.at - cursor)
            val power = (beat.intensity * strength).coerceIn(0f, 1f)
            val pulse = if (beat.swell > 0) {
                max(10, (beat.swell * (0.45f + 0.55f * strength)).roundToInt())
            } else {
                val base = if (beat.sharpness >= 0.5f) 18 else 30
                max(5, (base * (0.35f + 0.65f * power)).roundToInt())
            }
            hold(pulse)
        }
        return VibrationEffect.createWaveform(timings.toLongArray(), -1)
    }

    private fun amplitude(intensity: Float): Int {
        if (intensity <= 0f || strength <= 0f) return 0
        return (intensity.coerceIn(0f, 1f) * strength * 255).roundToInt().coerceIn(1, 255)
    }

    private fun predefined(beats: List<Beat>): VibrationEffect? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return null
        val taps = beats.filter { it.swell == 0 }
        val strongest = taps.maxOfOrNull { it.intensity * strength } ?: return null
        val id = when {
            taps.size > 1 -> VibrationEffect.EFFECT_DOUBLE_CLICK
            strongest >= 0.75f -> VibrationEffect.EFFECT_HEAVY_CLICK
            strongest >= 0.45f -> VibrationEffect.EFFECT_CLICK
            else -> VibrationEffect.EFFECT_TICK
        }
        return VibrationEffect.createPredefined(id)
    }

    companion object {
        private val TUNED_CLICKS = intArrayOf(
            VibrationEffect.EFFECT_TICK,
            VibrationEffect.EFFECT_CLICK,
            VibrationEffect.EFFECT_HEAVY_CLICK,
        )
        private val TOUCH: AudioAttributes = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
    }
}
