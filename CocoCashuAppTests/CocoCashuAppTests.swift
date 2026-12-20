//
//  CocoCashuAppTests.swift
//  CocoCashuAppTests
//

import Testing
@testable import CocoCashuApp

/// What the app accepts in its amount, token and invoice fields.
struct InputHandlingTests {

    @Test func amountsMustBePositiveWholeNumbers() {
        #expect(WalletView.positiveAmount("21") == 21)
        #expect(WalletView.positiveAmount(" 21 ") == 21)
        #expect(WalletView.positiveAmount("0") == nil)
        #expect(WalletView.positiveAmount("-5") == nil)
        #expect(WalletView.positiveAmount("1.5") == nil)
        #expect(WalletView.positiveAmount("abc") == nil)
        #expect(WalletView.positiveAmount("") == nil)
        #expect(WalletView.positiveAmount("99999999999999999999") == nil)
    }

    @Test func cashuLinkPrefixIsRemovedOnlyAtTheFront() {
        #expect(WalletView.withoutCashuScheme("cashuBabc") == "cashuBabc")
        #expect(WalletView.withoutCashuScheme("  cashu:cashuBabc\n") == "cashuBabc")
        #expect(WalletView.withoutCashuScheme("CASHU:cashuBabc") == "cashuBabc")
        #expect(WalletView.withoutCashuScheme("cashu://cashuBabc") == "cashuBabc")
        #expect(WalletView.withoutCashuScheme("web+cashu://cashuBabc") == "cashuBabc")
        // Token text that happens to contain "cashu:" is left alone.
        #expect(WalletView.withoutCashuScheme("cashuBab-cashu:-c") == "cashuBab-cashu:-c")
        #expect(WalletView.withoutCashuScheme("creqAabc") == "creqAabc")
    }

    @Test func invoicesAreTidied() {
        #expect(MeltView.normalized(" LIGHTNING:LNBC50N1ABC ") == "lnbc50n1abc")
        #expect(MeltView.normalized("lnbc50n1abc") == "lnbc50n1abc")
    }
}
