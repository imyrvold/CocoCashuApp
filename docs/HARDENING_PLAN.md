# CocoCashu hardening plan

Review date: 2026-12-12. Covers the app (`CocoCashuApp`, `main` at `fac0e3f`) and the
library (`CocoCashuSwift` 0.4.0, `e047f69`).

This plan follows on from `SECURITY_REMEDIATION_PLAN.md` (34 findings, all closed). It
lists what a fresh review of the current code found. Nothing here has been fixed yet.

## How the review was done

- Two independent read-throughs, one per repository, each reading every source file.
- The main findings were then re-checked against the code. Items marked **(checked)**
  were confirmed that way; items marked **(reported)** come from the read-through and
  were not re-checked line by line.
- Library: `swift test` passes 41/41; one compiler warning. App: builds; 11 Swift 6
  concurrency warnings, all in `NFCService.swift`, plus camera-orientation deprecations.
- Nothing was run against a live mint for this review.

Paths starting `App/` are in `CocoCashuApp/CocoCashuApp/`. Paths starting `Lib/` are in
`CocoCashuSwift/Sources/`.

## Summary

| Phase | Theme | Items | Do before |
|---|---|---|---|
| 1 | Paths that can lose or strand funds | 10 | any release to other users |
| 2 | Wrong results, hangs and misleading UI | 13 | App Store review |
| 3 | Release and project configuration | 8 | App Store review |
| 4 | Tests, structure and upkeep | 9 | ongoing |

The three that matter most:

1. **Send does not use the safe path.** The Send button calls `MintService.swap` with
   every unspent proof at the mint, and `swap` has none of the reserve / pending /
   spent handling that `createToken` has (1.1).
2. **A paid Lightning deposit can be lost.** The mint quote is held only in view state,
   and polling gives up after 120 seconds (1.2).
3. **Seed restore stops at index 120.** Every "recoverable by a seed scan" fallback
   depends on a scan that is capped (1.3).

---

## Progress

**2026-12-12 — first batch, released as library 0.5.0; app pinned to it.**

- Library 0.5.0: typed errors (4.6), mock mint and money-flow
  tests (4.1, part), unsafe `swap` removed (1.1), restore cap (1.3), melt reply
  reading (1.5), timeouts (2.1). `swift test`: 59 passing.
- Also fixed, found while writing the tests: every elliptic-curve call built and
  destroyed its own secp256k1 context. One shared context is used now
  (`Lib/CocoCashuCore/Core/EC.swift`). The 41 earlier tests went from 17.4 s to 0.09 s,
  with all NUT vectors still passing.
- App: the Send button calls `createToken` (1.1); pin moved to 0.5.0 and the app
  builds against it. Not yet run on a device or against a live mint.
- `FakeMint` can reproduce 2.5 (too few blank outputs for melt change); no fix or test
  for that yet.

**2026-12-19 — second batch (deposits), released as library 0.6.0; app pinned to it.**

- Library: `Deposit`, `DepositRepository` (file-backed, fails closed on an unreadable
  file), `DepositService` on `CashuManager.deposits`; `MintAPI.checkMintQuote`;
  `BlindedOutput.index`; `RealMintAPI.requestTokens` now honours its `mint` argument
  (it posted to the default mint); NUT-04 `expiry` is read. The in-memory deposit
  path in `MintCoordinator` is removed. `swift test`: 75 passing.
- App: Mint uses `deposits.create` / `checkAndMint`; the invoice sheet polls only
  while it is open and has no deadline; a "Deposits in progress" list reopens or
  discards (unpaid only) an invoice; deposits resume on return to the foreground.
- The app project builds against 0.6.0 in the simulator.
- Not run on a device or against a live mint.

**2026-12-19 — third batch (app only), committed.**

- 1.6 payment-request confirmation, 1.9 single shared wallet, and the overwrite half
  of 1.10. The app builds in the simulator; not run on a device.

**2026-12-19 — fourth batch (1.7, 1.8, 3.6), released as library 0.7.0; app pinned to it.**

- Library: atomic reservation and guarded state changes in `ProofStore`;
  fail-closed proofs and counters files; `WalletStorageError`; `setAside` with a
  scan-at-next-launch marker; storage errors after a settled swap or melt are logged,
  not thrown. `swift test`: 89 passing.
- App: launch error screen (`WalletLoadErrorView`) replaces the `fatalError`; pending
  proofs are reconciled when the app returns to the foreground.
- Still fail-open, by choice: the mint registry and history files (losing them costs
  no money; the registry is rebuilt from stored proofs).

**2026-12-19 — fifth batch (rest of 1.10), released as library 0.8.0; app pinned to it. Phase 1 is complete.**

- Library: `OutgoingToken`, `OutgoingTokenRepository` (file-backed, fails closed);
  `createToken` saves the token before returning and still returns it if the save
  fails; if the token cannot be serialised after the swap, its proofs stay in the
  wallet. Importing a seed keeps unshared tokens; a full reset removes them.
  `swift test`: 95 passing.
- App: "Unshared token" row on the home screen; the Send sheet's Done offers
  "I've Shared It", "Take It Back Into My Wallet" and "Keep for Later".
- Known limit: taking a token back is an ordinary receive, so a lost reply during it
  is covered by 2.2 (restore scan), not by this item.

**2026-12-20 — sixth batch (Phase 2, first part), released as library 0.9.0; app pinned to it.**

- Library: 2.2 (lost replies recovered from notes of each request), 2.3 (strict
  signature checks), 2.4 (sat keysets only), 2.5 (NUT-08 change outputs, input fee),
  2.7 (no overflow, fee-rate cap). `swift test`: 116 passing.
- App: 2.8, 2.9 (Pay sheet), 2.11 (stale mint choice); Send amount uses the number
  pad; the Send sheet scrolls; Mac app category set for the App Store.
- Still open in Phase 2 after this batch: 2.6, 2.12, 2.13 (see the next entry).
- Not run on a device. No Lightning payment has been made with the new change-output
  code on a real mint.

**2026-12-20 — seventh batch (rest of Phase 2), released as library 0.10.0; app pinned to it.**

- Library: 2.6 (one spelling per mint URL), token summary and known-mint check for
  2.12. `swift test`: 120 passing.
- App: 2.12 (prompt before accepting a token from an unfamiliar mint), 2.13 (privacy
  cover in its own window on iOS).
- Checked on an iPhone 17 the same day: the privacy cover over an open sheet (2.13),
  the Pay sheet reading an upper-case `lightning:` invoice and showing the fee (2.8,
  2.9, without paying), and the unfamiliar-mint prompt with a test-mint token (2.12).
- Phase 2 is done. A real Lightning payment with the new change-output code (2.5)
  was made the same day and its change came back in full.

**2026-12-20 — eighth batch (Phase 3), released as library 0.11.0; app pinned to it (exact).**

- Library 0.11.0: a wallet can be closed for good (`StorageGate`, `CashuManager.close()`);
  `addMint`, `registeredMints`, `forgetMint`, `MintSelection.parse`. `swift test`: 127 passing.
- App: 3.1, 3.2, 3.7, 3.8 done; 3.3, 3.4 and 3.5 done as far as they can be without a
  decision or hardware (see each item). App tests: 3 passing. No compiler warnings on
  iOS or macOS.
- Left in Phase 3: display name, minimum OS (decisions; export compliance was answered
  later the same day, see 3.3);
  NFC on real hardware; the destructive actions with Face ID on a real device.

**2026-12-20 — ninth batch (Phase 4), library 0.12.0 and 0.13.0; app pinned to 0.13.0 (exact).**

- Library: receive in Core with tests (4.1), dead code removed (4.5), dependencies
  updated (4.7), version-01 keyset IDs verified and keysets cached by ID (4.8), a test
  support target with the fake mint and a demo wallet (for 4.2), CI (4.3).
  `swift test`: 144 passing.
- App: UI tests on the demo wallet (4.2), `WalletView` split (4.4), CI (4.3), optional app
  lock (4.8), documentation (4.9). 3 unit and 6 UI tests passing.
- Left open: see 4.8 and 4.9, and the decisions and hardware checks listed under 3.3,
  3.4 and 3.5.

---

## Phase 1 — Paths that can lose or strand funds

### 1.1 Send uses the unprotected `swap` with the whole mint balance (checked)
- [x] Done (2026-12-12, library 0.5.0). Send calls `createToken`; `swap` removed; `CashuManager.send` now delegates to `createToken`. Tests: `testSendSubmitsOnlyTheInputsItNeeds`, `testSendWithLostReplyParksInputsThenRecovers`.
- **Where:** `App/WalletView.swift:576-580`; `Lib/CocoCashuCore/Services/MintService.swift:348-400`.
- **Problem:** `createToken()` in the app passes all unspent proofs for the mint to
  `swap`. `swap` does not reserve them and has no error handling around the request. If
  the response is lost after the mint ran the swap, the inputs stay "unspent" locally
  but are spent at the mint; the token and change exist nowhere. Later sends and
  payments at that mint fail with "already spent". Fees are also charged on every proof.
- **Fix:** call `mintService.createToken(amount:from:tokenVersion: .v4)` from the Send
  button. Remove `swap`, or rewrite it on the same three phases. Remove
  `CashuManager.send` (`Lib/CocoCashuCore/Core/CashuManager.swift:62-104`), which
  releases inputs on any error and has no callers.
- **Done when:** a send with the response dropped leaves the inputs pending, not
  unspent, and a test with a mock mint covers it.

### 1.2 The Lightning deposit quote is never saved (checked)
- [x] Done (2026-12-19, library 0.6.0). Deposits are saved by `DepositService` (`deposits.json`) before the invoice is shown, resumed at launch and on return to the foreground, and listed as "Deposits in progress". No polling deadline. Tests: `testDepositPaidWhileAppClosedIsClaimedAtNextLaunch`, `testNoInvoiceIsReturnedWhenTheDepositCannotBeSaved`.
- **Where:** `App/WalletView.swift:245-309`; `Lib/CocoCashuUI/MintCoordinator.swift:22-37`;
  `Lib/CocoCashuUI/CashuWalletFactory.swift:21` (`InMemoryQuoteRepository`).
- **Problem:** the quote ID, invoice and amount live in `@State`. `pollUntilPaid` stops
  after 120 seconds and throws on the first network error. If the user pays from another
  app and returns late, or the app is killed, the quote ID is gone. Nothing was signed,
  so a seed scan cannot find the sats.
- **Fix:** add a file-backed `QuoteRepository`. Save the quote before showing the
  invoice. Re-check unissued quotes at launch and on foreground, and show them as
  "pending deposits". Tie each poll task to its invoice.
- **Done when:** paying an invoice, killing the app and relaunching mints the tokens.

### 1.3 Seed restore is capped at index 120 and can stop at 60 (checked)
- [x] Done (2026-12-12, library 0.5.0). Cap removed (anti-hang bound of 100,000 indices); a batch is empty only when the mint signed nothing in it. Test: `testRestoreScansPastSpentStretchesAndOldIndexCap`, which fails against the old code (0 of 30 found, counter at 60).
- **Where:** `Lib/CocoCashuCore/Services/WalletRestorationService.swift:56-57, 123-132`.
- **Problem:** `if currentIndex > 100 { break }` ends every keyset scan at index 119. A
  batch whose proofs are all spent counts as empty, so three such batches end the scan
  early. A wallet that has used more indices restores only part of its funds, and the
  counter is advanced too little, so new secrets collide with ones the mint has signed.
- **Fix:** remove the cap. Count a batch as empty only when the mint returns no
  signatures for it.
- **Done when:** a test restores a wallet with proofs beyond index 300, including runs
  of spent proofs.

### 1.4 Deposit minting: a lost response is not recovered, and the "already signed" branch can record a false success (reported)
- [x] Done (2026-12-19, library 0.6.0). The outputs' derivation indices are saved before the mint request; a retry re-derives the same outputs and first asks the mint (NUT-09) whether it already signed them. Recovery is only accepted when the quote itself is ISSUED. Tests: `testLostMintReplyIsRecoveredAfterRestart`, `testFailedMintRequestIsRetriedWithTheSameOutputs`, `testOutputsAlreadySignedForAnotherDepositAreNotMistakenForThisOne`.
- **Where:** `Lib/CocoCashuUI/MintCoordinator.swift:66-124`.
- **Problem:** if the mint signs but the response is lost, a retry uses new indices and
  the mint answers "quote already issued". The branch for error 10002 fetches old
  signatures and pairs them by position with no DLEQ check; a reordered reply would be
  stored as balance and logged as "Minted via Lightning".
- **Fix:** keep the same outputs across retries, and restore them by matching the echoed
  `B_`. On 10002, retry with fresh indices as `receive()` does.
- **Done when:** a mock-mint test drops the mint response and the retry yields the proofs.

### 1.5 An unrecognised melt reply is treated as "not paid" (checked)
- [x] Done (2026-12-12, library 0.5.0). Test: `testMeltReplyIsOnlyUnpaidWhenItSaysSo`.
- **Where:** `Lib/CocoCashuCore/Network/RealMintAPI.swift:161-170, 344-351`.
- **Problem:** any reply that is not PAID or PENDING throws `meltUnpaid`, and `spend`
  then releases the inputs. A reply with a missing or unknown state after the mint took
  the inputs would make spent proofs spendable again.
- **Fix:** throw `meltUnpaid` only on an explicit `UNPAID` or `paid: false`. Treat
  everything else as pending.

### 1.6 Scanning a payment request spends at once, with no confirmation (checked)
- [x] Done (2026-12-19). A `creqA` is only decoded; the Receive sheet then shows the amount, note and mint with Cancel / "Pay N sats". Paid as a V4 token. Not yet tried on a device.
- **Where:** `App/WalletView.swift:626-629, 670-694`.
- **Problem:** in the Receive sheet, any `creqA…` string is paid immediately for the
  amount it names. No amount or mint is shown first, and the button reads "Claim Token".
- **Fix:** show amount, mint and description, and require a "Pay" tap. Pass
  `tokenVersion: .v4` to match Send.

### 1.7 Proof selection can race, and state changes are unconditional (checked)
- [x] Done (2026-12-19, library 0.7.0). Select-and-reserve is one repository call; spent is final; release only applies to reserved or pending; `insertMany` revives only from spent; an expired reservation becomes pending. Tests: `testConcurrentReservationsNeverShareAProof`, `testConcurrentSendsFromOneProofDoNotDoubleSubmit`, `testLateReleaseCannotResurrectAProofAnotherOperationSpent`.
- **Where:** `Lib/CocoCashuCore/Services/ProofService.swift:20-32, 92-95`;
  `Lib/CocoCashuCore/Repositories/ProofStore.swift:29, 64-81`.
- **Problem:** `reserve` fetches and then reserves across two awaits, so two operations
  can pick the same proofs. `unreserve` sets "unspent" whatever the current state, so it
  can revive a spent proof. `insertMany` revives spent proofs during a restore.
- **Fix:** one atomic select-and-reserve method in the repository. Allow only
  reserved → unspent, and never move a proof out of spent.

### 1.8 Wallet files load fail-open and write errors are ignored (checked)
- [x] Done (2026-12-19, library 0.7.0). Proofs and counters files fail closed (`loadFailure`, every call throws, file never written); write errors are thrown with memory kept; the factory refuses to open on an unreadable file; `WalletStorage.setAside` keeps the damaged file and triggers a scan from the seed at the next launch. The app shows an error screen with Try Again and a confirmed "Set the Damaged File Aside". Tests: `testUnreadableProofsFileFailsClosedAndIsNotOverwritten`, `testUnreadableCountersFileFailsClosedAndIsNotOverwritten`, `testFailedSaveIsReportedAndRetriedOnTheNextSave`. Error screen checked in the simulator with a damaged proofs file; the set-aside button was not tapped there.
- **Where:** `Lib/CocoCashuCore/Repositories/InMemoryRepositories.swift:44-57, 74-82, 197-205`.
- **Problem:** an unreadable `proofs.json` loads as an empty wallet and is then
  overwritten. An unreadable `counters.json` resets counters to zero, which leads to
  secret reuse. `persist()` uses `try?`, so a failed write is never reported.
- **Fix:** treat only "file not found" as empty. Otherwise stop, keep the bad file, and
  tell the user. Propagate write errors.

### 1.9 A second window builds a second wallet over the same files (checked)
- [x] Done (2026-12-19). `CashuBootstrap.sharedWallet()` builds the wallet once and gives every window the same instance. Multiple-window support is still enabled: Xcode has no build setting to turn it off with a generated Info.plist, and with one shared wallet a second window is safe.
- **Where:** `App/CocoCashuAppApp.swift:25-28`; multiple scenes enabled in the project.
- **Problem:** `.task` runs per scene with no "already built" guard. On iPad a second
  window creates a second set of repositories on the same files; whichever writes last
  erases the other's changes, and both can issue the same counter values.
- **Fix:** build the wallet once. Turn off multiple-scene support.

### 1.10 An unshared token is lost on overwrite or app kill (reported)
- [x] Done (2026-12-19, library 0.8.0). `createToken` writes the token to `outgoing-tokens.json` (protected, fails closed) before it returns. The app shows a saved token again after a relaunch, on the home screen and in Send, until it is marked as shared or taken back into the wallet; no new token can be created or payment request paid while one is outstanding. Tests: `testCreatedTokenIsOnDiskWhenCreateTokenReturns`, `testTokenIsStillReturnedWhenItCannotBeSaved`, `testNoTokenIsSavedWhenTheSwapFails`.
- **Where:** `App/WalletView.swift:28, 583, 683`. Carried over as L8 in the earlier plan.
- **Problem:** the created token lives only in `tokenToShare`. Paying a payment request
  replaces it without warning; an app kill loses it.
- **Fix:** store outgoing tokens in a protected file until marked shared or reclaimed.
  Refuse to create a new one while one is outstanding.

---

## Phase 2 — Wrong results, hangs and misleading UI

### 2.1 Every request waits 120 seconds (checked)
- [x] Done (2026-12-12, library 0.5.0). 15 seconds by default, 120 for the melt request; connection failures surface as `mintUnreachable`.
- **Where:** `Lib/CocoCashuCore/Network/RealMintAPI.swift:418, 438`.
- **Problem:** the 120-second timeout meant for Lightning payments applies to all
  requests. With cashu.cz unreachable on 2026-12-12, Send showed only a spinner.
- **Fix:** about 15 seconds by default; keep 120 for the melt request only. Map
  connection failures to a clear "mint unreachable" error.

### 2.2 Pending proofs are only reconciled at launch, and their outputs are not recovered (checked in part)
- [x] Done (2026-12-20, library 0.9.0). Every send, payment and receive is noted (`PendingOperation`, `pending-operations.json`) before its request leaves. Once NUT-07 has settled the inputs, reconciliation asks the mint for the signatures over exactly those outputs (NUT-09) and stores what is still unspent; a token that was already saved is not taken back. A pending payment's history entry is settled as paid or failed. An unreadable pending proof is skipped on its own. Tests: `RecoveryTests` (11), `testSendWithLostReplyParksInputsThenRecovers`. The notes file starts empty if unreadable (a seed scan still covers it).
- **Where:** `Lib/CocoCashuCore/Services/MintService.swift:218-248, 303-308`.
- **Problem:** `createToken` parks inputs as pending on every error, including ones
  where nothing left the device, so an offline attempt hides funds until relaunch.
  When reconciliation finds the inputs spent, the change and token proofs are not
  restored. One proof with a non-UTF-8 secret blocks reconciliation for the whole mint
  (`guard dtos.count == pending.count`).
- **Fix:** release inputs when the request never left the device or the mint rejected
  it outright. Record each submitted operation (keyset, counter range, quote ID) and
  restore that range when the inputs turn out spent. Skip bad proofs one at a time.

### 2.3 Signatures can be dropped without an error (reported)
- [x] Done (2026-12-20, library 0.9.0). `unblind` throws on any bad signature, including a DLEQ proof that cannot be read; send and receive compare the signed amounts with the requested ones. Recovery and the deposit re-check unblind one signature at a time so a bad one does not hide the rest. Tests: `testOneBadSignatureFailsTheWholeBatch`, `testDLEQProofThatCannotBeReadIsRejected`.
- **Where:** `Lib/CocoCashuCore/Engines/CocoBlindingEngine.swift:223-273`;
  `Lib/CocoCashuUI/MintCoordinator.swift:113-121, 183-190`.
- **Problem:** `unblind` skips a bad signature and carries on. Receive and deposit store
  whatever is left and log the full amount. A DLEQ proof that is present but not valid
  hex is skipped, not rejected.
- **Fix:** throw when any signature is rejected, and check signed amounts against the
  requested ones (melt change excepted).

### 2.4 Units are ignored (reported)
- [x] Done (2026-12-20, library 0.9.0). `fetchKeyset` picks a sat keyset (the active one when `/v1/keysets` says which) and fails when the mint has none; restore scans skip keysets in other units; V3 tokens in another unit are refused like V4. Checked live: testnut.cashu.space lists msat, usd and sat keysets and the sat one is chosen. Test: `testOnlyASatKeysetIsChosen`.
- **Where:** `Lib/CocoCashuCore/Network/RealMintAPI.swift:539-547, 579, 850-875`;
  `Lib/CocoCashuUI/MintCoordinator.swift:268-326`.
- **Problem:** the first keyset is used whatever its unit, and V3 tokens are not
  unit-checked. On a mint with sat and usd keysets, usd proofs could be stored as sats.
- **Fix:** decode `unit`, choose the active sat keyset, and reject non-sat tokens.

### 2.5 Melt change outputs do not follow NUT-08 (reported)
- [x] Done (2026-12-20, library 0.9.0). Paying sends enough blank outputs for the largest possible change and includes the mint's input fee when reserving; the fixed 3-sat margin is removed, so a whole balance can be paid out. Tests: `testAllChangeComesBackWhenTheFeeIsLowerThanReserved`, `testWholeBalanceCanBePaidOut`. Also run for real on 2026-12-20: a 5-sat invoice from another wallet was paid from cashu.cz on an iPhone 17; the mint reserved 5 sats for fees, charged 1, and the other 4 came back as change (balance 82 → 76).
- **Where:** `Lib/CocoCashuCore/Services/MintService.swift:113-116`.
- **Problem:** the number of blank outputs is taken from the estimated change. If the
  real fee is lower, the mint may need more outputs than it was given and the excess is
  lost. Input fees are not included in the reserve.
- **Fix:** send `max(1, ceil(log2(totalInput − amount)))` blank outputs and include
  input fees. Confirm the loss against a real mint first; the size is unverified.

### 2.6 The same mint under two spellings is double-counted (reported)
- [x] Done (2026-12-20, library 0.10.0). `MintSelection.canonical` (lower-case scheme and host, no trailing slash, path case kept) is applied where a mint URL enters: the proof store (older files are brought into line on load), the registry, received tokens and the UI grouping. Tests: `MintIdentityTests` (4).
- **Where:** `Lib/CocoCashuUI/ObservableWallet.swift:34-37, 66-70`;
  `Lib/CocoCashuCore/Repositories/ProofStore.swift:13-16`.
- **Fix:** normalise mint URLs once when they enter the wallet and key everything by
  that form.

### 2.7 Crashes from untrusted values (checked for the fee case)
- [x] Done (2026-12-20, library 0.9.0). Fee arithmetic saturates and cannot overflow; a keyset asking more than 100 sats per input is refused; `planOutputs` and `createToken` throw on non-positive or overflowing amounts. Tests: `testAbsurdFeeRateDoesNotOverflow`, `testMintWithAbsurdFeeRateIsRefusedWithoutTouchingFunds`, `testNonPositiveAmountsAreErrorsNotCrashes`.
- **Where:** `Lib/CocoCashuCore/Models/Types.swift:125-129`;
  `Lib/CocoCashuCore/Engines/CocoBlindingEngine.swift:40-46`;
  `Lib/CocoCashuCore/Services/MintService.swift:105`.
- **Problem:** `calculateFee` multiplies unchecked, so a mint serving a huge
  `input_fee_ppk` crashes the app on receive. `planOutputs` uses `precondition`.
- **Fix:** overflow-checked arithmetic, a cap on the fee rate, and thrown errors.

### 2.8 The Pay scanner rejects `lightning:` codes (checked)
- [x] Done (2026-12-20). Scanned, pasted and typed invoices all go through `MeltView.normalized` (trim, drop `lightning:`, lower case). Builds; not tried on a device.
- **Where:** `App/MeltView.swift:97-99, 170-172`.
- **Problem:** only Paste strips the `lightning:` prefix. Most wallets' invoice QR codes
  carry it, including this app's own, so scanning shows "Could not detect amount".
- **Fix:** normalise the invoice in one place for scan, paste and typing.

### 2.9 The Pay sheet can be closed mid-payment (reported)
- [x] Done (2026-12-20). The sheet cannot be closed while a payment runs and says it can take minutes; after a pending result the form is locked with a Done button; the mint's fee reserve is shown before Pay; History marks pending payments "Pending" and (with library 0.9.0) settles them as paid or failed. Builds; not tried on a device.
- **Where:** `App/MeltView.swift:77-93, 113-155`.
- **Problem:** a payment can take over three minutes with only a small spinner. Closing
  the sheet hides the outcome. After a pending result the Pay button is live again. The
  quoted fee is never shown (carried over from the earlier plan).
- **Fix:** block dismissal while processing, show progress, lock the form after
  pending, show the fee before Pay, and report the result on the main screen. Show
  pending payments as pending in History (`App/WalletView.swift:809-819`).

### 2.10 "I've paid – Refresh" can start a second mint for the same quote (checked)
- [x] Done (2026-12-19, library 0.6.0). Concurrent checks of one deposit join a single task; the button is disabled while a check runs; the amount comes from the saved deposit. Test: `testConcurrentChecksMintOnce`.
- **Where:** `App/WalletView.swift:218-220, 283`.
- **Fix:** disable while polling; one task per invoice; keep the amount with the quote.
  Fold into 1.2.

### 2.11 A stale mint choice makes every Send fail (checked)
- [x] Done (2026-12-20). The choice is cleared after each send and ignored when that mint no longer holds funds.
- **Where:** `App/WalletView.swift:41, 399, 553-566`.
- **Problem:** `selectedMintURL` is never reset, and the picker hides when only one mint
  has funds. After emptying the chosen mint, Send fails until restart.
- **Fix:** reset the choice after a send and when the mint leaves the balance list.

### 2.12 Tokens from unknown mints are accepted silently (reported)
- [x] Done (2026-12-20, library 0.10.0). A token from a mint the wallet has not used shows the mint's host and the amount and is only swapped after "Receive". The per-mint breakdown is always shown. Builds; the prompt has not been seen on a device.
- **Where:** `App/WalletView.swift:634-644`.
- **Fix:** when a token names a mint the wallet has not used, show the host and ask
  before swapping. Always show the per-mint breakdown.

### 2.13 The privacy cover does not cover sheets (checked that the cover is a root overlay)
- [x] Done (2026-12-20). On iOS a separate window above everything (`PrivacyShield`) is shown when a scene deactivates and removed when it activates. Confirmed on an iPhone 17: with the Send sheet open, the app-switcher card shows only the cover, and the app is usable again on return.
- **Where:** `App/CocoCashuAppApp.swift:33-43`.
- **Problem:** sheets sit above the root overlay, so the app-switcher snapshot can show
  a token QR or a typed seed phrase. The earlier plan lists this as fixed (M2).
- **Fix:** put the cover in its own top-level window, or inside every sheet. Confirm on
  a device.

---

## Phase 3 — Release and project configuration

### 3.1 Destructive actions need stronger guards, and `exit(0)` should go (checked for `exit(0)`)
- [x] Done (2026-12-20). Reset, Clear Balance and Import each show what is at stake
  (balance, deposits in progress, unshared tokens), ask for Face ID or the passcode, and
  replace the wallet in the running process: `exit(0)` is gone. The library closes the old
  wallet first (`StorageGate`), so work it still had in flight cannot write over the new
  wallet's files. Import marks the wallet for a scan before touching the seed and reports
  what the scan found. "(safe)" removed from Clear Balance. The unused `RestoreView`,
  which replaced the seed with no confirmation, is deleted.
  Evidence: on a simulator with 21 test sats at testnut: Clear Balance (0 sats, then Scan
  restored 21), Reset (new seed, empty history), Import of the first seed ("Found 21
  sats"), all in one process (same PID), each behind the passcode prompt. Library test
  `testClosedWalletCannotWriteItsFilesBack`. Not tried on a real device with Face ID.
- **Where:** `App/BackupView.swift:150-209`; `App/ImportWalletView.swift:78-100`.
- **Problem:** Reset, Clear Balance and Import need two taps and no Face ID. Clear
  Balance is labelled "(safe)". All three end in `exit(0)`, which App Review can reject.
- **Fix:** require device authentication, show the balance at stake, rebuild the wallet
  in-process, and run the scan automatically after import.

### 3.2 Pin the library exactly and remove duplicate product references (checked)
- [x] Done (2026-12-20). Exact version (0.11.0); one reference per product.
- **Where:** `CocoCashuApp.xcodeproj/project.pbxproj:11-18, 67-76, 136-145, 683-686`.
- **Problem:** the requirement is "up to next major from 0.1.0", which allows any 0.x;
  only `Package.resolved` holds 0.4.0. Each library product is listed four times.
- **Fix:** exact version, and one reference per product.

### 3.3 App Store metadata (checked that the keys are absent)
- [ ] Partly done (2026-12-20). Done: camera text, `PrivacyInfo.xcprivacy` (no tracking,
  no collected data, UserDefaults reason CA92.1). The build number needs nothing: Xcode
  Cloud sets it on every archive (builds 14 and 16 were uploaded that way).
  Export compliance decided by Ivan (2026-12-20): `ITSAppUsesNonExemptEncryption` = NO
  in `Config/Info.plist`. The app has no encryption of its own (checked: no cipher in
  the app, the library or its dependencies; secp256k1 is used for signatures and key
  derivation only). Review if the app ever encrypts data itself.
  Open, Ivan's to decide: the display name.
- Add `ITSAppUsesNonExemptEncryption` after deciding the export-compliance answer.
- Add a display name; the home screen currently shows "CocoCashuApp".
- Correct the camera text, which mentions only Lightning invoices.
- Add a minimal `PrivacyInfo.xcprivacy`.
- Automate the build number (`CURRENT_PROJECT_VERSION` is fixed at 1).

### 3.4 Deployment target and leftover settings (checked)
- [ ] Partly done (2026-12-20). Done: one team ID (`NJVCTU6K2V`) everywhere; visionOS
  leftovers removed (the target is iOS and macOS now, so the `#if os(macOS)` note below
  no longer applies); `README.md` no longer ships in the bundle; local Xcode is a release
  (27.3). Open: the minimum OS. The app compiles with an iOS 17 and an iOS 18 target but
  has only ever run on 26, so it stays at 26.0 until Ivan decides and it is tested lower.
  The Xcode version Xcode Cloud uses is set in App Store Connect and was not checked.
- `IPHONEOS_DEPLOYMENT_TARGET = 26.0`, while the library needs iOS 17. Decide the real
  minimum.
- Two team IDs: the app target uses `NJVCTU6K2V`, the project and test targets
  `6LM876PP9X`.
- `TARGETED_DEVICE_FAMILY = "1,2,7"` and macOS/visionOS settings remain on an iOS-only
  target; `#if os(macOS)` branches no longer compile.
- `README.md` ships inside the app bundle and is out of date.
- The uploaded build was made with an Xcode beta; a review submission needs a release
  Xcode.

### 3.5 NFC service (checked for the warnings)
- [ ] Code done (2026-12-20), hardware untested. No warnings left. Each NFC sheet is its
  own object with a fixed job (read, or write this token) and reports once, so a late
  callback cannot touch a newer sheet. A written token is read back before success is
  reported, and the result is shown under the token. More than one tag in range is
  refused. The NDEF application ID is listed in `Config/Info.plist` so ISO 7816 tags
  (an Android wallet acting as a tag) are reported at all.
  Open: none of this has been tried with a card or an Android phone.
- **Where:** `App/NFCService.swift`.
- 11 Swift 6 concurrency warnings; two are errors in Swift 6 mode.
- Session bookkeeping: a late callback can clear a newer session; read/write mode is
  read from mutable state at detect time; a written token is not read back.
- Write results are not shown on the token screen (`App/WalletView.swift:318-385`).
- Reading an Android wallet acting as a tag may no longer work after the move to
  `NFCTagReaderSession` (needs AIDs in Info.plist). Unverified; needs a device test.
- The card write/read round trip is still untested on hardware.

### 3.6 Launch failure is a crash (reported)
- [x] Done (2026-12-19) with 1.8: a keychain or storage failure at launch shows the error screen with Try Again instead of `fatalError`.
- **Where:** `App/CashuBootstrap.swift:16-23`.
- **Fix:** replace `fatalError` on a keychain read failure with a "wallet locked or
  unreadable — retry" screen.

### 3.7 Scanner and input handling (reported)
- [x] Done (2026-12-20). The scanner has a Cancel button and explains itself when the
  camera is refused (with a Settings button) or missing. Amount fields accept only
  positive whole numbers. `cashu:`, `cashu://` and `web+cashu://` prefixes are removed
  from pasted, scanned and NFC tokens alike. The scan alert says "Scan Failed" or "Scan
  Incomplete" when that is what happened. Evidence: app tests `InputHandlingTests`; the
  no-camera screen and Cancel seen on the simulator. The camera-refused screen was not
  seen (the simulator has no camera).
- No message or Settings link when camera access is denied; no Cancel button
  (`App/QRScannerView.swift:84-93`).
- Amount fields accept "0" and "-5" and then do nothing; Send lacks the number pad.
- A pasted `cashu:` link fails although a scanned one works (`App/WalletView.swift:602`).
- The scan alert is titled "Scan Complete" on errors (`App/BackupView.swift:248-271`).

### 3.8 Default mint is a single point of failure (checked)
- [x] Done (2026-12-20). Settings has a Mints screen: balances per mint, the mint for
  deposits (saved; `cashu.cz` is only the starting value), add a mint (stored only if it
  answers with a usable sat keyset), remove a mint (refused while funds, deposits,
  unshared tokens or unsettled requests depend on it). The deposit sheet names the mint.
  Evidence: on the simulator a web site was refused, testnut was added under a sloppy
  spelling and stored canonically, chosen for deposits, and a deposit went there.
  Library tests in `WalletLifecycleTests`. Removing a mint was not tried in the app.
- **Where:** `App/CashuBootstrap.swift:12`.
- **Problem:** `https://cashu.cz` is compiled in and is the only mint deposits can use.
  There is no screen to add or choose a mint.
- **Fix:** a mint management screen, with the default as a starting value only.

---

## Phase 4 — Tests, structure and upkeep

### 4.1 Mock mint and money-flow tests
- [x] Done (2026-12-20). Receive moved into the library core and is tested end to end on the
  fake mint (`ReceiveTests`, 8 tests: both token formats, double receive, swap fee, lost
  reply, unreachable mint, crafted tokens refused before any request). `unblind` edge cases
  in `MintTrustTests` (signature count, keyset rotated between request and reply).
  `swift test`: 144 passing.
- No mock `MintAPI` exists, so `spend`, `createToken`, `reconcilePending`, receive,
  deposit and the restore loop have no tests. Build the mock first; items 1.1–1.5,
  1.7 and 2.2–2.5 each need a test on it.

### 4.2 App tests
- [x] Done (2026-12-20). `-uiTestWallet` starts the app on a wallet of 1000 play sats in
  memory on the library's fake mint: no seed, Keychain, wallet files or network. Six UI
  tests (launch, deposit, send and take back, pay with fee and change, receive refusal,
  mints) and three unit tests of the input rules. 18 of 18 over three local runs.
  Not covered by UI tests: scanning, NFC, reset and import (those were checked by hand on
  the simulator, see 3.1).
- Both app test targets hold only Xcode templates. The UI tests launch the real app,
  create a real seed and contact live mints. Add a launch argument for a mock wallet.

### 4.3 Continuous integration
- [x] Done (2026-12-20). GitHub Actions in both repositories, on every push and pull
  request. Library: `swift test`. App: build for macOS, then unit and UI tests on an
  iPhone simulator. Release builds stay with Xcode Cloud.
- Neither repository has CI. Run `swift test` on the library and an app build on push.

### 4.4 Split `WalletView.swift`
- [x] Done (2026-12-20). `WalletView.swift` is the main screen only (288 lines, from about
  1200). `DepositSheets`, `SendSheet` and `ReceiveSheet` each hold their own state, error
  and busy flag. Input tidying, clipboard handling and QR generation each exist once
  (`WalletInput`, `Clipboard`, `TokenQRView.qrImage`). The token screen got explicit
  buttons: "Keep for Later" was a cancel action that iOS 26 does not show as a button.
  Evidence: the UI tests, written before the split, pass after it.
- 829 lines, 22 state properties, five flows. Split into deposit, send and receive
  sheets with their own state; Send and Receive currently share one error and one
  processing flag. Merge the duplicated helpers (QR generation, copy with expiry,
  `cashu:` / `lightning:` stripping, amount parsing).

### 4.5 Remove dead and misleading code
- [x] Done (2026-12-20). Removed from the library: the invoice-only mint path, unused DTOs
  and helpers (`RealMintAPI.swift` 1016 to 771 lines), `Blinder`, `CounterService`,
  `QuoteService` and the `Quote` model, plugins, `CashuManager.send`, events nothing
  emitted, an empty file, leftover "FIX:" comments. From the app: `RestoreView` (in 3.1).
- `ProofService.spend` (`Lib/CocoCashuCore/Services/ProofService.swift:63-85`) is public
  and fabricates a change proof with an empty secret. No callers; remove first.
- Legacy invoice-only mint path, unused DTOs and helpers in `RealMintAPI.swift`, unused
  types (`Blinder`, `CounterService`, `QuoteService` until 1.2 uses it), empty files.
- `App/RestoreView.swift` is unreferenced and has the old unsafe behaviour.
- Leftover "FIX:" and "rest of the function remains the same" comments.

### 4.6 Typed errors
- [x] Done (2026-12-12, library 0.5.0). New cases `mintRejected(status:code:detail:)`, `mintUnreachable`, `noResponse`, `insecureMint`; `provesRequestNotExecuted` and `mintErrorCode` on any `Error`. Tests: `testHTTPErrorsAreClassified`, `testTransportErrorsAreClassified`.
- Mint rejections and transport failures are both `CashuError.network(String)`, and code
  matches on substrings such as "10002". Separate "mint said no" from "no answer"; 1.1,
  1.5 and 2.2 depend on telling them apart.

### 4.7 Dependencies
- [x] Done (2026-12-20). `secp256k1.swift` 0.2.0 to 0.25.1 (only its C library is used) and
  `BIP39` 1.0.1 to 1.0.2, both still pinned exactly. All protocol test vectors pass on the
  new versions, and `testRecoveryPhraseStillGivesTheSameSeed` pins the phrase-to-seed
  step against values computed independently, so an update cannot hand an existing user
  a different wallet.
- `secp256k1.swift` is pinned at 0.2.0; upstream is at 0.25.1. `BIP39` is pinned at
  1.0.1 because 1.0.2 changed its API. Plan an upgrade behind the existing vectors.

### 4.8 Carried over from the earlier plan
- [ ] Mostly done (2026-12-20).
  - Keyset IDs: version-01 IDs are now verified (keys, unit, fee rate, expiry). All three
    mints in use had moved to version 01, so their active keysets were not being checked
    at all. IDs of any other version are refused, including version 02, whose keys this
    wallet cannot use. The derivation was confirmed against the 9 sat keysets those mints
    serve; one is a test vector (`KeysetIdTests`). With every accepted ID verified
    against its keys, separate pinning adds nothing and was not built.
  - Keyset cache: keyed by mint and keyset ID. Signatures are unblinded with the keyset
    their outputs were made for, fetched by ID if the mint has rotated since.
  - DLEQ on received tokens: not added, on purpose. A received token is swapped at once
    and the mint decides whether it is good; the signatures that come back are checked.
  - App lock: optional, off by default (settings, "Require Authentication to Open").
    Seen working on the simulator: turning it on, the prompt after returning from the
    background and at a cold start, unlocking, turning it off. Not tried with Face ID or
    VoiceOver on a device.
  - Induced failures at a real mint (testnut, test sats): with the reply to a swap thrown
    away after the mint ran it, 32 sats were parked and 31 came back on reconcile (1 sat
    fee); with the reply to a payment thrown away, the payment settled with its change.
  - Open, decisions: whether to REQUIRE a DLEQ proof on every signature a mint returns
    (today it must verify if present; without one, signatures returned in the wrong order
    cannot be detected). Certificate pinning: not practical with mints the user adds, so
    proposed to drop. Data Protection entitlement: every wallet file is already written
    with complete protection and the seed is "when unlocked, this device only"; the
    entitlement would add a default for future files, but the entitlements file is shared
    with the Mac build, where it does not apply, so it was left alone.
- DLEQ check on received tokens, and a decision on requiring DLEQ.
- Version-01 keyset ID verification and keyset pinning; the keyset cache is keyed by
  mint only.
- App-launch lock. Certificate pinning. Data Protection entitlement.
- Live test of melt and swap failure paths with induced timeouts.

### 4.9 Documentation, localisation, accessibility
- [ ] Partly done (2026-12-20). `SECURITY_REMEDIATION_PLAN.md` is marked as a historical
  record with its known stale points listed; `README.md` rewritten to match the app.
  Accessibility labels added on the settings button, the amount fields, the token and
  invoice QR codes. The one piece of logic that keyed on English text (the Pay sheet's
  colour) uses a flag now. A string catalog is in the project.
  Open: no translations, and strings built in code are not all in the catalog; a VoiceOver
  pass on a device. The README says MIT, but the repository has no LICENSE file.
- `SECURITY_REMEDIATION_PLAN.md` still describes the NDEF entitlement and
  `NFCNDEFReaderSession`, shows M8 unticked beside "34/34", and lists M2 and M3 as fixed
  where 2.13 and the `requestTokens` mint parameter say otherwise.
- No string catalog; UI logic keys on English text (`hasPrefix("Error")`).
- Missing accessibility labels on the settings button and the invoice QR.

---

## Suggested order

1. **4.1 and 4.6 first**, since most Phase 1 fixes need a mock mint and typed errors to
   be testable.
2. **1.1, 1.3, 1.5, 2.1** as library release 0.5.0, with the app switched to
   `createToken`.
3. **1.2, 1.4, 2.10** together (deposit quotes), then **1.6–1.10**.
4. Phase 2, then Phase 3 before submitting for review.

## Judged sound

NUT-13 derivation and `HDKey`; `hash_to_curve`; DLEQ maths for well-formed proofs;
version-00 keyset ID validation; counter reservation (persisted before any request);
the three-phase structure of `createToken` and `spend`; the CBOR decoder's bounds;
V4 token encoding; BOLT11 amount parsing; keychain handling; HTTPS enforcement; the
seed reveal gate and pasteboard expiry; the claim re-entrancy guard; BC-UR frame
accumulation.
