package com.zerogentic.expensetracker

import android.content.Intent
import android.provider.ContactsContract
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** Hosts the Flutter UI and opens the system contact picker for friends' numbers. */
class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        registerContacts(flutterEngine)
    }

    // ---- Contact picker: the system picker, so no contacts permission is needed ----
    private val pickContactCode = 4343
    private var pendingPick: MethodChannel.Result? = null

    private fun registerContacts(flutterEngine: FlutterEngine) {
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "zg/contacts")
            .setMethodCallHandler { call, result ->
                if (call.method == "pickPhone") {
                    pendingPick?.success(null)
                    pendingPick = result
                    try {
                        startActivityForResult(
                            Intent(Intent.ACTION_PICK, ContactsContract.CommonDataKinds.Phone.CONTENT_URI),
                            pickContactCode
                        )
                    } catch (e: Exception) {
                        pendingPick = null
                        result.success(null)
                    }
                } else {
                    result.notImplemented()
                }
            }
    }

    @Deprecated("Uses the classic activity result API")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != pickContactCode) return
        val result = pendingPick ?: return
        pendingPick = null
        val uri = data?.data
        if (resultCode != RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        var picked: Map<String, String>? = null
        try {
            contentResolver.query(
                uri,
                arrayOf(
                    ContactsContract.CommonDataKinds.Phone.NUMBER,
                    ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME
                ),
                null, null, null
            )?.use { c ->
                if (c.moveToFirst()) {
                    picked = mapOf("phone" to (c.getString(0) ?: ""), "name" to (c.getString(1) ?: ""))
                }
            }
        } catch (e: Exception) {
            picked = null
        }
        result.success(picked)
    }
}
