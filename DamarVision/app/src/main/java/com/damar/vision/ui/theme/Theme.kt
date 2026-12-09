package com.damar.vision.ui.theme

import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color

val Accent = Color(0xFF34D399)
val AccentDim = Color(0xFF0F5132)
val Warning = Color(0xFFFBBF24)
val Danger = Color(0xFFF87171)
val PanelBackground = Color(0xE6101418)
val HudBackground = Color(0x99000000)

private val scheme = darkColorScheme(
    primary = Accent,
    onPrimary = Color(0xFF00281A),
    primaryContainer = AccentDim,
    onPrimaryContainer = Color(0xFFB7F5DA),
    secondary = Color(0xFF93C5FD),
    secondaryContainer = AccentDim,
    onSecondaryContainer = Color(0xFFB7F5DA),
    background = Color.Black,
    onBackground = Color(0xFFE5E7EB),
    surface = Color(0xFF101418),
    onSurface = Color(0xFFE5E7EB),
    surfaceVariant = Color(0xFF1F262D),
    onSurfaceVariant = Color(0xFFAAB4BE),
    outline = Color(0xFF3B4651),
    error = Danger,
)

private val lightScheme = lightColorScheme(
    primary = Color(0xFF007A47),
    onPrimary = Color.White,
    primaryContainer = Color(0xFFB7F5DA),
    onPrimaryContainer = Color(0xFF00281A),
    secondary = Color(0xFF1D4ED8),
    background = Color(0xFFF8FAFC),
    onBackground = Color(0xFF0F172A),
    surface = Color(0xFFFFFFFF),
    onSurface = Color(0xFF0F172A),
    surfaceVariant = Color(0xFFE2E8F0),
    onSurfaceVariant = Color(0xFF475569),
    outline = Color(0xFFCBD5E1),
    error = Danger,
)

@Composable
fun DamarTheme(darkTheme: Boolean = true, content: @Composable () -> Unit) {
    MaterialTheme(colorScheme = if (darkTheme) scheme else lightScheme, content = content)
}
