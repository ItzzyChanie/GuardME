package com.example.guardme

fun main() {
    for (mask in 0..31) {
        check(allowCue(mask and 1 != 0, mask and 2 != 0, mask and 4,
            mask and 8 != 0, mask and 16 != 0) == (mask == 31))
    }
}
