package me.ahmetcetinkaya.whph.updates

import java.nio.ByteBuffer
import java.nio.charset.CodingErrorAction
import java.nio.charset.StandardCharsets
import java.security.MessageDigest
import java.time.Instant
import java.time.format.DateTimeFormatter
import org.json.JSONArray
import org.json.JSONObject

/**
 * Haoke Signed Client Updates v2 verifier for Android.
 *
 * Strictly enforces the Haoke v2 wire contract:
 * - Ed25519 signature over exact decoded payload bytes before JSON parsing
 * - Pinned public key trust (never accepts untrusted response keys)
 * - Exact softwareId, applicationId, platform, channel, and APK signing cert SHA-256 binding
 * - Bounded validity (<= 48h, clock skew <= 5m) and monotonic revision/version anti-rollback
 * - Immutable haoke.org pageUrl & actionUrl validation
 */
object HaokeUpdateVerifier {
  const val SOFTWARE_ID = "85c992edba86fc20"
  const val APPLICATION_ID = "me.ahmetcetinkaya.whph"
  const val PLATFORM = "Android"
  const val CHANNEL = "stable"
  const val FEED_URL = "https://haoke.org/api/client-updates/v2/$PLATFORM/$APPLICATION_ID/$CHANNEL"
  const val PINNED_KEY_ID = "haoke-updates-000ef7a45a5a58d5"
  const val PINNED_PUBLIC_KEY_B64 = "+8cSV1C+t+6GipgPi3a2zjZ4T3W/Z+tZDKzzO4tQXOY="

  const val MAX_ENVELOPE_BYTES = 65_536
  const val MAX_PAYLOAD_BYTES = 32_768
  const val MAX_VALIDITY_MS = 48L * 60L * 60L * 1000L
  const val CLOCK_SKEW_MS = 5L * 60L * 1000L

  private val ID_REGEX = Regex("^[A-Za-z0-9][A-Za-z0-9_-]{0,79}$")
  private val ANDROID_APP_ID_REGEX = Regex("^[a-z][a-z0-9_]*(?:\\.[a-z][a-z0-9_]*)+$")
  private val HEX64_REGEX = Regex("^[a-f0-9]{64}$")
  private val STRICT_BASE64_REGEX =
    Regex("^(?:[A-Za-z0-9+/]{4})*(?:[A-Za-z0-9+/]{2}==|[A-Za-z0-9+/]{3}=)?$")
  private val ISO_UTC_MS_REGEX = Regex("^\\d{4}-\\d{2}-\\d{2}T\\d{2}:\\d{2}:\\d{2}\\.\\d{3}Z$")
  private val ANDROID_API_REGEX = Regex("^\\d{1,3}$")
  private val FORBIDDEN_PLAIN_CHARS = Regex("[\\u0000-\\u0008\\u000B\\u000C\\u000E-\\u001F\\u007F<>]")
  private val ANDROID_ARCHS = setOf("arm64-v8a", "armeabi-v7a", "x86", "x86_64")

  class UpdateVerificationException(val code: String, message: String = code) : Exception(message)

  data class ClientConfig(
    val softwareId: String,
    val applicationId: String,
    val platform: String = PLATFORM,
    val channel: String = CHANNEL,
    val certificateSha256: String,
    val publicKeys: Map<String, String>,
  )

  data class DeviceState(
    val versionCode: Long,
    val sdkInt: Int,
    val supportedAbis: List<String>,
  )

  data class Checkpoint(
    val revision: Long,
    val digest: String,
    val maxVersionCode: Long,
  )

  data class VerifiedRelease(
    val releaseId: String,
    val softwareId: String,
    val versionCode: Long,
    val versionName: String,
    val publishedAt: String,
    val notesZh: String,
    val notesEn: String,
    val pageUrl: String,
    val actionUrl: String,
    val sha256: String,
    val sizeBytes: Long,
    val minOs: String,
    val architectures: List<String>,
  )

  data class VerificationResult(
    val availability: String, // available | current | incompatible | none | withdrawn
    val status: String,
    val revision: Long,
    val issuedAtMs: Long,
    val expiresAtMs: Long,
    val release: VerifiedRelease?,
    val checkpoint: Checkpoint,
  )

  fun defaultConfig(certificateSha256: String): ClientConfig =
    ClientConfig(
      softwareId = SOFTWARE_ID,
      applicationId = APPLICATION_ID,
      platform = PLATFORM,
      channel = CHANNEL,
      certificateSha256 = certificateSha256.lowercase(),
      publicKeys = mapOf(PINNED_KEY_ID to PINNED_PUBLIC_KEY_B64),
    )

  fun feedUrlFor(config: ClientConfig): String =
    "https://haoke.org/api/client-updates/v2/${config.platform}/${config.applicationId}/${config.channel}"

  fun expectedPageUrl(config: ClientConfig, releaseId: String): String =
    "https://haoke.org/software/${config.softwareId}/releases/v2/${config.platform}/${config.channel}/$releaseId"

  fun expectedActionUrl(config: ClientConfig, releaseId: String): String =
    "https://haoke.org/api/client-updates/v2/releases/${config.softwareId}/${config.platform}/${config.channel}/$releaseId/download"

  fun verifyEnvelope(
    envelopeText: String,
    config: ClientConfig,
    device: DeviceState,
    checkpoint: Checkpoint?,
    nowMs: Long = System.currentTimeMillis(),
  ): VerificationResult {
    validateConfigAndDevice(config, device)

    val envelopeBytes = envelopeText.toByteArray(StandardCharsets.UTF_8)
    if (envelopeBytes.size > MAX_ENVELOPE_BYTES) {
      throw UpdateVerificationException("ENVELOPE_TOO_LARGE")
    }

    val envelope = parseStrictJsonObject(envelopeText, "INVALID_ENVELOPE")
    requireExactKeys(envelope, setOf("algorithm", "keyId", "payload", "signature"), "INVALID_FIELDS")

    val algorithm = envelope.optString("algorithm", "")
    val keyId = envelope.optString("keyId", "")
    val payloadB64 = requireStringField(envelope, "payload", "INVALID_BASE64")
    val signatureB64 = requireStringField(envelope, "signature", "INVALID_BASE64")

    val pinnedKeyB64 = config.publicKeys[keyId]
    if (algorithm != "Ed25519" || pinnedKeyB64 == null) {
      throw UpdateVerificationException("UNTRUSTED_KEY")
    }

    val publicKeyBytes = decodeStrictBase64(pinnedKeyB64, exactLength = 32, maxLength = 32)
    val payloadBytes = decodeStrictBase64(payloadB64, exactLength = null, maxLength = MAX_PAYLOAD_BYTES)
    val signatureBytes = decodeStrictBase64(signatureB64, exactLength = 64, maxLength = 64)

    // Cryptographically verify exact decoded payload bytes BEFORE parsing payload JSON.
    if (!Ed25519Verifier.verify(publicKeyBytes, payloadBytes, signatureBytes)) {
      throw UpdateVerificationException("INVALID_SIGNATURE")
    }

    val payloadJsonText = decodeStrictUtf8(payloadBytes)
    val payload = parseStrictJsonObject(payloadJsonText, "INVALID_PAYLOAD")
    requireExactKeys(
      payload,
      setOf(
        "schemaVersion",
        "platform",
        "softwareId",
        "applicationId",
        "channel",
        "identity",
        "revision",
        "issuedAt",
        "expiresAt",
        "status",
        "release",
      ),
      "INVALID_FIELDS",
    )

    val schemaVersion = requireStrictLong(payload, "schemaVersion", "UNKNOWN_SCHEMA")
    if (schemaVersion != 2L) {
      throw UpdateVerificationException("UNKNOWN_SCHEMA")
    }

    val platform = requireStringField(payload, "platform", "IDENTITY_MISMATCH")
    val softwareId = requireStringField(payload, "softwareId", "IDENTITY_MISMATCH")
    val applicationId = requireStringField(payload, "applicationId", "IDENTITY_MISMATCH")
    val channel = requireStringField(payload, "channel", "IDENTITY_MISMATCH")
    if (
      platform != config.platform ||
        softwareId != config.softwareId ||
        applicationId != config.applicationId ||
        channel != config.channel
    ) {
      throw UpdateVerificationException("IDENTITY_MISMATCH")
    }

    val identityObj = payload.optJSONObject("identity")
      ?: throw UpdateVerificationException("INVALID_IDENTITY")
    requireExactKeys(identityObj, setOf("kind", "certificateSha256"), "INVALID_IDENTITY")
    val identityKind = requireStringField(identityObj, "kind", "INVALID_IDENTITY")
    val identityCert = requireStringField(identityObj, "certificateSha256", "INVALID_IDENTITY")
    if (
      identityKind != "android" ||
        !HEX64_REGEX.matches(identityCert) ||
        identityCert != config.certificateSha256.lowercase()
    ) {
      throw UpdateVerificationException("IDENTITY_MISMATCH")
    }

    val revision = requireStrictLong(payload, "revision", "INVALID_STATE")
    if (revision < 0L) throw UpdateVerificationException("INVALID_STATE")

    val status = requireStringField(payload, "status", "INVALID_STATE")
    if (status != "none" && status != "published" && status != "withdrawn") {
      throw UpdateVerificationException("INVALID_STATE")
    }

    val issuedAtMs = parseStrictUtcMillis(requireStringField(payload, "issuedAt", "INVALID_TIME"))
    val expiresAtMs = parseStrictUtcMillis(requireStringField(payload, "expiresAt", "INVALID_TIME"))
    if (
      issuedAtMs > nowMs + CLOCK_SKEW_MS ||
        expiresAtMs <= nowMs ||
        expiresAtMs <= issuedAtMs ||
        expiresAtMs - issuedAtMs > MAX_VALIDITY_MS
    ) {
      throw UpdateVerificationException("EXPIRED_OR_FUTURE")
    }

    var availability: String
    var verifiedRelease: VerifiedRelease? = null
    if (status != "published") {
      if (!payload.isNull("release")) {
        throw UpdateVerificationException("INVALID_STATE")
      }
      if ((status == "none" && revision != 0L) || (status == "withdrawn" && revision <= 0L)) {
        throw UpdateVerificationException("INVALID_STATE")
      }
      availability = status
    } else {
      if (revision <= 0L || payload.isNull("release")) {
        throw UpdateVerificationException("INVALID_STATE")
      }
      val rel = payload.optJSONObject("release")
        ?: throw UpdateVerificationException("INVALID_RELEASE")
      requireExactKeys(
        rel,
        setOf(
          "releaseId",
          "softwareId",
          "versionCode",
          "versionName",
          "publishedAt",
          "notes",
          "pageUrl",
          "artifact",
        ),
        "INVALID_FIELDS",
      )

      val releaseId = requireStringField(rel, "releaseId", "INVALID_RELEASE")
      val relSoftwareId = requireStringField(rel, "softwareId", "INVALID_RELEASE")
      val versionCode = requireStrictLong(rel, "versionCode", "INVALID_RELEASE")
      val versionName = requireStringField(rel, "versionName", "INVALID_RELEASE")
      if (
        !ID_REGEX.matches(releaseId) ||
          relSoftwareId != config.softwareId ||
          versionCode < 1L ||
          !isPlainText(versionName, 80) ||
          versionName.trim().isEmpty()
      ) {
        throw UpdateVerificationException("INVALID_RELEASE")
      }

      val publishedAtStr = requireStringField(rel, "publishedAt", "INVALID_TIME")
      val publishedAtMs = parseStrictUtcMillis(publishedAtStr)
      if (publishedAtMs > issuedAtMs + CLOCK_SKEW_MS) {
        throw UpdateVerificationException("INVALID_TIME")
      }

      val notesObj = rel.optJSONObject("notes")
        ?: throw UpdateVerificationException("INVALID_NOTES")
      requireExactKeys(notesObj, setOf("zh", "en"), "INVALID_FIELDS")
      val notesZh = requireStringField(notesObj, "zh", "INVALID_NOTES")
      val notesEn = requireStringField(notesObj, "en", "INVALID_NOTES")
      if (!isPlainText(notesZh, 4000) || !isPlainText(notesEn, 4000)) {
        throw UpdateVerificationException("INVALID_NOTES")
      }

      val pageUrl = requireStringField(rel, "pageUrl", "UNTRUSTED_URL")
      val artifactObj = rel.optJSONObject("artifact")
        ?: throw UpdateVerificationException("INVALID_ARTIFACT")
      requireExactKeys(
        artifactObj,
        setOf("distribution", "sha256", "sizeBytes", "minOS", "architectures", "actionUrl"),
        "INVALID_FIELDS",
      )
      val actionUrl = requireStringField(artifactObj, "actionUrl", "UNTRUSTED_URL")
      if (
        pageUrl != expectedPageUrl(config, releaseId) ||
          actionUrl != expectedActionUrl(config, releaseId)
      ) {
        throw UpdateVerificationException("UNTRUSTED_URL")
      }

      val distribution = requireStringField(artifactObj, "distribution", "DISTRIBUTION_MISMATCH")
      if (distribution != "direct") {
        throw UpdateVerificationException("DISTRIBUTION_MISMATCH")
      }

      val artifactSha256 = requireStringField(artifactObj, "sha256", "INVALID_ARTIFACT")
      val sizeBytes = requireStrictLong(artifactObj, "sizeBytes", "INVALID_ARTIFACT")
      if (!HEX64_REGEX.matches(artifactSha256) || sizeBytes < 1L) {
        throw UpdateVerificationException("INVALID_ARTIFACT")
      }

      val minOs = requireStringField(artifactObj, "minOS", "INVALID_OS_VERSION")
      if (!ANDROID_API_REGEX.matches(minOs)) {
        throw UpdateVerificationException("INVALID_OS_VERSION")
      }
      val minSdkInt = minOs.toInt()

      val archsArray = artifactObj.optJSONArray("architectures")
        ?: throw UpdateVerificationException("INVALID_ARCHITECTURE")
      if (archsArray.length() == 0) {
        throw UpdateVerificationException("INVALID_ARCHITECTURE")
      }
      val archList = mutableListOf<String>()
      val seenArchs = mutableSetOf<String>()
      for (i in 0 until archsArray.length()) {
        val raw = archsArray.opt(i)
        if (raw !is String || !ANDROID_ARCHS.contains(raw) || !seenArchs.add(raw)) {
          throw UpdateVerificationException("INVALID_ARCHITECTURE")
        }
        archList.add(raw)
      }

      verifiedRelease = VerifiedRelease(
        releaseId = releaseId,
        softwareId = relSoftwareId,
        versionCode = versionCode,
        versionName = versionName,
        publishedAt = publishedAtStr,
        notesZh = notesZh,
        notesEn = notesEn,
        pageUrl = pageUrl,
        actionUrl = actionUrl,
        sha256 = artifactSha256,
        sizeBytes = sizeBytes,
        minOs = minOs,
        architectures = archList,
      )

      val abiCompatible = device.supportedAbis.any { archList.contains(it) }
      availability = when {
        versionCode <= device.versionCode -> "current"
        device.sdkInt < minSdkInt || !abiCompatible -> "incompatible"
        else -> "available"
      }
    }

    val businessDigest = computeBusinessDigest(payload)
    val nextCheckpoint = acceptCheckpoint(revision, businessDigest, verifiedRelease?.versionCode, checkpoint)

    return VerificationResult(
      availability = availability,
      status = status,
      revision = revision,
      issuedAtMs = issuedAtMs,
      expiresAtMs = expiresAtMs,
      release = verifiedRelease,
      checkpoint = nextCheckpoint,
    )
  }

  private fun validateConfigAndDevice(config: ClientConfig, device: DeviceState) {
    if (
      !ID_REGEX.matches(config.softwareId) ||
        config.platform != PLATFORM ||
        !ANDROID_APP_ID_REGEX.matches(config.applicationId) ||
        (config.channel != "stable" && config.channel != "qa") ||
        !HEX64_REGEX.matches(config.certificateSha256.lowercase())
    ) {
      throw UpdateVerificationException("INVALID_CONFIGURATION")
    }
    if (config.publicKeys.isEmpty()) {
      throw UpdateVerificationException("MISSING_PIN")
    }
    for ((_, keyB64) in config.publicKeys) {
      decodeStrictBase64(keyB64, exactLength = 32, maxLength = 32)
    }
    if (device.versionCode < 0L || device.sdkInt < 1 || device.supportedAbis.isEmpty()) {
      throw UpdateVerificationException("INVALID_DEVICE")
    }
  }

  private fun acceptCheckpoint(
    revision: Long,
    digest: String,
    releaseVersionCode: Long?,
    previous: Checkpoint?,
  ): Checkpoint {
    if (previous != null) {
      if (previous.revision < 0L || !HEX64_REGEX.matches(previous.digest) || previous.maxVersionCode < 0L) {
        throw UpdateVerificationException("INVALID_CHECKPOINT")
      }
      if (revision < previous.revision) {
        throw UpdateVerificationException("REVISION_ROLLBACK")
      }
      if (revision == previous.revision && digest != previous.digest) {
        throw UpdateVerificationException("REVISION_CONTENT_CHANGED")
      }
      if (releaseVersionCode != null && releaseVersionCode < previous.maxVersionCode) {
        throw UpdateVerificationException("VERSION_ROLLBACK")
      }
    }
    val maxVersion = maxOf(previous?.maxVersionCode ?: 0L, releaseVersionCode ?: 0L)
    return Checkpoint(revision = revision, digest = digest, maxVersionCode = maxVersion)
  }

  private fun computeBusinessDigest(payload: JSONObject): String {
    val business = JSONObject()
    val keys = payload.keys()
    while (keys.hasNext()) {
      val key = keys.next()
      if (key != "issuedAt" && key != "expiresAt") {
        business.put(key, payload.get(key))
      }
    }
    val canonicalText = canonicalJson(business)
    val digestBytes = MessageDigest.getInstance("SHA-256")
      .digest(canonicalText.toByteArray(StandardCharsets.UTF_8))
    return digestBytes.joinToString("") { "%02x".format(it) }
  }

  fun canonicalJson(value: Any?): String =
    when (value) {
      null, JSONObject.NULL -> "null"
      is JSONObject -> {
        val sortedKeys = mutableListOf<String>()
        val it = value.keys()
        while (it.hasNext()) sortedKeys.add(it.next())
        sortedKeys.sort()
        sortedKeys.joinToString(",", "{", "}") { k ->
          "${JSONObject.quote(k)}:${canonicalJson(value.get(k))}"
        }
      }
      is JSONArray -> {
        (0 until value.length()).joinToString(",", "[", "]") { idx ->
          canonicalJson(value.get(idx))
        }
      }
      is String -> JSONObject.quote(value)
      is Boolean -> if (value) "true" else "false"
      is Int, is Long -> value.toString()
      is Number -> value.toString()
      else -> JSONObject.quote(value.toString())
    }

  private fun parseStrictJsonObject(raw: String, errorCode: String): JSONObject {
    val trimmed = raw.trim()
    if (!trimmed.startsWith("{") || !trimmed.endsWith("}")) {
      throw UpdateVerificationException(errorCode)
    }
    return try {
      JSONObject(trimmed)
    } catch (_: Exception) {
      throw UpdateVerificationException(errorCode)
    }
  }

  private fun requireExactKeys(obj: JSONObject, expected: Set<String>, errorCode: String) {
    val actual = mutableSetOf<String>()
    val it = obj.keys()
    while (it.hasNext()) actual.add(it.next())
    if (actual != expected) {
      throw UpdateVerificationException(errorCode)
    }
  }

  private fun requireStringField(obj: JSONObject, key: String, errorCode: String): String {
    val raw = obj.opt(key)
    if (raw !is String) throw UpdateVerificationException(errorCode)
    return raw
  }

  private fun requireStrictLong(obj: JSONObject, key: String, errorCode: String): Long {
    val raw = obj.opt(key)
    return when (raw) {
      is Int -> raw.toLong()
      is Long -> raw
      else -> throw UpdateVerificationException(errorCode)
    }
  }

  private const val B64_ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"

  private fun decodeStrictBase64(value: String, exactLength: Int?, maxLength: Int): ByteArray {
    val maxChars = ((maxLength + 2) / 3) * 4
    if (value.length > maxChars || !STRICT_BASE64_REGEX.matches(value)) {
      throw UpdateVerificationException("INVALID_BASE64")
    }
    if (value.isEmpty()) {
      if (exactLength != null && exactLength != 0) {
        throw UpdateVerificationException("INVALID_BASE64")
      }
      return ByteArray(0)
    }
    val padding = when {
      value.endsWith("==") -> 2
      value.endsWith("=") -> 1
      else -> 0
    }
    val outLen = (value.length / 4) * 3 - padding
    if (outLen > maxLength || (exactLength != null && outLen != exactLength)) {
      throw UpdateVerificationException("INVALID_BASE64")
    }
    val out = ByteArray(outLen)
    var outPos = 0
    var i = 0
    while (i < value.length) {
      val c0 = B64_ALPHABET.indexOf(value[i])
      val c1 = B64_ALPHABET.indexOf(value[i + 1])
      val ch2 = value[i + 2]
      val ch3 = value[i + 3]
      val c2 = if (ch2 == '=') 0 else B64_ALPHABET.indexOf(ch2)
      val c3 = if (ch3 == '=') 0 else B64_ALPHABET.indexOf(ch3)
      if (c0 < 0 || c1 < 0 || (ch2 != '=' && c2 < 0) || (ch3 != '=' && c3 < 0)) {
        throw UpdateVerificationException("INVALID_BASE64")
      }
      // Reject non-canonical trailing bits when padded
      if (ch2 == '=' && (c1 and 0x0F) != 0) throw UpdateVerificationException("INVALID_BASE64")
      if (ch3 == '=' && ch2 != '=' && (c2 and 0x03) != 0) {
        throw UpdateVerificationException("INVALID_BASE64")
      }
      val triple = (c0 shl 18) or (c1 shl 12) or (c2 shl 6) or c3
      if (outPos < outLen) out[outPos++] = ((triple shr 16) and 0xFF).toByte()
      if (outPos < outLen) out[outPos++] = ((triple shr 8) and 0xFF).toByte()
      if (outPos < outLen) out[outPos++] = (triple and 0xFF).toByte()
      i += 4
    }
    return out
  }

  private fun decodeStrictUtf8(bytes: ByteArray): String {
    return try {
      val decoder = StandardCharsets.UTF_8.newDecoder()
        .onMalformedInput(CodingErrorAction.REPORT)
        .onUnmappableCharacter(CodingErrorAction.REPORT)
      decoder.decode(ByteBuffer.wrap(bytes)).toString()
    } catch (_: Exception) {
      throw UpdateVerificationException("INVALID_PAYLOAD")
    }
  }

  private fun parseStrictUtcMillis(value: String): Long {
    if (!ISO_UTC_MS_REGEX.matches(value)) {
      throw UpdateVerificationException("INVALID_TIME")
    }
    return try {
      val instant = Instant.parse(value)
      val formatted = DateTimeFormatter.ISO_INSTANT.format(instant)
      // Instant.toString() omits trailing .000 when sub-second == 0, so reconstruct with millis
      val epochMs = instant.toEpochMilli()
      val canonical = formatIsoUtcMillis(epochMs)
      if (canonical != value && formatted != value) {
        throw UpdateVerificationException("INVALID_TIME")
      }
      epochMs
    } catch (_: UpdateVerificationException) {
      throw UpdateVerificationException("INVALID_TIME")
    } catch (_: Exception) {
      throw UpdateVerificationException("INVALID_TIME")
    }
  }

  private fun formatIsoUtcMillis(epochMs: Long): String {
    val instant = Instant.ofEpochMilli(epochMs)
    val base = DateTimeFormatter.ISO_INSTANT.format(instant)
    return if (base.contains('.')) {
      val dotIdx = base.indexOf('.')
      val frac = base.substring(dotIdx + 1, base.length - 1).padEnd(3, '0').take(3)
      "${base.substring(0, dotIdx)}.${frac}Z"
    } else {
      "${base.dropLast(1)}.000Z"
    }
  }

  private fun isPlainText(value: String, maxLen: Int): Boolean {
    return value.length <= maxLen && !FORBIDDEN_PLAIN_CHARS.containsMatchIn(value)
  }
}
