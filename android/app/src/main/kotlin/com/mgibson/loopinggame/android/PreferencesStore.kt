package com.mgibson.loopinggame.android

import android.content.SharedPreferences
import com.mgibson.loopinggame.core.KeyValueStore

/** Settings and stats, saved in SharedPreferences (the Android `UserDefaults`). */
class PreferencesStore(private val preferences: SharedPreferences) : KeyValueStore {
    override fun getString(key: String): String? = preferences.getString(key, null)

    override fun putString(key: String, value: String?) {
        preferences.edit().apply { if (value == null) remove(key) else putString(key, value) }.apply()
    }
}
