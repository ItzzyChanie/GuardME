package com.example.guardme

fun main() {
    check(acceptReceipt("sent", null, -1))
    check(!acceptReceipt("sent", -1, 1))
    check(!acceptReceipt("delivery", null, null))
    check(acceptReceipt("delivery", 32, 0))
    check(!acceptReceipt("delivery", 0, 0))
    check(!acceptReceipt("delivery", 0, 65))
    check(!acceptReceipt("delivery", 65, 0))
    println("SMS receipt checks passed")
}
