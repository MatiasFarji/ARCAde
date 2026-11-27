package com.mattkingst.arcade

import org.bouncycastle.asn1.ASN1Encoding
import org.bouncycastle.asn1.nist.NISTObjectIdentifiers
import org.bouncycastle.asn1.x500.X500NameBuilder
import org.bouncycastle.asn1.x500.style.BCStyle
import org.bouncycastle.cert.X509CertificateHolder
import org.bouncycastle.cert.jcajce.JcaCertStore
import org.bouncycastle.cert.jcajce.JcaX509CertificateConverter
import org.bouncycastle.cms.CMSProcessableByteArray
import org.bouncycastle.cms.CMSSignedDataGenerator
import org.bouncycastle.cms.jcajce.JcaSignerInfoGeneratorBuilder
import org.bouncycastle.jce.provider.BouncyCastleProvider
import org.bouncycastle.openssl.PEMParser
import org.bouncycastle.openssl.jcajce.JcaPEMKeyConverter
import org.bouncycastle.openssl.jcajce.JcaPEMWriter
import org.bouncycastle.openssl.jcajce.JceOpenSSLPKCS8DecryptorProviderBuilder
import org.bouncycastle.openssl.jcajce.JceOpenSSLPKCS8EncryptorBuilder
import org.bouncycastle.openssl.jcajce.JcaPKCS8Generator
import org.bouncycastle.operator.jcajce.JcaContentSignerBuilder
import org.bouncycastle.operator.jcajce.JcaContentVerifierProviderBuilder
import org.bouncycastle.operator.jcajce.JcaDigestCalculatorProviderBuilder
import org.bouncycastle.pkcs.PKCS10CertificationRequest
import org.bouncycastle.pkcs.PKCS8EncryptedPrivateKeyInfo
import org.bouncycastle.pkcs.jcajce.JcaPKCS10CertificationRequestBuilder
import java.io.StringWriter
import java.security.KeyPairGenerator
import java.security.cert.CertPathBuilder
import java.security.cert.CertStore
import java.security.cert.CollectionCertStoreParameters
import java.security.cert.PKIXBuilderParameters
import java.security.cert.TrustAnchor
import java.security.cert.X509CertSelector
import java.security.interfaces.RSAPrivateCrtKey
import java.security.interfaces.RSAPublicKey

internal object ArcaCrypto {
    // Pass the provider instance explicitly. Android also ships a provider named BC.
    private val provider = BouncyCastleProvider()
    private val cuitPattern = Regex("[0-9]{11}")

    private fun pem(value: Any): String {
        val text = StringWriter()
        JcaPEMWriter(text).use { it.writeObject(value) }
        return text.toString()
    }

    private inline fun <reified T> read(pem: String): T =
        PEMParser(pem.reader()).use { it.readObject() as T }

    private fun privateKey(encrypted: String, passphrase: String): RSAPrivateCrtKey {
        val password = passphrase.toCharArray()
        try {
            val decryptor = JceOpenSSLPKCS8DecryptorProviderBuilder()
                .setProvider(provider).build(password)
            val key = read<PKCS8EncryptedPrivateKeyInfo>(encrypted).decryptPrivateKeyInfo(decryptor)
            return JcaPEMKeyConverter().setProvider(provider).getPrivateKey(key) as RSAPrivateCrtKey
        } finally {
            password.fill('\u0000')
        }
    }

    fun generate(cuit: String, passphrase: String): Map<String, String> {
        require(cuitPattern.matches(cuit))
        val keys = KeyPairGenerator.getInstance("RSA").apply { initialize(2048) }.generateKeyPair()
        val subject = X500NameBuilder(BCStyle.INSTANCE)
            .addRDN(BCStyle.C, "AR")
            .addRDN(BCStyle.O, "ARCAde")
            .addRDN(BCStyle.CN, "arcade")
            .addRDN(BCStyle.SERIALNUMBER, "CUIT $cuit")
            .build()
        val signer = JcaContentSignerBuilder("SHA256withRSA").setProvider(provider).build(keys.private)
        val csr = JcaPKCS10CertificationRequestBuilder(subject, keys.public).build(signer)
        val password = passphrase.toCharArray()
        try {
            val encryptor = JceOpenSSLPKCS8EncryptorBuilder(NISTObjectIdentifiers.id_aes256_CBC)
                .setProvider(provider).setIterationCount(100_000).setPassword(password).build()
            return mapOf("key" to pem(JcaPKCS8Generator(keys.private, encryptor)), "csr" to pem(csr))
        } finally {
            password.fill('\u0000')
        }
    }

    fun matches(csr: String, certificate: String): Boolean = runCatching {
        read<PKCS10CertificationRequest>(csr).subjectPublicKeyInfo ==
            read<X509CertificateHolder>(certificate).subjectPublicKeyInfo
    }.getOrDefault(false)

    fun validate(csr: String, certificate: String, authority: String, expectedCuit: String?,
                 encrypted: String, passphrase: String): Map<String, Any>? = runCatching {
        val holder = read<X509CertificateHolder>(certificate)
        val subject = holder.subject
        val alias = subject.getRDNs(BCStyle.CN).single().first.value.toString()
        require(alias.equals("arcade", ignoreCase = true))
        val serial = subject.getRDNs(BCStyle.SERIALNUMBER).single().first.value.toString()
        val cuit = Regex("CUIT\\s+([0-9]{11})", RegexOption.IGNORE_CASE).matchEntire(serial)!!.groupValues[1]
        require(expectedCuit == null || expectedCuit == cuit)

        val converter = JcaX509CertificateConverter().setProvider(provider)
        val leaf = converter.getCertificate(holder)
        leaf.checkValidity()
        val trusted = PEMParser(authority.reader()).use { parser ->
            generateSequence { parser.readObject() }
                .filterIsInstance<X509CertificateHolder>()
                .map { TrustAnchor(converter.getCertificate(it), null) }.toSet()
        }
        val candidates = PEMParser(certificate.reader()).use { parser ->
            generateSequence { parser.readObject() }.filterIsInstance<X509CertificateHolder>()
                .map(converter::getCertificate).toList()
        }
        val parameters = PKIXBuilderParameters(trusted, X509CertSelector().apply { this.certificate = leaf })
        parameters.isRevocationEnabled = false
        parameters.addCertStore(CertStore.getInstance("Collection", CollectionCertStoreParameters(candidates)))
        CertPathBuilder.getInstance("PKIX", provider).build(parameters)

        val key = privateKey(encrypted, passphrase)
        val publicKey = leaf.publicKey as RSAPublicKey
        require(key.modulus == publicKey.modulus && key.publicExponent == publicKey.publicExponent)
        val request = read<PKCS10CertificationRequest>(csr)
        require(request.subjectPublicKeyInfo == holder.subjectPublicKeyInfo)
        require(request.isSignatureValid(JcaContentVerifierProviderBuilder().setProvider(provider).build(publicKey)))
        mapOf("cuit" to cuit, "expires" to leaf.notAfter.time)
    }.getOrNull()

    fun sign(certificate: String, encrypted: String, passphrase: String, content: ByteArray): ByteArray {
        val holder = read<X509CertificateHolder>(certificate)
        val leaf = JcaX509CertificateConverter().setProvider(provider).getCertificate(holder)
        val signer = JcaContentSignerBuilder("SHA256withRSA").setProvider(provider)
            .build(privateKey(encrypted, passphrase))
        val digest = JcaDigestCalculatorProviderBuilder().setProvider(provider).build()
        return CMSSignedDataGenerator().apply {
            addSignerInfoGenerator(JcaSignerInfoGeneratorBuilder(digest).build(signer, holder))
            addCertificates(JcaCertStore(listOf(leaf)))
        }.generate(CMSProcessableByteArray(content), true).toASN1Structure().getEncoded(ASN1Encoding.DER)
    }
}
