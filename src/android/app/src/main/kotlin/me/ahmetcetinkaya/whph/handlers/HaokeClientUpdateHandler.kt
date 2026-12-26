package me.ahmetcetinkaya.whph.handlers

import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.content.pm.PackageInfoCompat
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.nio.charset.StandardCharsets
import java.security.MessageDigest
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicReference
import me.ahmetcetinkaya.whph.updates.HaokeUpdateVerifier

/**
 * Android MethodChannel handler for Haoke signed client update checks (v2).
 *
 * Fetches https://haoke.org/api/client-updates/v2/Android/me.ahmetcetinkaya.whph/stable
 * with strict HTTPS, no redirects, 12s timeout, 65536-byte cap, verifies Ed25519 signature
 * against the pinned Haoke public key before parsing JSON, validates installed PackageManager
 * identity & signing certificate SHA-256, and persists anti-rollback checkpoints atomically.
 */
class HaokeClientUpdateHandler(private val context: Context) {
  companion object {
    private const val PREFS_NAME = "haoke_client_updates_v2"
    private const val NETWORK_TIMEOUT_MS = 12_000
  }

  private val executor = Executors.newSingleThreadExecutor()
  private val mainHandler = Handler(Looper.getMainLooper())
  private val generation = AtomicInteger(0)
  private val activeConnection = AtomicReference<HttpURLConnection?>(null)

  fun cancelActiveCheck() {
    generation.incrementAndGet()
    val conn = activeConnection.getAndSet(null)
    if (conn != null) {
      try {
        conn.disconnect()
      } catch (_: Exception) {}
    }
  }

  fun getInstalledIdentity(): Map<String, Any> {
    val pkgInfo = getPackageInfo()
    val certSha256 = readSigningCertificateSha256() ?: ""
    val versionCode = PackageInfoCompat.getLongVersionCode(pkgInfo)
    val versionName = pkgInfo.versionName ?: ""
    val abis = Build.SUPPORTED_ABIS?.toList() ?: emptyList()
    return mapOf(
      "softwareId" to HaokeUpdateVerifier.SOFTWARE_ID,
      "applicationId" to context.packageName,
      "platform" to HaokeUpdateVerifier.PLATFORM,
      "channel" to HaokeUpdateVerifier.CHANNEL,
      "feedUrl" to HaokeUpdateVerifier.FEED_URL,
      "keyId" to HaokeUpdateVerifier.PINNED_KEY_ID,
      "versionCode" to versionCode,
      "versionName" to versionName,
      "certificateSha256" to certSha256,
      "sdkInt" to Build.VERSION.SDK_INT,
      "supportedAbis" to abis,
    )
  }

  fun checkForUpdates(result: MethodChannel.Result) {
    val myGen = generation.incrementAndGet()
    executor.execute {
      val response = try {
        performCheck(myGen)
      } catch (e: HaokeUpdateVerifier.UpdateVerificationException) {
        errorMap(e.code)
      } catch (_: Exception) {
        errorMap("UNAVAILABLE")
      }
      mainHandler.post {
        result.success(response)
      }
    }
  }

  private fun performCheck(myGen: Int): Map<String, Any?> {
    if (generation.get() != myGen) return errorMap("CANCELLED")

    val certSha256 = readSigningCertificateSha256()
      ?: return errorMap("IDENTITY_UNAVAILABLE")

    val pkgInfo = getPackageInfo()
    val versionCode = PackageInfoCompat.getLongVersionCode(pkgInfo)
    val abis = Build.SUPPORTED_ABIS?.toList()?.filter { it.isNotBlank() } ?: emptyList()

    val config = HaokeUpdateVerifier.ClientConfig(
      softwareId = HaokeUpdateVerifier.SOFTWARE_ID,
      applicationId = context.packageName,
      platform = HaokeUpdateVerifier.PLATFORM,
      channel = HaokeUpdateVerifier.CHANNEL,
      certificateSha256 = certSha256,
      publicKeys = mapOf(
        HaokeUpdateVerifier.PINNED_KEY_ID to HaokeUpdateVerifier.PINNED_PUBLIC_KEY_B64,
      ),
    )
    val device = HaokeUpdateVerifier.DeviceState(
      versionCode = versionCode,
      sdkInt = Build.VERSION.SDK_INT,
      supportedAbis = abis,
    )

    val feedUrl = HaokeUpdateVerifier.feedUrlFor(config)
    val envelopeText = fetchSignedEnvelope(feedUrl, myGen)
    if (generation.get() != myGen) return errorMap("CANCELLED")

    val scopeKey = checkpointScopeKey(config)
    val existingCheckpoint = loadCheckpoint(scopeKey)
    val verified = HaokeUpdateVerifier.verifyEnvelope(
      envelopeText = envelopeText,
      config = config,
      device = device,
      checkpoint = existingCheckpoint,
      nowMs = System.currentTimeMillis(),
    )

    if (generation.get() != myGen) return errorMap("CANCELLED")

    // Fail closed if anti-rollback checkpoint cannot be committed.
    if (!saveCheckpoint(scopeKey, verified.checkpoint)) {
      return errorMap("STORAGE_FAILED")
    }

    val releaseMap = verified.release?.let { rel ->
      mapOf(
        "releaseId" to rel.releaseId,
        "softwareId" to rel.softwareId,
        "versionCode" to rel.versionCode,
        "versionName" to rel.versionName,
        "publishedAt" to rel.publishedAt,
        "notesZh" to rel.notesZh,
        "notesEn" to rel.notesEn,
        "pageUrl" to rel.pageUrl,
        "actionUrl" to rel.actionUrl,
        "sha256" to rel.sha256,
        "sizeBytes" to rel.sizeBytes,
        "minOs" to rel.minOs,
        "architectures" to rel.architectures,
      )
    }

    return mapOf(
      "availability" to verified.availability,
      "status" to verified.status,
      "revision" to verified.revision,
      "issuedAtMs" to verified.issuedAtMs,
      "expiresAtMs" to verified.expiresAtMs,
      "release" to releaseMap,
      "errorCode" to null,
    )
  }

  private fun fetchSignedEnvelope(urlString: String, myGen: Int): String {
    val parsed = URL(urlString)
    if (
      parsed.protocol != "https" ||
        parsed.host != "haoke.org" ||
        parsed.port != -1 ||
        parsed.userInfo != null ||
        parsed.query != null ||
        parsed.ref != null ||
        !parsed.path.startsWith("/api/client-updates/v2/")
    ) {
      throw HaokeUpdateVerifier.UpdateVerificationException("UNTRUSTED_URL")
    }

    val conn = (parsed.openConnection() as HttpURLConnection).apply {
      requestMethod = "GET"
      instanceFollowRedirects = false
      useCaches = false
      connectTimeout = NETWORK_TIMEOUT_MS
      readTimeout = NETWORK_TIMEOUT_MS
      setRequestProperty("Accept", "application/json")
      setRequestProperty("Cache-Control", "no-store")
    }
    activeConnection.set(conn)

    try {
      val statusCode = conn.responseCode
      if (generation.get() != myGen) {
        throw HaokeUpdateVerifier.UpdateVerificationException("CANCELLED")
      }
      if (statusCode != HttpURLConnection.HTTP_OK) {
        throw HaokeUpdateVerifier.UpdateVerificationException("HTTP_REJECTED")
      }
      val declaredLength = conn.contentLengthLong
      if (declaredLength > HaokeUpdateVerifier.MAX_ENVELOPE_BYTES) {
        throw HaokeUpdateVerifier.UpdateVerificationException("ENVELOPE_TOO_LARGE")
      }

      conn.inputStream.use { input ->
        val out = ByteArrayOutputStream()
        val buf = ByteArray(4096)
        var total = 0
        while (true) {
          if (generation.get() != myGen) {
            throw HaokeUpdateVerifier.UpdateVerificationException("CANCELLED")
          }
          val read = input.read(buf)
          if (read == -1) break
          total += read
          if (total > HaokeUpdateVerifier.MAX_ENVELOPE_BYTES) {
            throw HaokeUpdateVerifier.UpdateVerificationException("ENVELOPE_TOO_LARGE")
          }
          out.write(buf, 0, read)
        }
        return out.toString(StandardCharsets.UTF_8.name())
      }
    } finally {
      activeConnection.compareAndSet(conn, null)
      try {
        conn.disconnect()
      } catch (_: Exception) {}
    }
  }

  private fun getPackageInfo() =
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
      context.packageManager.getPackageInfo(
        context.packageName,
        PackageManager.PackageInfoFlags.of(0),
      )
    } else {
      @Suppress("DEPRECATION")
      context.packageManager.getPackageInfo(context.packageName, 0)
    }

  private fun readSigningCertificateSha256(): String? {
    return try {
      val certBytes: ByteArray? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
        val flags = PackageManager.GET_SIGNING_CERTIFICATES
        val pkgInfo = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
          context.packageManager.getPackageInfo(
            context.packageName,
            PackageManager.PackageInfoFlags.of(flags.toLong()),
          )
        } else {
          @Suppress("DEPRECATION")
          context.packageManager.getPackageInfo(context.packageName, flags)
        }
        val signingInfo = pkgInfo.signingInfo ?: return null
        val signers = if (signingInfo.hasMultipleSigners()) {
          signingInfo.apkContentsSigners
        } else {
          signingInfo.signingCertificateHistory
        }
        signers?.firstOrNull()?.toByteArray()
      } else {
        @Suppress("DEPRECATION")
        val pkgInfo = context.packageManager.getPackageInfo(
          context.packageName,
          PackageManager.GET_SIGNATURES,
        )
        @Suppress("DEPRECATION")
        pkgInfo.signatures?.firstOrNull()?.toByteArray()
      }

      if (certBytes == null) return null
      MessageDigest.getInstance("SHA-256").digest(certBytes).joinToString("") { "%02x".format(it) }
    } catch (_: Exception) {
      null
    }
  }

  private fun checkpointScopeKey(config: HaokeUpdateVerifier.ClientConfig): String {
    val raw = "${config.softwareId}|${config.applicationId}|${config.platform}|${config.channel}|${config.certificateSha256}"
    val hash = MessageDigest.getInstance("SHA-256")
      .digest(raw.toByteArray(StandardCharsets.UTF_8))
      .joinToString("") { "%02x".format(it) }
    return "cp_$hash"
  }

  private fun loadCheckpoint(scopeKey: String): HaokeUpdateVerifier.Checkpoint? {
    val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    val hasAny =
      prefs.contains("${scopeKey}_rev") ||
        prefs.contains("${scopeKey}_digest") ||
        prefs.contains("${scopeKey}_maxVer")
    if (!hasAny) return null
    val rev = prefs.getLong("${scopeKey}_rev", -1L)
    val digest = prefs.getString("${scopeKey}_digest", null)
    val maxVer = prefs.getLong("${scopeKey}_maxVer", -1L)
    if (rev < 0L || digest == null || maxVer < 0L) {
      throw HaokeUpdateVerifier.UpdateVerificationException("INVALID_CHECKPOINT")
    }
    return HaokeUpdateVerifier.Checkpoint(revision = rev, digest = digest, maxVersionCode = maxVer)
  }

  private fun saveCheckpoint(scopeKey: String, checkpoint: HaokeUpdateVerifier.Checkpoint): Boolean {
    val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
    return prefs.edit()
      .putLong("${scopeKey}_rev", checkpoint.revision)
      .putString("${scopeKey}_digest", checkpoint.digest)
      .putLong("${scopeKey}_maxVer", checkpoint.maxVersionCode)
      .commit()
  }

  private fun errorMap(code: String): Map<String, Any?> =
    mapOf(
      "availability" to "error",
      "status" to null,
      "revision" to null,
      "issuedAtMs" to null,
      "expiresAtMs" to null,
      "release" to null,
      "errorCode" to code,
    )
}
