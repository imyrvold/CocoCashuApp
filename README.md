# CocoCashu 🥥

A native Cashu ecash wallet for iPhone, iPad and Mac, written in SwiftUI on top of the [CocoCashuSwift](https://github.com/imyrvold/CocoCashuSwift) library.

<p align="center">
  <img src="icon.png" alt="CocoCashu icon" width="120" height="120">
</p>

> This is experimental software that holds real money. Ecash is a claim on the mint that issued it: a mint can fail or keep the funds. Use small amounts.

## What it does

- **Deposit** over Lightning: an invoice is created at the mint you choose, saved on the device, and the tokens are collected when it is paid, also after a restart.
- **Send and receive ecash** as a token: QR code (animated for large tokens), copy and paste, or an NFC card. A created token stays saved until you mark it as shared or take it back.
- **Pay Lightning invoices**, with the fee the mint reserves shown before you pay and the unused part returned as change.
- **Payment requests** (NUT-18): show a request as a QR code, or pay one after confirming the amount.
- **Several mints**: balances per mint, a Mints screen to add or remove a mint and to choose where deposits go. A token from a mint you have not used is only accepted after you agree.
- **Recovery phrase** (12 words, NUT-13): funds can be found again at your mints from the phrase alone. Import, reset and showing the phrase ask for Face ID, Touch ID or the passcode.
- **Privacy**: the wallet is covered in the app switcher, and an optional app lock asks for authentication when the app is opened.

## Requirements

- iOS 26.0 or macOS 26.0
- Xcode 27 to build

## Building

1. Clone the repository and open `CocoCashuApp.xcodeproj` in Xcode.
2. Xcode fetches the `CocoCashuSwift` package, which is pinned to an exact version.
3. Choose "My Mac" or an iPhone simulator and run.

## Tests

- **Unit tests** (`CocoCashuAppTests`): what the amount, token and invoice fields accept.
- **UI tests** (`CocoCashuAppUITests`): launch, deposit, send and take back, pay, and the Mints screen. They start the app with `-uiTestWallet`, which gives it a wallet of play money in memory on a fake mint. No recovery phrase is created, and the Keychain, the wallet files and the network are not touched.
- The protocol logic (blinding, swaps, recovery of lost replies, restore) is tested in the library, against the same fake mint.

GitHub Actions builds the app for macOS and iOS and runs both test targets on every push. Release builds are made and uploaded by Xcode Cloud.

## How it is put together

- **CocoCashuApp** (this repository): SwiftUI screens only. `WalletView` is the main screen; deposit, send, receive and pay are separate sheets. `WalletSession` owns the one wallet all windows share and is the only place that replaces it (reset, import).
- **CocoCashuUI** (library): `ObservableWallet`, the wallet's state for SwiftUI, and `CashuWalletFactory`, which assembles a wallet from its files and the Keychain.
- **CocoCashuCore** (library): the Cashu protocol, the cryptography, the mint client, the proof store and the services for deposits, sending, receiving and paying.

Where the wallet stands, what has been checked and what is still open is recorded in [`docs/HARDENING_PLAN.md`](docs/HARDENING_PLAN.md).

## Contributing

Pull requests are welcome. Please run the tests, and build for both macOS and iOS.

## License

MIT
