//
//  CocoCashuAppTests.swift
//  CocoCashuAppTests
//

import Testing
@testable import CocoCashuApp

/// What the app accepts in its amount, token and invoice fields.
struct InputHandlingTests {

    @Test func amountsMustBePositiveWholeNumbers() {
        #expect(WalletInput.positiveAmount("21") == 21)
        #expect(WalletInput.positiveAmount(" 21 ") == 21)
        #expect(WalletInput.positiveAmount("0") == nil)
        #expect(WalletInput.positiveAmount("-5") == nil)
        #expect(WalletInput.positiveAmount("1.5") == nil)
        #expect(WalletInput.positiveAmount("abc") == nil)
        #expect(WalletInput.positiveAmount("") == nil)
        #expect(WalletInput.positiveAmount("99999999999999999999") == nil)
    }

    @Test func cashuLinkPrefixIsRemovedOnlyAtTheFront() {
        #expect(WalletInput.withoutCashuScheme("cashuBabc") == "cashuBabc")
        #expect(WalletInput.withoutCashuScheme("  cashu:cashuBabc\n") == "cashuBabc")
        #expect(WalletInput.withoutCashuScheme("CASHU:cashuBabc") == "cashuBabc")
        #expect(WalletInput.withoutCashuScheme("cashu://cashuBabc") == "cashuBabc")
        #expect(WalletInput.withoutCashuScheme("web+cashu://cashuBabc") == "cashuBabc")
        // Token text that happens to contain "cashu:" is left alone.
        #expect(WalletInput.withoutCashuScheme("cashuBab-cashu:-c") == "cashuBab-cashu:-c")
        #expect(WalletInput.withoutCashuScheme("creqAabc") == "creqAabc")
    }

    @Test func invoicesAreTidied() {
        #expect(WalletInput.invoice(" LIGHTNING:LNBC50N1ABC ") == "lnbc50n1abc")
        #expect(WalletInput.invoice("lnbc50n1abc") == "lnbc50n1abc")
    }
}
