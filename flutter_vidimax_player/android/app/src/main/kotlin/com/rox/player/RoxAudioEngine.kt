package com.rox.player

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.media.audiofx.BassBoost
import android.media.audiofx.Equalizer
import android.media.audiofx.LoudnessEnhancer
import android.media.audiofx.Virtualizer
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import java.io.File
import java.io.FileInputStream
import java.util.Locale
import kotlin.math.ln
import kotlin.math.roundToInt

class RoxAudioEngine(
    private val context: Context,
    private val eventCallback: (method: String, args: Map<String, Any?>) -> Unit
) {
    companion object {
        private const val PREFS_NAME = "rox_equalizer_prefs"
        private const val KEY_ENABLED = "eq_enabled"
        private const val KEY_PRESET = "eq_preset"
        private const val KEY_BANDS = "eq_bands"
        private const val KEY_BASS = "eq_bass"
        private const val KEY_LOUDNESS = "eq_loudness"
        private const val KEY_VIRTUALIZER = "eq_virtualizer"

        val PRESET_NAMES = listOf(
            "Custom",
            "Bass booster",
            "Vocal booster",
            "Treble booster",
            "Normal",
            "Pop",
            "HipHop",
            "Rock",
            "Electronic",
            "Heavy metal",
            "R&B",
            "Folk",
            "Dance",
            "Jazz",
            "Classic",
            "Latin"
        )

        // Normalized [-1.0 .. +1.0] studio curves across 10 ISO center frequencies (Hz):
        // 31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000
        private val REF_FREQS_HZ = doubleArrayOf(
            31.0, 62.0, 125.0, 250.0, 500.0, 1000.0, 2000.0, 4000.0, 8000.0, 16000.0
        )

        private val PRESET_CURVES: Map<String, DoubleArray> = mapOf(
            "Normal" to doubleArrayOf(0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0),
            "Bass booster" to doubleArrayOf(0.75, 0.65, 0.50, 0.30, 0.10, 0.0, 0.0, 0.05, 0.10, 0.10),
            "Vocal booster" to doubleArrayOf(-0.25, -0.20, -0.10, 0.10, 0.35, 0.55, 0.60, 0.45, 0.20, 0.05),
            "Treble booster" to doubleArrayOf(0.0, 0.0, 0.0, 0.0, 0.05, 0.15, 0.35, 0.55, 0.70, 0.75),
            "Pop" to doubleArrayOf(-0.10, 0.15, 0.30, 0.35, 0.20, -0.05, -0.10, 0.15, 0.30, 0.35),
            "HipHop" to doubleArrayOf(0.65, 0.55, 0.35, 0.15, -0.10, -0.10, 0.10, 0.05, 0.20, 0.30),
            "Rock" to doubleArrayOf(0.45, 0.35, 0.20, 0.05, -0.15, -0.10, 0.15, 0.35, 0.45, 0.50),
            "Electronic" to doubleArrayOf(0.55, 0.45, 0.20, 0.0, -0.15, 0.10, 0.20, 0.35, 0.50, 0.55),
            "Heavy metal" to doubleArrayOf(0.35, 0.25, 0.10, -0.20, -0.25, -0.10, 0.20, 0.45, 0.50, 0.35),
            "R&B" to doubleArrayOf(0.45, 0.50, 0.35, 0.10, -0.15, -0.10, 0.15, 0.25, 0.30, 0.25),
            "Folk" to doubleArrayOf(0.10, 0.15, 0.10, 0.05, 0.15, 0.25, 0.20, 0.15, 0.10, 0.05),
            "Dance" to doubleArrayOf(0.50, 0.60, 0.40, 0.10, 0.0, 0.10, 0.25, 0.35, 0.40, 0.30),
            "Jazz" to doubleArrayOf(0.25, 0.20, 0.15, 0.10, -0.10, -0.10, 0.05, 0.20, 0.30, 0.35),
            "Classic" to doubleArrayOf(0.30, 0.25, 0.15, 0.05, -0.05, -0.05, 0.05, 0.20, 0.35, 0.40),
            "Latin" to doubleArrayOf(0.35, 0.30, 0.15, 0.0, -0.10, -0.10, 0.10, 0.25, 0.40, 0.45)
        )
    }

    private val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    private val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val mainHandler = Handler(Looper.getMainLooper())

    private var mediaPlayer: MediaPlayer? = null
    private var currentPath: String = ""
    private var isPrepared = false
    private var isPlayingState = false
    private var lastDurationMs = 0L

    private var audioSessionId: Int = 0
    private var attachedSessionId: Int = 0
    private var equalizer: Equalizer? = null
    private var bassBoost: BassBoost? = null
    private var loudnessEnhancer: LoudnessEnhancer? = null
    private var virtualizer: Virtualizer? = null

    private var eqSupported = true
    private var eqEnabled = prefs.getBoolean(KEY_ENABLED, false)
    private var currentPreset = prefs.getString(KEY_PRESET, "Normal") ?: "Normal"
    private var bassStrength = prefs.getInt(KEY_BASS, 0).coerceIn(0, 1000)
    private var loudnessGainMb = prefs.getInt(KEY_LOUDNESS, 0).coerceIn(0, 1500)
    private var virtualizerStrength = prefs.getInt(KEY_VIRTUALIZER, 0).coerceIn(0, 1000)

    private var minLevelMb = -1500
    private var maxLevelMb = 1500
    private var bandCenterFreqsHz = mutableListOf<Int>()
    private var bandLevelsMb = mutableListOf<Int>()

    private var focusRequest: AudioFocusRequest? = null
    private val focusChangeListener = AudioManager.OnAudioFocusChangeListener { focusChange ->
        when (focusChange) {
            AudioManager.AUDIOFOCUS_LOSS -> {
                if (isPlayingState) {
                    pause()
                }
            }
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> {
                if (isPlayingState) {
                    try {
                        mediaPlayer?.pause()
                        isPlayingState = false
                        stopProgressLoop()
                        emitPlaybackState(completed = false)
                    } catch (_: Exception) {
                    }
                }
            }
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> {
                try {
                    mediaPlayer?.setVolume(0.3f, 0.3f)
                } catch (_: Exception) {
                }
            }
            AudioManager.AUDIOFOCUS_GAIN -> {
                try {
                    mediaPlayer?.setVolume(1.0f, 1.0f)
                } catch (_: Exception) {
                }
            }
        }
    }

    private val progressRunnable = object : Runnable {
        override fun run() {
            val mp = mediaPlayer
            if (mp != null && isPrepared && isPlayingState) {
                emitPlaybackState(completed = false)
                mainHandler.postDelayed(this, 500L)
            }
        }
    }

    init {
        loadSavedBands()
        // Hardware audio effects are attached lazily on first play or Equalizer open
        // so app startup never blocks the UI thread on older/One UI audio HALs.
    }

    private fun loadSavedBands() {
        val raw = prefs.getString(KEY_BANDS, null)
        if (!raw.isNullOrBlank()) {
            val parsed = raw.split(",").mapNotNull { it.trim().toIntOrNull() }
            if (parsed.isNotEmpty()) {
                bandLevelsMb = parsed.toMutableList()
            }
        }
    }

    private fun persistSettings() {
        prefs.edit()
            .putBoolean(KEY_ENABLED, eqEnabled)
            .putString(KEY_PRESET, currentPreset)
            .putString(KEY_BANDS, bandLevelsMb.joinToString(","))
            .putInt(KEY_BASS, bassStrength)
            .putInt(KEY_LOUDNESS, loudnessGainMb)
            .putInt(KEY_VIRTUALIZER, virtualizerStrength)
            .apply()
    }

    private fun ensureSessionAndProbeEffects() {
        if (audioSessionId <= 0) {
            audioSessionId = try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                    audioManager.generateAudioSessionId()
                } else {
                    0
                }
            } catch (_: Exception) {
                0
            }
        }
        if (audioSessionId > 0) {
            attachAudioEffects(audioSessionId)
        } else {
            // Fallback probe with temporary MediaPlayer
            try {
                val probe = MediaPlayer()
                val sid = probe.audioSessionId
                if (sid > 0) {
                    audioSessionId = sid
                    attachAudioEffects(sid)
                }
                probe.release()
            } catch (_: Exception) {
            }
        }
    }

    private fun releaseAudioEffects() {
        try {
            equalizer?.release()
        } catch (_: Exception) {
        }
        equalizer = null

        try {
            bassBoost?.release()
        } catch (_: Exception) {
        }
        bassBoost = null

        try {
            loudnessEnhancer?.release()
        } catch (_: Exception) {
        }
        loudnessEnhancer = null

        try {
            virtualizer?.release()
        } catch (_: Exception) {
        }
        virtualizer = null

        attachedSessionId = 0
    }

    private fun attachAudioEffects(sessionId: Int) {
        if (sessionId <= 0) return
        if (attachedSessionId == sessionId && equalizer != null) {
            applyAllEffectsToHardware()
            return
        }

        releaseAudioEffects()
        attachedSessionId = sessionId

        try {
            val eq = Equalizer(0, sessionId)
            equalizer = eq
            eqSupported = true
            val bands = eq.numberOfBands.toInt().coerceAtLeast(0)
            val range = eq.bandLevelRange
            if (range != null && range.size >= 2) {
                minLevelMb = range[0].toInt()
                maxLevelMb = range[1].toInt()
            }

            val freqs = mutableListOf<Int>()
            for (i in 0 until bands) {
                val freqHz = (eq.getCenterFreq(i.toShort()) / 1000).coerceAtLeast(20)
                freqs.add(freqHz)
            }
            bandCenterFreqsHz = freqs

            if (bandLevelsMb.size != bands) {
                val defaultLevels = MutableList(bands) { 0 }
                for (i in 0 until minOf(bands, bandLevelsMb.size)) {
                    defaultLevels[i] = bandLevelsMb[i].coerceIn(minLevelMb, maxLevelMb)
                }
                bandLevelsMb = defaultLevels
                if (currentPreset != "Custom" && currentPreset != "Normal") {
                    bandLevelsMb = computeCurveForBands(currentPreset)
                }
            }
        } catch (_: Exception) {
            eqSupported = false
            equalizer = null
        }

        try {
            bassBoost = BassBoost(0, sessionId)
        } catch (_: Exception) {
            bassBoost = null
        }

        try {
            loudnessEnhancer = LoudnessEnhancer(sessionId)
        } catch (_: Exception) {
            loudnessEnhancer = null
        }

        try {
            virtualizer = Virtualizer(0, sessionId)
        } catch (_: Exception) {
            virtualizer = null
        }

        applyAllEffectsToHardware()
    }

    private fun applyAllEffectsToHardware() {
        try {
            val eq = equalizer
            if (eq != null) {
                val bands = eq.numberOfBands.toInt()
                for (i in 0 until bands) {
                    val lvl = bandLevelsMb.getOrElse(i) { 0 }.coerceIn(minLevelMb, maxLevelMb)
                    try {
                        eq.setBandLevel(i.toShort(), lvl.toShort())
                    } catch (_: Exception) {
                    }
                }
                try {
                    eq.enabled = eqEnabled
                } catch (_: Exception) {
                }
            }
        } catch (_: Exception) {
        }

        try {
            val bb = bassBoost
            if (bb != null) {
                if (bb.strengthSupported) {
                    bb.setStrength(bassStrength.coerceIn(0, 1000).toShort())
                }
                bb.enabled = eqEnabled && bassStrength > 0
            }
        } catch (_: Exception) {
        }

        try {
            val le = loudnessEnhancer
            if (le != null) {
                le.setTargetGain(loudnessGainMb.coerceIn(0, 1500))
                le.enabled = eqEnabled && loudnessGainMb > 0
            }
        } catch (_: Exception) {
        }

        try {
            val vz = virtualizer
            if (vz != null) {
                if (vz.strengthSupported) {
                    vz.setStrength(virtualizerStrength.coerceIn(0, 1000).toShort())
                }
                vz.enabled = eqEnabled && virtualizerStrength > 0
            }
        } catch (_: Exception) {
        }
    }

    private fun interpolateCurve(freqHz: Double, curve: DoubleArray): Double {
        if (freqHz <= REF_FREQS_HZ.first()) return curve.first()
        if (freqHz >= REF_FREQS_HZ.last()) return curve.last()
        val logTarget = ln(freqHz)
        for (i in 0 until REF_FREQS_HZ.size - 1) {
            val f0 = REF_FREQS_HZ[i]
            val f1 = REF_FREQS_HZ[i + 1]
            if (freqHz in f0..f1) {
                val l0 = ln(f0)
                val l1 = ln(f1)
                val t = (logTarget - l0) / (l1 - l0)
                return curve[i] + (curve[i + 1] - curve[i]) * t
            }
        }
        return 0.0
    }

    private fun computeCurveForBands(presetName: String): MutableList<Int> {
        val curve = PRESET_CURVES[presetName] ?: PRESET_CURVES["Normal"]!!
        val freqs = if (bandCenterFreqsHz.isNotEmpty()) {
            bandCenterFreqsHz
        } else {
            mutableListOf(60, 230, 910, 3600, 14000)
        }
        val result = MutableList(freqs.size) { 0 }
        val posSpan = maxLevelMb.coerceAtLeast(100)
        val negSpan = (-minLevelMb).coerceAtLeast(100)

        for (i in freqs.indices) {
            val norm = interpolateCurve(freqs[i].toDouble(), curve).coerceIn(-1.0, 1.0)
            val mb = if (norm >= 0.0) {
                (norm * posSpan).roundToInt()
            } else {
                (norm * negSpan).roundToInt()
            }
            result[i] = mb.coerceIn(minLevelMb, maxLevelMb)
        }
        return result
    }

    private fun formatFreqLabel(hz: Int): String {
        return if (hz >= 1000) {
            val khz = hz / 1000.0
            if (khz % 1.0 == 0.0) {
                "${khz.toInt()}kHz"
            } else {
                String.format(Locale.US, "%.1fkHz", khz)
            }
        } else {
            "${hz}Hz"
        }
    }

    fun getEqualizerInfo(): Map<String, Any> {
        ensureSessionAndProbeEffects()
        val freqs = if (bandCenterFreqsHz.isNotEmpty()) {
            bandCenterFreqsHz
        } else {
            mutableListOf(60, 230, 910, 3600, 14000)
        }
        if (bandLevelsMb.size != freqs.size) {
            bandLevelsMb = MutableList(freqs.size) { idx ->
                bandLevelsMb.getOrElse(idx) { 0 }.coerceIn(minLevelMb, maxLevelMb)
            }
        }
        val bandsList = freqs.indices.map { idx ->
            val hz = freqs[idx]
            mapOf(
                "index" to idx,
                "centerFreqHz" to hz,
                "label" to formatFreqLabel(hz),
                "levelMb" to bandLevelsMb.getOrElse(idx) { 0 }
            )
        }
        return mapOf(
            "supported" to eqSupported,
            "sessionId" to audioSessionId,
            "enabled" to eqEnabled,
            "preset" to currentPreset,
            "presets" to PRESET_NAMES,
            "minMb" to minLevelMb,
            "maxMb" to maxLevelMb,
            "bands" to bandsList,
            "bassStrength" to bassStrength,
            "loudnessGainMb" to loudnessGainMb,
            "virtualizerStrength" to virtualizerStrength
        )
    }

    fun setEqualizerEnabled(enabled: Boolean): Map<String, Any> {
        eqEnabled = enabled
        ensureSessionAndProbeEffects()
        applyAllEffectsToHardware()
        persistSettings()
        return getEqualizerInfo()
    }

    fun setBandLevel(bandIndex: Int, levelMb: Int): Map<String, Any> {
        ensureSessionAndProbeEffects()
        if (bandIndex in bandLevelsMb.indices) {
            val clamped = levelMb.coerceIn(minLevelMb, maxLevelMb)
            bandLevelsMb[bandIndex] = clamped
            currentPreset = "Custom"
            try {
                equalizer?.setBandLevel(bandIndex.toShort(), clamped.toShort())
                if (!eqEnabled) {
                    eqEnabled = true
                }
                applyAllEffectsToHardware()
            } catch (_: Exception) {
            }
            persistSettings()
        }
        return getEqualizerInfo()
    }

    fun applyPreset(presetName: String): Map<String, Any> {
        ensureSessionAndProbeEffects()
        currentPreset = if (PRESET_NAMES.contains(presetName)) presetName else "Normal"
        if (currentPreset != "Custom") {
            bandLevelsMb = computeCurveForBands(currentPreset)
            when (currentPreset) {
                "Bass booster" -> {
                    bassStrength = 700
                    loudnessGainMb = 250
                }
                "Vocal booster" -> {
                    bassStrength = 120
                    loudnessGainMb = 300
                }
                "Treble booster" -> {
                    bassStrength = 100
                    loudnessGainMb = 200
                }
                "Normal" -> {
                    bassStrength = 0
                    loudnessGainMb = 0
                    virtualizerStrength = 0
                }
                "Electronic", "HipHop", "Dance" -> {
                    bassStrength = 480
                    loudnessGainMb = 200
                }
                else -> {
                    if (bassStrength > 600) bassStrength = 300
                }
            }
        }
        if (!eqEnabled && currentPreset != "Normal") {
            eqEnabled = true
        }
        applyAllEffectsToHardware()
        persistSettings()
        return getEqualizerInfo()
    }

    fun setBassBoostStrength(strength: Int): Map<String, Any> {
        bassStrength = strength.coerceIn(0, 1000)
        ensureSessionAndProbeEffects()
        if (!eqEnabled && bassStrength > 0) {
            eqEnabled = true
        }
        applyAllEffectsToHardware()
        persistSettings()
        return getEqualizerInfo()
    }

    fun setLoudnessGain(gainMb: Int): Map<String, Any> {
        loudnessGainMb = gainMb.coerceIn(0, 1500)
        ensureSessionAndProbeEffects()
        if (!eqEnabled && loudnessGainMb > 0) {
            eqEnabled = true
        }
        applyAllEffectsToHardware()
        persistSettings()
        return getEqualizerInfo()
    }

    fun setVirtualizerStrength(strength: Int): Map<String, Any> {
        virtualizerStrength = strength.coerceIn(0, 1000)
        ensureSessionAndProbeEffects()
        if (!eqEnabled && virtualizerStrength > 0) {
            eqEnabled = true
        }
        applyAllEffectsToHardware()
        persistSettings()
        return getEqualizerInfo()
    }

    fun resetEqualizer(): Map<String, Any> {
        currentPreset = "Normal"
        bassStrength = 0
        loudnessGainMb = 0
        virtualizerStrength = 0
        bandLevelsMb = computeCurveForBands("Normal")
        applyAllEffectsToHardware()
        persistSettings()
        return getEqualizerInfo()
    }

    private fun requestAudioFocus() {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val attrs = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                    .build()
                val req = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                    .setAudioAttributes(attrs)
                    .setOnAudioFocusChangeListener(focusChangeListener)
                    .build()
                focusRequest = req
                audioManager.requestAudioFocus(req)
            } else {
                @Suppress("DEPRECATION")
                audioManager.requestAudioFocus(
                    focusChangeListener,
                    AudioManager.STREAM_MUSIC,
                    AudioManager.AUDIOFOCUS_GAIN
                )
            }
        } catch (_: Exception) {
        }
    }

    private fun abandonAudioFocus() {
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                focusRequest?.let { audioManager.abandonAudioFocusRequest(it) }
            } else {
                @Suppress("DEPRECATION")
                audioManager.abandonAudioFocus(focusChangeListener)
            }
        } catch (_: Exception) {
        }
    }

    fun play(path: String): Boolean {
        stopProgressLoop()
        currentPath = path
        isPrepared = false
        isPlayingState = false
        lastDurationMs = 0L

        releaseMediaPlayer()
        ensureSessionAndProbeEffects()
        requestAudioFocus()

        val mp = MediaPlayer()
        mediaPlayer = mp

        try {
            mp.setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                    .build()
            )
            if (audioSessionId > 0) {
                try {
                    mp.audioSessionId = audioSessionId
                } catch (_: Exception) {
                }
            }

            if (path.startsWith("http://") || path.startsWith("https://")) {
                mp.setDataSource(path)
            } else if (path.startsWith("content://")) {
                mp.setDataSource(context, Uri.parse(path))
            } else {
                val file = File(path)
                if (!file.exists()) {
                    emitPlaybackError("Audio file not found")
                    return false
                }
                try {
                    mp.setDataSource(path)
                } catch (_: Exception) {
                    FileInputStream(file).use { fis ->
                        mp.setDataSource(fis.fd)
                    }
                }
            }

            mp.setOnPreparedListener { preparedMp ->
                if (mediaPlayer !== preparedMp) return@setOnPreparedListener
                isPrepared = true
                lastDurationMs = preparedMp.duration.toLong().coerceAtLeast(0L)
                val actualSessionId = preparedMp.audioSessionId
                if (actualSessionId > 0) {
                    audioSessionId = actualSessionId
                    attachAudioEffects(actualSessionId)
                }
                try {
                    preparedMp.setVolume(1.0f, 1.0f)
                    preparedMp.start()
                    isPlayingState = true
                } catch (_: Exception) {
                    isPlayingState = false
                }
                emitPlaybackState(completed = false)
                startProgressLoop()
            }

            mp.setOnCompletionListener { completedMp ->
                if (mediaPlayer !== completedMp) return@setOnCompletionListener
                isPlayingState = false
                stopProgressLoop()
                emitPlaybackState(completed = true)
            }

            mp.setOnErrorListener { errorMp, _, _ ->
                if (mediaPlayer !== errorMp) return@setOnErrorListener true
                isPlayingState = false
                isPrepared = false
                stopProgressLoop()
                emitPlaybackState(completed = false)
                true
            }

            mp.prepareAsync()
            return true
        } catch (e: Exception) {
            releaseMediaPlayer()
            emitPlaybackError(e.message ?: "Unable to play audio")
            return false
        }
    }

    fun pause(): Boolean {
        val mp = mediaPlayer ?: return false
        return try {
            if (isPrepared && mp.isPlaying) {
                mp.pause()
            }
            isPlayingState = false
            stopProgressLoop()
            emitPlaybackState(completed = false)
            true
        } catch (_: Exception) {
            false
        }
    }

    fun resume(): Boolean {
        val mp = mediaPlayer ?: return false
        return try {
            if (isPrepared && !mp.isPlaying) {
                requestAudioFocus()
                mp.start()
                isPlayingState = true
                if (mp.audioSessionId > 0) {
                    attachAudioEffects(mp.audioSessionId)
                }
                emitPlaybackState(completed = false)
                startProgressLoop()
                true
            } else {
                false
            }
        } catch (_: Exception) {
            false
        }
    }

    fun stop(): Boolean {
        stopProgressLoop()
        isPrepared = false
        isPlayingState = false
        releaseMediaPlayer()
        abandonAudioFocus()
        emitPlaybackState(completed = false)
        return true
    }

    fun seekTo(positionMs: Long): Boolean {
        val mp = mediaPlayer ?: return false
        return try {
            if (isPrepared) {
                val target = positionMs.coerceAtLeast(0L).toInt()
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    mp.seekTo(positionMs.coerceAtLeast(0L), MediaPlayer.SEEK_CLOSEST)
                } else {
                    mp.seekTo(target)
                }
                emitPlaybackState(completed = false)
                true
            } else {
                false
            }
        } catch (_: Exception) {
            false
        }
    }

    private fun releaseMediaPlayer() {
        val mp = mediaPlayer
        mediaPlayer = null
        if (mp != null) {
            try {
                if (mp.isPlaying) mp.stop()
            } catch (_: Exception) {
            }
            try {
                mp.reset()
            } catch (_: Exception) {
            }
            try {
                mp.release()
            } catch (_: Exception) {
            }
        }
    }

    private fun startProgressLoop() {
        mainHandler.removeCallbacks(progressRunnable)
        mainHandler.postDelayed(progressRunnable, 500L)
    }

    private fun stopProgressLoop() {
        mainHandler.removeCallbacks(progressRunnable)
    }

    private fun emitPlaybackState(completed: Boolean) {
        val mp = mediaPlayer
        val pos = try {
            if (mp != null && isPrepared) mp.currentPosition.toLong().coerceAtLeast(0L) else 0L
        } catch (_: Exception) {
            0L
        }
        val dur = try {
            if (mp != null && isPrepared) mp.duration.toLong().coerceAtLeast(lastDurationMs) else lastDurationMs
        } catch (_: Exception) {
            lastDurationMs
        }
        eventCallback(
            "onAudioEngineState",
            mapOf(
                "playing" to isPlayingState,
                "completed" to completed,
                "positionMs" to if (completed && dur > 0) dur else pos,
                "durationMs" to dur,
                "sessionId" to audioSessionId
            )
        )
    }

    private fun emitPlaybackError(msg: String) {
        eventCallback(
            "onAudioEngineState",
            mapOf(
                "playing" to false,
                "completed" to false,
                "positionMs" to 0L,
                "durationMs" to 0L,
                "error" to msg
            )
        )
    }

    fun destroy() {
        stopProgressLoop()
        releaseMediaPlayer()
        releaseAudioEffects()
        abandonAudioFocus()
    }
}
