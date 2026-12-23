package com.example.guardme

import android.app.Activity
import android.hardware.GeomagneticField
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.SystemClock
import android.view.Surface
import io.flutter.plugin.common.EventChannel
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.hypot

/** Independent foreground listener. Never unregister another sensor client. */
class NavigationCompass(private val activity: Activity) :
    EventChannel.StreamHandler, SensorEventListener {
    private val sensors = activity.getSystemService(SensorManager::class.java)
    private val rotation = sensors.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)
        ?: sensors.getDefaultSensor(Sensor.TYPE_GEOMAGNETIC_ROTATION_VECTOR)
    private val magnet = sensors.getDefaultSensor(Sensor.TYPE_MAGNETIC_FIELD)
    private var sink: EventChannel.EventSink? = null
    private val matrix = FloatArray(9)
    private var field: GeomagneticField? = null
    private var magneticAt = 0L
    private var last = 0L
    private var active = false
    private val gravity = sensors.getDefaultSensor(Sensor.TYPE_GRAVITY)
    private val down = FloatArray(3)
    private val magnetic = FloatArray(3)
    private var gravityAt = 0L
    private var vectorAt = 0L
    private var accepted = 0
    private var interference = 0
    private var lowQuality = 0

    fun diagnostics() = "compass accepted=$accepted interference=$interference lowQuality=$lowQuality active=$active"

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        stop()
        val p = arguments as? List<*> ?: return
        field = GeomagneticField((p[0] as Number).toFloat(), (p[1] as Number).toFloat(),
            0f, System.currentTimeMillis())
        accepted = 0
        interference = 0
        lowQuality = 0
        sink = events
        start()
    }

    fun start() {
        if (sink == null || active || magnet == null) return
        active = runCatching {
            val magneticOk = sensors.registerListener(this, magnet, 100000)
            val gravityOk = gravity != null && sensors.registerListener(this, gravity, 100000)
            val vectorOk = rotation != null && sensors.registerListener(this, rotation, 80000)
            magneticOk && (gravityOk || vectorOk)
        }.getOrDefault(false)
        if (!active) stop()
    }

    fun stop() {
        sensors.unregisterListener(this)
        active = false
        magneticAt = 0L
        last = 0L
        gravityAt = 0L
        vectorAt = 0L
    }

    override fun onCancel(arguments: Any?) {
        stop()
        field = null
        sink = null
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {
        if (sensor?.type == Sensor.TYPE_MAGNETIC_FIELD &&
            accuracy < SensorManager.SENSOR_STATUS_ACCURACY_MEDIUM) {
            magneticAt = 0L
            sink?.success(null)
        }
    }

    @Suppress("DEPRECATION")
    override fun onSensorChanged(event: SensorEvent) {
        if (!active) return
        val model = field ?: return
        val now = SystemClock.elapsedRealtime()
        val v = event.values
        val reliable = event.accuracy >= SensorManager.SENSOR_STATUS_ACCURACY_MEDIUM
        if (event.sensor.type == Sensor.TYPE_GRAVITY) {
            gravityAt = if (hypot(hypot(v[0], v[1]), v[2]) in 8.5f..11f) now else 0L
            v.copyInto(down, endIndex = 3)
            return
        }
        if (event.sensor.type == Sensor.TYPE_MAGNETIC_FIELD) {
            val strength = hypot(hypot(v[0], v[1]), v[2])
            val plausible = abs(strength - model.fieldStrength / 1000f) < 15f
            if (!plausible) interference++
            if (!reliable) lowQuality++
            if (!reliable || !plausible) {
                magneticAt = 0L
                sink?.success(null)
                return
            }
            magneticAt = now
            v.copyInto(magnetic, endIndex = 3)
            // A system rotation vector sometimes has no usable heading accuracy.
            // Compute tilt-compensated magnetic north only with valid inputs.
            if (now - vectorAt < 500 || now - last < 95) return
            if (gravityAt == 0L || now - gravityAt > 500 ||
                !SensorManager.getRotationMatrix(matrix, null, down, magnetic)) {
                sink?.success(null)
                return
            }
        } else {
            if (!reliable || magneticAt == 0L || now - magneticAt > 500 ||
                v.size < 5 || v[4] !in 0f..0.60f) return
            vectorAt = now
            if (now - last < 95) return
            SensorManager.getRotationMatrixFromVector(matrix, v)
        }
        last = now
        // Project the display's top edge onto the east/north plane.
        val (east, north) = when (activity.windowManager.defaultDisplay.rotation) {
            Surface.ROTATION_90 -> -matrix[0] to -matrix[3]
            Surface.ROTATION_180 -> -matrix[1] to -matrix[4]
            Surface.ROTATION_270 -> matrix[0] to matrix[3]
            else -> matrix[1] to matrix[4]
        }
        if (hypot(east, north) < 0.28f) {
            sink?.success(null)
            return
        }
        accepted++
        val bearing = Math.toDegrees(atan2(east.toDouble(), north.toDouble()))
        sink?.success((bearing + model.declination + 360.0) % 360.0)
    }
}
