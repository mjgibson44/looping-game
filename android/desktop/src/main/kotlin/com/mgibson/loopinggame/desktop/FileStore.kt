package com.mgibson.loopinggame.desktop

import com.mgibson.loopinggame.core.KeyValueStore
import java.io.File
import java.util.Properties

/** Settings and stats for the desktop build, saved to a properties file. */
class FileStore(private val file: File) : KeyValueStore {
    private val properties = Properties().also { props ->
        if (file.exists()) file.inputStream().use { props.load(it) }
    }

    override fun getString(key: String): String? = properties.getProperty(key)

    override fun putString(key: String, value: String?) {
        if (value == null) properties.remove(key) else properties.setProperty(key, value)
        file.parentFile?.mkdirs()
        file.outputStream().use { properties.store(it, null) }
    }
}
