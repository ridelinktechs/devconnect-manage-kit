package com.devconnect.plugins

import android.app.Activity
import android.graphics.Bitmap
import android.graphics.Canvas
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.text.InputType
import android.text.method.PasswordTransformationMethod
import android.util.Base64
import android.view.PixelCopy
import android.view.View
import android.view.ViewGroup
import android.view.Window
import android.view.WindowManager
import android.widget.TextView
import androidx.annotation.RequiresApi
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * The screen as the desktop's Layout tab shows it: a screenshot plus the
 * view tree, every view with its on-screen bounds and a few properties —
 * all in dp. Compose content shows as its host `ComposeView`.
 */
internal object LayoutInspector {
    /** Past this many views the tree is cut short. */
    private const val MAX_NODES = 3000

    /** What a password field's text is shown as, whatever the session. */
    private const val MASKED = "\u2022\u2022\u2022\u2022"

    /** The view tree, without the screenshot ([screenshot] takes it): reads views, so call it on the main thread. */
    fun capture(activity: Activity): JSONObject {
        val root = activity.window.decorView
        val density = activity.resources.displayMetrics.density
        val origin = IntArray(2).also { root.getLocationOnScreen(it) }
        var count = 0
        var truncated = false

        fun node(view: View): JSONObject? {
            if (view.visibility == View.GONE) return null
            if (count >= MAX_NODES) {
                truncated = true
                return null
            }
            count++
            val location = IntArray(2).also { view.getLocationOnScreen(it) }
            val margin = view.layoutParams as? ViewGroup.MarginLayoutParams
            val children = JSONArray()
            if (view is ViewGroup) {
                for (i in 0 until view.childCount) node(view.getChildAt(i))?.let(children::put)
            }
            return JSONObject()
                .put("id", System.identityHashCode(view).toString())
                .put("name", view.javaClass.simpleName.ifEmpty { view.javaClass.name })
                .put("x", (location[0] - origin[0]) / density)
                .put("y", (location[1] - origin[1]) / density)
                .put("w", view.width / density)
                .put("h", view.height / density)
                .putOpt("padding", insets(view.paddingLeft, view.paddingTop, view.paddingRight, view.paddingBottom, density))
                .putOpt("margin", margin?.run { insets(leftMargin, topMargin, rightMargin, bottomMargin, density) })
                .put("props", props(view))
                .put("children", children)
        }

        return JSONObject()
            .put("width", root.width / density)
            .put("height", root.height / density)
            .put("root", node(root) ?: JSONObject.NULL)
            .apply { if (truncated) put("truncated", true) }
    }

    /** `[left, top, right, bottom]` in dp, or null when all zero. */
    private fun insets(left: Int, top: Int, right: Int, bottom: Int, density: Float): JSONArray? =
        if ((left or top or right or bottom) == 0) null
        else JSONArray(listOf(left, top, right, bottom).map { it / density.toDouble() })

    private fun props(view: View): JSONObject {
        val props = JSONObject()
        if (view.id != View.NO_ID) {
            runCatching { props.put("id", "@id/" + view.resources.getResourceEntryName(view.id)) }
        }
        if (view is TextView) props.put("text", if (isPassword(view)) MASKED else view.text?.toString()?.take(200))
        view.contentDescription?.let { props.put("contentDescription", it.toString().take(200)) }
        if (view.visibility == View.INVISIBLE) props.put("visibility", "invisible")
        if (view.alpha < 1f) props.put("alpha", view.alpha.toDouble())
        if (!view.isEnabled) props.put("enabled", false)
        return props
    }

    private fun isPassword(view: TextView): Boolean {
        val type = view.inputType
        val variation = type and InputType.TYPE_MASK_VARIATION
        return view.transformationMethod is PasswordTransformationMethod ||
            (type and InputType.TYPE_MASK_CLASS) == InputType.TYPE_CLASS_TEXT && variation in TEXT_PASSWORD_VARIATIONS ||
            (type and InputType.TYPE_MASK_CLASS) == InputType.TYPE_CLASS_NUMBER &&
            variation == InputType.TYPE_NUMBER_VARIATION_PASSWORD
    }

    private val TEXT_PASSWORD_VARIATIONS = setOf(
        InputType.TYPE_TEXT_VARIATION_PASSWORD,
        InputType.TYPE_TEXT_VARIATION_VISIBLE_PASSWORD,
        InputType.TYPE_TEXT_VARIATION_WEB_PASSWORD,
    )

    /**
     * [activity]'s window at one pixel per dp, as base64 PNG; null for a
     * secure window (FLAG_SECURE) or when it can't be read. API 26+ copies
     * the window's pixels (hardware bitmaps included, which a software
     * canvas can't draw); older versions draw the views. Encoding runs on
     * the calling thread: call it off the main thread.
     */
    suspend fun screenshot(activity: Activity): String? {
        val window = activity.window
        if (window.attributes.flags and WindowManager.LayoutParams.FLAG_SECURE != 0) return null
        val root = window.decorView
        val density = activity.resources.displayMetrics.density
        val width = (root.width / density).toInt().coerceAtLeast(1)
        val height = (root.height / density).toInt().coerceAtLeast(1)
        val bitmap = try {
            if (Build.VERSION.SDK_INT >= 26) {
                pixelCopy(window, width, height)
            } else {
                withContext(Dispatchers.Main) { drawn(root, density, width, height) }
            }
        } catch (_: Exception) {
            null
        } ?: return null
        return try {
            val png = ByteArrayOutputStream()
            bitmap.compress(Bitmap.CompressFormat.PNG, 100, png)
            Base64.encodeToString(png.toByteArray(), Base64.NO_WRAP)
        } finally {
            bitmap.recycle()
        }
    }

    /** The window's pixels scaled into a [width] × [height] bitmap; null if the copy fails. */
    @RequiresApi(26)
    private fun pixelCopy(window: Window, width: Int, height: Int): Bitmap? {
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val thread = HandlerThread("DevConnect-pixel-copy").apply { start() }
        try {
            val done = CountDownLatch(1)
            var result = PixelCopy.ERROR_UNKNOWN
            PixelCopy.request(window, bitmap, { code ->
                result = code
                done.countDown()
            }, Handler(thread.looper))
            if (done.await(2, TimeUnit.SECONDS) && result == PixelCopy.SUCCESS) return bitmap
        } finally {
            thread.quitSafely()
        }
        bitmap.recycle()
        return null
    }

    /** [root] drawn by software at one pixel per dp (before API 26, when there are no hardware bitmaps). */
    private fun drawn(root: View, density: Float, width: Int, height: Int): Bitmap {
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        Canvas(bitmap).apply { scale(1 / density, 1 / density) }.also(root::draw)
        return bitmap
    }
}
