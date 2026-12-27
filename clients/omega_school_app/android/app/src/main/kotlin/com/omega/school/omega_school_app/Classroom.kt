package com.omega.school.omega_school_app

import com.google.mlkit.common.model.DownloadConditions
import com.google.mlkit.common.model.RemoteModelManager
import com.google.mlkit.vision.digitalink.*
import io.flutter.plugin.common.MethodChannel

internal fun recognizeWriting(lines: List<List<Double>>, result: MethodChannel.Result) {
    val ink = Ink.builder()
    for (line in lines) {
        val stroke = Ink.Stroke.builder()
        for (i in 0 until line.size - 1 step 2) {
            stroke.addPoint(Ink.Point.create(line[i].toFloat(), line[i+1].toFloat()))
        }
        ink.addStroke(stroke.build())
    }
    val model = DigitalInkRecognitionModel.builder(DigitalInkRecognitionModelIdentifier.EN_US).build()
    val manager = RemoteModelManager.getInstance()
    manager.isModelDownloaded(model).onSuccessTask { ready ->
        if (ready) com.google.android.gms.tasks.Tasks.forResult(true)
        else manager.download(model, DownloadConditions.Builder().build()).onSuccessTask {
            com.google.android.gms.tasks.Tasks.forResult(true)
        }
    }.onSuccessTask {
        val reader = DigitalInkRecognition.getClient(DigitalInkRecognizerOptions.builder(model).build())
        reader.recognize(ink.build()).addOnCompleteListener { reader.close() }
    }.addOnSuccessListener { output ->
        result.success(output.candidates.take(5).map { it.text })
    }.addOnFailureListener { result.error("ink", "Recognition unavailable", null) }
}
