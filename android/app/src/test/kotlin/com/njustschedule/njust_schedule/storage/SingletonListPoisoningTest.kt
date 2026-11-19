package com.njustschedule.njust_schedule.storage

import io.flutter.plugins.sharedpreferences.StringListObjectInputStream
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.ObjectOutputStream
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * 复现 1.2.x 线上故障：
 *
 *   PlatformException(RuntimeException, java.lang.ClassNotFoundException:
 *   java.util.Collections$SingletonList, ...)
 *
 * 故障成因（详见 docs/SharedPreferences单元素列表故障分析.md）：
 *
 * 1. `CourseNotificationManager` 用 `putStringSet` 往 Flutter 的 prefs 命名空间
 *    （`FlutterSharedPreferences` + `flutter.` 前缀）写入提醒去重集合，首次只有 1 个元素；
 * 2. `shared_preferences_android` 读到 `Set` 会走兼容迁移：
 *    `(value as Set<String>).toList()` —— Kotlin 对**单元素**集合的 `toList()` 返回
 *    `Collections.singletonList`，于是把 `java.util.Collections$SingletonList` 写进了磁盘；
 * 3. 下次读取时 `StringListObjectInputStream` 的白名单只允许
 *    `Arrays$ArrayList / ArrayList / String / [Ljava.lang.String;`，
 *    于是插件把自己刚写下的值判定为非法，主动 `throw ClassNotFoundException`。
 *
 * 这个测试把 2、3 两步钉死在代码层面，且**不依赖设备**（纯 JVM 单元测试）。
 */
class SingletonListPoisoningTest {

    private val listPrefix = "VGhpcyBpcyB0aGUgcHJlZml4IGZvciBhIGxpc3Qu"

    @Test
    fun `kotlin toList on single element set returns SingletonList`() {
        // 迁移路径的输入：putStringSet 写入的 Set<String>
        val single = setOf("course_reminder:2026-11-18:1")
        val two = setOf("a", "b")

        assertEquals(
            "单元素 Set.toList() 必须等于 Collections\$SingletonList（故障的起点）",
            "java.util.Collections\$SingletonList",
            single.toList().javaClass.name,
        )
        assertEquals(
            "多元素 Set.toList() 是 ArrayList，在白名单内，所以只影响部分用户",
            "java.util.ArrayList",
            two.toList().javaClass.name,
        )
    }

    @Test
    fun `plugin decoder rejects the value produced by its own migration`() {
        val poisoned = serialize(setOf("course_reminder:2026-11-18:1").toList())

        val failure = runCatching {
            StringListObjectInputStream(ByteArrayInputStream(poisoned)).readObject()
        }.exceptionOrNull()

        assertTrue(
            "期望 ClassNotFoundException，实际为 $failure",
            failure is ClassNotFoundException,
        )
        assertEquals(
            "java.util.Collections\$SingletonList",
            failure?.message,
        )
    }

    @Test
    fun `two element list survives the same round trip`() {
        val healthy = serialize(setOf("a", "b").toList())

        val decoded = StringListObjectInputStream(ByteArrayInputStream(healthy)).readObject()

        assertEquals(listOf("a", "b"), decoded)
    }

    @Test
    fun `fix is wired from Application before Dart and keeps reminders in own namespace`() {
        val sanitizer = File(
            "src/main/kotlin/com/njustschedule/njust_schedule/LegacyPrefsSanitizer.kt",
        ).readText()
        val application = File(
            "src/main/kotlin/com/njustschedule/njust_schedule/NjustScheduleApplication.kt",
        ).readText()
        val manifest = File("src/main/AndroidManifest.xml").readText()
        val reminders = File(
            "src/main/kotlin/com/njustschedule/njust_schedule/widget/CourseNotificationManager.kt",
        ).readText()

        assertTrue("毒键必须在清理名单里", sanitizer.contains("flutter.course_reminder_fired_keys"))
        assertTrue("必须用 commit 同步落盘", sanitizer.contains("remove(LEGACY_FIRED_KEYS).commit()"))
        assertTrue("Application 必须调用清理", application.contains("LegacyPrefsSanitizer.sanitize"))
        assertTrue("Manifest 必须注册自定义 Application", manifest.contains(".NjustScheduleApplication"))
        assertTrue(
            "提醒键必须搬出 flutter. 命名空间",
            reminders.contains("njust.course_reminder_fired_keys"),
        )
    }

    /** 与插件 `ListEncoder.encode` 等价：Java 序列化后 Base64。这里直接返回原始字节。 */
    private fun serialize(list: List<String>): ByteArray =
        ByteArrayOutputStream().also { ObjectOutputStream(it).writeObject(list) }.toByteArray()

    /** 磁盘上的真实形态：LIST_PREFIX + Base64(序列化字节)，供手工注入毒数据时使用。 */
    @Suppress("unused")
    fun poisonedPrefValue(): String =
        listPrefix + java.util.Base64.getEncoder().encodeToString(
            serialize(setOf("course_reminder:2026-11-18:1").toList()),
        )
}
