package com.rehabform.rehab_form

import android.content.Context
import android.speech.tts.TextToSpeech
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

/**
 * Short spoken cues for hands-free recording (the phone's own text-to-speech, offline when the voice is installed).
 * It only says what the app passes it: positioning hints, the countdown, counts and "done" — never feedback text.
 */
class Speaker(private val ctx: Context, messenger: BinaryMessenger) {
    private var tts: TextToSpeech? = null
    private var ready = false
    private var pending: String? = null

    init {
        MethodChannel(messenger, "rehabform/speak").setMethodCallHandler { call, result ->
            when (call.method) {
                "say" -> { say(call.argument<String>("text") ?: "", call.argument<Boolean>("flush") != false); result.success(null) }
                "stop" -> { tts?.stop(); result.success(null) }
                else -> result.notImplemented()
            }
        }
    }

    private fun say(text: String, flush: Boolean) {
        if (text.isBlank()) return
        val t = tts ?: TextToSpeech(ctx) { status ->
            ready = status == TextToSpeech.SUCCESS
            if (ready) {
                tts?.language = Locale.getDefault().takeIf { tts?.isLanguageAvailable(it) ?: -1 >= TextToSpeech.LANG_AVAILABLE } ?: Locale.UK
                tts?.setSpeechRate(1.0f)
                pending?.let { tts?.speak(it, TextToSpeech.QUEUE_FLUSH, null, "rf") }; pending = null
            }
        }.also { tts = it }
        if (!ready) { pending = text; return }
        t.speak(text, if (flush) TextToSpeech.QUEUE_FLUSH else TextToSpeech.QUEUE_ADD, null, "rf-${System.nanoTime()}")
    }

    fun shutdown() { tts?.shutdown(); tts = null; ready = false }
}
