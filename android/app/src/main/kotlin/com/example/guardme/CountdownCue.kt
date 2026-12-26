package com.example.guardme

internal fun allowCue(allowed: Boolean, normal: Boolean, volume: Int,
                      unrestricted: Boolean, audible: Boolean) =
    allowed && normal && volume > 0 && unrestricted && audible
