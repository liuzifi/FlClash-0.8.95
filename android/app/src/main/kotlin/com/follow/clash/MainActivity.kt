package com.follow.clash

import android.content.Intent
import androidx.core.content.pm.ShortcutManagerCompat
import com.follow.clash.plugins.AppPlugin
import com.follow.clash.plugins.ServicePlugin
import com.follow.clash.plugins.TilePlugin
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.plugins.add(AppPlugin())
        flutterEngine.plugins.add(ServicePlugin())
        flutterEngine.plugins.add(TilePlugin())
        ServiceState.attachFlutterEngine(flutterEngine)
        handleShortcutIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleShortcutIntent(intent)
    }

    private fun handleShortcutIntent(intent: Intent?) {
        if (intent == null) {
            return
        }
        val shortcut = when (intent.action) {
            AppPlugin.ACTION_SWITCH_NODE -> AppPlugin.SHORTCUT_SWITCH_NODE
            AppPlugin.ACTION_SCAN_QR -> AppPlugin.SHORTCUT_SCAN_QR
            else -> return
        }
        if ((intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0) {
            intent.action = null
            return
        }
        intent.action = null
        ShortcutManagerCompat.reportShortcutUsed(this, shortcut)
        flutterEngine?.plugin<AppPlugin>()?.dispatchShortcut(shortcut)
    }

    override fun onDestroy() {
        flutterEngine?.let(ServiceState::detachFlutterEngine)
        super.onDestroy()
    }
}
