package com.wificonnect.app

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** Student ID and password, encrypted with a key that never leaves the Android Keystore. */
object Credentials {
    private const val KEY_ALIAS = "wificonnect.credentials"
    private const val PREFS = "credentials"
    private const val TRANSFORMATION = "AES/GCM/NoPadding"
    private const val IV_LENGTH = 12

    fun studentId(context: Context): String = read(context, "studentId")
    fun password(context: Context): String = read(context, "password")
    fun isConfigured(context: Context): Boolean = studentId(context).isNotEmpty() && password(context).isNotEmpty()

    fun setStudentId(context: Context, value: String) = write(context, "studentId", value)
    fun setPassword(context: Context, value: String) = write(context, "password", value)

    /** Other saved accounts, as JSON (see [Accounts]). */
    fun savedAccounts(context: Context): String = read(context, "savedAccounts")
    fun setSavedAccounts(context: Context, value: String) = write(context, "savedAccounts", value)

    private fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    private fun read(context: Context, name: String): String {
        val stored = prefs(context).getString(name, null) ?: return ""
        return runCatching {
            val bytes = Base64.decode(stored, Base64.NO_WRAP)
            val cipher = Cipher.getInstance(TRANSFORMATION)
            cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, bytes, 0, IV_LENGTH))
            String(cipher.doFinal(bytes, IV_LENGTH, bytes.size - IV_LENGTH), Charsets.UTF_8)
        }.getOrDefault("")
    }

    private fun write(context: Context, name: String, value: String) {
        if (value.isEmpty()) {
            prefs(context).edit().remove(name).apply()
            return
        }
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.ENCRYPT_MODE, key())
        val encrypted = cipher.iv + cipher.doFinal(value.toByteArray(Charsets.UTF_8))
        prefs(context).edit().putString(name, Base64.encodeToString(encrypted, Base64.NO_WRAP)).apply()
    }

    private fun key(): SecretKey {
        val keyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (keyStore.getEntry(KEY_ALIAS, null) as? KeyStore.SecretKeyEntry)?.let { return it.secretKey }

        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        generator.init(
            KeyGenParameterSpec.Builder(KEY_ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .build()
        )
        return generator.generateKey()
    }
}

/** Another student ID and password you can switch to. */
data class SavedAccount(val studentId: String, val password: String)

/** More than one account: the one in use is [Credentials]; the others wait here. */
object Accounts {
    fun others(context: Context): List<SavedAccount> = runCatching {
        val array = org.json.JSONArray(Credentials.savedAccounts(context).ifEmpty { "[]" })
        List(array.length()) {
            val item = array.getJSONObject(it)
            SavedAccount(item.getString("studentId"), item.getString("password"))
        }
    }.getOrDefault(emptyList())

    private fun save(context: Context, accounts: List<SavedAccount>) {
        val array = org.json.JSONArray()
        accounts.forEach { array.put(org.json.JSONObject().put("studentId", it.studentId).put("password", it.password)) }
        Credentials.setSavedAccounts(context, if (accounts.isEmpty()) "" else array.toString())
    }

    /** Puts the account in use aside, so a new one can be typed in. */
    fun keepCurrentAndStartNew(context: Context) {
        if (!Credentials.isConfigured(context)) return
        val current = SavedAccount(Credentials.studentId(context), Credentials.password(context))
        save(context, listOf(current) + others(context).filter { it.studentId != current.studentId })
        Credentials.setStudentId(context, "")
        Credentials.setPassword(context, "")
    }

    /** Uses [account] from now on; the one in use goes into the saved list. */
    fun switchTo(context: Context, account: SavedAccount) {
        val list = others(context).filter { it.studentId != account.studentId }.toMutableList()
        val currentId = Credentials.studentId(context)
        if (Credentials.isConfigured(context) && currentId != account.studentId) {
            list.add(0, SavedAccount(currentId, Credentials.password(context)))
        }
        save(context, list)
        Credentials.setStudentId(context, account.studentId)
        Credentials.setPassword(context, account.password)
    }

    fun remove(context: Context, account: SavedAccount) =
        save(context, others(context).filter { it.studentId != account.studentId })
}
