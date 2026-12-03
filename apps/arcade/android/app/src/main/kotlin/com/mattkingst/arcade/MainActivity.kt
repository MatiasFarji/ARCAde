package com.mattkingst.arcade

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import androidx.core.content.FileProvider
import androidx.browser.auth.AuthTabIntent
import androidx.browser.customtabs.CustomTabsClient
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayInputStream
import java.io.File
import java.io.InputStream
import java.util.concurrent.Executors

class MainActivity : FlutterFragmentActivity() {
    private val worker = Executors.newSingleThreadExecutor()
    private var pendingSave: Pair<() -> InputStream, MethodChannel.Result>? = null
    private var pendingAuth: Pair<Uri, MethodChannel.Result>? = null
    private val authLauncher = AuthTabIntent.registerActivityResultLauncher(this) { outcome ->
        val (completion, reply) = pendingAuth ?: return@registerActivityResultLauncher
        pendingAuth = null
        if (outcome.resultCode == AuthTabIntent.RESULT_OK && outcome.resultUri == completion) {
            reply.success(null)
        } else {
            reply.error("AUTH_CANCELLED", "La autorización se canceló.", null)
        }
    }


    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(messenger, "arcade/android_updates").setMethodCallHandler { call, result ->
            if (call.method != "openInstaller") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val opened = runCatching {
                val root = File(cacheDir, "updates").canonicalPath + File.separator
                val file = File(call.arguments as String).canonicalFile
                require(file.path.startsWith(root) && file.extension == "apk" && file.isFile)
                val uri = FileProvider.getUriForFile(this, "$packageName.documents", file)
                startActivity(Intent(Intent.ACTION_VIEW).apply {
                    setDataAndType(uri, "application/vnd.android.package-archive")
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                })
            }.isSuccess
            result.success(opened)
        }
        MethodChannel(messenger, "arcade/android_auth").setMethodCallHandler { call, result ->
            if (call.method != "openAuthTab") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val authorization = call.argument<String>("authorization")?.let(Uri::parse)
            val completion = call.argument<String>("completion")?.let(Uri::parse)
            if (authorization?.scheme != "https" || authorization.host != "accounts.google.com" ||
                completion?.scheme != "arcade-auth" || completion.host != "finished" || pendingAuth != null) {
                result.error("AUTH_INVALID", "No se pudo iniciar la autorización.", null)
                return@setMethodCallHandler
            }
            val browser = CustomTabsClient.getPackageName(this, null)
            if (browser == null || !CustomTabsClient.isAuthTabSupported(this, browser)) {
                result.error("AUTH_UNAVAILABLE", "El navegador no admite Auth Tab.", null)
                return@setMethodCallHandler
            }
            val tab = AuthTabIntent.Builder().build()
            tab.intent.setPackage(browser)
            pendingAuth = completion to result
            try {
                tab.launch(authLauncher, authorization, completion.scheme!!)
            } catch (_: ActivityNotFoundException) {
                pendingAuth = null
                result.error("AUTH_UNAVAILABLE", "No se pudo abrir Auth Tab.", null)
            }
        }
        MethodChannel(messenger, "arcade/android_crypto").setMethodCallHandler { call, result ->
            fun text(key: String): String = requireNotNull(call.argument<String>(key))
            worker.execute {
                try {
                    val value = when (call.method) {
                        "generate" -> ArcaCrypto.generate(text("cuit"), text("passphrase"))
                        "matches" -> ArcaCrypto.matches(text("csr"), text("pem"))
                        "validate" -> ArcaCrypto.validate(
                            text("csr"), text("pem"), text("authority"), call.argument("cuit"),
                            text("key"), text("passphrase"),
                        )
                        "sign" -> ArcaCrypto.sign(
                            text("pem"), text("key"), text("passphrase"),
                            requireNotNull(call.argument<ByteArray>("content")),
                        )
                        else -> {
                            runOnUiThread { result.notImplemented() }
                            return@execute
                        }
                    }
                    runOnUiThread { result.success(value) }
                } catch (_: Exception) {
                    runOnUiThread { result.error("ARCA_CRYPTO", "No se pudo procesar el certificado.", null) }
                }
            }
        }
        MethodChannel(messenger, "arcade/android_documents").setMethodCallHandler { call, result ->
            val name = call.argument<String>("name")
            val mime = call.argument<String>("mime")
            val bytes = call.argument<ByteArray>("bytes")
            val source = if (call.method == "saveFile") {
                runCatching {
                    call.argument<String>("path")?.let { File(it).canonicalFile }
                        ?.takeIf { it.path.startsWith(cacheDir.canonicalPath + File.separator) && it.isFile }
                }.getOrNull()
            } else null
            if (name.isNullOrBlank() || mime == null || File(name).name != name ||
                (if (call.method == "saveFile") source == null else bytes == null)) {
                result.error("DOCUMENT", "Documento inválido.", null)
                return@setMethodCallHandler
            }
            when (call.method) {
                "save", "saveFile" -> {
                    if (pendingSave != null) {
                        result.error("DOCUMENT", "Ya hay un guardado en curso.", null)
                        return@setMethodCallHandler
                    }
                    val input: () -> InputStream = if (source != null) {
                        { source.inputStream() }
                    } else {
                        { ByteArrayInputStream(requireNotNull(bytes)) }
                    }
                    pendingSave = input to result
                    try {
                        startActivityForResult(Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = mime
                            putExtra(Intent.EXTRA_TITLE, name)
                        }, saveRequest)
                    } catch (_: ActivityNotFoundException) {
                        pendingSave = null
                        result.error("DOCUMENT", "No se pudo abrir el selector de archivos.", null)
                    } catch (_: SecurityException) {
                        pendingSave = null
                        result.error("DOCUMENT", "Android no permitió abrir el selector de archivos.", null)
                    }
                }
                "open" -> worker.execute {
                    try {
                        val root = File(cacheDir, "pdf").apply { mkdirs() }
                        root.listFiles()?.filter { it.lastModified() < System.currentTimeMillis() - 86_400_000 }
                            ?.forEach { it.delete() }
                        val file = File(root, name).apply { writeBytes(requireNotNull(bytes)) }
                        val uri = FileProvider.getUriForFile(this, "$packageName.documents", file)
                        runOnUiThread {
                            try {
                                val view = Intent(Intent.ACTION_VIEW).apply {
                                    setDataAndType(uri, mime)
                                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                }
                                if (view.resolveActivity(packageManager) == null) {
                                    result.success(false)
                                } else {
                                    startActivity(Intent.createChooser(view, "Abrir PDF"))
                                    result.success(true)
                                }
                            } catch (_: ActivityNotFoundException) {
                                result.success(false)
                            } catch (_: SecurityException) {
                                result.error("DOCUMENT", "Android no permitió abrir el PDF con el visor.", null)
                            }
                        }
                    } catch (_: Exception) {
                        runOnUiThread { result.error("DOCUMENT", "No se pudo abrir el documento.", null) }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    @Deprecated("FlutterActivity forwards document picker results through this callback")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != saveRequest) return
        val (input, reply) = pendingSave ?: return
        pendingSave = null
        val uri: Uri = data?.data ?: run {
            reply.success(false)
            return
        }
        if (resultCode != RESULT_OK) {
            reply.success(false)
            return
        }
        worker.execute {
            try {
                requireNotNull(contentResolver.openOutputStream(uri, "wt")).use { output ->
                    input().use { it.copyTo(output, bufferSize = 64 * 1024) }
                }
                runOnUiThread { reply.success(true) }
            } catch (_: Exception) {
                runOnUiThread { reply.error("DOCUMENT", "No se pudo guardar el documento.", null) }
            }
        }
    }

    override fun onDestroy() {
        pendingAuth?.second?.error("AUTH_CANCELLED", "La autorización se canceló.", null)
        pendingAuth = null
        pendingSave?.second?.success(false)
        pendingSave = null
        worker.shutdown()
        super.onDestroy()
    }

    companion object {
        private const val saveRequest = 5173
    }
}
