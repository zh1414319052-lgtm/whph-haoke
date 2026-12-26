package me.ahmetcetinkaya.whph.updates

import java.math.BigInteger
import java.security.MessageDigest

/**
 * Pure-Kotlin RFC 8032 Ed25519 signature verifier.
 *
 * Works identically across Android API 24-36 and standard JVM unit tests without
 * relying on API 33+ JCA Ed25519 providers or external cryptographic libraries.
 */
object Ed25519Verifier {
  // Field prime p = 2^255 - 19
  private val P: BigInteger = BigInteger.ONE.shiftLeft(255).subtract(BigInteger.valueOf(19))

  // Group order L = 2^252 + 27742317777372353535851937790883648493
  private val L: BigInteger =
    BigInteger.ONE.shiftLeft(252).add(BigInteger("27742317777372353535851937790883648493"))

  // Curve constant d = -121665 * inv(121666) mod p
  private val D: BigInteger =
    BigInteger.valueOf(-121665)
      .multiply(BigInteger.valueOf(121666).modInverse(P))
      .mod(P)

  // sqrt(-1) mod p = 2^((p - 1) / 4) mod p
  private val SQRT_M1: BigInteger =
    BigInteger.valueOf(2).modPow(P.subtract(BigInteger.ONE).shiftRight(2), P)

  // (p + 3) / 8
  private val P_PLUS_3_DIV_8: BigInteger = P.add(BigInteger.valueOf(3)).shiftRight(3)

  private val TWO: BigInteger = BigInteger.valueOf(2)
  private val ONE: BigInteger = BigInteger.ONE
  private val ZERO: BigInteger = BigInteger.ZERO

  private data class ExtPoint(
    val x: BigInteger,
    val y: BigInteger,
    val z: BigInteger,
    val t: BigInteger,
  )

  private val NEUTRAL = ExtPoint(ZERO, ONE, ONE, ZERO)

  // Standard RFC 8032 base point B
  private val BASE_POINT: ExtPoint by lazy {
    val by = BigInteger.valueOf(4).multiply(BigInteger.valueOf(5).modInverse(P)).mod(P)
    val bx = recoverX(by, false) ?: throw IllegalStateException("Failed to initialize Ed25519 B")
    ExtPoint(bx, by, ONE, bx.multiply(by).mod(P))
  }

  /**
   * Verifies an RFC 8032 Ed25519 signature over the exact message bytes.
   * Rejects non-canonical public keys, non-canonical R encodings, and S >= L.
   */
  fun verify(publicKey: ByteArray, message: ByteArray, signature: ByteArray): Boolean {
    if (publicKey.size != 32 || signature.size != 64) return false

    val rBytes = signature.copyOfRange(0, 32)
    val sBytes = signature.copyOfRange(32, 64)

    val s = decodeLittleEndian(sBytes)
    if (s >= L) return false

    val aPoint = decodePoint(publicKey) ?: return false
    val rPoint = decodePoint(rBytes) ?: return false

    val digest = MessageDigest.getInstance("SHA-512")
    digest.update(rBytes)
    digest.update(publicKey)
    digest.update(message)
    val k = decodeLittleEndian(digest.digest()).mod(L)

    val lhs = scalarMul(BASE_POINT, s)
    val rhs = pointAdd(rPoint, scalarMul(aPoint, k))
    return pointsEqual(lhs, rhs)
  }

  private fun decodeLittleEndian(bytes: ByteArray): BigInteger {
    val reversed = ByteArray(bytes.size)
    for (i in bytes.indices) {
      reversed[bytes.size - 1 - i] = bytes[i]
    }
    return BigInteger(1, reversed)
  }

  private fun decodePoint(encoded: ByteArray): ExtPoint? {
    if (encoded.size != 32) return null
    val copy = encoded.copyOf()
    val signBit = (copy[31].toInt() and 0x80) != 0
    copy[31] = (copy[31].toInt() and 0x7F).toByte()
    val y = decodeLittleEndian(copy)
    if (y >= P) return null
    val x = recoverX(y, signBit) ?: return null
    return ExtPoint(x, y, ONE, x.multiply(y).mod(P))
  }

  private fun recoverX(y: BigInteger, signBit: Boolean): BigInteger? {
    val y2 = y.multiply(y).mod(P)
    val u = y2.subtract(ONE).mod(P)
    val v = D.multiply(y2).add(ONE).mod(P)
    if (v == ZERO) return null

    // x2 = u / v mod p
    val x2 = u.multiply(v.modInverse(P)).mod(P)
    if (x2 == ZERO) {
      return if (signBit) null else ZERO
    }

    var x = x2.modPow(P_PLUS_3_DIV_8, P)
    if (x.multiply(x).subtract(x2).mod(P) != ZERO) {
      x = x.multiply(SQRT_M1).mod(P)
    }
    if (x.multiply(x).subtract(x2).mod(P) != ZERO) {
      return null
    }

    if (x.testBit(0) != signBit) {
      x = P.subtract(x)
    }
    return x
  }

  private fun pointAdd(p1: ExtPoint, p2: ExtPoint): ExtPoint {
    val a = p1.y.subtract(p1.x).multiply(p2.y.subtract(p2.x)).mod(P)
    val b = p1.y.add(p1.x).multiply(p2.y.add(p2.x)).mod(P)
    val c = TWO.multiply(p1.t).multiply(p2.t).multiply(D).mod(P)
    val d = TWO.multiply(p1.z).multiply(p2.z).mod(P)
    val e = b.subtract(a).mod(P)
    val f = d.subtract(c).mod(P)
    val g = d.add(c).mod(P)
    val h = b.add(a).mod(P)

    val x3 = e.multiply(f).mod(P)
    val y3 = g.multiply(h).mod(P)
    val t3 = e.multiply(h).mod(P)
    val z3 = f.multiply(g).mod(P)
    return ExtPoint(x3, y3, z3, t3)
  }

  private fun pointDouble(p: ExtPoint): ExtPoint {
    val a = p.x.multiply(p.x).mod(P)
    val b = p.y.multiply(p.y).mod(P)
    val c = TWO.multiply(p.z).multiply(p.z).mod(P)
    val h = a.add(b).mod(P)
    val xy = p.x.add(p.y).mod(P)
    val e = h.subtract(xy.multiply(xy).mod(P)).mod(P)
    val g = a.subtract(b).mod(P)
    val f = c.add(g).mod(P)

    val x3 = e.multiply(f).mod(P)
    val y3 = g.multiply(h).mod(P)
    val t3 = e.multiply(h).mod(P)
    val z3 = f.multiply(g).mod(P)
    return ExtPoint(x3, y3, z3, t3)
  }

  private fun scalarMul(point: ExtPoint, scalar: BigInteger): ExtPoint {
    var result = NEUTRAL
    var addend = point
    var k = scalar
    while (k > ZERO) {
      if (k.testBit(0)) {
        result = pointAdd(result, addend)
      }
      addend = pointDouble(addend)
      k = k.shiftRight(1)
    }
    return result
  }

  private fun pointsEqual(p1: ExtPoint, p2: ExtPoint): Boolean {
    val xEq = p1.x.multiply(p2.z).subtract(p2.x.multiply(p1.z)).mod(P) == ZERO
    val yEq = p1.y.multiply(p2.z).subtract(p2.y.multiply(p1.z)).mod(P) == ZERO
    return xEq && yEq
  }
}
