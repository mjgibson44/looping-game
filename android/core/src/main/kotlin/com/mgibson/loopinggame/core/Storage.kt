package com.mgibson.loopinggame.core

import kotlinx.serialization.json.Json

/** Simple key-value persistence (Swift's `UserDefaults`). Each platform plugs in its own. */
interface KeyValueStore {
    fun getString(key: String): String?
    fun putString(key: String, value: String?)
    fun getInt(key: String): Int? = getString(key)?.toIntOrNull()
    fun putInt(key: String, value: Int) = putString(key, value.toString())
    fun getBoolean(key: String): Boolean? = getString(key)?.toBooleanStrictOrNull()
    fun putBoolean(key: String, value: Boolean) = putString(key, value.toString())
    fun remove(key: String) = putString(key, null)
}

/** Keeps values in memory only: the default, and what tests use. */
class InMemoryStore : KeyValueStore {
    private val values = mutableMapOf<String, String>()

    override fun getString(key: String): String? = values[key]

    override fun putString(key: String, value: String?) {
        if (value == null) values.remove(key) else values[key] = value
    }
}

object Storage {
    /** The app sets this at launch (SharedPreferences on Android, a file on desktop). */
    var store: KeyValueStore = InMemoryStore()

    val json = Json { ignoreUnknownKeys = true; encodeDefaults = true }
}
