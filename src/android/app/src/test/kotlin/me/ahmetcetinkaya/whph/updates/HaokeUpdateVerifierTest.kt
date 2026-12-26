package me.ahmetcetinkaya.whph.updates

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Verifies RFC 8032 Ed25519 signature verification and Haoke v2 contract rules
 * using the official isolated server-v2 Android signed fixtures (test public key only).
 */
class HaokeUpdateVerifierTest {
  companion object {
    // Official isolated test fixtures from server-v2.json (no production private keys)
    private const val TEST_NOW_MS = 1791158400000L
    private const val TEST_KEY_ID = "haoke-v2-isolated-test"
    private const val TEST_PUBLIC_KEY_B64 = "8K/areUIrRnmHuxk/2IV6E2F714KSsrFl5r71luewbc="
    private const val TEST_SOFTWARE_ID = "v2-muuqbrwg-product"
    private const val TEST_APP_ID = "org.haoke.v2muuqbrwg"
    private const val TEST_CERT_SHA =
      "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"

    private const val ANDROID_NONE_ENVELOPE =
      """{"algorithm":"Ed25519","keyId":"haoke-v2-isolated-test","payload":"eyJzY2hlbWFWZXJzaW9uIjoyLCJwbGF0Zm9ybSI6IkFuZHJvaWQiLCJzb2Z0d2FyZUlkIjoidjItbXV1cWJyd2ctcHJvZHVjdCIsImFwcGxpY2F0aW9uSWQiOiJvcmcuaGFva2UudjJtdXVxYnJ3ZyIsImNoYW5uZWwiOiJzdGFibGUiLCJpZGVudGl0eSI6eyJraW5kIjoiYW5kcm9pZCIsImNlcnRpZmljYXRlU2hhMjU2IjoiYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYSJ9LCJyZXZpc2lvbiI6MCwiaXNzdWVkQXQiOiIyMDI2LTEwLTA1VDAwOjAwOjAwLjAwMFoiLCJleHBpcmVzQXQiOiIyMDI2LTEwLTA2VDAwOjAwOjAwLjAwMFoiLCJzdGF0dXMiOiJub25lIiwicmVsZWFzZSI6bnVsbH0=","signature":"xpwkdRUWpwBWHHIij1SeX0RcQruAEQOw/tB9z4b9AnhG8Bj2hD4O86J2fMV3I3L/mVZ/CNZzeTs5vAm+xF52AA=="}"""

    private const val ANDROID_PUBLISHED_ENVELOPE =
      """{"algorithm":"Ed25519","keyId":"haoke-v2-isolated-test","payload":"eyJzY2hlbWFWZXJzaW9uIjoyLCJwbGF0Zm9ybSI6IkFuZHJvaWQiLCJzb2Z0d2FyZUlkIjoidjItbXV1cWJyd2ctcHJvZHVjdCIsImFwcGxpY2F0aW9uSWQiOiJvcmcuaGFva2UudjJtdXVxYnJ3ZyIsImNoYW5uZWwiOiJzdGFibGUiLCJpZGVudGl0eSI6eyJraW5kIjoiYW5kcm9pZCIsImNlcnRpZmljYXRlU2hhMjU2IjoiYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYSJ9LCJyZXZpc2lvbiI6MSwiaXNzdWVkQXQiOiIyMDI2LTEwLTA1VDAwOjAwOjAwLjAwMFoiLCJleHBpcmVzQXQiOiIyMDI2LTEwLTA2VDAwOjAwOjAwLjAwMFoiLCJzdGF0dXMiOiJwdWJsaXNoZWQiLCJyZWxlYXNlIjp7InJlbGVhc2VJZCI6InJlbGVhc2UtMSIsInNvZnR3YXJlSWQiOiJ2Mi1tdXVxYnJ3Zy1wcm9kdWN0IiwidmVyc2lvbkNvZGUiOjEwLCJ2ZXJzaW9uTmFtZSI6IjEuMCIsInB1Ymxpc2hlZEF0IjoiMjAyNi0xMC0wNVQwMDowMDowMC4wMDBaIiwibm90ZXMiOnsiemgiOiLpmpTnprvmtYvor5XniYjmnKwiLCJlbiI6Iklzb2xhdGVkIHRlc3QgcmVsZWFzZSJ9LCJwYWdlVXJsIjoiaHR0cHM6Ly9oYW9rZS5vcmcvc29mdHdhcmUvdjItbXV1cWJyd2ctcHJvZHVjdC9yZWxlYXNlcy92Mi9BbmRyb2lkL3N0YWJsZS9yZWxlYXNlLTEiLCJhcnRpZmFjdCI6eyJkaXN0cmlidXRpb24iOiJkaXJlY3QiLCJzaGEyNTYiOiJiYmJiYmJiYmJiYmJiYmJiYmJiYmJiYmJiYmJiYmJiYmJiYmJiYmJiYmJiYmJiYmJiYmJiYmJiYmJiYmJiYmJiIiwic2l6ZUJ5dGVzIjoxMjM0NTYsIm1pbk9TIjoiMjMiLCJhcmNoaXRlY3R1cmVzIjpbImFybTY0LXY4YSJdLCJhY3Rpb25VcmwiOiJodHRwczovL2hhb2tlLm9yZy9hcGkvY2xpZW50LXVwZGF0ZXMvdjIvcmVsZWFzZXMvdjItbXV1cWJyd2ctcHJvZHVjdC9BbmRyb2lkL3N0YWJsZS9yZWxlYXNlLTEvZG93bmxvYWQifX19","signature":"vVmJDWXjbDwGW5hbh1F9/B8NHnDnp3b+V4KvahONou0ulCb5E+jPiXbzAj8+yqsKkNiAMdRD+wBq/OeYuC8HAQ=="}"""

    private const val ANDROID_WITHDRAWN_ENVELOPE =
      """{"algorithm":"Ed25519","keyId":"haoke-v2-isolated-test","payload":"eyJzY2hlbWFWZXJzaW9uIjoyLCJwbGF0Zm9ybSI6IkFuZHJvaWQiLCJzb2Z0d2FyZUlkIjoidjItbXV1cWJyd2ctcHJvZHVjdCIsImFwcGxpY2F0aW9uSWQiOiJvcmcuaGFva2UudjJtdXVxYnJ3ZyIsImNoYW5uZWwiOiJzdGFibGUiLCJpZGVudGl0eSI6eyJraW5kIjoiYW5kcm9pZCIsImNlcnRpZmljYXRlU2hhMjU2IjoiYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYSJ9LCJyZXZpc2lvbiI6MiwiaXNzdWVkQXQiOiIyMDI2LTEwLTA1VDAwOjAwOjAwLjAwMFoiLCJleHBpcmVzQXQiOiIyMDI2LTEwLTA2VDAwOjAwOjAwLjAwMFoiLCJzdGF0dXMiOiJ3aXRoZHJhd24iLCJyZWxlYXNlIjpudWxsfQ==","signature":"G6oI3UXXdFllIK+Q2OiaAM/BJjsnvIm7MR48cxzEl+K6LYmIgXXv201+Mxh6wEsB779WrXrf/iJQI+SJ24msAA=="}"""

    private const val WINDOWS_PUBLISHED_ENVELOPE =
      """{"algorithm":"Ed25519","keyId":"haoke-v2-isolated-test","payload":"eyJzY2hlbWFWZXJzaW9uIjoyLCJwbGF0Zm9ybSI6IldpbmRvd3MiLCJzb2Z0d2FyZUlkIjoidjItbXV1cWJyd2ctcHJvZHVjdCIsImFwcGxpY2F0aW9uSWQiOiJvcmcuaGFva2UudjJtdXVxYnJ3ZyIsImNoYW5uZWwiOiJzdGFibGUiLCJpZGVudGl0eSI6eyJraW5kIjoiYXV0aGVudGljb2RlIiwicHVibGlzaGVyIjoiQ049SGFva2UgVGVzdCIsImNlcnRpZmljYXRlU2hhMjU2IjoiYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYWFhYSJ9LCJyZXZpc2lvbiI6MSwiaXNzdWVkQXQiOiIyMDI2LTEwLTA1VDAwOjAwOjAwLjAwMFoiLCJleHBpcmVzQXQiOiIyMDI2LTEwLTA2VDAwOjAwOjAwLjAwMFoiLCJzdGF0dXMiOiJwdWJsaXNoZWQiLCJyZWxlYXNlIjp7InJlbGVhc2VJZCI6InJlbGVhc2UtMSIsInNvZnR3YXJlSWQiOiJ2Mi1tdXVxYnJ3Zy1wcm9kdWN0IiwidmVyc2lvbkNvZGUiOjEwLCJ2ZXJzaW9uTmFtZSI6IjEuMCIsInB1Ymxpc2hlZEF0IjoiMjAyNi0xMC0wNVQwMDowMDowMC4wMDBaIiwibm90ZXMiOnsiemgiOiLpmpTnprvmtYvor5XniYjmnKwiLCJlbiI6Iklzb2xhdGVkIHRlc3QgcmVsZWFzZSJ9LCJwYWdlVXJsIjoiaHR0cHM6Ly9oYW9rZS5vcmcvc29mdHdhcmUvdjItbXV1cWJyd2ctcHJvZHVjdC9yZWxlYXNlcy92Mi9XaW5kb3dzL3N0YWJsZS9yZWxlYXNlLTEiLCJhcnRpZmFjdCI6eyJkaXN0cmlidXRpb24iOiJkaXJlY3QiLCJzaGEyNTYiOiJiYmJiYmJiYmJiYmJiYmJiYmJiYmJiYmJiYmJiYmJiYmJiYmJiYmJiYmJiYmJiYmJiYmJiYmJiYmJiYmJiYmJiIiwic2l6ZUJ5dGVzIjoxMjM0NTYsIm1pbk9TIjoiMTAuMC4xOTA0MSIsImFyY2hpdGVjdHVyZXMiOlsieDY0Il0sImFjdGlvblVybCI6Imh0dHBzOi8vaGFva2Uub3JnL2FwaS9jbGllbnQtdXBkYXRlcy92Mi9yZWxlYXNlcy92Mi1tdXVxYnJ3Zy1wcm9kdWN0L1dpbmRvd3Mvc3RhYmxlL3JlbGVhc2UtMS9kb3dubG9hZCJ9fX0=","signature":"aGAtTFC/EF7T34XfbCcEOLv/t5I9UfJnyBMf7yJq6eOh8BayVY4RS588r3MWEdNectJxYWlXXWQCQ+DQsJcXDQ=="}"""
  }

  private fun testConfig(
    softwareId: String = TEST_SOFTWARE_ID,
    applicationId: String = TEST_APP_ID,
    channel: String = "stable",
    certSha: String = TEST_CERT_SHA,
    publicKeys: Map<String, String> = mapOf(TEST_KEY_ID to TEST_PUBLIC_KEY_B64),
  ) =
    HaokeUpdateVerifier.ClientConfig(
      softwareId = softwareId,
      applicationId = applicationId,
      platform = "Android",
      channel = channel,
      certificateSha256 = certSha,
      publicKeys = publicKeys,
    )

  private fun testDevice(
    versionCode: Long = 5,
    sdkInt: Int = 35,
    abis: List<String> = listOf("arm64-v8a"),
  ) = HaokeUpdateVerifier.DeviceState(versionCode = versionCode, sdkInt = sdkInt, supportedAbis = abis)

  private fun expectCode(expectedCode: String, block: () -> Unit) {
    try {
      block()
      throw AssertionError("Expected UpdateVerificationException($expectedCode) but succeeded")
    } catch (e: HaokeUpdateVerifier.UpdateVerificationException) {
      assertEquals(expectedCode, e.code)
    }
  }

  @Test
  fun verifiesServerV2AndroidLifecycleNonePublishedWithdrawn() {
    val cfg = testConfig()
    val dev = testDevice(versionCode = 5, sdkInt = 35, abis = listOf("arm64-v8a"))

    // 1. Signed none (revision 0)
    val r0 = HaokeUpdateVerifier.verifyEnvelope(ANDROID_NONE_ENVELOPE, cfg, dev, null, TEST_NOW_MS)
    assertEquals("none", r0.availability)
    assertEquals(0L, r0.revision)
    assertNull(r0.release)

    // 2. Signed published (revision 1, versionCode 10 > 5)
    val r1 = HaokeUpdateVerifier.verifyEnvelope(ANDROID_PUBLISHED_ENVELOPE, cfg, dev, r0.checkpoint, TEST_NOW_MS)
    assertEquals("available", r1.availability)
    assertEquals(1L, r1.revision)
    assertNotNull(r1.release)
    assertEquals("1.0", r1.release!!.versionName)
    assertEquals(10L, r1.release!!.versionCode)
    assertEquals("隔离测试版本", r1.release!!.notesZh)
    assertEquals("Isolated test release", r1.release!!.notesEn)

    // 3. Re-verifying identical published revision succeeds (same business digest)
    val r1Again = HaokeUpdateVerifier.verifyEnvelope(ANDROID_PUBLISHED_ENVELOPE, cfg, dev, r1.checkpoint, TEST_NOW_MS + 60_000)
    assertEquals("available", r1Again.availability)
    assertEquals(r1.checkpoint.digest, r1Again.checkpoint.digest)

    // 4. Signed withdrawn (revision 2) clears release
    val r2 = HaokeUpdateVerifier.verifyEnvelope(ANDROID_WITHDRAWN_ENVELOPE, cfg, dev, r1.checkpoint, TEST_NOW_MS)
    assertEquals("withdrawn", r2.availability)
    assertEquals(2L, r2.revision)
    assertNull(r2.release)
    assertEquals(10L, r2.checkpoint.maxVersionCode)

    // 5. Rolling back from revision 2 -> revision 1 must fail
    expectCode("REVISION_ROLLBACK") {
      HaokeUpdateVerifier.verifyEnvelope(ANDROID_PUBLISHED_ENVELOPE, cfg, dev, r2.checkpoint, TEST_NOW_MS)
    }
  }

  @Test
  fun detectsCurrentAndIncompatibleDevices() {
    val cfg = testConfig()

    // Already on versionCode 10 -> current
    val current = HaokeUpdateVerifier.verifyEnvelope(
      ANDROID_PUBLISHED_ENVELOPE,
      cfg,
      testDevice(versionCode = 10, sdkInt = 35, abis = listOf("arm64-v8a")),
      null,
      TEST_NOW_MS,
    )
    assertEquals("current", current.availability)

    // Older Android API (< 23) -> incompatible
    val oldOs = HaokeUpdateVerifier.verifyEnvelope(
      ANDROID_PUBLISHED_ENVELOPE,
      cfg,
      testDevice(versionCode = 5, sdkInt = 22, abis = listOf("arm64-v8a")),
      null,
      TEST_NOW_MS,
    )
    assertEquals("incompatible", oldOs.availability)

    // Unsupported ABI -> incompatible
    val wrongAbi = HaokeUpdateVerifier.verifyEnvelope(
      ANDROID_PUBLISHED_ENVELOPE,
      cfg,
      testDevice(versionCode = 5, sdkInt = 35, abis = listOf("x86")),
      null,
      TEST_NOW_MS,
    )
    assertEquals("incompatible", wrongAbi.availability)
  }

  @Test
  fun rejectsTamperedPayloadWrongKeyCrossProductAndExpiry() {
    val cfg = testConfig()
    val dev = testDevice()

    // Tampered signature byte -> INVALID_SIGNATURE
    val envObj = JSONObject(ANDROID_PUBLISHED_ENVELOPE)
    val origSig = envObj.getString("signature")
    val flipped = (if (origSig[0] == 'A') "B" else "A") + origSig.substring(1)
    envObj.put("signature", flipped)
    expectCode("INVALID_SIGNATURE") {
      HaokeUpdateVerifier.verifyEnvelope(envObj.toString(), cfg, dev, null, TEST_NOW_MS)
    }

    // Untrusted pinned key -> UNTRUSTED_KEY
    expectCode("UNTRUSTED_KEY") {
      HaokeUpdateVerifier.verifyEnvelope(
        ANDROID_PUBLISHED_ENVELOPE,
        testConfig(publicKeys = mapOf(HaokeUpdateVerifier.PINNED_KEY_ID to HaokeUpdateVerifier.PINNED_PUBLIC_KEY_B64)),
        dev,
        null,
        TEST_NOW_MS,
      )
    }

    // Cross-platform (Windows envelope sent to Android client) -> IDENTITY_MISMATCH
    expectCode("IDENTITY_MISMATCH") {
      HaokeUpdateVerifier.verifyEnvelope(WINDOWS_PUBLISHED_ENVELOPE, cfg, dev, null, TEST_NOW_MS)
    }

    // Wrong softwareId / applicationId / channel / signing cert -> IDENTITY_MISMATCH
    expectCode("IDENTITY_MISMATCH") {
      HaokeUpdateVerifier.verifyEnvelope(
        ANDROID_PUBLISHED_ENVELOPE,
        testConfig(softwareId = "other-software-id"),
        dev,
        null,
        TEST_NOW_MS,
      )
    }
    expectCode("IDENTITY_MISMATCH") {
      HaokeUpdateVerifier.verifyEnvelope(
        ANDROID_PUBLISHED_ENVELOPE,
        testConfig(applicationId = "me.ahmetcetinkaya.whph"),
        dev,
        null,
        TEST_NOW_MS,
      )
    }
    expectCode("IDENTITY_MISMATCH") {
      HaokeUpdateVerifier.verifyEnvelope(
        ANDROID_PUBLISHED_ENVELOPE,
        testConfig(channel = "qa"),
        dev,
        null,
        TEST_NOW_MS,
      )
    }
    expectCode("IDENTITY_MISMATCH") {
      HaokeUpdateVerifier.verifyEnvelope(
        ANDROID_PUBLISHED_ENVELOPE,
        testConfig(certSha = "2634cbd6f8e2b791b666fef1cde457f95662387ea292320c69f9a56dfc33dc01"),
        dev,
        null,
        TEST_NOW_MS,
      )
    }

    // Expired (after 2026-10-06T00:00:00.000Z) -> EXPIRED_OR_FUTURE
    expectCode("EXPIRED_OR_FUTURE") {
      HaokeUpdateVerifier.verifyEnvelope(
        ANDROID_PUBLISHED_ENVELOPE,
        cfg,
        dev,
        null,
        TEST_NOW_MS + 25L * 3600L * 1000L,
      )
    }

    // Too far in future (issuedAt > now + 5m) -> EXPIRED_OR_FUTURE
    expectCode("EXPIRED_OR_FUTURE") {
      HaokeUpdateVerifier.verifyEnvelope(
        ANDROID_PUBLISHED_ENVELOPE,
        cfg,
        dev,
        null,
        TEST_NOW_MS - 10L * 60L * 1000L,
      )
    }

    // Changed content at same revision -> REVISION_CONTENT_CHANGED
    val forgedCp = HaokeUpdateVerifier.Checkpoint(
      revision = 1L,
      digest = "ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff",
      maxVersionCode = 10L,
    )
    expectCode("REVISION_CONTENT_CHANGED") {
      HaokeUpdateVerifier.verifyEnvelope(ANDROID_PUBLISHED_ENVELOPE, cfg, dev, forgedCp, TEST_NOW_MS)
    }

    // Production WHPH default config sanity check
    val prodCfg = HaokeUpdateVerifier.defaultConfig("2634cbd6f8e2b791b666fef1cde457f95662387ea292320c69f9a56dfc33dc01")
    assertEquals(
      "https://haoke.org/api/client-updates/v2/Android/me.ahmetcetinkaya.whph/stable",
      HaokeUpdateVerifier.feedUrlFor(prodCfg),
    )
    assertTrue(prodCfg.publicKeys.containsKey("haoke-updates-000ef7a45a5a58d5"))
    assertFalse(Ed25519Verifier.verify(ByteArray(31), ByteArray(10), ByteArray(64)))
  }
}
