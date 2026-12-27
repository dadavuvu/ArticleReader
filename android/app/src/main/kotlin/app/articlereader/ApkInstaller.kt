package app.articlereader

import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.os.Build
import io.flutter.plugin.common.MethodChannel
import java.io.File
import kotlin.concurrent.thread

/**
 * Installs a downloaded update over this app with PackageInstaller.
 *
 * From Android 12 an app may update itself without a system prompt. Older
 * versions, and the first install before "install unknown apps" is allowed,
 * show the system's own confirmation. Android refuses an APK signed with
 * another key, so a tampered download cannot be installed.
 */
class ApkInstaller(private val activity: Activity) {
    /**
     * Answers [result] with an error if the install fails, or with success once
     * the system confirmation is on screen. After an update without a prompt
     * there is no answer: Android has already closed the app.
     */
    fun install(apk: File, result: MethodChannel.Result) {
        var pending: MethodChannel.Result? = result
        InstallReceiver.onStatus = { status, message, confirm ->
            if (status == PackageInstaller.STATUS_PENDING_USER_ACTION && confirm != null) {
                try {
                    activity.startActivity(confirm)
                    pending?.success(null)
                } catch (e: Exception) {
                    pending?.error("INSTALL_FAILED", e.message, null)
                }
            } else if (status == PackageInstaller.STATUS_SUCCESS) {
                pending?.success(null)
            } else {
                pending?.error("INSTALL_FAILED", message, null)
            }
            pending = null
        }
        thread {
            try {
                commit(apk)
            } catch (e: Exception) {
                activity.runOnUiThread {
                    pending?.error("INSTALL_FAILED", e.message, null)
                    pending = null
                }
            }
        }
    }

    private fun commit(apk: File) {
        val installer = activity.packageManager.packageInstaller
        // Left over from an install the user never confirmed.
        for (old in installer.mySessions) {
            try {
                installer.abandonSession(old.sessionId)
            } catch (_: Exception) {
            }
        }
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
        params.setAppPackageName(activity.packageName)
        params.setSize(apk.length())
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            params.setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
        }
        val id = installer.createSession(params)
        try {
            installer.openSession(id).use { session ->
                session.openWrite("base.apk", 0, apk.length()).use { out ->
                    apk.inputStream().use { it.copyTo(out, 1 shl 16) }
                    session.fsync(out)
                }
                // Mutable: the system adds the status extras.
                val mutable = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0
                val status = PendingIntent.getBroadcast(
                    activity, id, Intent(activity, InstallReceiver::class.java),
                    PendingIntent.FLAG_UPDATE_CURRENT or mutable,
                )
                session.commit(status.intentSender)
            }
        } catch (e: Exception) {
            try {
                installer.abandonSession(id)
            } catch (_: Exception) {
            }
            throw e
        }
    }
}

/** Not exported, so no other app can send a fake status with its own intent. */
class InstallReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        @Suppress("DEPRECATION")
        val confirm = intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)
        onStatus?.invoke(
            intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE),
            intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE),
            confirm,
        )
    }

    companion object {
        var onStatus: ((status: Int, message: String?, confirm: Intent?) -> Unit)? = null
    }
}
