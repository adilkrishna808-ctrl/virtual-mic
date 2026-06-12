package com.example.virtualmicpro

import android.Manifest
import android.bluetooth.BluetoothA2dp
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.media.AudioDeviceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.AudioTrack
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.MediaRecorder
import android.os.Build
import android.util.Log
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import kotlin.math.sqrt
import android.media.audiofx.AcousticEchoCanceler
import android.media.audiofx.NoiseSuppressor
import android.media.audiofx.AutomaticGainControl

class AudioBluetoothPlugin(
    private val context: Context,
    private val activity: FlutterActivity
) : MethodChannel.MethodCallHandler {

    companion object {
        private const val TAG = "VirtualMicPlugin"
        private const val METHOD_CHANNEL = "virtualmicpro/audio"
        private const val EVENT_CHANNEL = "virtualmicpro/amplitude"
        private const val DEVICE_EVENT_CHANNEL = "virtualmicpro/devices"

        private const val SAMPLE_RATE = 44100
        private const val CHANNEL_IN = AudioFormat.CHANNEL_IN_MONO
        private const val CHANNEL_OUT = AudioFormat.CHANNEL_OUT_MONO
        private const val ENCODING = AudioFormat.ENCODING_PCM_16BIT

        fun register(flutterEngine: FlutterEngine, activity: FlutterActivity) {
            val plugin = AudioBluetoothPlugin(activity.applicationContext, activity)
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
                .setMethodCallHandler(plugin)
            EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL)
                .setStreamHandler(plugin.amplitudeStreamHandler)
            EventChannel(flutterEngine.dartExecutor.binaryMessenger, DEVICE_EVENT_CHANNEL)
                .setStreamHandler(plugin.deviceStreamHandler)
        }
    }

    // ─── Audio engine state ───────────────────────────────────────────────────
    private val minBufferSize get() = AudioRecord.getMinBufferSize(SAMPLE_RATE, CHANNEL_IN, ENCODING)
        .coerceAtLeast(4096)

    private var audioRecord: AudioRecord? = null
    private var audioTrack: AudioTrack? = null
    private var captureThread: Thread? = null
    private var playbackThread: Thread? = null

    // Audio effects for Echo & Noise Cancellation
    private var aec: AcousticEchoCanceler? = null
    private var ns: NoiseSuppressor? = null
    private var agc: AutomaticGainControl? = null

    // Speaker history circular buffer for software echo cancellation reference
    private val speakerHistoryCapacity = 44100 * 2 // 2 seconds of history at 44.1kHz
    private val speakerHistory = ShortArray(speakerHistoryCapacity)
    private val speakerHistoryWrite = AtomicInteger(0)
    private val isRunning = AtomicBoolean(false)

    // Frequency Shifter (Hartley SSB Modulator at 5Hz) for feedback howling prevention
    private val shifterHistory = FloatArray(16)
    private var shifterIndex = 0
    private var shifterPhase = 0.0
    private val shifterPhaseIncrement = 2.0 * Math.PI * 5.0 / SAMPLE_RATE.toDouble()

    // Smooth Noise Gate / Downward Expander for noise/bleed gate
    private var gateGain = 0.0f
    private val gateThreshold = 0.015f // Approx -36dB (scale 0..1)
    private val gateAttack = 0.1f      // Speed to open gate
    private val gateRelease = 0.02f    // Speed to close gate

    // Ring buffer
    private val ringCapacity = 1024 * 64
    private val ringBuf = ByteArray(ringCapacity)
    private val ringWrite = AtomicInteger(0)
    private val ringRead = AtomicInteger(0)
    private val ringAvail = AtomicInteger(0)

    // ─── Bluetooth state ──────────────────────────────────────────────────────
    private val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val btManager = context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
    private val btAdapter: BluetoothAdapter? = btManager?.adapter
    private var a2dpProxy: BluetoothA2dp? = null
    private var connectedAddress: String? = null
    private var audioFocusRequest: AudioFocusRequest? = null

    // ─── Flutter event sinks ──────────────────────────────────────────────────
    private var amplitudeSink: EventChannel.EventSink? = null
    private var deviceSink: EventChannel.EventSink? = null

    val amplitudeStreamHandler = object : EventChannel.StreamHandler {
        override fun onListen(args: Any?, sink: EventChannel.EventSink?) { amplitudeSink = sink }
        override fun onCancel(args: Any?) { amplitudeSink = null }
    }

    val deviceStreamHandler = object : EventChannel.StreamHandler {
        override fun onListen(args: Any?, sink: EventChannel.EventSink?) {
            deviceSink = sink
            loadPairedDevices()
        }
        override fun onCancel(args: Any?) { deviceSink = null }
    }

    // BroadcastReceiver for BT discovery + connection state
    private val btReceiver = object : BroadcastReceiver() {
        override fun onReceive(ctx: Context, intent: Intent) {
            when (intent.action) {
                BluetoothDevice.ACTION_FOUND -> {
                    val device: BluetoothDevice? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU)
                        intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE, BluetoothDevice::class.java)
                    else @Suppress("DEPRECATION") intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE)
                    val rssi = intent.getShortExtra(BluetoothDevice.EXTRA_RSSI, -70).toInt()
                    device?.let { pushDevice(it, rssi, false) }
                }
                BluetoothA2dp.ACTION_CONNECTION_STATE_CHANGED -> {
                    val device: BluetoothDevice? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU)
                        intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE, BluetoothDevice::class.java)
                    else @Suppress("DEPRECATION") intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE)
                    val state = intent.getIntExtra(BluetoothProfile.EXTRA_STATE, -1)
                    val isConn = state == BluetoothProfile.STATE_CONNECTED
                    if (isConn) connectedAddress = device?.address
                    else if (device?.address == connectedAddress) {
                        connectedAddress = null
                        // Auto-stop mic if device disconnects
                        if (isRunning.get()) stopMic()
                        activity.runOnUiThread {
                            deviceSink?.success(mapOf("event" to "disconnected", "address" to (device?.address ?: "")))
                        }
                    }
                    device?.let { pushDevice(it, -60, isConn) }
                }
                BluetoothAdapter.ACTION_DISCOVERY_FINISHED -> {
                    activity.runOnUiThread {
                        deviceSink?.success(mapOf("event" to "scanDone"))
                    }
                }
            }
        }
    }

    init {
        val filter = IntentFilter().apply {
            addAction(BluetoothDevice.ACTION_FOUND)
            addAction(BluetoothA2dp.ACTION_CONNECTION_STATE_CHANGED)
            addAction(BluetoothAdapter.ACTION_DISCOVERY_FINISHED)
        }
        context.registerReceiver(btReceiver, filter)

        // Get A2DP profile proxy
        btAdapter?.getProfileProxy(context, object : BluetoothProfile.ServiceListener {
            override fun onServiceConnected(profile: Int, proxy: BluetoothProfile) {
                if (profile == BluetoothProfile.A2DP) {
                    a2dpProxy = proxy as BluetoothA2dp
                    Log.d(TAG, "A2DP proxy connected")
                    loadPairedDevices()
                }
            }
            override fun onServiceDisconnected(profile: Int) {
                if (profile == BluetoothProfile.A2DP) a2dpProxy = null
            }
        }, BluetoothProfile.A2DP)
    }

    // ─── MethodChannel handler ────────────────────────────────────────────────
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "startMic" -> {
                startMic()
                result.success(null)
            }
            "stopMic" -> {
                stopMic()
                result.success(null)
            }
            "scanDevices" -> {
                scanDevices()
                result.success(null)
            }
            "connectDevice" -> {
                val address = call.argument<String>("address") ?: return result.error("NO_ADDRESS", "No address", null)
                connectDevice(address, result)
            }
            "getPairedDevices" -> {
                result.success(getPairedDevicesList())
            }
            else -> result.notImplemented()
        }
    }

    // ─── Mic start/stop ───────────────────────────────────────────────────────
    private fun startMic() {
        if (isRunning.get()) return
        try {
            // [E3] Force Communication Audio Mode before starting capture
            audioManager.mode = AudioManager.MODE_IN_COMMUNICATION

            // [E7] Use VOICE_COMMUNICATION audio source for built-in echo handling
            audioRecord = AudioRecord(
                MediaRecorder.AudioSource.VOICE_COMMUNICATION,
                SAMPLE_RATE, CHANNEL_IN, ENCODING,
                minBufferSize * 4
            )
            if (audioRecord?.state != AudioRecord.STATE_INITIALIZED) {
                Log.e(TAG, "AudioRecord init failed"); return
            }

            // [E1] Enable Android Native Acoustic Echo Canceller (AEC)
            val sessionId = audioRecord!!.audioSessionId
            if (AcousticEchoCanceler.isAvailable()) {
                aec = AcousticEchoCanceler.create(sessionId)
                aec?.enabled = true
                Log.d(TAG, "Hardware AcousticEchoCanceler enabled")
            } else {
                Log.w(TAG, "Hardware AcousticEchoCanceler is not available on this device")
            }

            // [E2] Enable Noise Suppressor & Automatic Gain Control
            if (NoiseSuppressor.isAvailable()) {
                ns = NoiseSuppressor.create(sessionId)
                ns?.enabled = true
                Log.d(TAG, "Hardware NoiseSuppressor enabled")
            }
            if (AutomaticGainControl.isAvailable()) {
                agc = AutomaticGainControl.create(sessionId)
                agc?.enabled = true
                Log.d(TAG, "Hardware AutomaticGainControl enabled")
            }

            setupAudioTrack()
            requestAudioFocus()
            
            // Clear history and ring buffer
            ringWrite.set(0); ringRead.set(0); ringAvail.set(0)
            speakerHistoryWrite.set(0)
            speakerHistory.fill(0)
            shifterHistory.fill(0f)
            shifterIndex = 0
            shifterPhase = 0.0
            gateGain = 0.0f

            isRunning.set(true)
            audioRecord?.startRecording()
            audioTrack?.play()
            startCaptureThread()
            startPlaybackThread()
        } catch (e: SecurityException) {
            Log.e(TAG, "Permission denied: ${e.message}")
        }
    }

    private fun stopMic() {
        isRunning.set(false)
        captureThread?.join(500); captureThread = null
        playbackThread?.join(500); playbackThread = null
        try { audioRecord?.stop(); audioRecord?.release() } catch (_: Exception) {}
        try { audioTrack?.stop(); audioTrack?.release() } catch (_: Exception) {}
        
        // Clean up effects and restore audio mode to normal
        aec?.release(); aec = null
        ns?.release(); ns = null
        agc?.release(); agc = null
        audioManager.mode = AudioManager.MODE_NORMAL

        audioRecord = null; audioTrack = null
        abandonAudioFocus()
        activity.runOnUiThread { amplitudeSink?.success(0.0) }
    }

    // ─── AudioTrack setup with Bluetooth routing ──────────────────────────────
    private fun setupAudioTrack() {
        val trackBufSize = AudioTrack.getMinBufferSize(SAMPLE_RATE, CHANNEL_OUT, ENCODING)
            .coerceAtLeast(minBufferSize * 2)

        val attrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION)
            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
            .build()

        val format = AudioFormat.Builder()
            .setSampleRate(SAMPLE_RATE)
            .setChannelMask(CHANNEL_OUT)
            .setEncoding(ENCODING)
            .build()

        audioTrack = AudioTrack.Builder()
            .setAudioAttributes(attrs)
            .setAudioFormat(format)
            .setBufferSizeInBytes(trackBufSize * 4)
            .setTransferMode(AudioTrack.MODE_STREAM)
            .build()

        // ── KEY FIX: Force output to Bluetooth speaker ──
        routeAudioToBluetoothSpeaker()
    }

    /**
     * Finds the connected Bluetooth A2DP or SCO output device and binds
     * the AudioTrack to it using setPreferredDevice().
     */
    private fun routeAudioToBluetoothSpeaker() {
        val outputDevices = audioManager.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
        val btOutputDevice = outputDevices.firstOrNull { device ->
            device.type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP ||
            device.type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO
        }
        if (btOutputDevice != null) {
            val success = audioTrack?.setPreferredDevice(btOutputDevice) ?: false
            Log.d(TAG, "Set preferred BT device: ${btOutputDevice.productName} → success=$success")
        } else {
            // No BT output found yet — try SCO fallback
            Log.w(TAG, "No BT output device found, trying SCO fallback")
            try {
                audioManager.mode = AudioManager.MODE_IN_COMMUNICATION
                @Suppress("DEPRECATION")
                audioManager.startBluetoothSco()
                @Suppress("DEPRECATION")
                audioManager.isBluetoothScoOn = true
            } catch (e: Exception) {
                Log.w(TAG, "SCO fallback failed: ${e.message}")
            }
        }
    }

    // ─── Capture thread ───────────────────────────────────────────────────────
    private fun startCaptureThread() {
        captureThread = Thread {
            val bufA = ByteArray(minBufferSize)
            val bufB = ByteArray(minBufferSize)
            var useA = true
            while (isRunning.get()) {
                val buf = if (useA) bufA else bufB; useA = !useA
                val read = audioRecord?.read(buf, 0, buf.size) ?: -1
                if (read > 0) {
                    // Convert captured bytes to shorts for DSP processing
                    val len = read / 2
                    val capturedBuf = ShortArray(len)
                    for (i in 0 until len) {
                        capturedBuf[i] = ((buf[i * 2 + 1].toInt() shl 8) or (buf[i * 2].toInt() and 0xFF)).toShort()
                    }

                    // ─── DSP Processing (Software AEC Fallback Layer) ───
                    val historyPos = speakerHistoryWrite.get()
                    val baseDelay = getEstimatedDelaySamples()
                    
                    // Dynamic delay tracking (correlation-based alignment)
                    val optimalDelay = findOptimalDelay(capturedBuf, historyPos, baseDelay)
                    
                    // Copy corresponding reference buffer from speaker history
                    val refPos = historyPos - optimalDelay - len
                    val refBuf = ShortArray(len)
                    if (refPos >= 0) {
                        for (i in 0 until len) {
                            refBuf[i] = speakerHistory[(refPos + i) % speakerHistoryCapacity]
                        }
                    }

                    // [E6] Double-talk detection
                    val micRms = calculateRmsShort(capturedBuf)
                    val speakerRms = calculateRmsShort(refBuf)
                    val silenceThreshold = 0.04f
                    var doubleTalkGain = 1.0f
                    if (micRms > silenceThreshold && speakerRms > silenceThreshold) {
                        doubleTalkGain = 0.60f // Reduce mic sensitivity by 40%
                    }

                    // [E8] Dynamic Echo Suppression based on Stream Volume
                    val maxVol = audioManager.getStreamMaxVolume(AudioManager.STREAM_MUSIC).coerceAtLeast(1)
                    val currVol = audioManager.getStreamVolume(AudioManager.STREAM_MUSIC)
                    val volPercent = currVol.toFloat() / maxVol.toFloat()
                    val echoGainFactor = when {
                        volPercent <= 0.30f -> 0.30f
                        volPercent <= 0.60f -> 0.60f
                        volPercent <= 0.85f -> 0.85f
                        else -> 0.95f
                    }

                    // [E5] Reference Signal Echo Suppression & Custom DSP (Frequency Shifting + Noise Gate)
                    val targetGateGain = if (micRms > gateThreshold) 1.0f else 0.05f
                    gateGain += (targetGateGain - gateGain) * (if (targetGateGain > gateGain) gateAttack else gateRelease)

                    for (i in 0 until len) {
                        // 1. Subtract reference echo and apply double talk gain
                        val cleaned = (capturedBuf[i] - (refBuf[i] * echoGainFactor)).toInt()
                        val suppressed = (cleaned * doubleTalkGain).toInt().coerceIn(-32768, 32767)

                        // 2. Convert to float (-1.0f to 1.0f)
                        val floatVal = suppressed.toFloat() / 32768.0f

                        // 3. Apply noise gate and frequency shifting
                        val gated = floatVal * gateGain
                        val shifted = applyFrequencyShift(gated)

                        // 4. Convert back to short
                        capturedBuf[i] = (shifted * 32768.0f).toInt().coerceIn(-32768, 32767).toShort()
                    }

                    // Convert processed shorts back to bytes
                    for (i in 0 until len) {
                        val sample = capturedBuf[i].toInt()
                        buf[i * 2] = (sample and 0xFF).toByte()
                        buf[i * 2 + 1] = ((sample ushr 8) and 0xFF).toByte()
                    }

                    // Write to ring buffer for transmission
                    ringWrite(buf, read)

                    // Send amplitude to Flutter UI
                    val amp = computeRms(buf, read)
                    activity.runOnUiThread { amplitudeSink?.success(amp.toDouble()) }
                }
            }
        }.apply { name = "MicCapture"; priority = Thread.MAX_PRIORITY; start() }
    }

    // ─── Playback thread ──────────────────────────────────────────────────────
    private fun startPlaybackThread() {
        playbackThread = Thread {
            val buf = ByteArray(minBufferSize)
            while (isRunning.get()) {
                val read = ringRead(buf)
                if (read > 0) {
                    audioTrack?.write(buf, 0, read)

                    // Store in speaker history circular buffer for software echo cancellation reference
                    val samples = read / 2
                    var pos = speakerHistoryWrite.get()
                    for (i in 0 until samples) {
                        val s = ((buf[i * 2 + 1].toInt() shl 8) or (buf[i * 2].toInt() and 0xFF)).toShort()
                        speakerHistory[pos % speakerHistoryCapacity] = s
                        pos++
                    }
                    speakerHistoryWrite.set(pos)
                } else {
                    Thread.sleep(1)
                }
            }
        }.apply { name = "BtPlayback"; priority = Thread.MAX_PRIORITY; start() }
    }

    // ─── Ring buffer ──────────────────────────────────────────────────────────
    private fun ringWrite(data: ByteArray, len: Int) {
        val space = ringCapacity - ringAvail.get()
        val toWrite = minOf(len, space); if (toWrite <= 0) return
        var pos = ringWrite.get()
        for (i in 0 until toWrite) { ringBuf[pos % ringCapacity] = data[i]; pos++ }
        ringWrite.set(pos); ringAvail.addAndGet(toWrite)
    }

    private fun ringRead(dest: ByteArray): Int {
        val avail = ringAvail.get(); if (avail <= 0) return 0
        val toRead = minOf(dest.size, avail)
        var pos = ringRead.get()
        for (i in 0 until toRead) { dest[i] = ringBuf[pos % ringCapacity]; pos++ }
        ringRead.set(pos); ringAvail.addAndGet(-toRead)
        return toRead
    }

    // ─── RMS amplitude ────────────────────────────────────────────────────────
    private fun computeRms(buf: ByteArray, len: Int): Float {
        var sum = 0.0; var count = 0; var i = 0
        while (i + 1 < len) {
            val s = ((buf[i + 1].toInt() shl 8) or (buf[i].toInt() and 0xFF)).toDouble() / 32768.0
            sum += s * s; count++; i += 2
        }
        return if (count > 0) sqrt(sum / count).toFloat().coerceIn(0f, 1f) else 0f
    }

    // ─── Bluetooth scanning ───────────────────────────────────────────────────
    private fun scanDevices() {
        if (!hasBtPermission()) return
        if (btAdapter?.isDiscovering == true) btAdapter.cancelDiscovery()
        loadPairedDevices()
        try { btAdapter?.startDiscovery() } catch (e: SecurityException) {
            Log.e(TAG, "Discovery permission denied")
        }
    }

    // ─── KEY FIX: Real Bluetooth A2DP connection ──────────────────────────────
    private fun connectDevice(address: String, result: MethodChannel.Result) {
        if (!hasBtPermission()) {
            result.error("NO_PERMISSION", "Bluetooth permission denied", null); return
        }
        val device = try { btAdapter?.getRemoteDevice(address) } catch (e: Exception) { null }
        if (device == null) { result.error("NO_DEVICE", "Device not found", null); return }

        Log.d(TAG, "Connecting A2DP to ${device.address}")

        val proxy = a2dpProxy
        if (proxy != null) {
            try {
                // Disconnect any existing connection first
                val connected = proxy.connectedDevices
                connected.forEach { d ->
                    if (d.address != address) {
                        try {
                            val disconnectMethod = proxy.javaClass.getMethod("disconnect", BluetoothDevice::class.java)
                            disconnectMethod.invoke(proxy, d)
                        } catch (e: Exception) {
                            Log.e(TAG, "Reflection disconnect failed: ${e.message}")
                        }
                    }
                }
                // Connect the new device
                var ok = false
                try {
                    val connectMethod = proxy.javaClass.getMethod("connect", BluetoothDevice::class.java)
                    ok = connectMethod.invoke(proxy, device) as Boolean
                } catch (e: Exception) {
                    Log.e(TAG, "Reflection connect failed: ${e.message}")
                }
                Log.d(TAG, "A2DP connect() called via reflection → $ok")
                connectedAddress = address
                result.success(mapOf("status" to "connecting", "address" to address))
            } catch (e: SecurityException) {
                Log.e(TAG, "A2DP connect permission denied: ${e.message}")
                result.error("PERMISSION", e.message, null)
            } catch (e: Exception) {
                Log.e(TAG, "A2DP connect error: ${e.message}")
                result.error("ERROR", e.message, null)
            }
        } else {
            // A2DP proxy not ready yet — bond and wait for CONNECTION_STATE_CHANGED
            try {
                device.createBond()
                connectedAddress = address
                result.success(mapOf("status" to "bonding", "address" to address))
            } catch (e: SecurityException) {
                result.error("PERMISSION", e.message, null)
            }
        }
    }

    // ─── Paired devices ───────────────────────────────────────────────────────
    private fun loadPairedDevices() {
        if (!hasBtPermission()) return
        try {
            val paired = btAdapter?.bondedDevices ?: return
            val list = paired.mapNotNull { device ->
                try {
                    mapOf(
                        "name" to (device.name ?: device.address),
                        "address" to device.address,
                        "rssi" to -60,
                        "bonded" to true,
                        "connected" to (device.address == connectedAddress)
                    )
                } catch (_: SecurityException) { null }
            }
            activity.runOnUiThread {
                deviceSink?.success(mapOf("event" to "list", "devices" to list))
            }
        } catch (_: SecurityException) {}
    }

    private fun getPairedDevicesList(): List<Map<String, Any>> {
        if (!hasBtPermission()) return emptyList()
        return try {
            btAdapter?.bondedDevices?.mapNotNull { device ->
                try {
                    mapOf(
                        "name" to (device.name ?: device.address),
                        "address" to device.address,
                        "rssi" to -60,
                        "bonded" to true,
                        "connected" to (device.address == connectedAddress)
                    )
                } catch (_: SecurityException) { null }
            } ?: emptyList()
        } catch (_: SecurityException) { emptyList() }
    }

    private fun pushDevice(device: BluetoothDevice, rssi: Int, connected: Boolean) {
        val name = try { if (hasBtPermission()) device.name ?: device.address else device.address }
            catch (_: SecurityException) { device.address }
        val bonded = try { device.bondState == BluetoothDevice.BOND_BONDED }
            catch (_: SecurityException) { false }
        activity.runOnUiThread {
            deviceSink?.success(mapOf(
                "event" to "device",
                "device" to mapOf(
                    "name" to name, "address" to device.address,
                    "rssi" to rssi, "bonded" to bonded, "connected" to connected
                )
            ))
        }
    }

    // ─── Audio focus ──────────────────────────────────────────────────────────
    private fun requestAudioFocus() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val attrs = AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
                .build()
            val req = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                .setAudioAttributes(attrs)
                .setOnAudioFocusChangeListener {}
                .build()
            audioManager.requestAudioFocus(req)
            audioFocusRequest = req
        } else {
            @Suppress("DEPRECATION")
            audioManager.requestAudioFocus(null, AudioManager.STREAM_MUSIC, AudioManager.AUDIOFOCUS_GAIN)
        }
    }

    private fun abandonAudioFocus() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            audioFocusRequest?.let { audioManager.abandonAudioFocusRequest(it) }
        } else {
            @Suppress("DEPRECATION")
            audioManager.abandonAudioFocus(null)
        }
        audioFocusRequest = null
    }

    private fun hasBtPermission() = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S)
        ContextCompat.checkSelfPermission(context, Manifest.permission.BLUETOOTH_CONNECT) == PackageManager.PERMISSION_GRANTED
    else
        ContextCompat.checkSelfPermission(context, Manifest.permission.BLUETOOTH) == PackageManager.PERMISSION_GRANTED

    // ─── Echo Cancellation Helper Methods ───
    private fun getEstimatedDelaySamples(): Int {
        val outputDevices = audioManager.getDevices(AudioManager.GET_DEVICES_OUTPUTS)
        val btDevice = outputDevices.firstOrNull { device ->
            device.type == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP ||
            device.type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO
        }
        return when {
            btDevice == null -> (35 * 44.1).toInt() // Internal Speaker: ~35ms delay
            btDevice.type == AudioDeviceInfo.TYPE_BLUETOOTH_SCO -> (90 * 44.1).toInt() // Bluetooth SCO: ~90ms delay
            else -> (210 * 44.1).toInt() // Bluetooth A2DP: ~210ms delay
        }
    }

    private fun calculateRmsShort(buf: ShortArray): Float {
        var sum = 0.0
        for (i in buf.indices) {
            val s = buf[i].toDouble() / 32768.0
            sum += s * s
        }
        return if (buf.isNotEmpty()) sqrt(sum / buf.size).toFloat().coerceIn(0f, 1f) else 0f
    }

    private fun findOptimalDelay(captured: ShortArray, historyPos: Int, baseDelay: Int): Int {
        var bestDelay = baseDelay
        var maxCorrelation = -Double.MAX_VALUE
        
        val searchWindow = 400 // +/- 9ms search window
        val step = 10
        val start = (baseDelay - searchWindow).coerceAtLeast(0)
        val end = (baseDelay + searchWindow).coerceAtLeast(0)
        
        for (d in start..end step step) {
            var correlation = 0.0
            val refPos = historyPos - d - captured.size
            if (refPos < 0) continue
            
            // Subsample by 4 to keep CPU footprint very low
            val subStep = 4
            for (i in 0 until captured.size step subStep) {
                val refSample = speakerHistory[(refPos + i) % speakerHistoryCapacity].toDouble()
                val capSample = captured[i].toDouble()
                correlation += refSample * capSample
            }
            
            if (correlation > maxCorrelation) {
                maxCorrelation = correlation
                bestDelay = d
            }
        }
        return bestDelay
    }

    private fun applyFrequencyShift(sample: Float): Float {
        shifterHistory[shifterIndex] = sample
        
        var img = 0f
        img += 0.6366f * (shifterHistory[(shifterIndex - 8 + 16) % 16] - shifterHistory[(shifterIndex - 6 + 16) % 16])
        img += 0.2122f * (shifterHistory[(shifterIndex - 10 + 16) % 16] - shifterHistory[(shifterIndex - 4 + 16) % 16])
        img += 0.1273f * (shifterHistory[(shifterIndex - 12 + 16) % 16] - shifterHistory[(shifterIndex - 2 + 16) % 16])
        img += 0.0909f * (shifterHistory[(shifterIndex - 14 + 16) % 16] - shifterHistory[(shifterIndex - 0 + 16) % 16])
        
        val real = shifterHistory[(shifterIndex - 7 + 16) % 16]
        
        shifterPhase += shifterPhaseIncrement
        if (shifterPhase > 2.0 * Math.PI) shifterPhase -= 2.0 * Math.PI
        
        val cosVal = Math.cos(shifterPhase).toFloat()
        val sinVal = Math.sin(shifterPhase).toFloat()
        
        val shifted = real * cosVal - img * sinVal
        shifterIndex = (shifterIndex + 1) % 16
        return shifted
    }
}
